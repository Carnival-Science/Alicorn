# Field Session Cueboard

Native field recording session editor built with Alicorn's consumer archive. `main.odin` exposes `App` and `render(^App, ^ui.UI)` and supplies the native entry point.

## Lifetime and behavior

Initialize `App.label` with `ui.text_buffer` before `ui.run`; destroy it after the native runner returns. `on_start` launches the catalog worker, which writes deterministic cue metadata under the app mutex and calls the borrowed waker. `on_wake` adopts readiness on the UI thread; the runner's default wake policy requests one root description. `on_stop` destroys/joins the worker and releases cue storage. The native runner keeps the app alive for the full lifecycle.

Rundown entry keys use item identity, so reversing the visual order does not move each checkbox's enabled state. Its procedure owns the outer panel and directly nests the row container. The library uses `virtual_list` to describe only the viewport range. The supplied `starter_cue_catalog_status.odin` is included in the app package and reused for readiness presentation.

Monitoring uses Alicorn's built-in accessible `select_control`, which offers controlled single selection and keyboard navigation. I chose it over copying the larger segmented-control example because its interaction and selection contract fit this three-option choice directly; the visual treatment is a dropdown rather than a segmented strip.

## Build and test

The consumer runner was attempted as requested:

```sh
ALICORN_ODIN=/private/tmp/alicorn-307-308-sdk/odin ./vendor/alicorn/tools/test.sh .
```

It stops before compilation because the archive's `vendor/alicorn/.deps/odin-accesskit` checkout is an empty local Git repository with a nested symlink to the supplied shared cache; the runner rejects its uncommitted nested symlink as a dirty checkout. With the supplied shared dependencies, direct checks pass:

```sh
/private/tmp/alicorn-307-308-sdk/odin check . -collection:alicorn=vendor/alicorn -collection:accesskit=/private/tmp/alicorn-308-trial2/shared-deps/odin-accesskit -collection:accesskit_c=/private/tmp/alicorn-308-trial2/shared-deps/accesskit/accesskit-c-0.23.1/lib/macos/arm64/static -no-entry-point
/private/tmp/alicorn-307-308-sdk/odin test . -collection:alicorn=vendor/alicorn -collection:accesskit=/private/tmp/alicorn-308-trial2/shared-deps/odin-accesskit -collection:accesskit_c=/private/tmp/alicorn-308-trial2/shared-deps/accesskit/accesskit-c-0.23.1/lib/macos/arm64/static -out:/private/tmp/alicorn-308-trial2/condition-1/app/tests.bin
```

Both authored tests passed. `odin check` emitted one warning from the vendored Darwin menu rebind contract, not app code.

## Implementation record

- Compiler: `/private/tmp/alicorn-307-308-sdk/odin version` → `dev-2026-12-nightly:709b1cf`.
- Alicorn revision: supplied consumer archive; no repository history was available.
- Consulted `docs/getting-started.md`, `docs/reference.md` (app lifecycle, worker wakes, virtual list and transient surfaces), `docs/guide.md` (workers and virtualized lists), `examples/02_form/main.odin`, `examples/17_browser_webgpu_ui/main.odin`, `examples/12_custom_segmented_control/`, and `.agents/skills/alicorn-odin-ui/SKILL.md`.
- Source archive friction: `docs/development.md` is absent in the reduced archive; the correct consumer start page is `docs/getting-started.md`. Shared dependency paths were exposed through a nested symlink that the consumer runner treats as a dirty checkout, so compilation and tests used the exact pinned compiler and supplied dependency directories directly.
- Remaining review: use native TestUI to verify menu/modal dismissal and focus restoration. Modal Escape handling is not yet wired to app state, and the custom app's menu flag is not synchronized on Escape dismissal. No native visual review was run.

Native build also succeeded with:

```sh
/private/tmp/alicorn-307-308-sdk/odin build . -collection:alicorn=vendor/alicorn -collection:accesskit=/private/tmp/alicorn-308-trial2/shared-deps/odin-accesskit -collection:accesskit_c=/private/tmp/alicorn-308-trial2/shared-deps/accesskit/accesskit-c-0.23.1/lib/macos/arm64/static -out:/private/tmp/alicorn-308-trial2/condition-1/app/cueboard
```

## Maintenance update (2026-12-10)

Changed `main.odin`, `starter_cue_catalog_status.odin`, and `main_test.odin` for the compact viewport and rundown/monitoring changes. The window now opens at 430×540 logical units. Rundown presentation order maps stable canonical entry IDs to Footsteps, Closing call, Wind pass, Opening ambience; enabled defaults remain attached to the canonical entries. Monitoring uses a three-button row with selected state visible, and the application key callback handles Home/End only while one of its three buttons owns focus; ordinary Tab traversal remains unhandled. The catalog status component is now a compact panel with loaded count and the wrapping “Available for this take” note.

Checks run after maintenance:

```sh
ALICORN_ODIN=/private/tmp/alicorn-307-308-sdk/odin ./vendor/alicorn/tools/check.sh .
ALICORN_ODIN=/private/tmp/alicorn-307-308-sdk/odin ./vendor/alicorn/tools/test.sh .
```

Both passed; four tests succeeded. Both commands emit the existing warning from `vendor/alicorn/native/sdl_gpu/menu_rebind_contract_darwin.odin:40` about a retained stack reference. Test additions verify the requested order and state attachment, plus Home/End bounds and that other keys are not consumed.
