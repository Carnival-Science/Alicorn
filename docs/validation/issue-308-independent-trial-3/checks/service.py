#!/usr/bin/env python3
"""Run an author's finished build outside the agent sandbox, on request.

service.py FOLDER... watches FOLDER/.checks for request files written by
checks/native and checks/browser. It only starts the named executable or opens
the named web folder; it never builds, edits or advises.
"""
import json, os, pathlib, signal, struct, subprocess, sys, time, zlib

here = pathlib.Path(__file__).resolve().parent

def png(source, target):
    data = source.read_bytes(); parts = data.split(None, 4)[:4]; w, h = int(parts[1]), int(parts[2]); body = data[len(data) - w * h * 3:]
    rows = b"".join(b"\0" + body[y * w * 3:(y + 1) * w * 3] for y in range(h))
    chunk = lambda kind, payload: struct.pack(">I", len(payload)) + kind + payload + struct.pack(">I", zlib.crc32(kind + payload))
    target.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))

def inside(root, value):
    path = (root / value).resolve()
    if root != path and root not in path.parents: raise ValueError(f"{value} is outside the application folder")
    return path

def native(root, request, out):
    app = inside(root, request["target"])
    seconds = min(max(float(request.get("seconds", 5)), 1), 30)
    with open(out / "log.txt", "wb") as log:
        process = subprocess.Popen([str(app), *request["args"], "--diagnostics", "--capture-after=0", f"--capture-dir={out / 'capture'}"], cwd=root, stdout=log, stderr=subprocess.STDOUT)
        time.sleep(seconds); running = process.poll() is None
        if running:
            process.send_signal(signal.SIGTERM)
            try: process.wait(5)
            except subprocess.TimeoutExpired: process.kill(); process.wait()
    shots = sorted((out / "capture").glob("*/screenshot.ppm"))
    if shots: png(shots[-1], out / "screenshot.png")
    print(f"still running after {seconds:g}s: {running}; exit code: {process.returncode}; screenshot: {bool(shots)}")
    return f"still running after {seconds:g}s: {running}\nexit code: {process.returncode}\nscreenshot.png: {bool(shots)}\n" + (out / "log.txt").read_text(errors="replace")[:3000]

def browser(root, request, out):
    folder = inside(root, request["target"])
    result = subprocess.run(["node", str(here / "browser_check.js"), str(folder), str(out), request["args"][0] if request["args"] else "[]"], capture_output=True, text=True, timeout=90)
    return (result.stdout + result.stderr)[:12000]

roots = [pathlib.Path(p).resolve() for p in sys.argv[1:]]
while True:
    for root in roots:
        for path in sorted((root / ".checks").glob("*.request")):
            request = json.loads(path.read_text()); name = path.stem; out = root / "check-results" / name; out.mkdir(parents=True, exist_ok=True); path.unlink()
            print(time.strftime("%H:%M:%S"), root.name, request, flush=True)
            try: text = {"native": native, "browser": browser}[request["kind"]](root, request, out)
            except Exception as error: text = f"check failed to run: {error}\n"
            (root / ".checks" / f"{name}.response").write_text(f"results: check-results/{name}\n{text}")
    time.sleep(0.3)
