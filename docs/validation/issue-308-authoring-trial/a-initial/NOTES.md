# Stage A notes

Started 2026-12-10 16:39:05 CST; frozen approximately 16:47 CST (about 8 minutes elapsed).

## Sources consulted

- `TASK.md`
- `vendor/alicorn/README.md`, `docs/getting-started.md`, `docs/consumer-recipes.md`, `docs/recipes.md`, `docs/layout.md`, `docs/reference.md`, `docs/guide.md`
- `vendor/alicorn/.agents/skills/alicorn-odin-ui/SKILL.md`
- `examples/02_form/main.odin`, `examples/12_custom_segmented_control/` and `testui/README.md`
- Compiler: `/private/tmp/alicorn-307-308-sdk/odin version` reported `dev-2026-12-nightly:709b1cf`.

## Attempts and results

- Initial `./vendor/alicorn/tools/build.sh main.odin --odin /private/tmp/alicorn-307-308-sdk/odin` failed on a dynamic map literal. Replaced it with conditional label text; build passed.
- Added the worker lifecycle, virtual list, and two-option Monitoring buttons. A later build caught malformed Odin pointer/string-key syntax; switched to literal button keys and Odin `^` pointer access. Build passed.
- First `./vendor/alicorn/tools/test.sh . --odin /private/tmp/alicorn-307-308-sdk/odin` ran before the test file was in this app folder and reported no test procedures. Added TestUI replay checks. The first actual run found duplicate checkbox identity from the shared row-procedure call site; gave each profile a stable key derived from its name. Tests then passed.
- Replaced the initial inline Actions disclosure with `context_menu_begin` and a `modal_overlay_begin` confirmation. Added Escape handling and deferred focus restoration. Initial replay query used the wrong semantic role for menu commands; corrected it to Button. Split the confirmation test's Escape and Confirm paths into separate TestUI sessions.
- Latest native build: `./vendor/alicorn/tools/build.sh main.odin --odin /private/tmp/alicorn-307-308-sdk/odin` — passed. It emitted an existing warning in `vendor/alicorn/native/sdl_gpu/menu_rebind_contract_darwin.odin` and a duplicate `-lobjc` linker warning.
- Latest tests: `./vendor/alicorn/tools/test.sh . --odin /private/tmp/alicorn-307-308-sdk/odin` — 3 tests passed.
- `./vendor/alicorn/tools/check.sh . --odin /private/tmp/alicorn-307-308-sdk/odin` completed without an error before the final Actions overlay edits; those edits are covered by the later build and TestUI runs.

## Current state and unfinished scope

The native consumer builds. It has app-owned workspace/profile state, stable profile checkbox identities, reverse ordering, a procedure-owned fit-content Profiles panel with nested rows, visible selectable Mono/Stereo buttons, a 1,000-row virtual list, a worker that prepares the deterministic ordinal catalog, a one-shot native wake, and the supplied `catalog_status.odin`. Actions is an Alicorn context menu. Restore defaults opens a modal with distinct Confirm and Cancel actions; Escape dismisses the modal and focus restoration is scheduled after the next description. TestUI checks profile identity under reversal, Monitoring activation, no mutation on opening confirmation, Escape dismissal, and restoring defaults on Confirm.

Browser build was not attempted. Odin's consumer docs say browser builds have no worker threads and that `ui.run` returns before session startup; browser consumers must use program-lifetime `App` state. This native-only worker would need a browser-specific loading/adoption path to show Presets ready there, so browser catalog readiness is not implemented or verified. Native visual appearance in light/dark mode and real OS accessibility/IME behavior were not inspected. Monitoring uses documented Button selected state, not radio-group semantics.
