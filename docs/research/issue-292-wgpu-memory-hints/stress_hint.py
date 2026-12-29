"""Runs tests/fixtures/webgpu_memory_hint_stress with --wgpu-memory-preference
=performance and =memory, and records memory, frame intervals and errors.

    python stress_hint.py --hint <folder> --loss <folder> --out results.json

Each folder holds stress.exe, SDL3.dll and a wgpu_native.dll with #619. The
--loss one also needs the device-loss patches, and a stress.exe built with
-define:ALICORN_WEBGPU_TEST_D3D12_REMOVE_DEVICE=true.

The window takes focus, so every run waits until nobody has used the machine for
--when-idle seconds, and is repeated if someone uses it during the run.
"""
import argparse, ctypes, ctypes.wintypes as w, json, pathlib, random, re, statistics, subprocess, threading, time

MIB = 2**20
user32, kernel32 = ctypes.WinDLL("user32"), ctypes.WinDLL("kernel32")
psapi, pdh = ctypes.WinDLL("psapi"), ctypes.WinDLL("pdh")
ctypes.windll.shcore.SetProcessDpiAwareness(2)
kernel32.OpenProcess.restype = w.HANDLE


class LastInput(ctypes.Structure):
    _fields_ = [("size", w.UINT), ("time", w.DWORD)]


def last_input():
    info = LastInput(8, 0)
    user32.GetLastInputInfo(ctypes.byref(info))
    return info.time


def idle_seconds():
    return ((kernel32.GetTickCount() - last_input()) & 0xFFFFFFFF) / 1000


class MemoryCounters(ctypes.Structure):
    _fields_ = [("size", w.DWORD), ("faults", w.DWORD)] + [(n, ctypes.c_size_t) for n in (
        "peak_ws", "ws", "peak_paged_pool", "paged_pool", "peak_nonpaged", "nonpaged", "pagefile", "peak_pagefile", "private")]


def private_mib(process):
    counters = MemoryCounters(ctypes.sizeof(MemoryCounters))
    psapi.GetProcessMemoryInfo(w.HANDLE(int(process._handle)), ctypes.byref(counters), counters.size)
    return counters.private / MIB


class CounterValue(ctypes.Structure):
    _fields_ = [("name", w.LPWSTR), ("status", w.DWORD), ("value", ctypes.c_double)]


class GpuMemory:
    """Dedicated and shared GPU memory of one process, summed over adapters."""

    def __init__(self, pid):
        self.query, self.counters = w.HANDLE(), {}
        pdh.PdhOpenQueryW(None, 0, ctypes.byref(self.query))
        for name in ("Dedicated", "Shared"):
            counter = w.HANDLE()
            pdh.PdhAddEnglishCounterW(self.query, f"\\GPU Process Memory(*)\\{name} Usage", 0, ctypes.byref(counter))
            self.counters[name] = counter
        self.prefix = f"pid_{pid}_"

    def read(self):
        pdh.PdhCollectQueryData(self.query)
        result = []
        for counter in self.counters.values():
            size, count = w.DWORD(0), w.DWORD(0)
            pdh.PdhGetFormattedCounterArrayW(counter, 0x200, ctypes.byref(size), ctypes.byref(count), None)
            buffer = ctypes.create_string_buffer(size.value or 1)
            failed = pdh.PdhGetFormattedCounterArrayW(counter, 0x200, ctypes.byref(size), ctypes.byref(count), buffer)
            items = ctypes.cast(buffer, ctypes.POINTER(CounterValue))
            result.append(sum(items[i].value for i in range(0 if failed else count.value)
                              if items[i].name.startswith(self.prefix)) / MIB)
        return result

    def close(self):
        pdh.PdhCloseQuery(self.query)


def windows_of(pid):
    found = []

    @ctypes.WINFUNCTYPE(w.BOOL, w.HWND, w.LPARAM)
    def visit(hwnd, _):
        owner = w.DWORD()
        user32.GetWindowThreadProcessId(hwnd, ctypes.byref(owner))
        if owner.value == pid and user32.IsWindowVisible(hwnd):
            found.append(hwnd)
        return True

    user32.EnumWindows(visit, 0)
    return found


def run(folder, arguments, resize, limit):
    """One run, or None if someone used the machine."""
    command = [str(pathlib.Path(folder).resolve() / "stress.exe"), "--timings", *arguments]
    process = subprocess.Popen(command, cwd=folder, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                               encoding="utf-8", errors="replace")
    lines = []
    reader = threading.Thread(target=lambda: [lines.append((time.perf_counter(), line.rstrip())) for line in process.stdout])
    reader.start()
    gpu, samples, sizes, resizes = GpuMemory(process.pid), [], random.Random(1), 0
    started, before, next_sample = time.perf_counter(), last_input(), 0
    interrupted = timed_out = False
    try:
        while process.poll() is None:
            now = time.perf_counter()
            if now >= next_sample:
                samples.append((now, private_mib(process), *gpu.read()))
                next_sample = now + 0.25
            if last_input() != before:
                interrupted = True
                break
            if now - started > limit:
                timed_out = True
                break
            if resize and now - started > 5:
                for hwnd in windows_of(process.pid)[:1]:
                    # NOMOVE | NOZORDER | NOACTIVATE | ASYNCWINDOWPOS
                    user32.SetWindowPos(hwnd, None, 0, 0, sizes.randrange(700, 1900), sizes.randrange(500, 1050), 0x4016)
                    resizes += 1
            time.sleep(0.05)
    finally:
        if process.poll() is None:
            process.kill()
        process.wait()
        reader.join()
        gpu.close()
    if interrupted:
        return None
    return summarize(lines, samples, process.returncode, timed_out, resizes)


def summarize(lines, samples, code, timed_out, resizes):
    text = [line for _, line in lines]
    if code != 0:
        print("\n".join(text[-15:]), flush=True)
    result = {"exit": code, "timed_out": timed_out, "resizes": resizes, "phases": {},
              "peak": [round(max((s[i] for s in samples), default=0), 1) for i in (1, 2, 3)],
              "errors": [line for line in text if re.search(r"uncaptured|FAIL|failed|panicked", line)][:10],
              "recovered": sum("WebGPU device recovered" in line for line in text),
              "result": next((line for line in text if "[hint-stress] result=" in line), "")}
    for line in text:
        if match := re.search(r"adapter backend=.*", line):
            result["adapter"] = match.group(0)
        if match := re.search(r"step_to_present_ns_p50=(\d+) step_to_present_ns_p95=(\d+) step_to_present_ns_p99=(\d+)", line):
            result["last 256 frames, step to present ms"] = [round(int(v) / 1e6, 2) for v in match.groups()]
    begins = [(at, line.split("phase=")[1]) for at, line in lines if "begin phase=" in line]
    ends = {re.search(r"phase=(\w+)", line).group(1): (at, line) for at, line in lines if "end phase=" in line}
    for at, name in begins:
        if name not in ends:
            continue
        end, line = ends[name]
        phase = {key: float(value) for key, value in re.findall(r"(\w+)=([\d.]+)", line)}
        inside = [s for s in samples if at <= s[0] <= end]
        settled = [s for s in inside if s[0] >= (at + end) / 2] or inside
        if settled:
            phase["memory"] = [round(statistics.median(s[i] for s in settled), 1) for i in (1, 2, 3)]
            phase["peak"] = [round(max(s[i] for s in inside), 1) for i in (1, 2, 3)]
        result["phases"][name] = phase
    if samples and samples[-1][0] - samples[0][0] > 60:  # one row per 30 s shows whether memory creeps up
        start = samples[0][0]
        result["series"] = [[round(statistics.median(s[i] for s in group), 1) for i in (1, 2, 3)]
                            for step in range(int(samples[-1][0] - start) // 30 + 1)
                            if (group := [s for s in samples if step * 30 <= s[0] - start < (step + 1) * 30])]
    return result


def cases(options):
    for round_ in range(options.rounds):
        for gpu in ("discrete", "integrated"):
            for backend in ("d3d12", "vulkan"):
                for mode, extra in (("textures", ["--cycles=60"]), ("glyphs", []), ("windows", ["--cycles=8"])):
                    yield f"{gpu} {backend} {mode}", round_, options.hint, [f"--mode={mode}", *extra], gpu, backend, False, 180
    # The second removal hits a device in full use, which aborts in wgpuTextureRelease.
    removal, simulated = "--test-remove-d3d12-device", "--test-simulate-unexpected-device-loss"
    for name, backend, flag, losses, seconds, rounds in (
            ("removal", "d3d12", removal, 1, 5, 10), ("second removal", "d3d12", removal, 2, 5, 3),
            ("simulated loss", "d3d12", simulated, 10, 20, options.rounds),
            ("simulated loss", "vulkan", simulated, 10, 20, options.rounds)):
        for round_ in range(rounds):
            yield (f"discrete {backend} {name}", round_, options.loss,
                   ["--mode=animate", f"--seconds={seconds}", flag, f"--test-device-loss-count={losses}"],
                   "discrete", backend, False, 120)
    for backend in ("d3d12", "vulkan"):
        yield (f"discrete {backend} long", 0, options.hint, ["--mode=animate", f"--seconds={options.long}"],
               "discrete", backend, True, options.long + 60)
    # The long scene without resizing, to tell growth caused by resizing apart.
    for backend in ("d3d12", "vulkan"):
        yield (f"discrete {backend} unresized", 0, options.hint, ["--mode=animate", "--seconds=90"],
               "discrete", backend, False, 150)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--hint", required=True)
    parser.add_argument("--loss", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--rounds", type=int, default=3)
    parser.add_argument("--long", type=int, default=300)
    parser.add_argument("--when-idle", type=float, default=240)
    parser.add_argument("--only", default="", help="regular expression on the case name")
    options = parser.parse_args()
    out = pathlib.Path(options.out)
    results = json.loads(out.read_text()) if out.exists() else {}
    GpuMemory(0).read()  # the first read of a process takes seconds
    for name, round_, folder, arguments, gpu, backend, resize, limit in cases(options):
        if not re.search(options.only, name):
            continue
        order = ("performance", "memory") if round_ % 2 == 0 else ("memory", "performance")
        for preference in order:
            key = f"{name} {preference} {round_}"
            if key in results:
                continue
            full = [*arguments, f"--backend={backend}", f"--wgpu-memory-preference={preference}",
                    f"--wgpu-power-pref={'low' if gpu == 'integrated' else 'high'}"]
            result = None
            while result is None:
                while idle_seconds() < options.when_idle:
                    time.sleep(2)
                result = run(folder, full, resize, limit)
            results[key] = result
            out.write_text(json.dumps(results, indent=1))
            print(time.strftime("%H:%M:%S"), key, "exit", result["exit"], result["peak"], result["result"][14:], result["errors"][:1], flush=True)


if __name__ == "__main__":
    main()
