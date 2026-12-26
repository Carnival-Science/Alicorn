"""Sample a visible Linux desktop process without instrumenting the application."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import time


def sample(root):
    # The comm field may contain spaces and closing parentheses.
    fields = (root / "stat").read_text().rsplit(")", 1)[1].split()
    timestamp = time.monotonic_ns()
    if fields[0] == "Z":
        raise RuntimeError("process exited")
    memory = {}
    for line in (root / "smaps_rollup").read_text().splitlines():
        key, _, value = line.partition(":")
        if key in ("Rss", "Pss", "Private_Clean", "Private_Dirty", "Swap"):
            memory[key] = int(value.split()[0]) * 1024
    return dict(monotonic_ns=timestamp, start_ticks=int(fields[19]),
                user_ticks=int(fields[11]), system_ticks=int(fields[12]),
                rss_bytes=memory["Rss"], pss_bytes=memory["Pss"],
                threads=int(fields[17]), private_clean_bytes=memory["Private_Clean"],
                private_dirty_bytes=memory["Private_Dirty"],
                private_bytes=memory["Private_Clean"] + memory["Private_Dirty"],
                swap_bytes=memory["Swap"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pid", type=int)
    parser.add_argument("--revision", required=True)
    parser.add_argument("--profile", required=True)
    args = parser.parse_args()
    root = Path("/proc") / str(args.pid)
    exe = root / "exe"
    initial = sample(root)
    with exe.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    time.sleep(3)
    samples = [sample(root)]
    for _ in range(5):
        time.sleep(1)
        samples.append(sample(root))
    if any(s["start_ticks"] != initial["start_ticks"] for s in samples):
        raise RuntimeError("PID changed during measurement")
    first, last = samples[0], samples[-1]
    elapsed = (last["monotonic_ns"] - first["monotonic_ns"]) / 1e9
    ticks = sum(last[k] - first[k] for k in ("user_ticks", "system_ticks"))
    hz = os.sysconf("SC_CLK_TCK")
    print(json.dumps(dict(schema=1, revision=args.revision, profile=args.profile,
                          kernel=platform.release(), arch=platform.machine(),
                          executable_bytes=exe.stat().st_size, sha256=digest,
                          ticks_per_second=hz, elapsed_seconds=elapsed,
                          cpu_percent_per_tick=100 / hz / elapsed,
                          cpu_percent_one_core=100 * ticks / hz / elapsed,
                          samples=samples), indent=2))


if __name__ == "__main__":
    main()
