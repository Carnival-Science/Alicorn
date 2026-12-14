#!/usr/bin/env python3
"""client.py native EXECUTABLE [seconds=N] [app args...] | client.py browser FOLDER [ACTIONS_JSON]"""
import json, pathlib, sys, time
root = pathlib.Path(__file__).resolve().parent.parent; kind, target, args = sys.argv[1], sys.argv[2], sys.argv[3:]
request = {"kind": kind, "target": target, "args": [a for a in args if not a.startswith("seconds=")]}
for a in args:
    if a.startswith("seconds="): request["seconds"] = a[8:]
folder = root / ".checks"; folder.mkdir(exist_ok=True); name = f"{kind}-{time.strftime('%H%M%S')}-{time.time_ns() % 1000:03d}"
(folder / f"{name}.tmp").write_text(json.dumps(request)); (folder / f"{name}.tmp").rename(folder / f"{name}.request")
response = folder / f"{name}.response"
for _ in range(400):
    if response.exists(): time.sleep(0.1); print(response.read_text()); sys.exit(0)
    time.sleep(0.3)
sys.exit("the check service did not answer")
