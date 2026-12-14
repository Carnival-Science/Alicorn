# Environment

You are working in an application folder that contains `TASK.md`, `starter/` and
`vendor/alicorn`, an unpacked Alicorn source archive with no repository history.

- `odin` on PATH is the official `dev-2026-12` release. `wasm-ld`, Node.js,
  Python 3 and SDL3 are installed. The network is available to build scripts.
- Your shell runs in a sandbox that cannot open windows or a browser. Two
  commands do that for you and save logs and a screenshot you can view:
  - `python3 checks/client.py native ./build/app seconds=5 [app arguments]` starts
    your built executable in a real window, captures its first frame and closes
    it.
  - `python3 checks/client.py browser FOLDER '[{"click":[120,80]},{"key":"Escape"}]'`
    serves a folder over localhost, opens `index.html` in Chrome with WebGPU, and
    replays the optional actions. Actions are `click`, `scroll` (`[x,y,deltaY]`),
    `key`, `text`, `wait` (ms), `size` (`[w,h]`), `dark` and `shot` (a file name).
    It reports console output, exceptions, missing files and the published
    accessibility tree.
- Work only inside this folder. `vendor/alicorn` is the only Alicorn source you
  may read: do not look for other copies on this machine or online. Do not edit
  it; if something in it blocks you, record that in `NOTES.md`.
- Nobody can answer questions. Make a reasonable choice and note it. Plan for
  about 40 minutes.
