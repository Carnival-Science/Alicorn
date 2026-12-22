#!/usr/bin/env python3
"""Match isolated SDL wheel batches to PresentMon records on Windows."""

import argparse
import csv
from decimal import Decimal, InvalidOperation
import json
from pathlib import Path
import re

WHEEL_EVENT = 1027  # SDL3 EVENT_MOUSE_WHEEL


def correlate(lines, rows, process_id):
    batches = []
    for line in lines:
        if line.startswith("[alicorn-input-batch]"):
            batches.append({key: int(value) for key, value in re.findall(r"(\w+)=(\d+)", line)})
    matches, rejected = [], []
    used = set()
    for batch in batches:
        reason = None
        if batch["kind"] != WHEEL_EVENT or batch["count"] != 1:
            reason = "not an isolated wheel input"
        frequency = Decimal(batch["qpc_frequency"])
        if not frequency or not batch["input_qpc"] or not batch["present_start_qpc"]:
            reason = "missing clock data"
        if reason:
            rejected.append({"input": batch["first"], "reason": reason})
            continue
        start = Decimal(batch["present_start_qpc"]) * 1000 / frequency
        end = Decimal(batch["present_end_qpc"]) * 1000 / frequency
        input_ms = Decimal(batch["input_qpc"]) * 1000 / frequency
        if not input_ms <= start <= end:
            rejected.append({"input": batch["first"], "reason": "invalid clock order"})
            continue
        candidates = []
        for index, row in enumerate(rows):
            if row["ProcessID"] != str(process_id):
                continue
            try:
                # In the default CSV format CPUStart is the start of CPU work.
                # MsCPUBusy ends at Present(), not at CPUStart.
                timestamp = Decimal(row["CPUStartQPCTimeInMs"]) + Decimal(row["MsCPUBusy"])
                if not timestamp.is_finite():
                    continue
            except InvalidOperation:
                continue
            if start <= timestamp <= end:
                candidates.append((index, row, timestamp))
        if len(candidates) != 1:
            rejected.append({"input": batch["first"], "reason": f"{len(candidates)} present matches"})
            continue
        index, row, timestamp = candidates[0]
        if index in used or row["MsUntilDisplayed"] in ("", "NA"):
            rejected.append({"input": batch["first"], "reason": "duplicate or undisplayed present"})
            continue
        display_delay = Decimal(row["MsUntilDisplayed"])
        if not display_delay.is_finite() or display_delay < 0:
            rejected.append({"input": batch["first"], "reason": "invalid display delay"})
            continue
        used.add(index)
        latency = timestamp + display_delay - input_ms
        if latency < 0:
            rejected.append({"input": batch["first"], "reason": "negative latency"})
            continue
        matches.append({
            "input": batch["first"],
            "submission": batch["submission"],
            "revision": batch["revision"],
            "latency_ms": float(latency),
            "present_call_ms": float(end - start),
            "present_mode": row["PresentMode"],
            "sync_interval": row["SyncInterval"],
            "input_qpc_ms": str(input_ms),
            "present_qpc_ms": str(timestamp),
            "display_qpc_ms": str(timestamp + display_delay),
        })
    return {"matches": matches, "rejected": rejected}


def perfetto_trace(matches):
    """Export only the correlated QPC domain; display times are estimates."""
    events = []
    if not matches:
        return {"traceEvents": events}
    origin = min(Decimal(match["input_qpc_ms"]) for match in matches)
    for match in matches:
        start = Decimal(match["input_qpc_ms"])
        present = Decimal(match["present_qpc_ms"])
        display = Decimal(match["display_qpc_ms"])
        args = {"input": match["input"], "submission": match["submission"],
                "revision": match["revision"], "present_call_ms": match["present_call_ms"]}
        events.append({"name": "Wheel to display (estimated)", "cat": "latency",
                       "ph": "X", "pid": 1, "tid": 1,
                       "ts": float((start-origin)*1000), "dur": float((display-start)*1000),
                       "args": args})
        events.append({"name": "Present", "cat": "latency", "ph": "i", "s": "t",
                       "pid": 1, "tid": 1, "ts": float((present-origin)*1000), "args": args})
    return {"traceEvents": events, "displayTimeUnit": "ms"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("application_log", type=Path)
    parser.add_argument("presentmon_csv", type=Path)
    parser.add_argument("--pid", required=True, type=int)
    parser.add_argument("--trace", type=Path, help="Write a QPC-only Perfetto trace")
    args = parser.parse_args()
    try:
        with args.presentmon_csv.open(encoding="utf-8-sig", newline="") as stream:
            rows = list(csv.DictReader(stream))
        result = correlate(args.application_log.read_text(encoding="utf-8").splitlines(), rows, args.pid)
        print(json.dumps(result, indent=2))
        if not result["matches"]:
            raise ValueError("no unambiguous displayed wheel frames")
        if args.trace:
            args.trace.write_text(json.dumps(perfetto_trace(result["matches"])), encoding="utf-8")
    except (OSError, ValueError, KeyError, InvalidOperation) as error:
        parser.exit(1, f"correlation failed: {error}\n")


if __name__ == "__main__":
    main()
