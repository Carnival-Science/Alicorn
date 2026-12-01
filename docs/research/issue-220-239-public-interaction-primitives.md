# Public interaction primitives: issues #220, #234, #239, #241, and #242

Date: 2026-11-30
Scope: public runtime/UI seams and the native SDL_GPU, hosted, SDL3 accessibility,
and browser accessibility adapters.

## Findings

The five issues describe narrow gaps around existing infrastructure rather than
requests for a new component framework:

| Issue | Verified starting point | Bounded change |
| --- | --- | --- |
| [#220](https://github.com/Carnival-Science/Alicorn/issues/220) | Interaction scopes queued pointer-down events but did not retain an arbitrary owner's gesture. Built-in sliders, splits, text selection, and scrollbars had their own capture. | Allow a scope to claim its just-consumed `Down`; route its `Move`/`Up`/`Cancel` sequence to that stable owner. Reuse the existing host cancellation and overlay arbitration. |
| [#234](https://github.com/Carnival-Science/Alicorn/issues/234) | `viewport_bounds` was public, and hosts already distinguished display scale from drawable-to-logical presentation scale. Ordinary render callbacks could not query that host value. | Publish display-scale and viewport queries through the Runtime and `ui` facade; update the Runtime at initial host setup and scale/resize changes. |
| [#241](https://github.com/Carnival-Science/Alicorn/issues/241) | `.Menu` and `Menu_Item` existed, but collection validation rejected `.Menu`. Focus recovery already had a shared eligibility predicate, but no public descendant enumeration. | Accept Menu collections and expose a caller-buffer query using the existing focus-recovery policy. |
| [#242](https://github.com/Carnival-Science/Alicorn/issues/242) | Focusable Scroll_Regions already handled line, page, and endpoint keys through `focused_scroll_region_key`; adding another key controller would duplicate behavior. Scrollbar colors were recipe-only, and semantic Grid roles were absent. | Keep the existing keyboard path. Add a per-region namespaced thumb role and Grid/Grid_Cell semantic projection. |
| [#239](https://github.com/Carnival-Science/Alicorn/issues/239) | Notices owned a bounded queue, expiry scheduler, action queue, and Status/Alert announcements, but their card body was fixed. Applications had no public live annotation or Runtime-clock read. | Add an optional card-content callback and typed result while preserving the notice runtime's queue, position, expiry, action validation, and announcements. Expose live-region and clock queries. |

The issues' acceptance boundaries were fetched from GitHub on this date. The
code locations above were checked against this checkout before implementation.

## Ownership decisions

### Pointer capture

Capture is interaction-scope state, not a new `Node_Kind` and not a replacement
for built-in slider/split capture. A component first consumes a scoped
`Pointer.Down`, then claims that sequence during the same description. The
runtime sends later move/up events to the scope owner even when hit testing
finds a different target. Up and cancellation retire the capture. Explicit
release ends the sequence without fabricating an Up.

The owner must remain mounted. Native focus loss, host cancellation, another
pointer press, and context-menu takeover use the existing cancellation
boundary. If the owner is removed, scope retirement drops its queued events and
ends the capture. Opening a modal outside the captured owner queues a Cancel
when that new tree is published; a capture cannot start behind an existing
modal boundary. A claimed scope capture wins over built-in drag-source
recognition; context-menu arbitration remains host-owned. Host paths
that also send legacy application cancellation callbacks suppress that callback
for a scoped capture, so its queued `Cancel` is delivered once through the
scope. No new native pointer-capture primitive is required because SDL already
delivers motion for a held button to the window.

Capture is claimed after the initial Down has passed through hit testing, so a
hit control's immediate Down behavior (for example, positioning a slider thumb)
is not rolled back. The claim clears the built-in capture/drag state before
subsequent movement; scoped controls that overlap such primitives should
account for any initial Down-side effect in their own state.

### Metrics and time

`display_scale` means host UI/text content scale. `presentation_scale_x/y`
remain the drawable pixel ratio, and can differ. `ui.display_scale` and
`ui.viewport_bounds` read host-updated Runtime values during ordinary render
callbacks. `runtime_monotonic_now_ns` returns the last sample written by the
existing motion clock; it does not sample another clock or schedule work.

### Focus and semantics

`focusable_descendants` uses `focus_candidate_is_valid`, so candidates follow
the runtime's existing focus-recovery rules for visibility, enabled state,
presentation activity, and modal containment. The root itself is excluded.
The caller supplies the output buffer; results use retained traversal order
and the function does not allocate. It observes the last completed tree, so
callers query between descriptions (for example, after layout) rather than
expecting pending nodes from the current build.

`Menu` and `Grid` are collection-owner roles. `Grid_Cell` is distinct from
`Table_Cell`; native AccessKit receives Grid/GridCell, and the browser bridge
publishes `grid`/`gridcell`. Existing static Table behavior stays unchanged.

### Scrollbar appearance

`scrollbar_thumb_role` is an optional per-Scroll_Region extension-color role.
If the active theme lacks that role, the ordinary scrollbar recipe supplies
the thumb. Recipe hover/pressed transforms still apply to the selected base
color. The override changes paint/style resolution, not track geometry,
reserved logical width, scroll mapping, or keyboard behavior.

### Notice presentation

`Notice_Presentation_Proc` replaces only card contents. Alicorn still owns the
positioned overlay root and accessible live Status/Alert description. The
callback receives one synchronous borrowed view and returns `.Dismiss`,
`.Action`, or `.None`; action IDs are checked against the current notice before
entering the existing bounded action queue. The callback cannot alter notice
lifetime or post arbitrary action IDs. Passing a nil callback restores the
built-in presentation. State is borrowed until replacement or Runtime
destruction.

`semantic_live_region` annotates the last semantic description without
changing focus. Notices now use this same public path instead of a private
pending-descriptor mutation.

## Behavioral acceptance results

The follow-up added focused Runtime, UI facade, hosted-runtime, native AccessKit,
browser accessibility, SDL host, and live-resize regressions. The Runtime suite
now has 593 passing tests. Important new coverage includes:

| Issue | Observed automated result |
| --- | --- |
| #220 | Same-batch Down/Move/Up capture passes before another description; an unclaimed Down still activates the overlapping Button; captured moves reach the owner outside its bounds; release stops delivery; focus loss and context-menu takeover produce one Cancel; modal takeover and owner removal retire the stream; deferred built-in drag events wait for claim/decline. Public `ui` and synthetic SDL event-pump fixtures exercise the API, including host focus loss and suppression of duplicate legacy callbacks. |
| #234 | Runtime and `ui` queries expose viewport, display scale, and independent drawable X/Y ratios. Tests cover initial values, scale/viewport changes, invalid updates, geometry/hit-test stability, and independent metrics for two hosted windows. The SDL host test covers a nonuniform drawable ratio. |
| #239 | Custom presentation tests cover multiple notices, action dispatch and stale action rejection, dismissal, presenter replacement/default restoration, Status/Alert semantics, expiry, monotonic time, and idle deadlines. |
| #241 | Focus-descendant tests cover retained order, disabled nodes, adaptive visibility, modal containment, short/nil output buffers, and no persistent allocation. Runtime collection tests and native AccessKit/browser projections cover Menu/Menu_Item and Grid/Grid_Cell, while existing Table tests remain in the suite. |
| #242 | Scrollbar tests exercise extension-role resolution, fallback, hover/pressed paint, theme replacement, and unchanged geometry. Existing focused-scroll keyboard tests, Grid semantics, and Table regressions pass. |

The SDL3 live-resize nested-expose test initially failed intermittently because
parallel tests shared the package-global `global_core`. The fixture now keeps
its own Core pointer; the 10-test live-resize suite passes with the normal
parallel runner.

## Commands and results

| Command | Result |
| --- | --- |
| `odin test runtime -out:/private/tmp/alicorn_runtime_acceptance_all` | Passed: 593 tests. Existing test-only allocation warnings remain in unrelated builder, diagnostics, and renderer cases. |
| `odin test host/web -collection:alicorn=<repo> -out:/private/tmp/alicorn_web_acceptance` | Passed: 15 tests. |
| `odin test host/sdl3 -collection:alicorn=<repo>` | Passed: 8 tests. |
| `odin test host/sdl3/accessibility -collection:alicorn=<repo>` | Passed: 25 tests. |
| `odin test host/sdl3/live_resize -collection:alicorn=<repo>` | Passed: 10 tests after isolating its shared test fixture. |
| `odin test native/sdl_gpu -collection:alicorn=<repo>` | Passed: 169 tests, including the queued SDL capture/focus-loss regression. |
| `./tools/build_examples.sh --odin <resolved-odin>` | Passed: all native examples built, including the interaction and styling galleries. |
| `odin build benchmarks -out:/private/tmp/alicorn_benchmarks_acceptance` | Passed. |
| `sh ./tools/test_restoration.sh` | Passed: persisted, narrow, short, missing, and invalid restoration states. |
| `./tools/test.sh` | All suites through the native menu-rebinding contract passed; the final executable could not run that contract because SDL reported no displays in this session. |
| `./tools/check.sh` | AccessKit ABI, binding tests, external consumer, and macOS smoke passed; the WebAssembly package build stopped because the required linker subprocess was unavailable (`wasm-ld` is not on PATH). |
| `git diff --check` | Passed. |

The test scripts used a temporary Clang module cache under `/private/tmp` and
the resolved Homebrew Odin executable path so native dylib lookup used Odin's
actual installation directory. No dependencies were installed or changed.

## Remaining acceptance limits

### #220: Windows review, 2026-12-01

The maintainer physically exercised the Windows SDL_GPU fixture in
[`tests/fixtures/scoped_capture`](../../tests/fixtures/scoped_capture/README.md).
They reported that both drags beyond the native window registered one Down and
one Up, Move increased, no unexpected Cancel occurred, and the window redrew
smoothly while its edge was dragged between gestures. This is operator-attested
evidence; the fixture did not record a trace or measure frames during the modal
loop. An injected drag outside the scoped owner also produced a Down, Move, and
Up. The physical check did not start a window resize while a scoped gesture was
held, and does not establish reentrancy during such a transition.

Runtime and public UI tests cover same-batch
ordering, the negative control, overlapping Button arbitration, release,
cancellation, modal takeover, owner removal, and deferred drag lifecycle. A
synthetic SDL event batch also passed through the actual native pump and
verified focus-loss cancellation. The shared live-resize tests cover nested
dispatch and modal geometry gating independently; they do not compose a scoped
pointer capture with a Windows modal resize transition. The regression
`test_scoped_pointer_capture_survives_viewport_resize` additionally checks that
a retained owner keeps capture through viewport reconciliation and receives the
subsequent Move and Up. It is a runtime test, not a Windows message-loop test.
On this Windows checkout at `7dba6cd` with the fixture and regression added,
`odin test runtime` passed 601 tests and `tools/test.ps1 -Odin C:\odin\odin.exe`
passed the foundation and native ownership contracts.

#239, #241, and #242 meet their stated acceptance targets through Runtime and
native/browser projection tests. Their acceptance does not include a physical
assistive-technology session; no VoiceOver or equivalent screen-reader session
was performed.

Keep #234 open. Its native high-DPI pixel check and monitor-to-monitor scale
change remain unverified; the hosted and synthetic SDL tests establish metric
propagation, not physical display behavior. Browser WASM linking also remains
unverified in this checkout because the local WebAssembly linker is unavailable.

GitHub issue status after the original pass: #239, #241, and #242 were closed;
#220 and #234 remained open. The Windows review above supersedes the original
display-backed limitation for #220. #234 remains open for physical high-DPI and
monitor-change validation.

`focusable_descendants` reports the last completed retained state; it is not a
query over pending descriptions. The Runtime tests cover short and nil output
buffers without allocating.
