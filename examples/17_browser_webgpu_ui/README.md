# Browser WebGPU UI

This example uses `ui.run` on `js_wasm32`. The UI description, retained
runtime, text shaping, and shared WebGPU renderer remain in Odin. The browser
host owns canvas sizing, adapter/device creation, input and text composition,
the bounded semantic DOM projection, and demand-driven frame scheduling.

Build and serve it over localhost (WebGPU requires a secure context):

```powershell
.\build.ps1
python -m http.server 8092 --directory out/web
```

```sh
./build.sh
python3 -m http.server 8092 --directory out/web
```

Open `http://localhost:8092/` in a browser with WebGPU support. Application
state passed to `ui.run` must outlive the browser host; this example stores it
in package-global memory and releases what it owns in `on_stop`, not with a
`defer` in `main`. `ui.run` returns after requesting the adapter and
device because WebGPU initialization is asynchronous in browsers; a stack-local
state is rejected. See the guide's
[lifetime section](../../docs/guide.md#own-your-state-and-its-lifetime-on-every-target).

If WebGPU is unavailable, the page reports whether it needs a secure context
(HTTPS or localhost) or a browser that exposes WebGPU before downloading the
WASM application.

The example demonstrates basic control interaction and textarea-backed text
input, plus the permission-gated `Read clipboard` and `Copy sample text`
actions through `ui.clipboard_read` and `ui.clipboard_write`. `Queue application wake` verifies that a
posted `Application_Waker` is delivered to `on_wake` on the next demand-scheduled
owner-thread frame. Its `on_wake` handler also applies queued browser
accessibility `Set_Value` requests to the application-owned text buffer. Use
the buttons directly in the browser; clipboard access may be denied by browser
policy. It does not claim assistive-technology validation or device-loss
recovery.

The browser CI first types an ordinary Unicode character through the example's
real hidden textarea and retained text field. It then drives synthetic
composition events through that same path, checking composition commit,
Escape cancellation, and suppression of a duplicate post-composition input
event. This is browser-host integration coverage, not a physical operating-
system IME or candidate-window test.
