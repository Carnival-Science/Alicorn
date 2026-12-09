# Issue #181 — Control Gallery on macOS (Metal)

Date: 2026-12-09. Status: **the documented clone, bootstrap, smoke and
screenshot workflow reproduces on macOS/Metal at 2.0 display scale; this is
still the maintainer's run, not an independent new-user trial**.

This extends the [Windows record](issue-181-control-gallery-2026-12-01.md),
which remains the reference for what the Gallery contains and how its sources
are laid out. Only what differs on macOS is recorded here.

## What was run

On an Apple M1 MacBook Air (macOS 27.2.1), from a fresh clone of master at
`6d1bc8bd` made with `gh repo clone`:

| Step | Command | Result |
| --- | --- | --- |
| Clone | `gh repo clone Carnival-Science/Alicorn` | about 5.5 s |
| Bootstrap | `sh tools/bootstrap_alikit.sh` | 1.5 s, AliKit `58e8e0166d8e3f2fc414326ca7fc92c362cfb033` |
| Smoke | `./tools/run_example.sh 08_control_gallery --smoke` | about 19 s including the build; `gallery_smoke sections 7 modal true ok true` on SDL 3.4.20, cocoa video driver, Metal |

The Gallery now has seven sections (the Windows record counted six). The
build prints compiler warnings about large stack declarations and one unused
`-define:WGPU_SHARED`; none stopped the run.

## Rendered captures

The same three fixtures as the Windows record, captured with `--diagnostics
--capture-after=0` and a unique `--capture-dir`, then converted losslessly to
PNG. Window 1180x756 logical, 2360x1512 pixels, display scale 2.0.

| Fixture | Arguments | Screenshot |
| --- | --- | --- |
| Overview | `--section=0 --theme=light` | [overview-paper.png](screenshots/issue-181-macos/overview-paper.png) |
| Controls | `--section=1 --theme=default` | [controls-default.png](screenshots/issue-181-macos/controls-default.png) |
| Modal | `--section=4 --theme=light --dialog` | [overlays-paper-dialog.png](screenshots/issue-181-macos/overlays-paper-dialog.png) |

A second overview capture was byte-identical to the first. Hashes, versions
and arguments are in the
[manifest](screenshots/issue-181-macos/manifest.json). I opened the overlays
image and it rendered the dialog correctly; I did not compare the three
against the Windows captures pixel for pixel, and they are not expected to
match (different scale, font rasterisation and GPU).

## Toolchain note

This host had Odin `dev-2026-11:9a6991685`. The docs and the
`alicorn-odin-ui` skill pin `dev-2026-12`, and the skill pins Alicorn
`d190977c`. The clone, smoke and captures worked on the older compiler, but
that is one observation, not a statement that the pins are unnecessary.

## What this does not establish

- No independent new user ran this. Setup time, confusion points and first-run
  errors are not collected. The trial described in the Windows record is
  still outstanding.
- No physical keyboard, focus-order or screen-reader review was done. The
  gallery interaction tests exercise keyboard behaviour through the headless
  testui harness only.
- One Apple M1/Metal host at 2.0 scale. No other GPU, macOS version or
  display scale.

## Decision

macOS joins Windows as a platform where the documented workflow and capture
gate reproduce. Keep #181 open for the independent onboarding trial and the
physical keyboard/focus review.
