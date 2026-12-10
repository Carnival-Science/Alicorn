# Stage A notes

- Started: 2026-12-10 16:39:09 CST.
- Stage A timebox: 12 minutes from start; work completed within the initial window.
- Consumer sources used: `vendor/alicorn/README.md`, `vendor/alicorn/docs/getting-started.md`, `vendor/alicorn/docs/consumer-recipes.md`, `vendor/alicorn/docs/recipes.md`, `vendor/alicorn/docs/layout.md`, `vendor/alicorn/docs/reference.md`, `vendor/alicorn/testui/README.md`, `vendor/alicorn/examples/02_form/main.odin`, `vendor/alicorn/examples/12_custom_segmented_control/` and `vendor/alicorn/.agents/skills/alicorn-odin-ui/SKILL.md`.
- Compiler: `/private/tmp/alicorn-307-308-sdk/odin version` reported `dev-2026-12-nightly:709b1cf`.

## Build and test attempts

1. `odin check . -collection:alicorn=vendor/alicorn` failed because direct invocation did not configure the `accesskit` collection.
2. `ALICORN_ODIN=/private/tmp/alicorn-307-308-sdk/odin ./vendor/alicorn/tools/build.sh main.odin` initially found app type errors (constant indexing, deferred scope calls in boolean expressions, and virtual row style syntax). Those were fixed.
3. The same build command then succeeded. Only a vendored Darwin native-menu stack lifetime warning and duplicate `-lobjc` linker warning were emitted.
6. `ALICORN_ODIN=/private/tmp/alicorn-307-308-sdk/odin ./vendor/alicorn/tools/test.sh .` succeeded: 3 tests passed. The final build was rerun after the profile extraction and Escape/focus behavior; it succeeded with the vendored Darwin menu and duplicate-linker warnings noted above.

## Delivered

- Ordinary native entry point, public `App` and `render`, editable workspace name, stable profile row identity and reorder, confirmation before reset, selected Stereo/Mono buttons, virtualized 1,000-row catalog, and one-shot native worker wake with synchronization and shutdown join.
- Usage/lifecycle instructions in `README.md`.

## Remaining gaps

- Native appearance is inherited from host defaults; no native window screenshot or manual dark-appearance review was run.
- Browser build/lifetime was not verified or documented as a supported build. This Stage A app targets the native SDL_GPU entry point.
- The worker prepares the catalog completion count; display names are deterministically formatted as visible rows rather than stored as a separate catalog allocation.
