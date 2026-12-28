# Agent guidance

Alicorn is a native GUI runtime for Odin. Start with
[docs/development.md](docs/development.md) for the repository map, build and
test entry points, and change boundaries. Author UI against
[docs/guide.md](docs/guide.md) and [docs/reference.md](docs/reference.md).

## Component authoring

Reusable components follow the five-point standard in
[docs/component-authoring.md](docs/component-authoring.md): a complete copyable
implementation, composable parts, styling and motion, keyboard/accessibility
contracts, and `testui` conformance. Apply the two-consumer rule before
extracting shared behavior, and do not add a component framework.

For Alicorn UI implementation tasks, use
[`.agents/skills/alicorn-odin-ui/SKILL.md`](.agents/skills/alicorn-odin-ui/SKILL.md)
as the version-aware source map. Verify its pinned compiler and repository
revision against the consumer before using examples.

## Layout scopes

`ui.row`, `ui.column`, `ui.panel`, and other deferred-scope helpers must be
invoked directly in the block that describes their children. Do not wrap their
opening calls in procedures or describe children after the invocation block.

These helpers open an `@(deferred_in_out)` scope that closes at the end of the
invocation block, not at the end of the enclosing procedure. The compiler accepts
the wrapped form, but the children then lay out as siblings in the parent and a
padded fit-content container measures padding only. A procedure that owns its
container uses `ui.row_begin`/`ui.column_begin`/`ui.panel_begin` and the matching
`_end` (normally through `defer`) instead; see
[guide.md](docs/guide.md#procedures-that-own-a-container). The
[#206 research record](docs/research/issue-206-fit-content-panel.md) has the
full evidence.

## Native renderer

Native `ui.run` and `testui/capture` use the shared SDL3/WebGPU host by
default. SDL_GPU remains an explicit development override
(`-define:ALICORN_RENDERER=sdl_gpu`, `--renderer=sdl-gpu` / `--sdl-gpu`, or
`-Renderer SDL_GPU` in PowerShell). Keep both paths building and document any
renderer-specific behavior. Native builds need the pinned wgpu-native library
in the Odin SDK (`tools/setup_macos_wgpu_native.sh` /
`tools/setup_linux_wgpu_native.sh`; Windows includes it).

## Checks

Run `.\tools\test.ps1` on Windows or `./tools/test.sh` on Unix-like systems
before proposing changes. Update the relevant docs and regression fixtures with
behavior changes.
