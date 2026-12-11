# Field Session Cueboard

Native field recording session editor built with Alicorn's consumer archive.

Initialize `App.label` with `ui.text_buffer` before `ui.run`; destroy it after the native runner returns. `on_start` launches the catalog worker, which writes deterministic cue metadata under the app mutex and calls the borrowed waker. `on_wake` adopts readiness on the UI thread. `on_stop` joins the worker and releases catalog storage. The native runner keeps the app alive for this entire lifecycle.

Build/run with `sh vendor/alicorn/tools/run.sh main.odin --odin /private/tmp/alicorn-307-308-sdk/odin`.

## Implementation record

- Started: 2026-12-10 20:20 local (America/Chicago); wrapped within the assigned 12-minute window.
- Compiler: `/private/tmp/alicorn-307-308-sdk/odin version` → `dev-2026-12-nightly:709b1cf`.
- Alicorn revision: supplied consumer archive; no repository history available in the archive.
- Consulted: `docs/getting-started.md`, `docs/reference.md` (application, lifecycle, virtual list, transient surfaces), `docs/guide.md` (worker and virtualized list), `examples/02_form/main.odin`, `examples/17_browser_webgpu_ui/main.odin`, `examples/12_custom_segmented_control/` and `.agents/skills/alicorn-odin-ui/SKILL.md`.
- Commands: `sh vendor/alicorn/tools/check.sh --odin /private/tmp/alicorn-307-308-sdk/odin` (expected full-repository check unavailable in consumer archive); `sh vendor/alicorn/tools/check.sh . --odin /private/tmp/alicorn-307-308-sdk/odin` (blocked because pinned AccessKit cache is absent and network DNS cannot resolve GitHub).
- Remaining work: compilation and deterministic test execution could not be verified until the pinned AccessKit dependency cache is provisioned. The archive did not contain a catalog-status component; the app uses a small status text treatment. Confirmation/menu Escape state synchronization and richer segmented-control radio semantics still need native TestUI review.
