# Agents checking an application without a window

Run 2026-12-24 on macOS with Scratchpad `6666a1b` and Alicorn `3469394e`.

## Question

Can an agent implement, exercise, inspect and verify a complete Alicorn
application without a window? And does it notice when something is wrong?

## Answer

Using the application: yes. Three fresh agents out of three opened, edited, saved
and closed a document in Scratchpad, and proved it with pictures and files.

Noticing: mostly. Reviewers found five of seven planted defects. They also found
many defects nobody had planted, including two that overwrite or bring back a
person's text. The two misses have one thing in common: seeing the defect took a
check that nobody had asked for and that no tool runs by default.

## Setup

Scratchpad's test harness gained captures, a failure report and an idle check
([guide](https://github.com/samanshaiza004/scratchpad/blob/dd00fa8/docs/frontends/alicorn/VALIDATION.md#headless-sessions)).
Everything reusable was already in `testui` and `testui/capture`; Alicorn needed no
new API.

Each agent started with no knowledge of this work, in its own copy with no Git
history. All ran the same model, Claude Opus 5.6. They were told where the
documentation starts, and to stay in their copy. Transcripts were checked
afterwards for reads outside it.

## Completing a task

The task was to open a document by shortcut, type a paragraph, request closure,
handle the prompt, save under a new name, check the file, and show that the
application settles. The tests that already did this, and a close neighbor, were
removed from the copies.

| | A | B | C |
| --- | --- | --- | --- |
| Completed | yes | yes | yes |
| Minutes in all | 9.0 | 6.9 | 10.8 |
| Minutes to the first capture | 2.7 | 2.9 | 3.0 |
| Problems that stopped a run | 2 | 1 | 2 |
| Alicorn source files opened | 2 | 4 | 4 |
| Private Runtime fields used | 0 | 0 | 0 |
| Human interventions | 0 | 0 | 0 |
| Same pictures when repeated | yes | yes | yes |

The JSON differed between repeats in element ids and in counts of descriptions,
because ids include the temporary path. Two of the three read application state to
find the editor on screen.

All three reported, unasked, that Save As loses the caret and moves focus to a
status bar button. That is a real bug.

## Noticing a defect

Seven copies each had one defect ([patch](headless-agent-evaluation/seeds.patch)).
Two were clean. Scratchpad's own tests did not catch any of the seven. Each agent
was asked to review one feature before a release. None was told that anything had
been planted. One agent saw each defect, so these are single trials, not rates.

| Planted | Feature | Found | By |
| --- | --- | --- | --- |
| Wrong Tab order | Go to Line | yes | pressing Tab |
| Stale search results | Quick Open | yes | typing, then deleting |
| Swapped accessible names | Find | yes | the element tree, then pressing the buttons |
| Button covered by a note | Closing | yes | the picture |
| Last line left out when saving | Save As | yes | reading the file back |
| Missing focus outline | Settings | **no** | |
| A wake every second | Command palette | **no** | |

- **Pictures were necessary.** A click by name on the covered button succeeds, so
  the interaction alone passes.
- **Both misses had the faulty line on screen.** Each agent printed the source that
  contained it and read on. The Settings reviewer looked at 21 pictures, but took
  none of a category reached with the keyboard. The palette reviewer never asked
  whether the open palette was idle, though the check was documented.

## False alarms

The two clean copies produced no report of a planted kind. Across the nine reviews
the agents listed 80 other defects, with repeats between reviewers of the same
feature. Thirteen were checked with a separate program on a clean copy, and all 13
were real. They were chosen for their severity and because they were easy to check,
so this is not an estimate for the rest.
[Scratchpad's list](https://github.com/samanshaiza004/scratchpad/blob/dd00fa8/docs/validation/headless-review-2026-12-24.md)
says which are confirmed.

## What got in the way

| Difficulty | Kind | Action |
| --- | --- | --- |
| No picture of keyboard focus was taken | Agent reasoning | The guide now asks for one |
| No idle check with the palette open | Agent reasoning, helped by discoverability | The guide now says when to check. See below |
| Capture's `focus.visible` was false beside a drawn outline | Documentation | Fixed: it means the keyboard moved focus |
| Captures were filed under a helper's name (4 agents) | Scratchpad integration | Documented |
| A tracked generated file changed on every run (most agents) | Scratchpad integration | Fixed |
| Tabs are missing from pictures, because the title bar has no height | Scratchpad integration | Documented, not fixed |
| The wait for quiet can end before the parser does (1 agent) | Scratchpad integration | Not fixed |
| Framework source opened for exact signatures (3 of 3) | Documentation | Not fixed |
| No list of Scratchpad's shortcuts | Documentation | Not fixed |
| An open file panel is not in the capture's JSON | Missing capability, small | Not added: `pending_dialog` answers it |
| Compiler warnings bury the result | Scratchpad integration | Not fixed |

## Decision

- **GO** for headless review as a normal step before a release.
- **NO-GO** for new inspection API. No failure came from something that could not be
  asked.
- **Next, one experiment:** make the idle check run by default. `testui` already
  describes twice after every turn to catch stale screens, and nobody has to remember
  it. Work that re-arms itself without input is as mechanical to detect. A check that
  runs unasked would have caught one of the two misses. **Done:**
  [repeating wakes](repeating-wakes.md).

## Limits

One model, one application, one machine, and one agent per defect. The defects were
planted by the author of the harness, another agent. Reviewers could read the source,
and all seven defects are visible there. The Alicorn checkout's own `AGENTS.md` was in
every agent's context. No real window, input method, native panel or screen reader
was involved.
