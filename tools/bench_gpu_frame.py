#!/usr/bin/env python3
"""Run benchmarks/gpu_frame under Metal System Trace (issues #168 and #171).

    python3 tools/bench_gpu_frame.py --binary PATH [--scales 1 2] [--frames 120] [--interactions NAME ...]

Each line adds the GPU's busy time and Metal pass count per measured frame to
the fixture's own CPU timings.
"""

import argparse
import subprocess
import tempfile
from pathlib import Path

import metal_gpu_trace as gpu

INTERACTIONS = ("unchanged", "typing", "selection", "scroll", "tabs", "dense", "damage_floor")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--binary", type=Path, required=True)
    parser.add_argument("--scales", nargs="+", default=["1", "2"])
    parser.add_argument("--frames", type=int, default=120)
    parser.add_argument("--interactions", nargs="+", default=INTERACTIONS)
    args = parser.parse_args()
    binary = args.binary.resolve()

    with tempfile.TemporaryDirectory() as directory:
        scratch = Path(directory)
        for scale in args.scales:
            for interaction in args.interactions:
                command = [str(binary), f"--interaction={interaction}",
                           f"--scale={scale}", f"--frames={args.frames}"]
                # CPU timings come from an untraced run: tracing adds overhead.
                timings = subprocess.run(command, check=True, capture_output=True,
                                         text=True).stdout.strip()
                trace = scratch / f"{interaction}-{scale}.trace"
                gpu.record(command, trace)
                # The measured frames are the last command buffers submitted.
                frames = gpu.command_buffers(trace, binary.name, scratch)[-args.frames:]
                busy = [frame.busy_ns for frame in frames]
                print(timings,
                      "gpu_busy_p50_ns", gpu.percentile(busy, 0.50),
                      "gpu_busy_p95_ns", gpu.percentile(busy, 0.95),
                      "metal_passes", gpu.percentile([f.encoders for f in frames], 0.50),
                      flush=True)


if __name__ == "__main__":
    main()
