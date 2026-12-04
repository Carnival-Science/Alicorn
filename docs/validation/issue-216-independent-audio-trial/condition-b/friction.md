# Initial authoring friction log

This log records the first authoring pass. Alicorn #286 now exposes normalized
modifiers to the focused interaction scope, and Condition B uses that path for
fine keyboard steps. The malformed-text Escape behavior was corrected and is
covered by the shared acceptance rerun; see the parent README for current
results and the Condition A harness crash investigation.

## Resolved: Shift+Arrow precision modifier was unavailable to a Slider scope

- **Intended result:** Arrow keys change gain by 1 dB; Shift+Arrow changes it by 0.1 dB.
- **APIs and docs consulted:** `docs/reference.md#scoped-component-input`, `examples/08_control_gallery/rotary.odin`, public `ui.interaction_scope` / `ui.interaction_event_next`, and TestUI's typed `Input`.
- **Initial public capability:** `testui.Input` accepted `Input_Modifiers`, but scoped key events carried only the key.
- **Initial workaround:** None; the first version could not distinguish modified arrows.
- **Resolution:** Merged Alicorn #286 exposes the physical modifier snapshot as `Interaction_Event.modifiers`. Condition B now uses Shift+arrows for 0.1 dB and verifies both directions in its authored and shared TestUI tests.
- **Origin:** Alicorn API.

## Resolved: Escape left malformed text in the controlled field

- **Intended result:** After entering malformed text and pressing Escape, restore the last applied value in both the model and the visible field, and clear Invalid.
- **Initial behavior:** Invalid cleared, but the controlled text buffer continued to show the malformed string.
- **Resolution:** Escape now restores the formatted applied value and invalidates the root for a fresh description. The shared acceptance suite checks the restored semantic value, visible field text and cleared Invalid state.
- **Origin:** Condition B implementation and test coverage.
