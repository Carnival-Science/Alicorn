# Authoring reusable components

AliKit is optional. A component can be an ordinary Odin procedure that
composes Alicorn's public controls, retained identity, input scopes, semantic
roles, and typed style values. It does not need a registration framework or a
new lifecycle.

## Keep ownership visible

- The application owns domain data, stable item IDs, product policy, and
  command execution.
- The component owns reusable interaction mechanics and its visual composition.
- Alicorn owns retained layout, focus/input delivery, paint, semantics, and
  scheduling.

Pass application-owned state explicitly. Keep focus, selection, and the active
document/item distinct. Return `bool` for a simple activation or change; return
a typed event when the caller needs to distinguish several actions. Report
fallible initialization or resource operations separately from UI events.

## Make the component copyable and replaceable

1. Provide a complete Odin implementation or point to an included runnable
   example, including state lifetime and imports.
2. Preserve a single interaction owner when supplying alternate visual parts.
   Replacing a label, icon, or row presentation must not duplicate keyboard or
   pointer behavior.
3. Expose appearance through typed options or recipes. Use semantic Alicorn
   theme roles by default; make application overrides opt-in.
4. Document keyboard, pointer, focus, disabled, selection, and accessibility
   behavior. Publish only the semantic actions the component actually handles.
5. Test deterministic interaction with `alicorn:testui`, and add native visual
   review when the claim depends on a GPU, OS focus behavior, DPI, or IME.

## Start from the included examples

- [`examples/12_custom_segmented_control/`](../examples/12_custom_segmented_control/)
  owns one segmented interaction while allowing alternate part presentations.
- [`examples/18_composable_select_parts/`](../examples/18_composable_select_parts/)
  composes public parts around Alicorn's Select behavior.
- [`examples/02_form/main.odin`](../examples/02_form/main.odin) shows ordinary
  application-owned values and standard controls.

Use the smallest implementation that fits. Extract shared interaction policy
only after two independent consumers need the same behavior. Keep product
commands, search ranking, filesystem mutations, and navigation policy in the
application.
