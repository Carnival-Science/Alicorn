# Issue #181 — Control Gallery validation

Date: 2026-12-01. Status: **reproducible Windows screenshots and the
documented maintainer smoke workflow completed; independent first-time-user
onboarding remains unmeasured**.

## What a new evaluator can find

The official example is
[08_control_gallery](../../examples/08_control_gallery/README.md). Its README
now links each section to the Odin source that describes the actual controls,
documents the supported keyboard behavior and boundaries, and gives the
official run and smoke commands. The six sections cover the representative
controls, form validation, virtualized lists and tabs, layout/surfaces,
overlays, motion, and themes already present in Alicorn.

The gallery smoke run exercises all six sections and the modal, and its
interaction tests drive keyboard, pointer, scroll, focus restoration, and
virtual-list removal through the headless testui harness. These are application
interaction tests, not physical keyboard/accessibility testing.

On 2026-12-01, the documented native `run_example.ps1 --smoke` command reported
`gallery_smoke sections 6 modal true ok true` on SDL 3.4.20 / Direct3D 12.

## Reproducible rendered captures

The example's existing section, theme, and dialog startup arguments combine
with Alicorn's native diagnostics readback. Each capture pins the first
presented frame using capture-after=0 and saves the PPM plus a diagnostics
bundle; the committed PNGs are lossless conversions of those readbacks.

| Fixture | Startup state | Screenshot |
| --- | --- | --- |
| Overview | section 0, Paper palette | [overview-paper.png](screenshots/issue-181/overview-paper.png) |
| Controls | section 1, runtime default palette | [controls-default.png](screenshots/issue-181/controls-default.png) |
| Modal | section 4, Paper palette, confirmation dialog open | [overlays-paper-dialog.png](screenshots/issue-181/overlays-paper-dialog.png) |

The pinned machine, renderer, logical and pixel dimensions, display scale,
Odin/SDL versions, bundled font hashes, theme source, capture times, and image
hashes are in the
[screenshot manifest](screenshots/issue-181/manifest.json).
Regeneration uses the official run_example.ps1 runner with the exact section
and theme arguments in the manifest, plus --diagnostics, --capture-after=0,
and a unique --capture-dir. The capture bundle's screenshot.ppm can be
converted to PNG with Pillow, or inspected directly as a raw PPM image.

## What this does not establish

The native readbacks and headless interaction tests establish repeatability on
one Windows/D3D12 host at 1.0 display scale. They do not establish pixel parity
across GPU vendors, another operating system, high-DPI displays, or a user's
physical keyboard and screen reader.

I ran the documented example workflow as its maintainer, not as an independent
new user on a clean machine. No participant's setup time, confusion points, or
first-run errors have been collected. That part of the issue acceptance still
needs a short hands-on trial: give the linked guide and checkout to someone new
to Alicorn, ask them to run the Gallery, find a demonstrated control, copy its
source, and reproduce one screenshot and keyboard test; record elapsed setup
time and exact failures without coaching.

## Decision

The Gallery, source discovery, smoke path, and reproducible screenshot gate are
in place for the tested Windows setup. Keep #181 open until the independent
onboarding trial and physical keyboard/focus review are recorded. Do not expand
the component catalog to satisfy this research issue.
