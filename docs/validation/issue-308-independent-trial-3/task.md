# Kiln Desk

Build a small application for a shared pottery studio that plans kiln firings.
It must run as a native window on this machine and in a Chromium browser from
the same application code.

The vendored `vendor/alicorn` folder is the toolkit. Start with its
`docs/getting-started.md`; its public docs, examples and UI authoring skill are
yours to use. Keep behavior in ordinary Odin application state. Use only public
APIs, and do not create a framework.

## What it does

- A **Potter** text field starts as `Ana Müller — Studio 2`. It accepts Unicode
  text and shows when it has keyboard focus.
- A **Queue** lists pieces waiting to be fired: Celadon bowl, Tall vase, Tea set,
  Wall tiles, Moon jar, in that order. Each piece has a checkbox for whether it
  is glazed; Tea set and Moon jar start checked. The checkbox's accessible name
  is the piece's name. One reusable procedure describes every row and owns its
  container.
- Each row has a button named `Move <piece> up` (for example `Move Tea set up`).
  Moving a piece never transfers another piece's state or identity.
- Each row has a button named `Options for <piece>` that opens a menu with
  **Mark as priority** and **Remove piece…**. A line reading `Priority: none`
  follows the choice, for example `Priority: Tea set`.
- **Remove piece…** asks for confirmation in a dialog with **Cancel** and
  **Remove**. Escape dismisses the menu or the dialog and returns keyboard focus
  to the button that opened it.
- A **Cone** choice offers Low, Mid and High and starts on Mid. It works with
  pointer and keyboard and exposes each option's name and selected state.
  All three options stay on screen.
- A **Firing archive** scrolls through 2500 generated records, `Firing 0001` to
  `Firing 2500`. Only the visible range plus a small margin is realized. The
  records are prepared after the window is already usable: on a worker on
  native, and by a supported means in the browser. When they are ready, a line
  reads `Archive ready: 2500 firings`. Nothing polls or redraws afterward.
- The app follows light and dark appearance and the system text size.

`starter/kiln_status.odin` is an existing component another studio wrote. Use it
for the archive line.

## What to hand over

- The package in this folder, with `App` and `render(^App, ^ui.UI)`, plus your
  own deterministic tests for the main interactions.
- `build_web.sh`, which produces a folder that can be served over localhost.
- Evidence that you ran both targets: what you did and what you saw.
- `NOTES.md`: how to run each target, how state is created, completed and torn
  down on each, which docs and examples you used, the commands you ran, every
  build error or wrong turn you hit, elapsed time, and anything unfinished.

A small, clear, correct tool is the goal.
