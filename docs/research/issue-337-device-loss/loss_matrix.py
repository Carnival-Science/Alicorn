"""Loses the WebGPU device several times in one process and records the outcome.

    python loss_matrix.py --root <folder> --exe before --exe after --out results.json

<root>/exe/<exe>/stress.exe is tests/fixtures/webgpu_memory_hint_stress built with
-define:ALICORN_WEBGPU_TEST_D3D12_REMOVE_DEVICE=true. <root>/loss-libs/<library>/
holds each wgpu_native.dll, and <root>/SDL3.dll the pinned SDL3.

The window takes focus, so every run waits until nobody has used the machine for
--when-idle seconds and no other measurement is running, and is repeated if
someone uses it during the run. Finished runs are kept in --out and skipped.
"""
import argparse, importlib.util, json, pathlib, re, shutil, subprocess, threading, time

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("stress_hint", HERE.parent / "issue-292-wgpu-memory-hints" / "stress_hint.py")
source = spec.loader.get_data(spec.origin).decode("utf-8")
stress = type(importlib)("stress_hint")
exec(compile(re.sub(r"\nmain\(\)\s*$", "\n", source), spec.origin, "exec"), stress.__dict__)

ABORT = 3221226505  # STATUS_STACK_BUFFER_OVERRUN, which is how a Rust abort ends
SECONDS = {0: 4, 1: 4, 2: 4, 5: 6, 10: 9}
KINDS = {"removal": "--test-remove-d3d12-device", "simulated": "--test-simulate-unexpected-device-loss"}


def other_measurement():
    query = "Get-CimInstance Win32_Process | Where-Object { $_.Name -like 'python*' -and $_.CommandLine -match 'measure_resize|stress_hint|measure_hint' } | Select-Object -Expand ProcessId"
    return subprocess.run(["powershell", "-NoProfile", "-Command", query], capture_output=True, text=True).stdout.split()


def wait_until_free(idle):
    while stress.idle_seconds() < idle or other_measurement():
        time.sleep(3)


def run(folder, arguments, limit, log):
    process = subprocess.Popen([str(folder / "stress.exe"), *arguments], cwd=folder, stdout=subprocess.PIPE,
                               stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace")
    lines, peak, before, started = [], 0, stress.last_input(), time.perf_counter()
    reader = threading.Thread(target=lambda: lines.extend(line.rstrip() for line in process.stdout))
    reader.start()
    interrupted = timed_out = False
    while process.poll() is None:
        peak = max(peak, stress.private_mib(process))
        interrupted = stress.last_input() != before
        timed_out = time.perf_counter() - started > limit
        if interrupted or timed_out:
            process.kill()
        time.sleep(0.05)
    reader.join()
    log.write_text("\n".join(lines), encoding="utf-8")
    if interrupted:
        return None
    text = "\n".join(lines)
    lifetimes = []
    for label, values in re.findall(r"test lifetime: (.+?) (generation=.*)", text):
        lifetimes.append({"at": label, **{key: int(value) for key, value in re.findall(r"(\w+)=(\d+)", values)}})
    return {"exit": process.returncode, "timed_out": timed_out, "peak_private_mib": round(peak),
            "recovered": text.count("WebGPU device recovered"), "state_kept": "[hint-stress] result=PASS" in text,
            "panic": next((line for line in lines if "Error in wgpu" in line or "panicked at" in line), ""),
            "lifetimes": lifetimes}


def verdict(result, losses):
    if result["exit"] == 0 and result["recovered"] == losses and result["state_kept"]:
        return "recovered"
    if result["timed_out"]:
        return "hang"
    if result["panic"] or result["exit"] >= 0xC0000000:
        return f"abort at {result['recovered'] + 1}"
    return f"controlled failure at {result['recovered'] + 1}"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", required=True)
    parser.add_argument("--exe", action="append", required=True)
    parser.add_argument("--library", action="append")
    parser.add_argument("--kind", choices=KINDS, default="removal")
    parser.add_argument("--backend", default="d3d12")
    parser.add_argument("--losses", default="1,2,5,10")
    parser.add_argument("--rounds", type=int, default=3)
    parser.add_argument("--preference", default="performance", choices=("performance", "memory"))
    parser.add_argument("--mode", default="animate")
    parser.add_argument("--when-idle", type=float, default=240)
    parser.add_argument("--out", required=True)
    options = parser.parse_args()
    root, out = pathlib.Path(options.root).resolve(), pathlib.Path(options.out)
    results = json.loads(out.read_text()) if out.exists() else {}
    (root / "logs").mkdir(exist_ok=True)
    for exe in options.exe:
        for library in options.library or ("shipped", "patched", "pr650", "combined"):
            folder = root / "run" / f"{exe}-{library}"
            folder.mkdir(parents=True, exist_ok=True)
            for file in (root / "exe" / exe / "stress.exe", root / "loss-libs" / library / "wgpu_native.dll", root / "SDL3.dll"):
                shutil.copy2(file, folder)
            for losses in map(int, options.losses.split(",")):
                for round_ in range(options.rounds):
                    key = f"{exe} {library} {options.kind} {options.backend} {options.mode} {options.preference} x{losses} #{round_}"
                    if key in results:
                        continue
                    arguments = [f"--mode={options.mode}", f"--seconds={SECONDS[losses]}", "--cycles=4", f"--backend={options.backend}",
                                 f"--wgpu-memory-preference={options.preference}", "--wgpu-power-pref=high", "--timings"]
                    if options.mode == "windows":
                        # Lose the device only while the second window is open.
                        arguments[2] = "--cycles=30"
                        arguments.append("--test-device-loss-needs-secondary")
                    if losses:
                        arguments += [KINDS[options.kind], f"--test-device-loss-count={losses}"]
                    result = None
                    while result is None:
                        wait_until_free(options.when_idle)
                        result = run(folder, arguments, 60, root / "logs" / (key.replace(" ", "_").replace("#", "r") + ".log"))
                    result["verdict"] = verdict(result, losses)
                    results[key] = result
                    out.write_text(json.dumps(results, indent=1))
                    print(time.strftime("%H:%M:%S"), key, "|", result["verdict"], "| exit", result["exit"], "| peak",
                          result["peak_private_mib"], "|", result["panic"][:110], flush=True)


if __name__ == "__main__":
    main()
