"""Compare wgpu_native.dll variants under one Scratchpad release build (Windows).

    python measure_hint.py --tools SCRATCHPAD/tools --runs DIR --out DIR

DIR/<variant>/ holds identical copies of the build except wgpu_native.dll.
Variants take turns and the order rotates each round. Every run that needs the
keyboard or pointer waits until nobody has used the machine for --when-idle
seconds, and is repeated if someone uses it during the run.
"""
import argparse, ctypes, ctypes.wintypes as w, json, os, pathlib, random, re, shutil, subprocess, sys, tempfile, time

parser = argparse.ArgumentParser()
parser.add_argument("--tools", required=True)
parser.add_argument("--runs", required=True)
parser.add_argument("--out", required=True)
parser.add_argument("--variants", default="shipped,stock,hint")
parser.add_argument("--rounds", type=int, default=3)
parser.add_argument("--starts", type=int, default=12)
parser.add_argument("--when-idle", type=float, default=180)
parser.add_argument("--stages", default="memory,vulkan,startup,resize,latency,frontend")
options = parser.parse_args()
sys.path.insert(0, options.tools)
import measure_frontend as mf
import memory_matrix as mm
import measure_latency as ml

ctypes.windll.shcore.SetProcessDpiAwareness(2)
VARIANTS = options.variants.split(",")
RUNS = pathlib.Path(options.runs).resolve()
OUT = pathlib.Path(options.out).resolve()
OUT.mkdir(parents=True, exist_ok=True)
ml.App.presence = ml.Presence(options.when_idle)
LARGE = ml.go_file(13_500)
TYPED = "scratchpad" * 64
results = json.loads((OUT / "results.json").read_text()) if (OUT / "results.json").exists() else {}


def exe(variant):
    return str(RUNS / variant / "scratchpad-alicorn.exe")


def save():
    (OUT / "results.json").write_text(json.dumps(results, indent=1))


def gpu_memory(pid):
    script = (f"(Get-Counter -ErrorAction SilentlyContinue -Counter '\\GPU Process Memory(pid_{pid}_*)\\Dedicated Usage',"
              f"'\\GPU Process Memory(pid_{pid}_*)\\Shared Usage').CounterSamples | ForEach-Object {{ \"$($_.Path)|$($_.CookedValue)\" }}")
    output = subprocess.run(["powershell", "-NoProfile", "-Command", script], capture_output=True, text=True).stdout
    totals = {"dedicated": 0.0, "shared": 0.0}
    for line in output.splitlines():
        path, _, value = line.rpartition("|")
        for name in totals:
            if name + " usage" in path.lower():
                totals[name] += float(value) / 2**20
    return totals


def sample(app, prefix):
    gpu = gpu_memory(app.process.pid)
    return {f"{prefix} private MiB": mf.private_mb(app.handle),
            f"{prefix} GPU dedicated MiB": gpu["dedicated"], f"{prefix} GPU shared MiB": gpu["shared"]}


def fields(log):
    """The key=value pairs of the startup and timing lines."""
    out = {}
    for line in log.read_text(errors="replace").splitlines():
        if line.startswith(("[alicorn-webgpu-startup]", "[alicorn-webgpu-timing]")):
            out.update({k: int(v) for k, v in re.findall(r"(\w+)=(\d+)\b", line)})
    return out


def percentiles(values):
    return {f"p{int(f * 100)}": ml.percentile(values, f) for f in (0.5, 0.95, 0.99)}


def modules(app):
    """Path of the wgpu_native.dll the process really loaded."""
    script = f"(Get-Process -Id {app.process.pid}).Modules | Where-Object ModuleName -eq 'wgpu_native.dll' | ForEach-Object FileName"
    return subprocess.run(["powershell", "-NoProfile", "-Command", script], capture_output=True, text=True).stdout.strip()


def memory_run(variant, workspace, log, arguments):
    path = workspace / "large.go"
    path.write_text(LARGE, encoding="utf-8", newline="\n")
    app = ml.App(exe(variant), workspace, log, arguments)
    try:
        time.sleep(5)
        loaded = modules(app)
        if pathlib.Path(loaded).resolve() != (RUNS / variant / "wgpu_native.dll").resolve():
            raise SystemExit(f"wrong DLL loaded: {loaded}")
        result = sample(app, "startup")
        app.open("large.go")
        result.update(sample(app, "opened"))
        ml.control(app.hwnd, ml.HOME)
        time.sleep(1)
        for character in TYPED:
            mm.post_char(app.hwnd, character)
            time.sleep(0.05)
        time.sleep(2)
        app.presence.check()
        result.update(sample(app, "typed"))
        ml.control(app.hwnd, ord("S"))
        time.sleep(1.5)
        if TYPED not in path.read_text(encoding="utf-8"):
            raise RuntimeError("the saved file does not hold the typed text")
        before, clock = mf.cpu_ms(app.handle), time.perf_counter()
        time.sleep(30)
        result["idle CPU %"] = (mf.cpu_ms(app.handle) - before) / ((time.perf_counter() - clock) * 1000) * 100
        app.presence.check()
        result.update(sample(app, "idle 30s"))
        app.finish()
    finally:
        app.stop()
    timing = fields(log)
    for name in ("step_to_present", "surface_acquire", "renderer_encode", "queue_submit", "surface_present_call", "input_to_submit"):
        for p in ("p50", "p95", "p99"):
            result[f"typing {name} {p} ms"] = timing[f"{name}_ns_{p}"] / 1e6
    return result


def resize_run(variant, workspace, log):
    (workspace / "large.go").write_text(LARGE, encoding="utf-8", newline="\n")
    app = ml.App(exe(variant), workspace, log, [])
    try:
        app.open("large.go")
        calls, sizes = [], random.Random(1)
        before, clock = mf.cpu_ms(app.handle), time.perf_counter()
        for _ in range(360):
            width, height = sizes.randrange(900, 1900), sizes.randrange(600, 1100)
            start = time.perf_counter()
            # NOMOVE | NOZORDER | NOACTIVATE
            mm.user32.SetWindowPos(app.hwnd, None, 0, 0, width, height, 0x0002 | 0x0004 | 0x0010)
            calls.append((time.perf_counter() - start) * 1000)
            time.sleep(0.02)
        elapsed = time.perf_counter() - clock
        cpu = mf.cpu_ms(app.handle) - before
        time.sleep(1)
        app.presence.check()
        result = sample(app, "after resize")
        # Not App.finish: it wants key input records, which the resizes push out.
        mf.user32.PostMessageW(app.hwnd, ml.WM_CLOSE, 0, 0)
        app.process.wait(timeout=10)
    finally:
        app.stop()
    timing = fields(log)
    result.update({"CPU per resize ms": cpu / 360, "360 resizes s": elapsed,
                   "frames": timing["samples"] + timing["overwritten"]})
    result.update({f"SetWindowPos {k} ms": v for k, v in percentiles(calls).items()})
    for name in ("step_to_present", "surface_acquire", "renderer_encode", "surface_present_call"):
        for p in ("p50", "p95", "p99"):
            result[f"resize {name} {p} ms"] = timing[f"{name}_ns_{p}"] / 1e6
    return result


def startup_run(variant, workspace, log):
    profile = tempfile.mkdtemp(prefix="scratchpad-start-profile-")
    environment = dict(os.environ, SCRATCHPAD_CONFIG_DIR=profile, SCRATCHPAD_ALICORN_WORKSPACE=str(workspace),
                       SCRATCHPAD_DISABLE_SESSION="1", SCRATCHPAD_DISABLE_RECOVERY="1")
    ml.App.presence.wait()
    with open(log, "w") as output:
        launched = time.time_ns()
        process = subprocess.Popen([exe(variant), "--timings"], env=environment, stdout=output, stderr=output)
    try:
        deadline = time.perf_counter() + 60
        while not (hwnd := mf.window_of(process.pid)):
            if process.poll() is not None or time.perf_counter() > deadline:
                raise RuntimeError(f"no window; see {log}")
            time.sleep(0.01)
        time.sleep(2)
        mf.user32.PostMessageW(hwnd, ml.WM_CLOSE, 0, 0)
        process.wait(timeout=10)
    finally:
        process.kill()
        process.wait()
        shutil.rmtree(profile, ignore_errors=True)
    timing = fields(log)
    before = (timing["startup_origin_unix_ns"] - launched) / 1e6
    return {"launch to first present ms": before + timing["first_present_ns"] / 1e6,
            "host start to first present ms": timing["first_present_ns"] / 1e6,
            "device creation ms": (timing["device_ready_ns"] - timing["device_request_ns"]) / 1e6}


def latency_run(variant, workspace, log):
    every = ml.workloads()
    name, contents, place, pages = every["1.4 MB Go file, top"]
    latencies, cpu, private, _ = ml.type_run(exe(variant), workspace, log, [], name, contents, place, pages, 0.06)
    scroll = ml.scroll_run(exe(variant), workspace, log.with_suffix(".scroll.txt"), [], name, contents)
    timing = fields(log.with_suffix(".scroll.txt"))
    result = {"key latency samples ms": latencies, "CPU per key ms": cpu, "scroll interval samples ms": scroll}
    result.update({f"key latency {k} ms": v for k, v in percentiles(latencies).items()})
    result.update({f"scroll interval {k} ms": v for k, v in percentiles(scroll).items()})
    for p in ("p50", "p95", "p99"):
        result[f"scroll step_to_present {p} ms"] = timing[f"step_to_present_ns_{p}"] / 1e6
    return result


def frontend_run(variant, workspace, log):
    lines = [f"func item{n}(value int) int {{ return value * {n} }} // keep the sum" for n in range(20_000)]
    (workspace / "large.go").write_text("package large\n\n" + "\n".join(lines) + "\n")
    directory = log.with_suffix("")
    shutil.rmtree(directory, ignore_errors=True)
    directory.mkdir()
    ml.App.presence.wait()
    original, focused = mf.key, []

    def key(hwnd, code, up=True):
        if not focused:
            mm.focus_window(hwnd)
            mm.activate_with_click(hwnd)
            ml.App.presence.clicked()
            focused.append(True)
        original(hwnd, code, up)

    mf.key = key
    try:
        backend, kept, result = mf.measure(exe(variant), [], workspace, directory)
    finally:
        mf.key = original
    ml.App.presence.check()
    if not kept:
        raise RuntimeError("the window lost keyboard focus")
    return result


def attempt(stage, variant, turn, call):
    for tries in range(8):
        workspace = pathlib.Path(tempfile.mkdtemp(prefix="scratchpad-hint-"))
        log = OUT / f"{stage}-{variant}-{turn}.txt"
        try:
            run = call(variant, workspace, log)
            results.setdefault(stage, {}).setdefault(variant, []).append(run)
            save()
            print(time.strftime("%H:%M:%S"), "done", stage, variant, turn, flush=True)
            return
        except ml.Interrupted:
            print(time.strftime("%H:%M:%S"), "repeating", stage, variant, turn, "- the machine was used", flush=True)
        except (RuntimeError, IndexError, KeyError, subprocess.TimeoutExpired) as error:
            print(time.strftime("%H:%M:%S"), "failed", stage, variant, turn, repr(error), flush=True)
            time.sleep(5)
        finally:
            shutil.rmtree(workspace, ignore_errors=True)
    print("gave up", stage, variant, turn, flush=True)


STAGES = {
    "memory": (options.rounds, lambda v, ws, log: memory_run(v, ws, log, [])),
    "vulkan": (options.rounds, lambda v, ws, log: memory_run(v, ws, log, ["--backend=vulkan"])),
    "startup": (options.starts, startup_run),
    "resize": (options.rounds, resize_run),
    "latency": (options.rounds, latency_run),
    "frontend": (options.rounds, frontend_run),
}
for stage in options.stages.split(","):
    rounds, call = STAGES[stage]
    for turn in range(rounds):
        shift = turn % len(VARIANTS)
        for variant in VARIANTS[shift:] + VARIANTS[:shift]:
            attempt(stage, variant, turn, call)
print("finished", flush=True)
