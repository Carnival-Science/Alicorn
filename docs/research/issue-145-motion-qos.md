# Issue #145: motion priority classes and source/presentation clocks

**Recorded:** 2026-12-07
**Decision:** **NO-GO** on a semantic motion QoS policy, and **NO-GO** on a
second clock in Alicorn. Keep one coalesced per-window presentation schedule.
One coalescing defect found by the experiment is fixed.

## Update, 2026-12-30: a value driven by a clock of the application

The NO-GO for priority classes and for a second clock in the runtime stands. The
sentence "media transport scrubbing has no consumer and is not designed" does not:
Punks plays sounds, and described its whole window for each step of a playhead.

**Question.** Must an application keep updating its state to show a value that can
be worked out from the time?

**Before.** One 12 s sound playing in a release build, 10 s measured, 60 Hz
display, two runs each (`punks --measure-playback`):

| Each second | Published state, described for it | `ui.motion_follow` |
| --- | ---: | ---: |
| States published by the engine | 30.0, 29.9 | 0.0, 0.0 |
| Descriptions | 29.3, 29.9 | 19.4, 19.4 |
| Presentations | 87.8, 92.6 | 60.0, 59.8 |
| CPU time for the 10 s | 0.69 s, 0.78 s | 0.47 s, 0.44 s |
| Playhead moves | 30 | every frame |

The descriptions that are left are for the time in figures, which changes 20 times
a second; the playheads need none. Presentations probably fell because each publication
used to add frames beside the display's.

**What was added.** `ui.motion_follow` takes where the value was, how long ago, and
its rate, and places a node from that in each frame. It is a value on the runtime's
one clock: the application turns its own time stamp into an age, so the runtime
learns nothing of audio and gets no second clock. There is no priority class.

What the application has to get right:

- The audio callback notes what each buffer starts with and when it will be heard,
  with the latency the device reports, in a lock-free cell.
- A note is published only when the last one no longer foretells it within 20 ms:
  start, seek, pause, a loop changed, an underrun, or drift. A steady sound is
  published once.
- The offset between the two clocks is read at a publication and kept. A
  description that reads a live clock says something else each time; `testui`
  found this as a stale description.
- Figures are state, sampled at a timer. Only followed nodes use the live time.
- A dragged playhead is a source that does not play. It is at the pointer in the
  same turn and no correction is spread.

**Meters** remain as described below: the producer publishes time stamps and the
peak hold is a function of them. Punks has no meter, so nothing was built for one.
Later `ui.motion_follow` turned out to do for them: see [#344](issue-344-level-meter.md).

## Method

`benchmarks/motion_qos` (headless, UI-thread CPU only):

```bash
odin run benchmarks/motion_qos -o:speed
```

Apple M1, 8 GB, macOS 27.2, Odin `dev-2026-11:9a6991685`, AC power. Each frame
samples motion, optionally applies one `Direct` retarget (a drag), then composes
the retained display. 600 measured frames per case after 60 warm-up frames,
with static text rows standing in for the application.

The candidate classes were direct manipulation, navigation, informational and
decorative. The only shedding that matters is what happens to the lowest class
while the highest is active, so the fixture compares decorative motion left
animating with decorative motion snapped, which `Motion_Intent.Snap` already
does. That is the most any priority policy could shed. Throttling it instead
could only save less.

## Results

p95 total CPU per frame during a drag, after the fix below:

| Static rows | Decorative owners | Animating | Snapped | Difference |
| ---: | ---: | ---: | ---: | ---: |
| 200 | 10 | 0.039 ms | 0.027 ms | 0.012 ms |
| 200 | 100 | 0.127 ms | 0.054 ms | 0.073 ms |
| 200 | 1000 | 1.038 ms | 0.279 ms | 0.759 ms |
| 2000 | 10 | 0.297 ms | 0.298 ms | none |
| 2000 | 100 | 0.391 ms | 0.314 ms | 0.077 ms |
| 2000 | 1000 | 1.438 ms | 0.627 ms | 0.811 ms |

Sampling costs about 0.8 µs per animating owner. At the 1,024-owner bound the
worst p99 here is 1.6 ms, under a tenth of a 60 Hz interval. At ten
simultaneous animations, a busy ordinary interface, shedding saves about
0.01 ms. Composition covers the whole retained display on any motion frame, so
its cost follows what is on screen, not which owners are moving; a priority
class cannot reduce it while anything is animating.

A policy would buy little, and would make "why did this not animate?" depend on
load. That fails the issue's GO condition.

### The coalescing defect

Every retarget sampled every owner first, even at a timestamp already sampled.
A drag alongside other motion therefore sampled the window twice per frame, and
a description declaring *n* targets cost *n* full samples. Retargets now sample
once per timestamp
(`test_retargets_at_one_timestamp_sample_other_owners_once`). p95 during a drag:

| Static rows | Decorative owners | Before | After |
| ---: | ---: | ---: | ---: |
| 200 | 100 | 0.212 ms | 0.127 ms |
| 200 | 1000 | 2.033 ms | 1.038 ms |
| 2000 | 100 | 0.487 ms | 0.391 ms |
| 2000 | 1000 | 2.251 ms | 1.438 ms |

## Clocks

A meter fed 512-frame blocks at 48 kHz, with 14 single-block transients over
20 seconds:

| Presentation | Shown by "latest value" | Shown by timestamped peak hold |
| --- | ---: | ---: |
| 30 Hz | 4 of 14 | 14 of 14 |
| 60 Hz | 8 of 14 | 14 of 14 |
| 144 Hz | 14 of 14 | 14 of 14 |
| 60 Hz with a 200 ms stall | 8 of 14 | 14 of 14 |

The loss is a data-handling mistake, not a scheduling one, and no priority
class repairs it. The fix belongs to the application:

1. The producer, such as an audio callback, publishes only timestamped values
   into a bounded buffer. It runs no ballistics and no motion code.
2. The UI thread consumes every block and evaluates hold and release as a
   function of source timestamps and the time being shown. That value does not
   depend on presentation cadence, and costs tens of nanoseconds per
   presentation here.

The three clocks stay separate without new API: the host's monotonic time drives
retained motion; a signal carries its own timestamps and the application maps
them to the host's time; a gesture is a `Direct` target with no residual. Media
transport scrubbing had no consumer then; see the update above.

The 14-of-14 result and the cadence independence follow from the construction
(the hold outlasts a frame interval). The fixture demonstrates the contrast, it
does not measure perception.

## Already covered by the common scheduler

- One deadline per window however many owners move; late samples are dropped
  rather than replayed (`native/sdl_gpu/scheduling_test.odin`).
- Hidden, minimized and occluded windows lose their motion deadline and take one
  current-time sample on restore.
- Reduced Motion and `Snap` simplify motion where the user or the author asks.

## Not measured

GPU time, GPU-limited frames, compositor present timestamps, input-to-photon
latency, power, and whether people notice the difference. A future GPU-bound
case that shows motion frames missing deadlines would reopen this, with
composition locality (#228) examined first.
