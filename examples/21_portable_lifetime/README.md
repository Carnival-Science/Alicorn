# Portable application lifetime

The application record lives in package storage because browser `ui.run`
returns from `main` before later callbacks run. The text buffer is acquired
in `on_start` and released in `on_stop`. If the host fails before starting
the app, it has no application buffer to release. If creating the buffer
fails, the running app shows an error and has nothing to destroy.

On native, **Run background task** starts a worker that publishes completion
under a mutex and requests an owner thread wake. The wake adopts the result.
`on_stop` joins any remaining worker before releasing the buffer.

In the browser, **Read clipboard** uses the host clipboard Promise. The
completion checks the request ID and ignores cancellation. It copies only
the byte count from the borrowed result and requests an owner thread wake.
The registered `on_wake` adopts the completion and the default wake policy
requests a new description.
Clipboard permission denial is reported in the app. The example displays no
clipboard contents.

[`appearance.odin`](appearance.odin) registers a light theme and follows the
user's light or dark setting on both targets. Neither the page nor the native code
watches for it.

From the repository root:

```sh
./tools/run.sh examples/21_portable_lifetime
./examples/21_portable_lifetime/build.sh
python3 -m http.server --bind 127.0.0.1 --directory examples/21_portable_lifetime/out/web 8765
```

Open `http://127.0.0.1:8765` in a WebGPU-capable browser, edit the Note field,
and try the clipboard button. The browser build requires the pinned compiler
and `wasm-ld` on PATH. On native, start a task and close the window while it
is pending to exercise the join path.

See the [lifetime guide](../../docs/guide.md#own-your-state-and-its-lifetime-on-every-target)
for the host's startup failure, shutdown, and borrowed waker contracts.
