# Repeating wakes

Run 2026-12-26 on macOS with Alicorn `d0d7d049` and Scratchpad `dd00fa8`.

## Question

An application that calls `ui.schedule_after` on every description wakes for ever
while idle. `testui.scheduled_work` shows it, but only to someone who asks. In the
[headless evaluation](headless-agent-evaluation.md) nobody did. Can `testui` report it
unasked?

## Answer

**GO**, without letting time pass. The stale description check already describes a
settled application once more, with no input. If that description arms a wake, the
turn now fails with `Status.Repeating_Wake`. That proves the wake was armed, not that it
repeats for ever: the callback may still end it.

**NO-GO** for advancing time unasked, when a handle closes or when a turn settles.

## Three designs, measured

Each was built into `testui` and run over the same tests.

| | Describe again | Advance at `close` | Advance after each turn |
| --- | --- | --- | --- |
| Finds the planted palette defect | on every turn with the palette open | only if the palette is still open at the end | yes |
| Alicorn tests broken | 0 | 0 | 3 |
| Correct programs reported | 0 | the meter | the meter, and Scratchpad's selection autoscroll |
| Added to a turn | no description, no callback | nothing | up to four wakes |
| Can fail the turn at fault | yes | no, `close` returns nothing | yes |

The Alicorn tests are `testui`, examples 02, 20 and 22, and the eleven programs in
`tests/ideal`: 528 checked turns, of which six had a scheduled wake waiting. In
Scratchpad the check followed more than 1,800 turns and reported nothing on the clean
copy. The Control Gallery uses `open_host`, which has no scheduler, so nothing there is
checked.

The evaluation found that Scratchpad's own tests catch none of the planted defects. With
the shipped check, the 55 tests that use `testui` (one written for this) pass on the
clean copy, and four fail on the copy with the palette defect: three existing ones and
the new one. The first report comes from the turn that opens the palette.

The three broken tests are the ones about timers. One asserts that a debounced search
has *not* run yet; advancing time runs it. No amount of care avoids that: the wake is
application code, and running it is the side effect.

## False alarms

Each pattern was written as a small program.

| Pattern | Describe again | Really repeats |
| --- | --- | --- |
| `schedule_after` on every description, or in `after_frame` | reported | yes |
| A clock that arms from the description | reported | yes, on purpose |
| `if app.dirty { schedule_after }`, `if loading { schedule_after }` | reported | until the flag clears |
| A clock, poll or animation that arms from `on_scheduled_wake` | not reported | yes, on purpose |
| A debounce armed in the handler; a wake armed once behind a flag | not reported | no |
| Caret blink, tooltips, notices, motion, `on_tick` | not reported | not scheduled wakes |
| No `on_scheduled_wake`, or `explicit_wake_updates` | not reported | no, the wake describes nothing |

Rows two and three are the cost of this design: programs that work, and now fail a
test. They are reported on purpose, because arming from the description has a second
fault. A class holds one deadline and every description moves it. With an update every
500 ms, a one-second clock armed from the description ticked **0** times in ten
seconds; armed from the callback it ticked 10. The reference already said to rearm
from `on_scheduled_wake`. The fix is to move one line.

Every use of `schedule_after` in Alicorn's examples and fixtures, Scratchpad, Punks and
Acetate was read. All but one arm from a handler, a callback, or once behind a flag. The
exception is a prototype in Acetate, described next.

So the measured false alarm rate is zero, but few programs use timers at all.

## The defect in a real application

Acetate's `host-spike` (`3336833c`) arms a wake with no delay at the end of every
description, to redraw its surfaces after layout. Its description and callbacks were
run on the hosted runtime with no window, no input and a stub audio backend, stepped
once a millisecond for ten seconds of virtual time.

| Alicorn | After a scheduled wake | Descriptions |
| --- | --- | --- |
| `4beb3cc5`, the version it pins | the host does not describe | 1, then idle |
| v0.2.7 and `master`, default | the host describes | 10,000: one at every step |
| v0.2.7 and `master`, `explicit_wake_updates` | the host does not describe | 2, then idle |

So it is idle today and would never sleep after an upgrade. Its WebGPU entry point takes
the default. Its SDL_GPU one builds a `host.Application`, which does not describe by
default. `testui.open` reports it on the first description and names
`app/main.odin:1404`. The app was unmodified for the first two versions; on `master` four
removed names were replaced in a copy. The windowed application was not run.
`ui.after_frame` does this job without a wake.

## Decisions

- **A new status, not `.Stale_Description`.** Nothing on screen is old, and the
  remedy is different.
- **No new option.** `check_stale=false` turns both off. A second switch waits for a
  program that needs one.
- **Reported once**, and again if the wake stops and comes back. Old data is reported
  first when a turn has both.

## Limits

- A callback that arms its own next wake for ever is not reported. It looks the same
  as a clock, and only the author knows which it is. `scheduled_work` remains the
  check for that, so the guides still ask for it.
- Repeating work of other kinds, such as a worker that keeps waking the window, is
  not covered.
- The report names the line that called `schedule_after`. In Acetate that is a helper,
  not the description that called the helper.
- A test that builds its own `Runtime`, or uses `open_host`, is not checked. Several
  of Scratchpad's palette tests are like that.
- `ALICORN_CHECK_STALE`, the same check in a running application, does not report
  this.

## What would reopen it

A correct program that has to arm a wake from its description. That would justify a
separate switch, or removing the check for flags that clear by themselves.
