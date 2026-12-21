#!/usr/bin/env python3
"""Convert an Alicorn flight-recorder timeline into Perfetto JSON events."""

import argparse
import json
from pathlib import Path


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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("timeline", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    try:
        trace = convert(json.loads(args.timeline.read_text(encoding="utf-8")))
        args.output.write_text(json.dumps(trace, separators=(",", ":")), encoding="utf-8")
    except (OSError, ValueError, KeyError, TypeError) as error:
        parser.exit(1, f"timeline conversion failed: {error}\n")


if __name__ == "__main__":
    main()
