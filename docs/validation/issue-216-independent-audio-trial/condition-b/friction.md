# Authoring friction log

## Shift+Arrow precision modifier is not available to a Slider interaction scope

- **Intended result:** Arrow keys change gain by 1 dB; Shift+Arrow changes it by 0.1 dB.
- **APIs and docs consulted:** `docs/reference.md#scoped-component-input`, `examples/08_control_gallery/rotary.odin`, public `ui.interaction_scope` / `ui.interaction_event_next`, and TestUI's typed `Input`.
- **Did public capabilities suffice?** No. `testui.Input` accepts `Input_Modifiers`, but `Interaction_Event` carries only the `Application_Key`; `runtime/application_input.odin` confirms there is no modifier field on scoped key events. Pointer events do carry modifiers, so Shift-drag is implementable.
- **Workaround, duplication, or rewrite:** None. `ui.run`'s documented key callback also carries only the key, and reading runtime internals or changing Alicorn is out of scope. Coarse arrows and fine semantic increments are implemented; the component cannot distinguish modified keyboard arrows.
- **Smallest improvement:** Add the normalized `Input_Modifiers` to key `Interaction_Event`s and preserve them through focused-scope routing.
- **Origin:** Alicorn API.
