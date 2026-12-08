# Scratchpad benchmark scene repair — macOS arm64, 2026-12-07

`benchmarks/scratchpad_scene` did not draw what it described. Its editor and
workspace tree were each 24 points tall and showed one row, and three of its six
line templates printed `%!(MISSING ARGUMENT)`.

**Numbers recorded from this scene before 2026-12-07 measured that collapsed
version.** Do not compare them with numbers taken after this repair. The scene
was like this from the day it was added (2026-11-21): the material-stream
dogfood count recorded the next day, 78 surfaces and 40 other commands, is what
the unrepaired scene still reported on 2026-12-07.

A difference below is a change of workload, not a performance change. Matched
before-and-after comparisons that used the old scene on both sides remain valid
as comparisons, but they cover a much lighter frame than their description says.

## Cause

`ui.column`, `ui.row` and `ui.panel` default to fit-content height. The scene's
root, main row, sidebar, editor column and minimap set no height, so the growing
lists inside them had no space to grow into. They now pass `height=-1`. The line
templates now escape literal braces, which Odin's `fmt` reads as placeholders.

A `testui` case now requires both lists to fill their region and realize enough
rows for it. It fails on the old scene.

## Old and new

Apple M1 MacBook Air, macOS 27.2.1, Odin `dev-2026-11:9a6991685`, `-o:speed`.

### `ordinary_path`, median of five runs of 300 turns

| Interaction | Described nodes per turn | Wall p50 ms | Wall p95 ms |
|---|---|---|---|
| typing | 156 → 247 | 0.175 → 0.534 | 0.303 → 0.852 |
| scroll | 157 → 248 | 0.229 → 0.535 | 0.265 → 0.628 |
| selection | 156 → 247 | 0.093 → 0.316 | 0.098 → 0.356 |
| resize | 476 → 749 | 0.481 → 1.232 | 0.595 → 1.413 |
| tabs | 156 → 247 | 0.129 → 0.356 | 0.138 → 0.540 |
| churn | 156 → 247 | 0.366 → 1.204 | 0.495 → 1.531 |

The other `ordinary_path` workloads do not use this scene.

### Resolved frame

| Measure | Old | New |
|---|---|---|
| Paint commands | 124 | 191 |
| Text commands | 32 | 99 |
| Glyph quads | 377 | 1,523 |
| `material_stream --mode=dogfood` surfaces | 78 | 78 |
| `material_stream --mode=dogfood` other commands | 40 | 107 |

Solid surface counts, and so the material findings of
[#104 phase A](../validation/issue-104-phase-a-2026-11-22.md), are unchanged: the
missing rows were text.

## Not re-run

The Windows records ([#229 baseline](../validation/issue-229-phase1-baseline-2026-11-21.md),
description reuse, the D3D12 and Vulkan matrices) need a Windows host. The
`workload_matrix` scratchpad case was only smoke-tested here, on SDL_GPU Metal.
