#!/usr/bin/env python3
"""GPU execution time for the issue #201 point-marker fixture on macOS.

SDL_GPU exposes no timestamp queries, so this records the fixture under Xcode's
Metal System Trace and reads the GPU's own per-command-buffer intervals. Build
the fixture first with tools/validate_point_markers.sh.

    python3 tools/point_marker_gpu_time.py [--binary PATH] [--trace DIR.trace]
"""

import argparse
import sys
import tempfile
from pathlib import Path

import metal_gpu_trace as gpu

PROCESS = "alicorn_point_marker_validation"

# Submission order of native/sdl_gpu/point_marker_validation.odin. Each runtime
# submits one resource upload before its first frame.
CASES = 16
DENSE_AFTER_CASE = 10  # 1920px, 4x4, 1x
DENSE_FRAMES = 64
SWEEP_COUNTS = (128, 512, 1024, 1365)
SWEEP_FRAMES = 64
EXPECTED_BUFFERS = 2 * CASES + DENSE_FRAMES + len(SWEEP_COUNTS) * (1 + SWEEP_FRAMES)


def percentile(values: list[int], fraction: float) -> int:
    ordered = sorted(values)
    rank = -(-len(ordered) * int(fraction * 100) // 100)
    return ordered[min(max(rank, 1), len(ordered)) - 1]


def report(name: str, frames: list[int]) -> None:
    print("issue_201_gpu_time", "case", name, "frames", len(frames),
          "gpu_busy_p50_ns", percentile(frames, 0.50),
          "gpu_busy_p95_ns", percentile(frames, 0.95))


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--binary", type=Path,
                        default=Path(__file__).resolve().parent.parent / "out" / PROCESS)
    parser.add_argument("--trace", type=Path, help="reuse a recorded trace")
    args = parser.parse_args()

    with tempfile.TemporaryDirectory() as directory:
        scratch = Path(directory)
        trace = args.trace
        if trace is None:
            if not args.binary.exists():
                sys.exit(f"missing {args.binary}; run tools/validate_point_markers.sh first")
            trace = scratch / "markers.trace"
            gpu.record([str(args.binary), "--driver=metal"], trace)
        busy = [frame.busy_ns for frame in gpu.command_buffers(trace, PROCESS, scratch)]

    if len(busy) != EXPECTED_BUFFERS:
        sys.exit(f"expected {EXPECTED_BUFFERS} command buffers, traced {len(busy)}; "
                 "the fixture's submission order changed")
    start = 2 * DENSE_AFTER_CASE
    report("dense-1920px-640-markers-639-lines", busy[start:start + DENSE_FRAMES])
    start = 2 * CASES + DENSE_FRAMES
    for count in SWEEP_COUNTS:
        report(f"markers-{count}", busy[start + 1:start + 1 + SWEEP_FRAMES])
        start += 1 + SWEEP_FRAMES


if __name__ == "__main__":
    main()
