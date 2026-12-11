# Issue #305: safe `ui.run` application ownership and lifetime on native and browser

Parent: #261 (v0.3.0 authoring excellence, M3 lifecycle). Related: #210
(browser platform maturity), #216 (copyable recipes), #304 (safe application
wake callbacks, separate work in progress). Evidence: the website's command
palette preview generator,
[alicorn-website `cae6bc7`](https://github.com/Carnival-Science/alicorn-website/commit/cae6bc7797013fd784051b96b0921b01b2a8f5ad)
(`scripts/gen-palette-demo.mjs`), which rewrites the copyable snippet before
building it for the browser. This record states what was verified, the
reproduction, the options, the decision, and what was and was not run.

## 1. What `ui.run` actually does on each target

Signatures are identical (`ui/run_native.odin` and `ui/run_webgpu_browser.odin`
declare the same parameter list). Lifetimes are not.

**Native** (`host.Run(run_application(&run_state, ...))`): `run_state` is a
stack value of `ui.run` itself and the loop is synchronous. `on_initialize`,
`on_services`, `on_start` run before the first frame; `on_stop` runs in
`native/sdl_gpu/application_loop.odin` after the GPU is idle and before the
host retires its waker; then `ui.run` returns. A local `App` and a `defer` in
`main` are both correct. If the window or GPU cannot be created, `ui.run`
returns without calling `on_stop` (callbacks never started); `main` is the
cleanup site.

**Browser** (`js_wasm32`): `ui.run` copies its arguments into a heap
`Hosted_Run_State` (the callbacks and the `^T` pointer, not the `T`), starts
`browser_webgpu_run_start`, and returns. Adapter, device, runtime creation
(`hosted_runtime_init`, which runs `on_services`, `on_initialize`, `on_start`),
the first frame, input, wakes and clipboard promises all happen later, in
browser callbacks that call exports of the wasm module. `main` returns, so
every local of `main` is dead and every `defer` in it has run, before the
first of those. Shutdown is `pagehide` (not entering the back/forward cache)
calling `alicorn_browser_shutdown`, retried by the frame scheduler while GPU
work is pending, then `hosted_runtime_destroy` runs `on_stop`.

Other facts established from the source and in the browser:

- Odin links `js_wasm32` stack-first. The shadow stack is `[0, __global_base)`;
  package-level storage and the heap are above it. This is what makes a stack
  pointer detectable.
- The host calls `_start` and never `_end`, so `main` returning does not run
  runtime cleanup; only the author's own `defer`s run.
- Callbacks run with the `context` captured by `browser_webgpu_run_start`, a copy
  of the caller's `context`. An allocator or logger whose data lives in `main`
  (the usual tracking-allocator boilerplate) dangles the same way the state does.
- `on_stop` is called exactly once per `hosted_runtime_destroy`, which is
  idempotent. It is also called if browser initialization fails after the
  runtime exists (presenter, input or accessibility install failure), because
  that path destroys the runtime.
- Startup failures before the runtime exists (no instance, canvas surface,
  adapter, device or queue) set `alicorn_browser_status() == -1` and a failure
  code, and run no application callback.
- Pending clipboard requests are cancelled by `browser_clipboard_close`, which
  runs before `hosted_runtime_destroy`, so `.Cancelled` completions arrive while
  application state is still live. Later promise settlements find no token.
- There are no Odin worker threads in `js_wasm32` (no threads, no atomics build).
  "Worker and asynchronous completion" in the browser means JS promises (the
  Clipboard API) and browser events, all on the one thread.
- Reload is a new wasm instance; the old one is discarded with the page.
  `pagehide` with `persisted == true` suspends the same session (scheduler
  hidden) and `pageshow` resumes it; nothing is stopped or destroyed.

## 2. Reproduction

`tests/fixtures/web_lifetime` with `-define:LIFETIME_VARIANT=stack_local` is the
minimal native-looking program: an `App` that owns a `Text_Buffer` and an
initialized component, a local in `main`, `defer destroy`, `ui.run(&app, ...)`.

Before this change, loaded in a real browser (the Claude desktop app's browser
pane, Chromium, WebGPU working):

| Counter after the page started | Value |
| --- | --- |
| `main` returned before the session | 1 |
| component destroys (by `defer`, before any frame) | 1 |
| buffer destroys | 1 |
| `on_stop` | 0 |
| callbacks that saw destroyed or invalid state | 2 |
| a11y text of the first description | `state=[invalid]clicks=[0]wakes=[0]clipboard=[Success]` |

So the host kept calling `render` with a pointer into a dead stack frame whose
component had already been destroyed, and the application would free the buffer
the text field was still reading. (`clipboard=[Success]` is stale stack bytes.)
After this change the same program is rejected before it runs, with a panic that
names the rule; see section 5.

The website generator confirms the same finding from the other side: it deletes
`defer palette.destroy(&app.commands)`, turns `app := App{` into an assignment
to a package-level `app`, and renames `main` to `run`. The first two edits exist
only because of this lifetime; the third is a packaging choice.

## 3. Options compared

| Option | Safe on both targets? | Cost | Verdict |
| --- | --- | --- | --- |
| **A. Document the browser rule only.** | No: a stack local still compiles and silently corrupts. | None. | Insufficient: the issue is a silent hazard in ordinary code. |
| **B. Host copies `T` into host storage.** | Yes for plain data. | Breaks `^T` identity (pointers the app already took into itself, address-keyed identity, buffers pointing into the struct), copies arbitrary structs behind the author's back. | Rejected by the issue's non-goals. |
| **C. Host-owned state with `init`/`destroy` (`ui.run_owned(T, init, ...)`).** | Yes. | A second entry point repeating ~40 optional parameters, hidden state ownership, a new lifecycle that native `ui.run` users would also have to learn. | Rejected: broad redesign, hidden ownership, no evidence it is needed once `on_start`/`on_stop` are paired. |
| **D. Block the browser `ui.run`.** | n/a | Impossible in wasm without a new runtime (Asyncify, JSPI, a worker). | Rejected: non-goal. |
| **E. Explicit contract, one portable shape, host makes it true and rejects the unsafe form.** | Yes for the supported shape; the unsafe stack form fails loudly. | A documented rule, one runtime check, and host guarantees that already mostly held. | **Chosen.** |

## 4. Decision

Keep `ui.run`'s signature and native behaviour. Define the contract below,
document it as the portable shape, and make the browser host enforce what it
can and guarantee the rest.

**What is portable.** The shape: package-level (or heap) `App`; acquire what the
app owns in `on_start`; release it in `on_stop`; never destroy after `ui.run`;
use `on_wake` and `ui.invalidate` for asynchronous results. The same source
compiles and behaves correctly for native and browser. Native additionally
accepts a local `App` and `defer`, which are simply not portable.

**What is not portable, and is documented rather than hidden.** A blocking call
(`ui.run` returns early in the browser); a local or `defer`-destroyed state; the
timing of `on_stop` at page teardown (best effort: a killed tab never runs it);
dialogs, quit and menus (unchanged, the browser host has no such services);
Odin worker threads.

| Question | Answer |
| --- | --- |
| Who owns state? | The application. The host borrows `^T` until `on_stop` returns and never copies `T`. |
| Who owns the allocator and logger? | The application. They are the `context` captured at the `ui.run` call and must outlive `on_stop`. |
| Who owns component destroy? | The application, in `on_stop`, once. The host guarantees `on_stop` runs at most once and only for a started session. |
| Who owns `Hosted_Run_State`? | The host. It is allocated by `ui.run`, kept for the life of the page (wakers handed to `on_start` point into it), and **retired** when shutdown completes: the `app` pointer and every callback are cleared, so nothing can reach the application afterwards. |
| Who owns the waker? | The host. It is borrowed by the application and is cancelled right after `on_stop`: `ui.wake` becomes a no-op rather than touching the retired wake control. The application still must stop its own producers inside `on_stop`. |
| Who owns the runtime? | The host; destroyed after `on_stop`. `Application_Context` and `^Runtime` arguments are borrowed for a callback. |
| Shutdown order | Clipboard requests cancelled (`.Cancelled`, state live) → input and accessibility detach → presenter drains (retry on completion wake) → wake gate closes → `on_stop` → runtime destroyed → waker cancelled → run state retired → status `-2`. |
| Exactly once | `hosted_runtime_destroy` is idempotent; `browser_ui_run.retired` makes `alicorn_browser_shutdown` idempotent; the test counts destroys and double destroys. |

**Changes made.**

1. `ui/run_webgpu_browser.odin`: reject a `state` inside the shadow stack with a
   panic (`browser_state_is_on_stack`; it engages only when a local of the check
   itself is below `__global_base`, so a toolchain with another layout loses the
   check rather than rejecting valid state); retire the run state when shutdown
   completes; make shutdown idempotent after completion; document the contract on
   `run`.
2. `ui/run_common.odin`: after `on_stop` returns, clear the borrowed
   `hosted_waker`; install the stop wrapper when `on_start` is set even if the
   app gave no `on_stop`. This is cancellation only, not a change to when a wake
   is delivered or when invalidation happens.
3. `tests/fixtures/web_lifetime` (three variants) with `tools/test_web_lifetime.js`
   and a CI step; `ui/run_ownership_test.odin`; wasm and native builds of the
   fixture in the suite scripts; guide and reference sections; changelog.

Not changed: native `ui.run`, `ui/webgpu.run` ownership, wake delivery,
invalidation, hosted runtime semantics, and the `ui.run` parameter list.

## 5. Evidence

Real browser, Chromium in the Claude desktop app's Browser pane (WebGPU
available, Windows), page-side scenarios in `tests/fixtures/web_lifetime/scenario.js`
(DOM pointer events on the real canvas, the real `pagehide`/`pageshow` handlers,
the host's own JS clipboard bridge with a controllable promise, exported
counters). Every case passed:

| Case | Result |
| --- | --- |
| `portable normal` (init in `main`, destroy in `on_stop`) | PASS. Valid state after `main` returned; click delivered; async clipboard result adopted and woke `on_wake`; persisted `pagehide`/`pageshow` suspended and resumed without stop; shutdown with a request pending: `on_stop` 1, component destroys 1, double destroys 0, request cancelled once before stop, nothing after stop; late clipboard settlement, late `ui.wake`, late frame/resize/pointer events changed nothing; a second shutdown was a no-op. |
| `start_init normal` (init in `on_start`) | PASS, same counters. |
| `portable init_failure` (browser reports no adapter) | PASS: `main` returned, no callback, no render, no stop; later shutdown completes without `on_stop`. The component initialized in `main` is never released (this is the documented cost of initializing before the host starts). |
| `start_init init_failure` | PASS, and `Component_Inits == 0`: nothing initialized, nothing leaked. |
| `stack_local rejected` | PASS: start fails with `RuntimeError: unreachable` and console text `ui.run in the browser returns before the application runs: the state must be package-level or heap storage ...`; no session. |

Native: `ui/run_ownership_test.odin` (positive: exactly-once stop, component
destroyed once, waker cancelled after stop and delivery refused, idempotent
destroy, no stop for a session that failed to initialize; negative controls:
destroy-before-stop and a second stop are visible in the counters) and the
fixture source builds natively in `tools/test.ps1`/`test.sh`. Existing native
`ui.run` behaviour is unchanged (the suites that cover it pass).

`tools/test_web_lifetime.js` runs the same page in headless Chromium for CI
(`webgpu-browser.yml`). The first recorded session could not run it because no
Chrome binary was available. A subsequent local run is recorded in section 9;
it passes all five browser scenarios on the listed macOS/Chrome environment.

## 6. Not verified, and outstanding

- **Firefox and Safari**: not run. The scenarios use `PointerEvent`,
  `PageTransitionEvent` and the Clipboard API; engine differences in
  `pagehide`/bfcache behaviour, WebGPU availability, and clipboard permissions
  are open (#210).
- **IME and physical input**: no IME or text editing is exercised here. Text
  composition lifetime on pagehide (a composition in progress when `on_stop`
  runs) is untested; physical IME validation stays under #210.
- **Real clipboard permission prompts**: the scenario replaces
  `navigator.clipboard` with a controllable promise. Real prompts, denial and
  user-activation expiry across a shutdown were not exercised.
- **Page teardown reality**: `pagehide` delivery on mobile, tab discard and
  crashes; `on_stop` may never run there.
- **Visible-tab frames**: the Browser pane reported itself hidden (the session
  was not open in a window), and a background pane only paints, and so only
  runs `requestAnimationFrame`, when a screenshot forces a paint. The
  first runs therefore drove frames with the fixture's `?raf=timer` hook. A
  second pass used the ordinary `requestAnimationFrame` path (`?raf=count` only
  counts the requests) with screenshots to nudge paints; `visibilityState` was
  `visible` and both `portable` and `start_init` passed startup, input, async
  completion, an idle window, suspension, shutdown and late events. A
  hands-off run in a foreground tab is still owed to #210.
- **Failure after the runtime exists** (presenter, input or accessibility init
  failure runs `on_stop` through `hosted_runtime_destroy`): argued from the
  source, not triggered.
- **Heap state freed early** (`new(App)` plus `defer free`) is not detectable.
- **The website**: `scripts/gen-palette-demo.mjs` and the palette page live in
  `Carnival-Science/alicorn-website` and AliKit, outside this repository, and
  were not edited. See below.
- **Idle**: measured, ordinary `requestAnimationFrame` path. A fixture with no
  scenario requested 0 frames over 7 s. In `start_init normal`, after the click
  and the asynchronous result and a 2.5 s settle, the 2 s window requested 0
  frames and ran 0 renders. In `portable normal` the same window passed in one
  run; in an earlier run 2 frames (with no render) landed 1.5 to 2 s after the
  last input, and in another 6 frames did, before the window was judged
  separately from a recorded settle period. Those frames were not
  investigated; they are not caused by this change (it adds no timers and no
  per-frame work, only one pointer comparison at `ui.run`), but a deadline that
  wakes the scheduler without a render about 1.5 s after input is a possible
  follow-up for the frame scheduler owners.
- macOS and Linux were not run.

## 7. The website generator and the command palette snippet

The page snippet in `command-palette.mdx` (synced from AliKit) uses
`app := App{...}`, `defer palette.destroy(&app.commands)` and `ui.run`. Under the
new contract the snippet itself is the portable form once rewritten:

```odin
app: App

start :: proc(app: ^App, _: ui.Application_Waker) {
	app.palette_ok = palette.init(&app.commands)
}

stop :: proc(app: ^App) {
	if app.palette_ok { palette.destroy(&app.commands) }
}

main :: proc() {
	app = App{items = SAMPLE_ITEMS}
	ui.run(&app, render, title="AliKit Command Palette", width=760, height=520,
		on_start=start, on_stop=stop, on_key=on_key, render_overlays=render_overlays)
}
```

That proposal had one ordering flaw: `on_initialize` runs before `on_start`,
and the previous preview opened the palette from `on_initialize`, where
`open_palette` returns false until `init` has succeeded. The migrated snippet
instead initializes the palette in `main` before `ui.run` (so `on_initialize`
may open it) and destroys it in `on_stop`:

```odin
app: App // package-level

stop :: proc(app: ^App) { palette.destroy(&app.commands) }

main :: proc() {
	app = App{items = SAMPLE_ITEMS}
	if !palette.init(&app.commands) { return }
	ui.run(&app, render, on_initialize=initialize, on_stop=stop, on_key=on_key,
		render_overlays=render_overlays)
}
```

If `init` moves to `on_start`, the palette cannot be opened from
`on_initialize`; open it from `on_key` instead. AliKit's `init` returns a
`bool`, so the `palette_ok` guard in the earlier sketch is unnecessary when
`main` returns on failure.

With that snippet `gen-palette-demo.mjs` needs only the mechanical changes it
treats as packaging (`package` clause, `main` to `run`); the `defer` deletion
and the local-to-global rewrite are removed. Verified here: the regenerated
demo compiles for js_wasm32 against the AliKit revision pinned by this
repository (tests removed, as `stage/build-kit.sh` does), and the version with
`on_initialize` opening the palette started in the browser pane with the
palette open and listing both items. The patches for AliKit
(`docs/command-palette.md`) and the website (`command-palette.mdx`,
`gen-palette-demo.mjs`, the generated demo, against website `main`) are kept
outside this repository and were not pushed.

## 8. For #304 (safe application wake callbacks)

- The only waker change here is cancellation after `on_stop` in
  `run_common.odin` (`state.hosted_waker = {}`) and installing that stop wrapper
  whenever `on_start` is set. If #304 changes `Application_Waker` or how
  `hosted_waker` is stored, keep an equivalent "cancel after on_stop" step.
- A waker copied out of the borrowed `Application_Waker` (the struct value is
  `{data, wake}` and `data` points at `run_state.hosted_waker`) is cancelled with
  it. A waker cloned with `hosted_waker_clone` keeps the control alive but
  inactive, as before.
- The native SDL_GPU `Application_Waker` is host-owned and is not cancelled here;
  it remains valid only through `on_stop`.
- Nothing here changes when `on_wake` runs or what invalidates a description.


## 9. Follow-up validation: local headless Chromium (2026-12-10)

The automated browser test was subsequently executed against this candidate on
macOS 27.2.1 (arm64) using Google Chrome 158.0.8127.108 and Odin
`dev-2026-11-nightly:9a69916`. The browser fixture was built for all three
variants with the Rust 1.97.1 `wasm-ld` available on `PATH`, then served from a
temporary localhost directory to Chrome's headless WebGPU host. Results:

| Scenario | Result |
| --- | --- |
| `portable normal&clipboard=stub` | PASS |
| `start_init normal&clipboard=stub` | PASS |
| `portable init_failure&adapter=none` | PASS |
| `start_init init_failure&adapter=none` | PASS |
| `stack_local rejected` | PASS |

The normal scenarios initialized the browser host, then exercised click input,
clipboard completion after a delayed promise, idle settlement, persisted
pagehide/pageshow, shutdown with a clipboard request pending, late wake and
promise settlement, late frame/input events, and repeated shutdown. Both
initialization-failure variants observed no app callbacks or destruction when
no session started. The unsafe stack-local variant failed with the documented
lifetime diagnostic. This is actual headless Chromium execution of the browser
host, beyond Wasm compilation; it is not visible-tab, physical-GPU performance,
physical screen-reader, or cross-browser evidence.

The same compiler ran `odin test ui`: 94/94 tests passed, including the
native-positive ownership/waker tests. The native `tests/fixtures/web_lifetime`
package also built successfully. The compile emitted existing stack-size and
borrowed-test-fixture warnings in unrelated packages; none were reported in
the lifecycle tests.
