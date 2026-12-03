# Application recipes

These recipes use only public `alicorn:ui` APIs and the consumer source
distribution. For exact signatures, use the version-matched
[API reference](reference.md). The complete [Hello](../examples/01_hello/main.odin)
and [Form](../examples/02_form/main.odin) examples include runnable packages.

## Keep state in the application

Store values and product decisions in ordinary application data. Alicorn
retains control identity and execution products between descriptions; it does
not own an application state graph. See the complete app state in
[`examples/02_form/main.odin`](../examples/02_form/main.odin).

## Arrange a form

```odin
if ui.column(ctx, padding=20, gap=12) {
    ui.text(ctx, "Preferences", size=20)
    ui.checkbox(ctx, "Enable feature", &app.enabled)
}
```

For the current full interaction contract and accessibility defaults, use
[`examples/02_form/main.odin`](../examples/02_form/main.odin).

## Build a custom control from parts

Start with a built-in owner such as Select or Button when it already provides
the required keyboard, focus, and selection behavior. Compose alternate
presentation around that owner instead of reimplementing its interaction.

- [`examples/12_custom_segmented_control/`](../examples/12_custom_segmented_control/)
  demonstrates one behavior with replaceable visual parts.
- [`examples/18_composable_select_parts/`](../examples/18_composable_select_parts/)
  demonstrates a Select whose public parts can be composed by an application.

Keep stable keys and semantic IDs tied to application data, not the row's
current position. Preserve focus, selected value, and application-active value
as separate concepts.

## Make a list scroll

Use a virtual list when the logical collection can be large. Keep the data
provider and row identity application-owned; describe only the realized rows.
For small fixed collections, an ordinary Column is simpler. See the
[layout guide](layout.md#scrolling-and-virtualization) for viewport and
measurement behavior.

## Test without a native window

Import `alicorn:testui` from the consumer archive, build a fixture around the
same render procedure, and inject keyboard or pointer input. Assert the
application-owned result and relevant semantics. TestUI does not replace a
native screenshot or a real screen-reader/IME check.

## Add optional packages only when needed

- **Emoji:** import `alicorn:emoji` and load its bundled Twemoji fallback during
  application initialization.
- **WebGPU:** use the native or browser WebGPU entry point and its pinned
  toolchain. Default `ui.run` remains SDL_GPU.
- **AliKit:** pin and consume the optional source library separately; Alicorn
  does not require it.
