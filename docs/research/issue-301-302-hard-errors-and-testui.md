# Issues #301 and #302: hard authoring errors and TestUI parity

Parent: #261 (v0.3.0 authoring excellence, M1 correctness). Source audit:
[issue-261-authoring-audit.md](issue-261-authoring-audit.md), findings 1 and 3.
This record states the ordering, the decisions taken, the inventory the issue
asks for, and what was and was not run.

## Ordering and ownership

#261's campaign comment makes #301 the owner of diagnostic *production and host
reporting* and #302 the owner of the TestUI lifecycle, status and query
migration, with a shared hard-error/turn contract. The work therefore lands in
this order, as two commits:

1. **#301** adds one runtime-level outcome (`hard_error_outcome`,
   `hard_error_sequence`, bounded episode queue, optional sink, `hard_error_flush`)
   that every host calls and that clears when a clean description completes.
2. **#302** consumes that contract in `testui`: a turn is failed by the same
   sequence counter the hosts use, so there is no second notion of "hard error"
   to keep in step, and the TestUI diagnostic text is the host's text.

#304 depends on #302 and is not part of this change.

## What changed, and what did not

Detection and rejection are unchanged: `append_diagnostic` remains the single
producer; an identity collision still rejects the later declaration (first
declaration wins, `emit` returns 0) and never assigns a positional key. The
non-goals of #301 (positional identity, a new identity algorithm, visual error
widgets, a framework-wide exception system) are untouched.

New behavior:

- `Runtime.hard_error` and `Runtime.diagnostic` previously latched for the
  Runtime's lifetime. They now clear at the end of the first description that
  records no new hard error, which is what makes "repair, then continue" and
  "a collision introduced after mount, then repaired" observable.
- Hosts (primary and secondary native windows, SDL3 WebGPU/browser/plugin hosted
  runtimes) print the diagnostics once per episode, at most eight distinct
  messages, one overflow line. Default output is on for `-debug` and
  `-o:none`/`-o:minimal` builds (what `tools/run.ps1` and an unflagged
  `odin build` produce) and off for `-o:speed`; `ALICORN_HARD_ERROR_OUTPUT`
  overrides in both directions. Valid frames compare two counters and allocate
  nothing (asserted by an allocation-statistics test).
- The native loop also flushes after callbacks that may record an error outside a
  description (for example `invalidate_region` with an unknown key).

## Inventory of existing hard authoring errors

About ninety `append_diagnostic` call sites exist. They fall into groups; none
is promoted or demoted by this change, and none is "recoverable warning
promoted to hard error".

| Group | Files | Behavior | Treatment |
| --- | --- | --- | --- |
| Identity and scope collisions (`report_repeated_identity`, repeated key scope) and unbalanced scopes at `end_frame` (style environment, adaptive, container/identity) | `description.odin`, `reconcile.odin` | Later declaration rejected; identity of the first kept | Covered by the negative and repaired regression tests |
| Misused begin/end ordering and region misuse (modal overlay order, `text_input_target` on a missing or disabled node, `notice_overlay_describe` order, `invalidate_region` unknown key or revision regression) | `description.odin`, `notice.odin`, `runtime_state.odin` | Operation rejected | Hard error as before; reported by hosts now (the callback cases through the post-callback flush) |
| Rejected component arguments (grid tracks, select/tab_bar/context_menu definitions, positioning anchors, layout widgets, percent width, image/icon) | `grid.odin`, `select.odin`, `tab_bar.odin`, `context_menu.odin`, `positioning.odin`, `layout_widgets.odin`, `percent_width.odin`, `image_widget.odin`, `icons.odin`, `controlled_text.odin` | Operation rejected or reduced to a documented no-op | Hard error as before |
| Rejected with a documented substitute (adaptive "using zero", button variant "using .Default", lighting "ignored lights beyond LIGHTING_MAX_LIGHTS", style/visual-part value normalization) | `adaptive.odin`, `style.odin`, `style_surface.odin`, `visual_parts.odin`, `lighting.odin`, `material.odin` | Already hard errors before this change, with a deterministic substitute | **Documented exception**: kept hard (that was the existing contract); the substitute is not new behavior |
| Advisory trace events (`Mutation_Diagnostic`, `Continuity_Snap`) | trace only | Never call `append_diagnostic`; do not set `Runtime.hard_error` | Unchanged; the contract does not promote them |

The inspector still shows the latest message; it is now an additional surface,
not the only one.

## TestUI

- Default policy is `.Correct_After_Interaction`, the type and default `ui.run`
  uses, bounded by `MAX_DESCRIPTIONS_PER_TURN`. The corrective invalidation
  resumes the input's cause, so replay logs and `Turn_Report` still attribute
  the turn to the pointer or key. The explicit mode keeps the earlier guarantee
  (a description only when something invalidates) and has a regression test.
- Hard errors fail `open` and later turns with `Status.Hard_Error`, keep the text,
  and refuse queries and clicks until a clean `refresh`.
- `find_text`/`expect_text` read published `Static_Text` values exactly. They
  report Ambiguous and Not_Found, never guess, and make no pixel claim.
- `Query.value` gives the value axis `find` lacked.

### Latent errors this surfaced

Failing turns on hard errors found real authoring mistakes that had been
invisible:

- `examples/08_control_gallery/alikit_showcase.odin`: the AliKit dialog pushed a
  style environment at the overlay root ("requires a described container
  boundary"), so the call did nothing and the dialog described a hard error on
  every open. Fixed by pushing inside the open dialog, which is where a modal
  overlay can accept a boundary.
- `docs/validation/issue-216-independent-audio-trial/condition-b` (an archived
  trial artifact, not in `tools/test.ps1`): its Set_Value to -60 dB reaches a
  `surface_begin` argument the runtime rejects. The package already failed two of
  eight tests before this change (five of eight in condition-a, same before and
  after); the archived trial code is deliberately left unmodified, so it now fails
  a third test for a reason its own turn report states.

### The app-specific `Key` audit

`Fit_Selection`, `Open_Repository`, `Workspace_Search`, `Workspace_Rename`,
`Open_Command_Palette`, `Find`, `Find_Next`, `Find_Previous`, `Context_Menu`,
`Command_1..3`, `Toggle`, `Tab_Next`, `Tab_Previous` and `Zoom_*` are one
application's shortcuts. Upstream Scratchpad (`samanshaiza004/scratchpad`, shallow
clone at `a493aa8`) contains no `testui` references in its `.odin` files, and
Alicorn's own tests use none of the four named in #302. No consumer migration is
therefore blocked. Odin cannot attach a deprecation attribute to an enum value, so
the values remain working compatibility aliases and are documented as deprecated
in the `Key` declaration, `testui/README.md` and the reference; generic
replacements (a physical key and modifiers through a `Binding_Table` and
`on_command`, or a semantic action) are covered by a regression test.

## Validation

Pinned toolchain `dev-2026-12-nightly:709b1cf`, AliKit
`58e8e0166d8e3f2fc414326ca7fc92c362cfb033`.

Regression coverage added:

- `runtime/hard_error_test.odin`: unkeyed loop, helper called twice, duplicate
  explicit identity through a keyed helper, distinct keys recovering, once-per-
  episode reporting and re-reporting after recovery, bounded distinct messages,
  allocation-free valid frames, callback errors outside a description, hosted
  runtime step reporting.
- `ui/hard_error_authoring_test.odin`: the same cases through the public `ui` API,
  plus repaired cases, label changes keeping identity, nested key scopes,
  keyed reorder with focus, and a collision introduced after mount then repaired.
- `native/sdl_gpu/hard_error_host_test.odin`: native build-until-stable reports once
  with the window label; a callback error with no description is flushed.
- `testui/ordinary_host_test.odin`: the unmodified Getting Started counter with
  the label before and after the control, `.Explicit` retaining the lag,
  keyboard activation, controlled text, ambiguity and absence, stale handles,
  a non-stabilizing app, hard errors at open and after a turn, bounded repeated
  bad turns, and deprecated-key compatibility with the generic binding route.

### Real-host smoke

A four-line app that calls a keyed helper twice under one parent was built with
`tools/build.ps1` (default and `-Release`) and run as a native Windows window
for five seconds each (Windows 10, SDL_GPU backend, pinned Odin):

- default build: one `[alicorn] hard authoring error (native window)` report with
  the repeated-identity text, both declarations and the suggestion, printed once
  while the window rendered continuously; the app kept running;
- `-Release` (`-o:speed`): no output, window kept running, identical rejection.

### Suites and platforms

`.\tools\test.ps1` (pinned `dev-2026-12-nightly:709b1cf`, AliKit
`58e8e0166d8e3f2fc414326ca7fc92c362cfb033`) passed on Windows: runtime 687,
ui 73, native/sdl_gpu 188, testui 94, gallery 23, plus the AccessKit, host,
fixture, wasm package-boundary and native contract steps. The browser path
compiles (`examples/17_browser_webgpu_ui` for `js_wasm32`; hard error output
uses `console.error` there) but was not run in a browser. Examples 01, 11, 12,
18 and 19 pass. The native UIA step of the AccessKit check is sensitive to window
focus and failed once while other work held the desktop, then passed unchanged.

Not exercised: macOS, Linux, a browser, the plugin host, and the secondary-window
host with a real second window (covered only by the build-until-stable unit test).
