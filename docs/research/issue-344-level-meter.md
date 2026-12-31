# Issue #344: level meters that lose no peak

**Recorded:** 2026-12-31
**Decision:** **NO-GO** on `ui.motion_levels`. `ui.motion_follow` already does it, with a
[recipe](../reference.md#meter) that a test holds to.

**Question.** Should Alicorn have a described value for blocks of levels with time stamps,
so that a peak shorter than a frame is seen and nothing is described while a meter runs?

## What a held peak is

A peak that is held for half a second and then falls by 20 dB a second is a place, a
rate, and a time at which it begins to go. `ui.motion_follow` takes a place, a rate and
an age. An age that is still negative has not begun, and the limit at the top holds the bar
where it is until then:

```odin
{position=peak_db, age_ns=now-heard_at-HOLD_NS, rate=-FALL, playing=peak_db > FLOOR, first=FLOOR, last=peak_db}
```

So what is shown is a function of the block and the time, and only a block louder than
the bar would be by then is news. That is the rule the playhead follows too: tell the
interface what the last word no longer foretells.

The bar changes its length by coming in from the left of a clipped box.

## Measured

`testui/level_meter_test.odin`, 20 s of blocks of 512 frames at 48 kHz, in a debug build:

| Signal | Shown at | Peaks shown | Descriptions a second | CPU for a frame |
| --- | --- | --- | --- | --- |
| The 14 short peaks of #145 | 30 Hz | 14 of 14 | 0.9 | 11 us |
| | 60 Hz | 14 of 14 | 1.1 | 9 us |
| | 144 Hz | 14 of 14 | 1.2 | 9 us |
| | 60 Hz, a stall of 200 ms | 14 of 14 | 1.1 | 9 us |
| A drum hit each 250 ms | 60 Hz | all | 1.6 | 10 us |
| Louder with each block, twice a second | 60 Hz | all | 4.2 | 9 us |

At no frame is the bar more than 0.001 dB from the function, or below the loudest block of
that frame. After the sound it falls to the floor, and nothing is scheduled any more.

A value of its own would save those one to four descriptions a second. That is not worth
another kind of motion with its own rules for blocks, lifetime and clocks. The measurements are of
a window with only the meter in it; an application whose description is dear puts
the meter in a region of its own.

## What to get right

- The callback writes the peak and the time at which it is heard into a fixed buffer. The
  test for "louder than foretold" can be there too: it is a comparison and a
  multiplication. It wakes the interface only then.
- The age is as of the description, from `alicorn.runtime_monotonic_now_ns(ctx.runtime)`. A
  time kept from an earlier turn puts the bar one step off, which the first version
  of the test did.
- At the floor the source does not play. With no room between its limits it has none.
- Two peaks that follow each other within 1 dB, with the same top, are joined over
  200 ms, as every followed value is. A mark for an overload is state, not motion.

## Assistive technology

A meter that speaks is noise. Give the box the role and name of a meter and, as its value,
the held peak as of the last description. It is read when asked for and is never a live region. An overload that
stays marked is state, and may be announced once.

## What would change the decision

A consumer with dozens of bars, such as a spectrum, whose levels are news in every frame. That
is drawing and not a followed value, and `GPU_Surface` is for that. Pulse (#122) has not
been begun. Punks decided against a meter: it compares sounds by a still number.
