#!/usr/bin/env python3
"""Drag a tab and the empty title bar with the mouse on macOS.

usage: validate_titlebar_drag.py PATH_TO_titlebar_drag

Runs tests/fixtures/titlebar_drag on both hosts, with the standard and with the
content title bar, in the main and in a second window. Posts the mouse events a
hand would make: some movement over the target first, then the press. Needs a
desktop session that lets this process control the computer.
"""
import itertools
import json
import subprocess
import sys
import tempfile
import time

SCRIPT = """
ObjC.import('CoreGraphics');
function run(a) {
  const [pid, title, x0, y0, dx, dy] = [Number(a[0]), a[1], ...a.slice(2).map(Number)];
  const app = Application('System Events').processes.whose({unixId: pid})[0];
  const find = () => app.windows().find(w => w.title() === title);
  app.frontmost = true;
  find().actions.byName('AXRaise').perform();
  find().position = [120, 160];
  delay(0.6);
  const from = find().position();
  const send = (kind, x, y) => { $.CGEventPost(0, $.CGEventCreateMouseEvent(null, kind, {x: x, y: y}, 0)); delay(0.03); };
  const x = from[0] + x0, y = from[1] + y0;
  for (let i = 10; i >= 0; i--) send(5, x + i * 2, y);
  delay(0.4);
  send(1, x, y);
  for (let i = 1; i <= 20; i++) send(6, x + dx * i / 20, y + dy * i / 20);
  delay(0.3);
  send(2, x + dx, y + dy);
  delay(0.6);
  const to = find().position();
  return JSON.stringify([to[0] - from[0], to[1] - from[1]]);
}"""


def drag(pid, window, x, y):
    done = subprocess.run(["osascript", "-l", "JavaScript", "-e", SCRIPT, *map(str, (pid, window, x, y, 90, 60))],
                          capture_output=True, text=True, timeout=60)
    if done.returncode:
        raise SystemExit(f"could not send mouse events: {done.stderr.strip()}")
    return json.loads(done.stdout)


def windows(pid):
    done = subprocess.run(["osascript", "-l", "JavaScript", "-e",
                           "function run(a) { return JSON.stringify(Application('System Events').processes"
                           ".whose({unixId: Number(a[0])})[0].windows().map(w => w.title())) }", str(pid)],
                          capture_output=True, text=True, timeout=60)
    return json.loads(done.stdout) if done.returncode == 0 else []


def main():
    failed = 0
    for sdl_gpu, standard, menus in itertools.product((False, True), (False, True), (False, True)):
        if standard and menus:
            continue
        with tempfile.TemporaryFile("w+") as output:
            arguments = ["--second"] + ["--sdl-gpu"] * sdl_gpu + ["--standard"] * standard + ["--menus"] * menus
            process = subprocess.Popen([sys.argv[1], *arguments], stdout=output, stderr=subprocess.STDOUT)
            try:
                for _ in range(40):
                    time.sleep(0.5)
                    if {"main", "second"} <= set(windows(process.pid)):
                        break
                else:
                    output.seek(0)
                    raise SystemExit(f"the windows did not open: {windows(process.pid)}\n{output.read()[-2000:]}")
                # The standard title bar is above the header the application draws.
                header = 28 + 20 if standard else 20
                places = [("tab", 200, header, False), ("empty title bar", 480, 14 if standard else header, True)]
                for window, (place, x, y, should_move) in itertools.product(("main", "second"), places):
                    if sdl_gpu and not standard and window == "second":
                        continue  # that host gives a second window the system title bar
                    output.seek(0, 2)
                    start = output.tell()
                    moved = drag(process.pid, window, x, y)
                    output.seek(start)
                    seen = [line.strip() for line in output if line.startswith(f"released window={window} ")]
                    reached = any("presses=1" in line and int(line.rsplit("=", 1)[1]) >= 10 for line in seen)
                    passed = (moved != [0, 0]) == should_move and reached == (not should_move)
                    failed += not passed
                    print(f"{'PASS' if passed else 'FAIL'}  {'SDL_GPU' if sdl_gpu else 'WebGPU ':7}  "
                          f"{'standard' if standard else 'content '} title bar  {'menus' if menus else '     '}  {window:6}  {place}: "
                          f"window moved {moved}, application saw {seen}", flush=True)
            finally:
                process.kill()  # how the window closes is not what this checks
                process.wait(10)
    raise SystemExit(1 if failed else 0)


if __name__ == "__main__":
    main()
