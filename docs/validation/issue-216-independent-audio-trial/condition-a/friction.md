# Prospective friction log — Condition A

## Native build could not resolve AccessKit collection

- **Intended result:** Compile the standalone native demo with the pinned compiler.
- **API/docs consulted:** The allowed getting-started page explains that native build helpers supply the AccessKit collection; the runnable Control Gallery build command leaves its compiler arguments as `<AccessKit arguments>`.
- **Public capability:** The Alicorn APIs used by the demo are public; this is build setup rather than an API gap.
- **Workaround:** The first native build reported `Unknown library collection: 'accesskit'`. The checkout has `.deps/odin-accesskit/accesskit` plus the cached static library at `.deps/accesskit/accesskit-c-0.23.1/lib/macos/arm64/static`, so the build needs explicit `accesskit` and `accesskit_c` collection paths. Supplying only the binding path reaches a second `Unknown library collection: 'accesskit_c'` error; the two paths then allow compilation to reach the app source.
- **Smallest improvement:** Put a copyable standalone consumer build command, including both AccessKit collection arguments, beside the validation trial instructions.
- **Origin:** Build documentation / local validation setup.

## Shift+arrow modifiers are outside interaction-scope key events

- **Intended result:** Preserve the rotary Slider's coarse arrows while making Shift+arrows apply 0.1 dB.
- **API/docs consulted:** The rotary recipe uses `ui.interaction_scope`; the reference documents `Interaction_Event` and `Key_Event` separately, and the application command binding section documents modifier-aware `Binding_Key` strokes.
- **Public capability:** The public binding resolver and `on_command` callback preserve modifiers; `Interaction_Event` exposes only `Application_Key`, so a scope cannot distinguish Shift.
- **Workaround:** Add modifier-aware Shift+Up/Right and Shift+Down/Left commands via `Binding_Table`; the command handler applies ±0.1 dB only while the Slider owns focus. `testui.open` accepts the same table and callback, so the test path can use the same routing.
- **Smallest improvement:** Include modifiers in public scoped key events or show a modifier-aware custom-control example in the recipe.
- **Origin:** Public input API boundary / documentation discoverability.
