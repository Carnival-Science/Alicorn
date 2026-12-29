"""Measures memory while a window is resized: standalone, and in Alicorn.

    python measure_resize.py --repro <folder> --alicorn <folder> --out results.json

--repro holds resize.exe (repro/main.odin), --alicorn holds stress.exe
(tests/fixtures/webgpu_memory_hint_stress); both need SDL3.dll and wgpu_native.dll.
Runs wait for an idle machine, like stress_hint.py, which this borrows from.
Memory is [private, GPU dedicated, GPU shared, system RAM in use, system commit,
NVIDIA memory in use as its driver reports it] in MiB. The first three belong to
the process and come from Windows counters; the rest cover the whole machine.
"""
import argparse, ctypes, json, pathlib, random, re, subprocess, sys, threading, time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "issue-292-wgpu-memory-hints"))
from stress_hint import GpuMemory, idle_seconds, last_input, private_mib, user32, windows_of


class MemoryStatus(ctypes.Structure):
    _fields_ = [("size", ctypes.c_uint32), ("load", ctypes.c_uint32)] + [(n, ctypes.c_uint64) for n in (
        "total", "available", "commit_limit", "commit_available", "virtual", "virtual_available", "extended")]


def system_memory():
    status = MemoryStatus(ctypes.sizeof(MemoryStatus))
    ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(status))
    return (status.total - status.available) / 2**20, (status.commit_limit - status.commit_available) / 2**20


class NvidiaMemory(ctypes.Structure):
    _fields_ = [("total", ctypes.c_ulonglong), ("free", ctypes.c_ulonglong), ("used", ctypes.c_ulonglong)]


def nvidia_memory():
    """Memory in use on the first NVIDIA GPU, or 0 without one."""
    global nvml, nvidia_device
    try:
        if "nvml" not in globals():
            nvml, nvidia_device = ctypes.CDLL("nvml.dll"), ctypes.c_void_p()
            nvml.nvmlInit_v2()
            nvml.nvmlDeviceGetHandleByIndex_v2(0, ctypes.byref(nvidia_device))
        memory = NvidiaMemory()
        return memory.used / 2**20 if nvml.nvmlDeviceGetMemoryInfo(nvidia_device, ctypes.byref(memory)) == 0 else 0
    except OSError:
        return 0


def run(command, limit, resize=None):
    """One run, or None if someone used the machine. resize: (mode, seconds)."""
    process = subprocess.Popen(command, cwd=pathlib.Path(command[0]).parent, stdout=subprocess.PIPE,
                               stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace")
    lines, samples = [], []
    start = time.perf_counter()
    reader = threading.Thread(target=lambda: [lines.append((time.perf_counter() - start, line.rstrip())) for line in process.stdout])
    reader.start()
    gpu, sizes, before, next_sample, resizes, outcome = GpuMemory(process.pid), random.Random(1), last_input(), 0, 0, "ok"
    try:
        while process.poll() is None:
            now = time.perf_counter() - start
            if now >= next_sample:
                samples.append([round(now, 2)] + [round(value, 1) for value in (private_mib(process), *gpu.read(), *system_memory(), nvidia_memory())])
                next_sample = now + 0.25
            if last_input() != before:
                outcome = "interrupted"
                break
            if now > limit:
                outcome = "timed out"
                break
            if resize and 5 < now < 5 + resize[1]:
                size = ((1200, 760), (1600, 960))[resizes % 2] if resize[0] == "alternate" else (sizes.randrange(700, 1900), sizes.randrange(500, 1050))
                for hwnd in windows_of(process.pid)[:1]:
                    user32.SetWindowPos(hwnd, None, 0, 0, *size, 0x4016)
                    resizes += 1
            time.sleep(0.05)
    finally:
        if process.poll() is None:
            process.kill()
        process.wait()
        reader.join()
        gpu.close()
    if outcome == "interrupted":
        return None
    result = {"exit": process.returncode, "outcome": outcome, "resizes": resizes,
              "output": [line for _, line in lines if re.search(r"adapter|live |FAILED|panicked|result=|configures=|error", line)][:12],
              "marks": [[round(at, 2), line.split("] ")[1]] for at, line in lines if " phase=" in line], "samples": samples}
    if process.returncode:
        print("\n".join(line for _, line in lines[-10:]), flush=True)
    return result


def busy():
    """Whether another measurement's window is open."""
    listed = subprocess.run(["tasklist", "/nh", "/fo", "csv"], capture_output=True, text=True, errors="replace").stdout
    return '"stress.exe"' in listed or '"resize.exe"' in listed


def at(samples, when):
    """Memory at the last sample no later than when."""
    return ([s for s in samples if s[0] <= when] or samples[:1])[-1][1:]


def cases(options):
    repro, alicorn = (str(pathlib.Path(folder).resolve() / name) for folder, name in ((options.repro, "resize.exe"), (options.alicorn, "stress.exe")))
    def standalone(name, *arguments):
        return f"standalone {name}", [repro, *arguments], 400, None
    yield standalone("vulkan", "--api=vulkan")
    yield standalone("wgpu vulkan", "--api=wgpu")
    yield standalone("wgpu d3d12", "--api=wgpu", "--backend=d3d12")
    yield standalone("vulkan radeon", "--api=vulkan", "--gpu=low")
    yield standalone("wgpu vulkan radeon", "--api=wgpu", "--gpu=low")
    for present in ("mailbox", "immediate"):
        yield standalone(f"vulkan {present}", "--api=vulkan", f"--present={present}")
    for size in ("alternate", "same", "none"):
        yield standalone(f"vulkan size {size}", "--api=vulkan", f"--size={size}")
    for replace in ("destroy", "surface"):
        yield standalone(f"vulkan replace {replace}", "--api=vulkan", f"--replace={replace}")
        yield standalone(f"wgpu vulkan replace {replace}", "--api=wgpu", f"--replace={replace}")
    for scene in ("empty", "static", "animate"):
        yield f"alicorn {scene} random", [alicorn, f"--mode={scene}", "--seconds=60", "--backend=vulkan"], 120, ("random", 45)
    yield "alicorn empty alternate", [alicorn, "--mode=empty", "--seconds=60", "--backend=vulkan"], 120, ("alternate", 45)
    yield "alicorn empty radeon", [alicorn, "--mode=empty", "--seconds=60", "--backend=vulkan", "--wgpu-power-pref=low"], 120, ("random", 45)
    # Pass --alicorn a build with one configure per resize for these.
    for scene, size in (("empty", "alternate"), ("empty", "random"), ("animate", "random")):
        yield f"alicorn fixed {scene} {size}", [alicorn, f"--mode={scene}", "--seconds=60", "--backend=vulkan"], 120, (size, 45)
    yield "alicorn fixed empty radeon", [alicorn, "--mode=empty", "--seconds=60", "--backend=vulkan", "--wgpu-power-pref=low"], 120, ("random", 45)
    # The window is resized from outside while the program keeps presenting.
    def follow(name, *arguments, size="alternate"):
        return f"follow {name}", [repro, "--follow=45", *arguments], 100, (size, 32)
    yield follow("vulkan", "--api=vulkan")
    yield follow("wgpu vulkan", "--api=wgpu")
    yield follow("wgpu d3d12", "--api=wgpu", "--backend=d3d12")
    yield follow("vulkan late 3", "--api=vulkan", "--late=3")
    yield follow("vulkan twice", "--api=vulkan", "--twice")
    yield follow("wgpu vulkan twice", "--api=wgpu", "--twice")
    yield follow("vulkan twice replace destroy", "--api=vulkan", "--twice", "--replace=destroy")
    yield follow("vulkan mailbox", "--api=vulkan", "--present=mailbox")
    yield follow("vulkan replace destroy", "--api=vulkan", "--replace=destroy")
    yield follow("vulkan replace surface", "--api=vulkan", "--replace=surface")
    yield follow("vulkan radeon", "--api=vulkan", "--gpu=low")
    yield follow("vulkan radeon replace destroy", "--api=vulkan", "--gpu=low", "--replace=destroy")
    yield follow("vulkan radeon mailbox", "--api=vulkan", "--gpu=low", "--present=mailbox")
    yield follow("wgpu d3d12 radeon", "--api=wgpu", "--backend=d3d12", "--gpu=low")
    # Five minutes of resizing, then one minute of drawing without it.
    for name in ("alicorn long", "alicorn fixed long"):
        yield name, [alicorn, "--mode=animate", "--seconds=365", "--backend=vulkan"], 420, ("random", 300)
    yield "follow vulkan twice long", [repro, "--follow=365", "--api=vulkan", "--twice"], 420, ("random", 300)
    yield "follow vulkan long", [repro, "--follow=365", "--api=vulkan"], 420, ("random", 300)
    # Whether the driver's total registers memory that is known to be allocated.
    yield "alicorn textures", [alicorn, "--mode=textures", "--cycles=5", "--backend=vulkan"], 120, None
    # The run that first showed gigabytes, repeated with the driver's total.
    for preference in ("performance", "memory"):
        yield (f"alicorn original {preference}", [alicorn, "--timings", "--mode=animate", "--seconds=300", "--backend=vulkan",
               f"--wgpu-memory-preference={preference}", "--wgpu-power-pref=high"], 360, ("random", 300))
    yield standalone("vulkan long", "--api=vulkan", "--configures=8000", "--every=1", "--idle=300")[:2] + (1200, None)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--repro", required=True)
    parser.add_argument("--alicorn", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--when-idle", type=float, default=240)
    parser.add_argument("--only", default="", help="regular expression on the case name")
    options = parser.parse_args()
    out = pathlib.Path(options.out)
    results = json.loads(out.read_text()) if out.exists() else {}
    GpuMemory(0).read()  # the first read of a process takes seconds
    for name, command, limit, resize in cases(options):
        if name in results or not re.search(options.only, name):
            continue
        result = None
        while result is None:
            while idle_seconds() < options.when_idle or busy():
                time.sleep(2)
            result = run(command, limit, resize)
        results[name] = result
        out.write_text(json.dumps(results))
        marks = [(5, "resize start"), (5 + resize[1], "resize end")] if resize else result["marks"]
        print(time.strftime("%H:%M:%S"), name, "exit", result["exit"], result["outcome"], "resizes", result["resizes"],
              *(f"| {label.replace('phase=', '')} {at(result['samples'], when)}" for when, label in marks), flush=True)


if __name__ == "__main__":
    main()
