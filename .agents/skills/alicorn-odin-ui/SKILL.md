---
name: alicorn-odin-ui
description: Build or modify native Odin interfaces with Alicorn, including built-in controls, custom component parts, interaction behavior, styling, accessibility, deterministic tests, and native visual review.
---

# Alicorn UI authoring

Use this skill for Alicorn application UI and reusable component work. The
repository's versioned public docs and complete examples define the API.

## Check the version first

1. Read `odin version` and the Alicorn source revision or package pin used by
   the application. For an external consumer, work against that exact checkout,
   not whichever repository docs happen to be nearby.
2. Read `docs/getting-started.md` for the compiler baseline and consumer setup.
   This skill was checked against Odin `dev-2026-12` and Alicorn
   `bc3916b879df7bebe903c8f104004770d2aaa304`; verify current docs when either
   pin differs. Use the actual Alicorn revision pinned by the target application.
3. Read `docs/reference.md` for exact signatures and public contracts. Treat
   research and prototype pages as non-contractual unless the app's pinned
   source exports the API and its docs mark it stable.

## Choose the smallest authoring path

| Need | Start here |
| --- | --- |
| Standard control | Use Alicorn's one-call control and the matching recipe in `docs/recipes.md`. |
| Restyle a control | Keep its built-in behavior; change its typed recipe, style, or registered theme. Use `docs/themes.md`; the full-repository Control Gallery `treatments.odin` and `motion_themes.odin` show complete appearances. |
| Customize anatomy | Compose public visual parts around the existing control owner. See `examples/12_custom_segmented_control/` and `examples/18_composable_select_parts/`. |
| Menu, dialog, or compact window | Describe transient surfaces in `ui.run(render_overlays=...)`, after the ordinary root closes; opening one inside a column is a hard error. They already wear the theme of their owner; push one only to change it. Keep actions and status outside the scroll area. Copy `examples/20_responsive_overlays/`. |
| Worker result or browser target | Keep `App` in package storage, acquire in `on_start`, release in `on_stop`, and adopt every ready result in `on_wake`. Copy `examples/21_portable_lifetime/`. |
| Light and dark, or enlarged text | Choose a registered theme from `ui.system_color_scheme(ctx)` on every target. The host applies text size, contrast and reduced motion; write no page script or SDL code for them. Copy `examples/21_portable_lifetime/appearance.odin` and test with `testui.set_appearance`. |
| Add a distinct behavior | Use ordinary Odin state and public interaction scopes. The complete rotary/playhead implementation is in the full-repository Control Gallery; the reduced consumer archive includes the complete custom Select and segmented-control examples. |
| Need a higher-level reusable part | Check optional AliKit at the application's pinned revision. In a full repository checkout, start with `examples/08_control_gallery/alikit_showcase.odin` and its README for the exact source pin, then read the matching AliKit component guide and source. The reduced consumer archive omits AliKit; use the consumer application's own lock. Alicorn does not depend on AliKit. |

Keep one-call controls canonical when they fit. Copy the full package when a
recipe is an excerpt; imports, state lifetime, theme registration, teardown,
host hooks, and tests are part of a working example.

## Keep the screen current

- In a `ui.run`, `ui/webgpu.run`, browser `run` or `ui.open_window` application,
  change state where the event arrives and stop. Do not add `invalidate_root` or
  `ui.invalidate` after a control, a handled key, a command, a file drop,
  `on_wake`, a timer or a dialog. The host describes again, in every window of the
  application, so never wake or invalidate one window because another changed state.
- Do ask, only when something changed, from `on_drag`, `on_scroll`,
  `on_scroll_capture`, `on_tick`, pointer movement and after-frame work, and when
  state changes while describing without a control being used.
- Code on `host.Application`, `Hosted_Runtime_Config` or a bare Runtime owns this
  itself: both update policies default to `.Explicit` there.
- Do not add regions or revisions without a measured cost. A revision that does
  not advance keeps old content on screen.
- The full table is `docs/guide.md#when-the-interface-updates`;
  `examples/22_state_and_reuse/` shows it working and shows a diagnosed mistake.

## Author the component

1. Put domain values and stable identities in application-owned state. Pass
   ephemeral interaction state by pointer when the caller owns its lifetime.
   Derive retained keys and semantic IDs from stable data keys, never the
   current array position.
   Prefer the simplest state representation that meets the contract. Separate
   state, configuration, style, and behavior when their lifetimes or reuse
   justify it; do not add a wrapper or parallel state store as mandatory
   boilerplate.
2. Compose with direct `ui.row`, `ui.column`, `ui.panel`, `ui.layout`, and
   other documented scopes. Follow `docs/layout.md`; deferred layout scopes
   must open where their children are described. Use the documented fit,
   grow, compression, grid, split, adaptive, and scroll tools before estimating
   geometry yourself.
3. Keep input owners, visual parts, and app policy distinct. Reuse Button,
   Select, text, pointer-capture, focus, and semantic facilities where they
   match the contract. Route app commands back to app-owned state and return a
   clear `changed` result.
4. Give a reusable component typed style/recipe values. Use namespaced theme
   roles when a registered theme is needed; validate required roles at setup.
   Make selection and disabled state legible without color alone. Keep focus
   visible and independent from hover and selection.
5. Use `ui.motion` for decorative retained presentation. Keep layout, hit
   geometry, and semantics authoritative; make motion settle and honor reduced
   motion. Do not animate values that should respond immediately to direct
   manipulation.
6. Publish the role, accessible name, value, states, parent/collection
   relationship, and actions the interaction actually supports. Do not label a
   Button group as a Radio group or advertise keys/actions it does not handle.
   Treat IME and text-input focus as explicit owners when text entry is involved.
7. Follow `docs/component-authoring.md` before publishing a component: full
   copyable source, replaceable parts, appearance/motion contract, keyboard and
   accessibility contract, tests, and a named negative control. Extract shared
   interaction policy only after two independent consumers need it.

- A list with a highlighted row: pass `current=ui.current_row(row, query)` to
  `ui.virtual_list`. Do not save its node or scroll it yourself. If a text field keeps
  the keyboard, add `field=field.node` so assistive technology hears the row. Start a filtered
  list from `docs/recipes.md#a-searchable-list`.

## Verify it

1. Run `odin check`/`odin build` and `odin test` with the app's pinned Odin,
   Alicorn and optional AliKit collections. Use the repository runner where it
   applies; never silently substitute a different compiler or checkout.
2. Use `alicorn:testui` for deterministic input and semantic/layout checks.
   The stale check is on by default; `.Stale_Description` means old data stayed on
   screen, and `testui.stale_text(&h)` names the source line. Fix the missing
   request or revision; do not silence it with a blanket invalidation.
   `.Repeating_Wake` means describing calls `ui.schedule_after`; arm it from a
   handler or callback instead.
   `expect_text` proves a string was published, not that it can be read: use
   `expect_visible_text` and `element.bounds` at the smallest window and enlarged
   text the app supports. Cover pointer and keyboard paths, disabled behavior, focus, reorder/removal,
   stable identities, selection semantics, narrow layout, text scale, and idle
   settlement. Add a seeded regression and verify it fails before its fix.
   Use `testui.pattern_check` only when the published semantic contract matches
   a supported pattern.
3. Use native screenshots for visual judgments. Inspect the actual window in
   light and dark appearance, compact and desktop sizes, focus, disabled state,
   and increased text scale. TestUI geometry and paint checks do not prove GPU
   rasterization, native DPI, platform focus, IME, or a physical screen reader.
4. When performance or unexpected work matters, capture existing frame/runtime
   diagnostics and explain description, layout, paint, allocation, and idle
   behavior. Do not add counters or runtime APIs just to make an example look
   measurable.
5. Record concrete API or documentation gaps with the smallest reproduction.
   Keep consumer code on public APIs; do not reach into runtime storage or add a
   second event loop, component lifecycle, theme engine, or framework.

## Complete source map

- `docs/recipes.md` — control, layout, overlay, theme, motion and interaction
  recipes, with links to runnable source.
- `docs/component-authoring.md` — responsibility split, component contract,
  extraction rule, complete Select and segmented-control examples.
- `docs/layout.md` — problem-first layout guide and runnable specimens.
- `examples/08_control_gallery/` — in the full repository, built-in controls,
  themes, custom interactions, accessibility actions, motion and native review
  flags. The reduced consumer archive omits it because the Gallery imports
  optional AliKit; the archive includes the complete, Alicorn-only examples
  below.
- `examples/12_custom_segmented_control/` — complete third-party control with
  stable semantic identity, two presentations, theme contract and tests; this
  copyable example is included in the reduced consumer archive.
- `examples/18_composable_select_parts/` — complete public-API Select parts
  implementation and interaction tests; this copyable example is included in
  the reduced consumer archive.
- `examples/20_responsive_overlays/` — compact layout with pinned actions,
  clipped scrolling, a menu, a confirmation dialog, focus restoration and
  visible-text tests; included in the reduced consumer archive.
- `examples/21_portable_lifetime/` — application-owned resources, worker and
  browser completions through `on_wake`, a light theme that follows the user's
  setting, and a browser build script; included in
  the reduced consumer archive.
- `examples/22_state_and_reuse/` — ordinary updates, reuse of unchanged work and
  a deliberate stale value with the report that finds it; included in the reduced
  consumer archive.
- `examples/08_control_gallery/alikit_showcase.odin` and its README — full
  repository references for runnable usage against pinned AliKit packages;
  follow the consumer app's lock before copying any AliKit source. Neither file
  is in the reduced consumer archive.
- `testui/README.md` and `docs/reference.md` — deterministic harness and
  semantic/pattern-check contracts.
- `docs/application-mutation-diagnostics.md` — runtime work diagnosis, included
  in the reduced consumer archive. The native Gallery screenshot record at
  `docs/validation/issue-181-control-gallery-2026-12-01.md` is full-repository
  validation material.
- AliKit component pages and source — optional components at the consumer's
  pinned AliKit revision. Do not use a moving checkout as a version contract.
