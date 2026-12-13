# Issue #308: third independent authoring trial

**Date:** 2026-12-13. **Result: passed on the corrected revision.** Two fresh
authors each built and then changed a new application using only the consumer
archive. Both meet the acceptance tests once a fault in one test helper is
corrected. Running their finished browser builds found three Alicorn defects, one
of them made visible by this repository's own page template. All three are fixed,
and [a replay of both applications](#replay-on-the-corrected-revision) passes with
no change to their code.

The first attempt was [interrupted by a usage limit](attempt-1/README.md). This
one started again from empty folders with new authors.

## Protocol

- Candidate: the consumer archive built from
  `3b1b46fad9f30a59fe86c1bc539f5b056e8978b4`, SHA-256
  `5e2aa2a3868cb26e699ca713555c5d87a72f195d47fde08e0faf3fefd17af954`. All eight
  hosted workflows passed on that revision.
- Two fresh Codex processes per author (`gpt-6.2-sol`, medium effort), one for
  [the brief](task.md) and a new one for [the maintenance request](maintenance.md).
  No user configuration, no repository history, no shared session. Author B
  started after author A finished, and neither could see the other's folder.
- Changes from attempt 1: the brief says all three Cone options stay on screen, a
  plain Node.js comes first on `PATH`, and the authors ran one at a time. The
  maintenance request, starter component and
  [acceptance tests](evaluation/acceptance_test.odin) are unchanged, and
  [checksums](frozen.sha256) were recorded before the first author started.
- Every vendored file still matched the archive manifest afterwards. The commands
  in both transcripts read nothing outside the author's folder, the compiler and
  the system tools.
- The evaluator is a coding agent that also wrote the documentation under test.
  The authors are agents, not human newcomers.

## Results

| | Author A | Author B |
| --- | --- | --- |
| First version | 18 min | 13 min |
| Maintenance | 9 min | 9 min |
| Own tests at the end | 8/8 | 6/6 |
| Acceptance tests as frozen | 6/7 | 6/7 |
| Acceptance tests with the scroll correction | 7/7 | 7/7 |
| Native window, normal size | Ran | Ran |
| Chromium at 400x560 with 24px text | Readable, all rows reachable | Readable, all rows reachable |
| Page script written to follow appearance | None | None |

**The correction.** One helper scrolled 60 wheel notches per step. That jumps from
the top of the page to the bottom, so it never saw the rows between. The only
change is [one notch per step](attempt-2/evaluation/one-notch.patch), applied to
both. With it, a copy of A's application whose page cannot scroll still fails. The
change was made after seeing the results, which is why both scores are shown.

What transferred, compared with trial 2 and attempt 1:

- Both put overlays in `render_overlays`, kept `App` in package storage, paired
  start with stop, and checked visible glyphs.
- Both followed light, dark and text size through
  [#310](https://github.com/Carnival-Science/Alicorn/issues/310) with no page
  script and no SDL code.
- Rows kept their state and identity through moving, removing and undoing.
- The late archive stayed bounded and both applications settled to no work.

## Defects found in Alicorn

1. **The browser frame was stretched and clicks missed.** Fixed after the trial.
   The host listened for window resizes only. Both pages gave the canvas the space
   left by a status line that disappears at startup, so the canvas grew by 38px
   unnoticed. Everything drew about 5% too tall and clicks near the bottom landed
   on the wrong row ([capture](attempt-2/captures/b-chromium-stretched-dark-menu.png)).
   The gap was old, but the page template changed for #310 is what hid the status
   line, and both authors copied it. Neither noticed.
2. **The keyboard did not work properly in the browser after Tab.** Fixed after the
   trial.
   - Text typed into a field reached with Tab was lost unless the application
     handled a semantic `Set_Value` request. Alicorn's own
     [Portable Lifetime](../../../examples/21_portable_lifetime/README.md) lost it.
     Clicking the field first worked.
   - In B's application, Tab from Potter never reached Cone. The list around the
     options offered a Focus action and took a Tab stop, but the runtime cannot
     focus a list that only owns its options, so focus bounced back.
   - A found the typing problem and also wrote [25 lines of page
     script](attempt-2/author-a/maintenance/web/index.html) to forward Home, End,
     arrows and Escape, and to correct the tab stops. B shipped without noticing.
3. **The built-in context menu ignored the application's theme.** Fixed after the
   trial. It picked its colors before an application could push a theme, so both
   showed a dark menu on a light page. The guide wrongly said to push the theme there.

## Replay on the corrected revision

The submissions and scores above are unchanged. Copies of both maintained
applications were rebuilt, for native and browser, against the archive of
`835f1ecb3f76be3e7ca8b55bb8a3e324f535d1f9` (SHA-256
`75c81f000d9306610079ed99349de832ff45ac50ffef5f7dcebcfdcaa3a79181`), with all eight
hosted workflows passing on that revision. Only the vendored Alicorn changed. A third
copy is A with [its keyboard script deleted](replay/author-a-remediated/web/index.html).

| | A | B | A without its script |
| --- | --- | --- | --- |
| Own tests | 8/8 | 6/6 | 8/8 |
| Acceptance tests as frozen | 6/7 | 6/7 | 6/7 |
| Acceptance tests with the scroll correction | 7/7 | 7/7 | 7/7 |
| Keyboard-only product journey, four configurations | 22/22 each | 22/22 each | 22/22 each |
| Canvas matches its layout; every Options button responds where drawn | Canvas only | Yes | Yes |
| Native window | Not rerun | Ran | Ran |

[The journey](replay/keyboard_journey.js) was written by the evaluator after the
trial, not frozen before it. It sends no pointer event and covers typing, a
composed character, Cone, glazing, moving, the menu and dialog with Escape,
priority, removal, undo, a live light/dark change with the menu open, and Tab leaving
the application. It ran in light and dark at 900x820 with 16px text and at 400x560
with 24px text ([results](replay/logs/keyboard.log)).

Neither application needed new code, so the corrections add nothing to what an author
has to know. Captures: [A's menu](replay/captures/a-menu-light.png),
[B's menu](replay/captures/b-menu-light.png),
[A's dialog, dark and compact](replay/captures/a-dialog-dark-compact.png).

## Friction

- Both hit the same error on first launch: a style scope needs an open container,
  and `render_overlays` starts without one.
- Both wrote their own native build script, because the stock one keeps its
  dependency cache inside the vendored folder they were told not to edit.
- Both lost time to Odin rejecting a runtime index into a constant array, and to
  `.Mono` instead of `.Monospace`.

## Evaluator faults

- Two checks started in the same instant got the same file name, and
  [the check service](checks/service.py) then stopped. B's maintenance version
  therefore had no live run of its own, and said so plainly. The live results above
  are the evaluator's runs of the finished builds.
- The scroll helper described above.

## Limits

- Native was run on macOS only, and the browser was Chromium only. No screen reader
  or physical input method was used.
- The native captures show the first frame. Native interaction rests on the
  headless tests.

## Files

[Attempt 2](attempt-2/) holds each author's sources and notes for both stages, the
test adapters, logs and captures. Build output and the authors' own captures are
not kept, so capture links inside their notes do not resolve.

- A: [native](attempt-2/captures/a-native.png),
  [Chromium, compact with large text](attempt-2/captures/a-chromium-400x560-24px.png)
- B: [native, compact with large text](attempt-2/captures/b-native-400x560-large-text.png),
  [Chromium, compact with large text](attempt-2/captures/b-chromium-400x560-24px.png)
