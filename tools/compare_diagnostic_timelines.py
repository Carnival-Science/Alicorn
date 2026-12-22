#!/usr/bin/env python3
"""Compare bounded Alicorn recorder captures without exposing input payloads."""

import argparse
from collections import Counter, defaultdict
import json
import math
from pathlib import Path


def summarize(timeline):
    if (timeline.get("schema"), timeline.get("kind"), timeline.get("timestamp_clock")) != (
            1, "alicorn-flight-recorder", "monotonic"):
        raise ValueError("unsupported recorder schema or clock")
    work = Counter()
    timing = defaultdict(list)
    activity = Counter()
    gauges = defaultdict(list)
    samples = timeline["samples"]
    for sample in samples:
        activity[sample["activity_class"]] += 1
        for name, value in sample["work"].items():
            if name == "persistent_bytes_live" and type(value) is int and value >= 0:
                gauges[name].append(value)
            elif type(value) is int and value >= 0:
                work[name] += value
            elif isinstance(value, dict):
                for child, count in value.items():
                    if type(count) is int and count >= 0:
                        work[f"{name}.{child}"] += count
        for name, value in sample["timing_ns"].items():
            if type(value) is int and value >= 0:
                timing[name].append(value)

    def percentiles(values):
        values.sort()
        return {f"p{p}": values[math.ceil(len(values) * p / 100) - 1] for p in (50, 95, 99)}

    return {"samples": len(samples), "activity": dict(activity), "work_totals": dict(work),
            "timing_ns": {name: percentiles(values) for name, values in timing.items()},
            "gauges": {name: {"last": values[-1], "peak": max(values)} for name, values in gauges.items()}}


def compare(before, after):
    left, right = summarize(before), summarize(after)
    # Missing counters are unknown, not zero. Totals depend on sample count.
    return {"before": left, "after": right, "work_delta": {
        key: right["work_totals"][key] - left["work_totals"][key]
        for key in sorted(left["work_totals"].keys() & right["work_totals"].keys())
    }}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("before", type=Path)
    parser.add_argument("after", type=Path)
    args = parser.parse_args()
    try:
        captures = [json.loads(path.read_text(encoding="utf-8")) for path in (args.before, args.after)]
        print(json.dumps(compare(*captures), indent=2, sort_keys=True))
    except (OSError, ValueError, TypeError, KeyError) as error:
        parser.exit(1, f"comparison failed: {error}\n")


if __name__ == "__main__":
    main()
