# Maintenance request

Change the Kiln Desk in this folder. Keep everything not mentioned here working.
The previous version is saved elsewhere, so edit in place.

- Support a compact 400 by 560 logical window at 1.5× system text size. The
  Priority line and the archive line stay readable without scrolling. Everything
  else stays reachable.
- The Queue now starts as Moon jar, Wall tiles, Celadon bowl, Tea set, Tall vase.
  Which pieces start glazed does not change.
- After a removal, an **Undo remove** button puts the piece back where it was,
  with its glazed state. One level of undo is enough; hide the button when there
  is nothing to undo.
- Edit the archive status component so that, when the archive is ready, a second
  full-width line reads **The kiln is free tonight**. It wraps at large text.
- While any Cone option has keyboard focus, Home selects Low and End selects
  High. Tab still leaves the control.
- Update your tests for these changes, run both targets again, and add a
  **Maintenance** section to `NOTES.md` with changed files, commands, wrong turns
  and elapsed time.
