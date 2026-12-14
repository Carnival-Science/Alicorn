# Issue #309: host wake delivery and parity

**Date:** 2026-12-13. **Basis:** `785a7603`, Odin `dev-2026-12-nightly:709b1cf`,
Apple Silicon macOS 27.2. Follows sections 8 and 9 of
[the #304 record](issue-304-wake-invalidation.md).

## Result

All four findings are fixed. The scheduler, the wake update policy and renderer
cadence are unchanged.

| Finding | Before | Now |
| --- | --- | --- |
| (a) Native wake events | One SDL event and one `on_wake` per request | One queued per window; requests made while it is queued share its callback |
| (b) Native accessibility requests | Drained into the Runtime, never handed to `on_wake` | Handed to `on_wake` with the same policy settle and cause |
| (c) Hosted duplicate callbacks | Reproduced: a worker wake and a semantic request in one turn cost two callbacks, and requests left queued repeated the callback on every trigger | One callback per turn; requests left queued do not repeat it |
| (d) Hosted cause | `.Application` | `.Async_Wake` |

## How delivery works

`application_wake_deliver` in [`wake_policy.odin`](../../runtime/wake_policy.odin)
is the one path to `on_wake` for the native host, the hosted runtime (SDL3
WebGPU, browser, plugin) and TestUI. It opens the `.Async_Wake` cause, marks
every semantic request queued so far as delivered, calls the application, and
applies `Wake_Update_Policy`.

A delivery also consumes the window's queued worker wake, and does so *before*
the callback runs. Whichever trigger the host handles second in a turn therefore
finds nothing to do, and a worker that publishes while the callback is running
queues a new wake instead of being lost. The native pump and the SDL3 host drain
platform actions before they deliver a worker wake, so one call serves both.

If the bounded secondary-window queue ever rejects a wake event, the host clears
that window's flag. Otherwise every later request would coalesce into an event
that no longer exists.

## Evidence

- [`runtime/wake_policy_test.odin`](../../runtime/wake_policy_test.odin) counts
  callbacks in the orders the SDL3, browser and plugin hosts use, and checks the
  cause. Run against the unmodified `785a7603` sources, all three new tests fail
  (2 callbacks instead of 1; 5 instead of 1 for an undrained queue;
  `.Application` instead of `.Async_Wake`). Finding (c) was previously known from
  code reading only.
- [`native/sdl_gpu/wake_policy_test.odin`](../../native/sdl_gpu/wake_policy_test.odin)
  drives the real event pump: 1,000 requests leave one SDL event and one
  callback; a request made inside the callback is delivered; an action taken from
  the AccessKit host's queue reaches `on_wake`; an action and a worker wake share
  one callback in either order.
- [`host/sdl3/application_test.odin`](../../host/sdl3/application_test.odin) and
  [`testui/wake_policy_test.odin`](../../testui/wake_policy_test.odin) cover the
  SDL3 wake event and the harness.
- The two-window fixture `tests/fixtures/secondary_wake_policy` on real Cocoa
  windows (SDL_GPU/Metal):

  | Phase | requests | callbacks | descriptions |
  | --- | ---: | ---: | ---: |
  | primary, 1 request | 1 | 1 | 1 |
  | tool, 1 request | 1 | 1 | 1 |
  | primary, burst of 5 | 5 | 1 | 1 |
  | tool, burst of 5 | 5 | 1 | 1 |
  | idle 1.5 s | 0 | 0 | 0 |

  The same fixture recorded 5 callbacks for each burst under #304, on Windows.

## What an application may notice

A callback that adopted one result per call relied on the old one-event-per-request
behavior. Adopt everything that is ready. A callback that pops one semantic
request per call should drain the queue.

## Not covered

- No assistive technology drove the native path. The test places the action where
  the AccessKit callback stores it, so adapter-to-queue delivery rests on the
  existing accessibility tests.
- The plugin host's window message path is Windows only and was not run here. Its
  delivery goes through the hosted procedures tested above.
- A child-window event still invalidates the primary window and the reverse
  (finding F4 in the #304 record). That is a design question for the
  secondary-window model.
