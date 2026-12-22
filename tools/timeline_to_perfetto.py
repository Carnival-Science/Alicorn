#!/usr/bin/env python3
"""Convert an Alicorn flight-recorder timeline into Perfetto JSON events."""

import argparse
from decimal import Decimal
import json
from pathlib import Path

from correlate_scroll_present import perfetto_trace


def convert(timeline):
    if timeline.get("schema") != 1 or timeline.get("kind") != "alicorn-flight-recorder":
        raise ValueError("unsupported Alicorn timeline schema")
    if timeline.get("timestamp_clock") != "monotonic":
        raise ValueError("unsupported timestamp clock")
    events = []
    for sample in timeline["samples"]:
        events.append({
            "name": sample["activity_class"],
            "cat": "work",
            "ph": "i",
            "s": "t",
            "pid": 1,
            "tid": 1,
            "ts": sample["timestamp_ns"] / 1000,
            "args": {
                "sequence": sample.get("sequence"),
                "cause": sample["cause"],
                "work": sample["work"],
                "timing_ns": sample["timing_ns"],
            },
        })
    for pointer in timeline["pointer_events"]:
        events.append({
            "name": pointer["kind"],
            "cat": "pointer",
            "ph": "i",
            "s": "t",
            "pid": 1,
            "tid": 2,
            "ts": pointer["timestamp_ns"] / 1000,
            "args": {
                "sequence": pointer["sequence"],
                "cause_id": pointer["cause_id"],
                "target": pointer["target"],
            },
        })
    events.sort(key=lambda event: event["ts"])
    return {"traceEvents": events, "displayTimeUnit": "ns"}



def convert_aligned(timeline, scroll):
    """Align a host recorder and a correlated Windows capture using its QPC pair."""
    clock = timeline.get("clock_calibration", {})
    if clock.get("domain") != "windows_qpc" or clock.get("frequency", 0) <= 0:
        raise ValueError("a Windows QPC clock calibration is required")
    events = convert(timeline)["traceEvents"]
    matches = scroll["matches"]
    if not matches:
        raise ValueError("no correlated scroll matches")
    anchor_us = Decimal(clock["counter"]) * 1_000_000 / Decimal(clock["frequency"])
    host_us = Decimal(clock["host_ns"]) / 1000
    first_scroll_us = min(Decimal(m["input_qpc_ms"]) * 1000 for m in matches)
    first_host_us = min((anchor_us + Decimal(str(e["ts"])) - host_us for e in events),
                        default=first_scroll_us)
    origin = min(first_host_us, first_scroll_us)
    for event in events:
        event["ts"] = float(anchor_us + Decimal(str(event["ts"])) - host_us - origin)
    for event in perfetto_trace(matches)["traceEvents"]:
        event["ts"] += float(first_scroll_us - origin)
        event["tid"] = 3
        events.append(event)
    events.sort(key=lambda event: event["ts"])
    return {"traceEvents": events, "displayTimeUnit": "ns", "otherData": {
        "clock_domain": "windows_qpc", "calibration_uncertainty_ns": clock["uncertainty_ns"],
        "note": "Alignment excludes clock drift and PresentMon timestamp rounding.",
    }}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("timeline", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--scroll-matches", type=Path, help="Align with correlated Windows scroll JSON")
    args = parser.parse_args()
    try:
        timeline = json.loads(args.timeline.read_text(encoding="utf-8"))
        if args.scroll_matches:
            trace = convert_aligned(timeline, json.loads(args.scroll_matches.read_text(encoding="utf-8")))
        else:
            trace = convert(timeline)
        args.output.write_text(json.dumps(trace, separators=(",", ":")), encoding="utf-8")
    except (OSError, ValueError, KeyError, TypeError) as error:
        parser.exit(1, f"timeline conversion failed: {error}\n")


if __name__ == "__main__":
    main()
