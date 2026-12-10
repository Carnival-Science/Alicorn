# Maintenance stage notes

- Started after Stage A freeze: 2026-12-10 (maintenance timebox: 6 minutes).
- Comparison snapshot: `stage-a/` contains the frozen Stage A `main.odin`, `main_test.odin`, `catalog_status.odin`, and `README.md`.
- Public source reviewed: `vendor/alicorn/docs/layout.md` (bounded scroll regions and virtual lists), `vendor/alicorn/docs/reference.md` (focused interaction shortcuts, layout constraints and style scale), `vendor/alicorn/docs/recipes.md`, and `vendor/alicorn/testui/README.md`. The pinned compiler remains `/private/tmp/alicorn-307-308-sdk/odin`, version `dev-2026-12-nightly:709b1cf`; the app uses the published wrapper for dependency/link configuration.

## Maintenance changes

- The overall workbench is inside a bounded vertical scroll region, with the 1,000-row virtual catalog retaining its own scroll viewport. This keeps Actions and confirmation in the scrollable content at 420×520.
- Text scale is app state and applies through a style environment; the compact regression opens TestUI at 420×520 and 1.5×.
- Profiles now start Travel, Live, Studio. The row identity and enabled state remain keyed by the Studio/Travel/Live domain enum; Reverse profiles reverses that initial order.
- `catalog_status.odin` now draws a compact padded card with the loaded count and, when ready, a full-width availability line that wraps with the card at enlarged scale.
- Monitoring buttons use selected semantic state and `.Primary` appearance for the selected value. Focused Home/End select Mono/Stereo; Tab remains ordinary traversal.
- Added deterministic coverage for compact enlarged text, profile order/state identity and Home/End/Tab behavior.

## Attempts and checks

- `ALICORN_ODIN=/private/tmp/alicorn-307-308-sdk/odin ./vendor/alicorn/tools/build.sh main.odin` succeeded after one Odin tuple assignment correction (temporary identifiers are required for assigning returned node IDs to app fields).
- `ALICORN_ODIN=/private/tmp/alicorn-307-308-sdk/odin ./vendor/alicorn/tools/test.sh .` initially caught two assertions in the added checks: the initial Travel checkbox is off, so clicking turns it on; and TestUI physical Tab is `key=.Tab`, while `.Tab_Next` is a compatibility command. The assertions and inputs were corrected.
- Final check: `ALICORN_ODIN=/private/tmp/alicorn-307-308-sdk/odin ./vendor/alicorn/tools/build.sh main.odin` succeeded and `ALICORN_ODIN=/private/tmp/alicorn-307-308-sdk/odin ./vendor/alicorn/tools/test.sh .` passed all 6 tests.

Warnings remain limited to the bundled Darwin native-menu stack lifetime diagnostic and duplicate `-lobjc` linker warning. No requirements are known to be incomplete. No browser/native screenshot was part of this maintenance check.
