# Issue #308 Cueboard remediation

**Date:** 2026-12-10 (America/Chicago)

**Basis:** Trial 2's maintained Cueboard applications at `75454c58`,
with Odin `dev-2026-12-nightly:709b1cf`.

The repaired [A](condition-a/maintained/) and [B](condition-b/) packages are
maintainer fixtures. Both independent trials, including their evaluators and
logs, remain frozen. This work establishes that the demonstrated failures can
be repaired with the supported APIs. It does not measure whether unfamiliar
authors can now discover those patterns independently.

| Check | Cueboard A | Cueboard B |
| --- | --- | --- |
| Authored TestUI suite | 4/4 | 5/5 |
| Frozen independent assertions | 5/5 | 5/5 |
| Native build and inspected Metal frame | Passed | Passed |
| Headless Chromium running Wasm and publishing the ready catalog | Passed | Passed |

The replay runs the original assertions with one harness change. It passes
the repaired app's `render_overlays` callback to `testui.open`, just as each
app passes it to `ui.run`. The checks for text composition, menu and dialog
roles, Escape, reopening, focus restoration, compact status visibility,
bounded list realization, identity, and settled work remain intact.

## What the repairs needed

- Actions opens the anchored menu from an after-frame callback. The menu
  and confirmation are described after the ordinary root closes. The menu
  owns its dismissal and focus behavior. The app restores its dialog opener
  when the modal retires.
- Actions and the catalog status sit above the scroll viewport. The original
  lower controls and bounded virtual list remain reachable through the
  details scroller. The first native review showed that moving only Actions
  and the status could leave later controls below the window even though the
  replay passed. The final captures show the scroll region as well.
- Package storage keeps both app records alive after the browser entry point
  returns. The native worker publishes catalog readiness through a waker.
  The small browser catalog is prepared on the owner thread. The separate
  [Portable Lifetime example](../../../examples/21_portable_lifetime/README.md)
  exercises a real browser Promise completion through the clipboard bridge.
- The standalone [Recording Review example](../../../examples/20_responsive_overlays/README.md)
  demonstrates a button and secondary-pointer menu, a semantic dialog, and
  focus restoration, with scroll overflow and enlarged text in the same
  app. Its two tests distinguish published text from visible shaped glyphs.
  The context-menu diagnostic now points to `render_overlays`.

The portable app initially stayed on “Waiting for completion…” in Chromium
when the app requested a wake without registering `on_wake`. The final
example registers that callback and adopts the completion there. The shell
application runner and the browser staging command are separate entry
points, but the examples use the same `ui.run` ownership callbacks.

## Captures and scope

| Capture | Native SDL_GPU Metal | Chromium WebGPU |
| --- | --- | --- |
| Cueboard A | [430 × 540 logical](captures/native-cueboard-final-a.png) | [Running app](captures/browser-cueboard-a.png) |
| Cueboard B | [430 × 540 logical](captures/native-cueboard-final-b.png) | [Running app](captures/browser-cueboard-b.png) |
| Recording Review | [430 × 540 logical, 1.5× text](captures/native-review.png) | — |
| Portable Lifetime | Native executable built | [Async result visible after entry point returned](captures/browser-portable-completion.png) |

The native images are SDL_GPU readbacks from live Cocoa windows at 2× render
scale. They cover startup appearance. Menu interactions, enlarged-text
Cueboard geometry, and keyboard behavior were checked with TestUI. The
Chromium run used a localhost page, 1.25× device scale, and a delayed
clipboard stub for the portable example so that completion timing and data
did not depend on the OS clipboard or a permission prompt. Physical IME,
assistive technology, and browser permission UI were outside this pass.

The repository test script passed the headless suites it reached and stopped
at the Darwin menu rebind smoke because the shell process had no SDL display.
The separate native captures used the active desktop launch service.

## Reproduce

From the repository root with the pinned Odin selected:

```sh
./docs/validation/issue-308-remediation/replay.sh
./tools/test.sh examples/20_responsive_overlays
./docs/validation/issue-308-remediation/build_web.sh
python3 -m http.server --bind 127.0.0.1 --directory out/issue-308-remediation-web 8765
```

Open `/a/`, `/b/`, and `/portable/` on the local server. On the Cueboards,
check the catalog readout, Actions, Reset rundown and Escape. On the portable
page, use **Read clipboard** and observe the completion. Native captures can
be reproduced by appending `--diagnostics --capture-after=0 --capture-dir=PATH`
to each native launch. Use `--large-text` for Recording Review.

## Disposition

Keep #261 and #308 open. Both repairs use existing layout, overlay, testing,
and lifecycle APIs. The remaining authoring friction is finding the
overlay boundary, choosing what remains pinned when space runs out, and
pairing a wake with an owner callback. These changes put those contracts
next to complete examples. This pass did not identify a case requiring a new
authoring API. A fresh independent evaluation should explicitly require
both targets and provide a working browser before the task begins.
