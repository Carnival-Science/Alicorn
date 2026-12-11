# Field Session Cueboard

Build from this directory with `./vendor/alicorn/tools/build.sh main.odin` and run with `./vendor/alicorn/tools/run.sh main.odin`. The package exposes `App` and `render(^App, ^ui.UI)` for consumer-side fixtures.

`main` initializes the session label's `ui.Text_Buffer` and destroys it after `ui.run` returns. Cue labels are deterministic (`Take 0001` through `Take 1000`); `ui.virtual_list` realizes only the visible slice. The status line currently presents the ready state directly. No catalog worker is wired yet, so asynchronous preparation and wake/adoption remain unfinished.

Rundown values live in the four-element app array. Reverse changes only the iteration order, and each checkbox has a key based on its stable entry index. Reset requires an explicit Confirm; Cancel leaves app values untouched.

Compiler: Odin `dev-2026-12-nightly:709b1cf`. Consumer archive revision: `f6f824e0211cdc0be205d8b7f8f4b0475d76718a`.

Consulted `.agents/skills/alicorn-odin-ui/SKILL.md`, `docs/getting-started.md`, `docs/layout.md`, `docs/recipes.md`, `docs/reference.md`, `examples/02_form/main.odin`, and `examples/12_custom_segmented_control/`.

Elapsed: about 7 minutes from task start. Commands: `/private/tmp/alicorn-307-308-sdk/odin version`; `/private/tmp/alicorn-307-308-sdk/odin check . -collection:alicorn=vendor/alicorn` (blocked: AccessKit collection unavailable); `ALICORN_ODIN=/private/tmp/alicorn-307-308-sdk/odin ./vendor/alicorn/tools/check.sh .` (blocked: offline environment could not fetch pinned `odin-accesskit`).

Limitations: async native metadata preparation/adoption, native menu/modal surfaces, Escape/focus restoration, and interaction-driven TestUI checks are not implemented. No repository history was used.
