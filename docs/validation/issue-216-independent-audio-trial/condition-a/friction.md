# Initial friction log — Condition A

The entries below record the first authoring pass. The Shift-arrow API gap was
resolved by Alicorn #286; the app now uses `Interaction_Event.modifiers` and
does not install global command bindings. The Escape restoration path is also
covered by the rerun shared acceptance suite. See the parent README for the
crash isolation evidence and current results.

## Native build could not resolve AccessKit collection

- **Intended result:** Compile the standalone native demo with the pinned compiler.
- **API/docs consulted:** The allowed getting-started page explains that native build helpers supply the AccessKit collection; the runnable Control Gallery build command leaves its compiler arguments as `<AccessKit arguments>`.
- **Public capability:** The Alicorn APIs used by the demo are public; this is build setup rather than an API gap.
- **Workaround:** The first native build reported `Unknown library collection: 'accesskit'`. The checkout has `.deps/odin-accesskit/accesskit` plus the cached static library at `.deps/accesskit/accesskit-c-0.23.1/lib/macos/arm64/static`, so the build needs explicit `accesskit` and `accesskit_c` collection paths. Supplying only the binding path reaches a second `Unknown library collection: 'accesskit_c'` error; the two paths then allow compilation to reach the app source.
- **Smallest improvement:** Put a copyable standalone consumer build command, including both AccessKit collection arguments, beside the validation trial instructions.
- **Origin:** Build documentation / local validation setup.

## Resolved: Shift+arrow modifiers were outside interaction-scope key events

- **Intended result:** Preserve the rotary Slider's coarse arrows while making Shift+arrows apply 0.1 dB.
- **API/docs consulted:** The rotary recipe uses `ui.interaction_scope`; the reference documents `Interaction_Event` and `Key_Event` separately, and the application command binding section documents modifier-aware `Binding_Key` strokes.
- **Initial public capability:** The public binding resolver and `on_command` callback preserved modifiers, but `Interaction_Event` exposed only the key.
- **Initial workaround:** Modifier-aware global bindings dispatched fine steps when the Slider owned focus. The later test run isolated a crash in one helper-plus-borrowed-table setup; details are in the parent README.
- **Resolution:** Merged Alicorn #286 added normalized physical modifiers to scoped events. Condition A now reads `event.modifiers.shift`; Shift+Right/Left are covered through TestUI, and native macOS Shift+Right was observed changing the value by 0.1 dB.
- **Origin:** Public input API boundary / documentation discoverability.
