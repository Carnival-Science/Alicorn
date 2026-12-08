"""GPU execution time of a fixture's command buffers on macOS.

SDL_GPU and the WebGPU hosts expose no timestamp queries to these fixtures, so
this records the process under Xcode's Metal System Trace and reads the GPU's
own intervals.
"""

import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import NamedTuple


class Command_Buffer(NamedTuple):
    busy_ns: int
    # Metal encoders (render and blit passes) that reached the GPU.
    encoders: int


# xctrace occasionally never returns from a recording of a short-lived process.
RECORD_TIMEOUT_SECONDS = 180


def record(command: list[str], trace: Path) -> None:
    for attempt in (1, 2):
        shutil.rmtree(trace, ignore_errors=True)
        try:
            subprocess.run(
                ["xcrun", "xctrace", "record", "--template", "Metal System Trace",
                 "--output", str(trace), "--launch", "--", *command],
                check=False, stdout=subprocess.DEVNULL, timeout=RECORD_TIMEOUT_SECONDS,
            )
        except subprocess.TimeoutExpired:
            print(f"xctrace timed out (attempt {attempt})", file=sys.stderr, flush=True)
            continue
        if trace.exists():
            return
    sys.exit("xctrace did not write a trace")


def command_buffers(trace: Path, process: str, scratch: Path) -> list[Command_Buffer]:
    """The process's command buffers in the order the GPU started them."""
    export = scratch / "gpu-intervals.xml"
    export.unlink(missing_ok=True)
    subprocess.run(
        ["xcrun", "xctrace", "export", "--input", str(trace), "--xpath",
         '/trace-toc/run[@number="1"]/data/table[@schema="metal-gpu-intervals"]',
         "--output", str(export)],
        check=True, stdout=subprocess.DEVNULL,
    )
    root = ET.parse(export).getroot()
    # The export writes each distinct value once and refers back to it by id.
    values = {e.attrib["id"]: e for e in root.iter() if "id" in e.attrib}
    columns = [c.findtext("mnemonic") for c in root.find(".//schema").findall("col")]
    buffers: dict[int, list[tuple[int, int, int]]] = {}
    for row in root.findall(".//row"):
        cells = {
            name: values[cell.attrib["ref"]] if "ref" in cell.attrib else cell
            for name, cell in zip(columns, row)
        }
        # The column reads "name (pid)", and long names can be truncated.
        name = cells["process"].attrib.get("fmt", "").rsplit(" (", 1)[0]
        if name != process and not (len(name) >= 15 and process.startswith(name)):
            continue
        if cells["cmdbuffer-id"].tag == "sentinel":
            continue
        start = int(cells["start"].text)
        buffers.setdefault(int(cells["cmdbuffer-id"].text), []).append(
            (start, start + int(cells["duration"].text), int(cells["encoder-id"].text)))

    result = []
    for intervals in sorted(buffers.values(), key=min):
        # Vertex, fragment and blit channels can overlap, so take their union.
        busy, covered_to = 0, 0
        for start, end, _ in sorted(intervals):
            if end > covered_to:
                busy += end - max(start, covered_to)
                covered_to = end
        result.append(Command_Buffer(busy, len({i[2] for i in intervals})))
    return result


def percentile(values: list[int], fraction: float) -> int:
    ordered = sorted(values)
    return ordered[int(fraction * (len(ordered) - 1))]
