# Dialog

`alicorn:kit/dialog` is the composable dialog over Alicorn's modal overlay. It bakes
in the policies the gallery previously rebuilt by hand: Escape dismissal,
backdrop dismissal, initial focus placement, focus restoration, Alert vs Dialog
defaults, nested overlays, and `Dialog` semantics. It is the demonstration
component for why AliKit exists: a complete copyable implementation, not a new
runtime.

Alicorn confines pointer, wheel, focus traversal, and semantic activation to the
active modal overlay, blocks covered background activation, moves focus into a
newly opened overlay using `ui.initial_focus`, and restores focus when the
overlay closes. This component owns Escape/backdrop policy, configured focus
placement, the parts, Dialog semantics, and the Alert live-region annotation.
Nested dialogs rely on Alicorn's stacked top-level overlays: the most recently
described overlay owns input and focus.

## Responsibility split

| Layer | Responsibility |
| --- | --- |
| Alicorn | Modal overlay containment, pointer/wheel/focus confinement, modal focus entry and restoration, live-region annotations, overlay stacking, layout, theme roles. |
| `dialog` | Escape/backdrop policy, initial-focus nomination (`ui.initial_focus`), configured-focus fallback, Dialog semantics and Alert live annotation, parts (panel, title, description, content, actions, close), theme contract. |
| Application | When to open/close, action meaning and dispatch, content slot, dialog copy, whether an action resolves the dialog. |

`State` is caller-owned and needs no init/destroy. Use `open` (or
`open_from_node`) when opening and `close`/`dismiss` when resolving.

## Runnable examples

- [Quick Start](../examples/dialog_quick_start/main.odin): one message dialog
  with an application-owned opener and acknowledgement.
- [Reference application](../examples/dialog/main.odin): project settings,
  destructive-confirmation focus, and Alert_Dialog behavior used by the
  authoring-reliability benchmark.

## Package example and source-copy recipe

Production source closure: `dialog/dialog.odin`, `theme_contract/contract.odin`. The
complete recipe is in [`components.json`](../components.json); place copied files in
sibling packages and apply its `importRewrites`. The copied source uses local package imports instead of `alicorn:kit/...`.
For native SDL_GPU builds, follow Alicorn’s [Getting Started guide](../../docs/getting-started.md). Tests and examples live under `kit/`. The import snippet below uses the ordinary Alicorn collection.


The authoring-reliability reference is [a vector design target](research/authoring-reliability/references/dialog.svg),
not a desktop capture. The example uses a 516 px width to match that target and
leaves height at the component's intrinsic default; the modal stays inside the
viewport at the tested 760 × 640 size. This target width is an example choice,
not a requirement for application dialogs. The ordinary example imports only
`alicorn:ui` and `alicorn:kit/dialog`; the test package imports the runtime for
focused-node and retained-output assertions. The target uses 40 px actions;
`dialog.action` defaults to 32 px and accepts explicit width and height values.
The example uses 40 px component actions and calls `dialog.dismiss` to resolve
the state transition. Ordinary `ui.button` controls remain available when an
application needs a different button anatomy.

```odin
import ui "alicorn:ui"
import dialog "alicorn:kit/dialog"
// In the ordinary root:
if ui.button(ctx, "Delete", key=ui.key_string("delete")) {
	_ = dialog.open(&app.dialog, ctx.runtime)
}

// In render_overlays, after the root closes:
if app.dialog.open {
	visible, event := dialog.begin(ctx, &app.dialog, "Delete record",
		dialog.Options{description="This cannot be undone.",
			primary_key=ui.key_string("confirm")},
		key=ui.key_string("delete-dialog"), instance_id=1)
	if !visible {
		if event.kind == .Dismissed { /* Escape or backdrop */ }
		return
	}
	dialog.title(ctx, "Delete record")
	dialog.description(ctx, "This cannot be undone.")
	if dialog.content_begin(ctx, ui.key_string("dialog-content")) {
		/* application content */
		dialog.content_end(ctx)
	}
	if dialog.action_row_begin(ctx, key=ui.key_string("dialog-actions")) {
		if dialog.action(ctx, &app.dialog, "Delete", .Danger, key=ui.key_string("confirm")) {
			dialog.dismiss(ctx, &app.dialog, .Action)
		}
		if dialog.action(ctx, &app.dialog, "Cancel", .Cancel, key=ui.key_string("cancel")) {
			dialog.dismiss(ctx, &app.dialog, .Action)
		}
		dialog.action_row_end(ctx)
	}
	dialog.end(ctx, &app.dialog)
}
```

`dismiss` closes and invalidates so the overlay disappears in the same turn.
`close` only updates state.

## Parts and identities

| Part | Identity | Notes |
| --- | --- | --- |
| Surface/panel | `dialog_semantic_id(instance_id)` | One focusable panel per open dialog; publishes `Dialog` with the title. |
| Title | `title(ctx, ...)` | Static text heading part. |
| Description | `description(ctx, ...)` | Supporting copy part. |
| Content | `content_begin/content_end` | Caller-owned slot; may be omitted. |
| Action row | `action_row_begin/action_row_end` | Right-aligned row; may be omitted. |
| Actions | `action(ctx, state, label, kind, key, width, height)` | Primary/Danger/Cancel/Custom Button owners; 32 px default height; returns activation. |
| Close affordance | `close_affordance(ctx, state, key)` | Optional corner control. |
| Alert annotation | `dialog_semantic_id(instance_id)` | `Alert_Dialog` annotates the Dialog semantic node as assertive live. |

Parts are ordinary calls between `begin` and `end`; omit or replace any of them.
The panel is a focusable themed container: focus placement needs a focusable
owner, and the container measures arbitrary fit-content children through the
content-height composition path. The public surface helper does not accept a
`focusable` parameter, so rounded panel frames remain a follow-up.

## Styling, motion, and theme

`Recipe` has optional `panel_surface_role` and `backdrop_surface_role`.
`Style` has `corner_radius` (used by action parts), `focus_width`, and
`backdrop_alpha`. `Options` carries width, height (0 = fit content), max height,
padding, gaps, and action gap. `action` accepts optional button width and height;
height defaults to 32 px. Use `.Danger` for destructive actions; it applies
Alicorn's theme Danger button treatment. Zero padding/gap values resolve to the
documented defaults; pass a positive small value for a tighter layout.

There is no motion contract: opening and closing are immediate. The backdrop is
a color alpha, not an animated scrim.

## Keyboard and accessibility contract

- **Escape** dismisses a `Dialog` by default. `Alert_Dialog` prevents Escape by
  default. Both can be overridden with `Options.escape`.
- **Backdrop pointer down** dismisses a `Dialog` by default and is ignored by
  `Alert_Dialog`. Override with `Options.backdrop`.
- **Initial focus** is nominated through `ui.initial_focus`: Primary when
  `Options.primary_key` names an action, otherwise the first action;
  `Alert_Dialog` defaults to the panel. Explicit targets: `Panel`, `Primary`,
  `First_Action`, and `Configured` (`focus_key` + `focus_kind`, resolved by the
  after-frame fallback because a configured caller-owned node is not known until
  it is described).
- The reference example configures `Cancel` as initial focus for its destructive
  confirmation. This avoids making Enter delete data immediately after opening;
  the component's general-purpose default remains unchanged.
- **Focus restoration** is runtime-owned: closing the modal returns focus to the
  opener through nested and replaced overlays on Escape, backdrop, or
  `close`/`dismiss`.
- **Tab** traversal is contained and wraps within the modal subtree by Alicorn.
  Panel content controls are reachable in description order.
- The panel publishes `Dialog` with the title/description. An Alert Dialog adds
  an assertive live-region policy to that semantic node via `semantic_live_region`.
- Not claimed: automatic focus to the first content control without a
  configured key; a native window-modal session; pixel rendering of rounded
  panel frames.

## Conformance tests

`dialog/dialog_test.odin` covers:

- identities, theme contract, and variant policy resolution;
- `testui` `Modal_Dialog` pattern conformance: pointer opening, focus
  containment, Tab wrap, Escape dismissal, opener restoration, background
  rejection, and primary activation parity (pointer/keyboard/semantic);
- Alert backdrop and Escape prevention plus the assertive live Dialog annotation;
- Dialog backdrop dismissal and focus restoration;
- primary and configured focus placement;
- the authoring reference's wrapping, panel/action containment, shared action
  baseline, visible copy, Cancel-first focus, safe Return behavior, and
  containment after resize from 1280 × 800 through 960 × 720 to 760 × 640;
- the reference panel, action alignment, initial focus, and visible description
  at TestUI presentation scales 1×, 1.25×, 1.5×, and 2×;
- nested dialogs: topmost Escape only, parent survival, child focus restoration.

The Dialog suite passes 8/8 tests, including the reference scene's four TestUI
presentation scales and the `dialog.action` 32 px default-height regression.
These are headless scale checks, not physical-DPI captures.

## Limits

- Headless tests do not prove a physical screen-reader dialog announcement,
  native modal window behavior, or pixels.
- Focus to a content-slot control requires `Configured`; the after-frame node
  lookup resolves a caller-owned key after it is described.
- The panel uses a focusable themed container rather than a rounded surface
  because the public surface helper has no `focusable` parameter.
- `alert_semantic_id` remains exported for compatibility with earlier callers;
  current announcements use the Dialog node's live-region annotation.

## Source map

- [Package](../dialog/dialog.odin)
- [Tests](../dialog/dialog_test.odin)
- [Example](../examples/dialog/main.odin)
