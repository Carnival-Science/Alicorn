# Issue #304: application wake callbacks and implicit root invalidation

Parent: #261 (v0.3.0 authoring excellence, milestone M3a). Source audit:
[issue-261-authoring-audit.md](issue-261-authoring-audit.md). Depends on #302
(TestUI parity) for the negative-control fixtures.

**Decision: GO**, scoped as follows.

- `ui.run`, `ui/webgpu.run`, the browser `run`, and `testui.open` default to a new
  `wake_update_policy = .Invalidate_Root`: after an ordinary `on_wake` callback
  returns, the host requests one root description unless one is already pending.
- `.Explicit` is the opt-out, and it is the zero value of the low-level
  `host.Application` and `Hosted_Runtime_Config`, so embedders keep exactly the
  contract they have today.
- `on_scheduled_wake` and every other callback keep the explicit contract.
- Presentation-only deadlines (caret blink, notice/tooltip timers, motion and
  renderer recovery) never reach an application callback and still describe nothing.

The rest of this record gives the delivery trace the issue asks for, the design,
the measurements, and what was and was not run.

## 1. Where each wake is delivered

| Path | Delivery | Calls `on_wake` | Before | After |
| --- | --- | --- | --- | --- |
| Native SDL_GPU, primary window | `native/sdl_gpu/event_dispatch.odin` `pump_events`, SDL user event, inside an `.Async_Wake` cause | yes, once per SDL event | callback only | callback, then `application_wake_settle` |
| Native SDL_GPU, secondary window | per-child event type, replayed through the same `pump_events` with `application=&child.application` | yes, on that child's `Application` | callback only | same settle on the child's own Runtime |
| Hosted runtime (`runtime/hosted.odin`) shared by SDL3 WebGPU, browser and plugin | `hosted_runtime_deliver_wake`; the waker is coalesced by `wake_queued` | yes, at most once per queued wake | callback only | `hosted_call_on_wake` settles after the callback |
| Hosted semantic requests | `hosted_runtime_deliver_semantic_requests`, also from `hosted_runtime_accessibility_action`, the SDL3 host, browser `accessibility_dom`, plugin input and accessibility | yes (this is where accessibility actions reach `on_wake`) | callback only | same `hosted_call_on_wake` |
| Native SDL_GPU semantic requests | AccessKit action drain only queues requests | **no** | n/a | n/a, see finding F1 |
| TestUI | had no wake path; `refresh` was the substitute | n/a | none | `testui.wake` delivers `on_wake` in an `.Async_Wake` cause, then settles |
| `on_scheduled_wake`, `on_tick`, `on_drag`, `on_scroll`, `on_dialog`, others | host callbacks | n/a | explicit | explicit (unchanged) |
| Caret blink, tooltip, notice, motion, drag-autoscroll deadlines | host-internal `*_advance` calls | **never** | none | none |
| Renderer recovery | host-internal | never | none | none |

Findings recorded while tracing:

- **F1. Native SDL_GPU never delivers semantic requests to `on_wake`.** Only
  hosted hosts do. This is pre-existing and is not changed here. The guide's
  statement that `on_wake` adopts "queued application-owned accessibility
  actions" is therefore a hosted-host statement; the guide now says so.
- **F2. The policy coalesces description work, not wake delivery.**
  `native_application_wake` pushes one SDL event per call, so N native wake
  requests are N SDL events and N `on_wake` calls. The hosted waker merges
  requests only while one is still queued (`wake_queued`); a request made after
  that event is consumed posts a new one. What the policy coalesces is the
  invalidation: once the root is invalidated, later wakes delivered before the
  host's next build add nothing, and one description serves all of them. Wakes
  delivered in different turns, with a build between them, each get their own.
- **F3. One SDL3 WebGPU wake event can call `on_wake` twice** (worker wake and
  semantic delivery). Both calls settle; the second is a no-op against the
  already invalidated root.
- **F4. Pre-existing, bidirectional cross-window propagation.**
  `application_loop.odin:594` invalidates the secondary window's Runtime
  whenever the primary's `rt.invalidated` is set ("primary window changed shared
  application state"), and `application_loop.odin:733` invalidates the primary
  whenever the child handled any queued event ("secondary window input may have
  changed shared application state"), a wake event included. A policy-driven
  invalidation therefore describes the other window exactly as a manual
  `invalidate_root` in `on_wake` did. No new propagation was added; section 8.2
  measures it. A wake is settled against the Runtime of the window it was
  delivered to.
- **F5. `docs/hosted-runtime.md` told embedders** that `on_wake` "must call
  `invalidate_root`". That remains true for a host that leaves the policy at its
  `.Explicit` zero value; the section now says so.
- **F6. The hosted loop does not open an `.Async_Wake` cause** (native and now
  TestUI do). The invalidation falls back to its own `.Application` cause. Not
  changed; noted for #305 because a cause around the hosted callback would make
  the two attributions identical.

## 2. Design

```odin
Wake_Update_Policy :: enum { Explicit, Invalidate_Root }

application_wake_settle :: proc(rt: ^Runtime, policy: Wake_Update_Policy) -> bool
```

`application_wake_settle` increments `Frame_Stats.application_wake_callbacks`.
With `.Invalidate_Root` and no pending description it increments
`wake_root_invalidations` and calls `invalidate_root(rt, "application wake
callback returned")`. Skipping when `rt.invalidated` is already set does both
jobs the issue asks for with one rule:

- **Coalescing.** Any number of wakes before the host's next description share
  one root description.
- **Not overriding a narrower request.** `invalidate_region` also sets
  `rt.invalidated`, so an application that already described a narrower change
  in the callback is left alone (`test_hosted_wake_keeps_explicit_region_invalidation_without_root_label`
  checks the reason string starts with `region` and the policy counter stays 0).

Where the policy is applied matches the existing
`Interaction_Update_Policy` pattern: the host applies it, `ui.run`-family
entry points default it, and the low-level host struct keeps `.Explicit`.

Decisions:

1. **`on_scheduled_wake` is excluded.** Frequent-class scheduled wakes are
   timers whose cadence the application sets (the sparse-update benchmarks
   use them at 30 Hz and above). Describing the root on every tick would turn
   an application-chosen cadence into a full description rate. A timer that
   changes data keeps calling `invalidate_root`/`invalidate_region`; the
   decision is recorded in `runtime/wake_policy.odin`.
2. **Presentation-only requests are not treated as "narrower".** A pending
   `request_presentation` or GPU surface update does not suppress the policy.
   Keeping the rule to "a description is already pending" makes it stateless and
   cheap to state; a high-frequency consumer that wants only presentation uses
   `.Explicit`.
3. **Root, not region.** The runtime cannot know which region changed. Root
   invalidation with unchanged region revisions replays cached regions, which
   is what makes the cost of the conservative choice small for sparse scenes
   (section 3).
4. **Opt-out is a parameter, not a new API surface per host.** The same
   `wake_update_policy` name is accepted by `ui.run`, `ui/webgpu.run`, the
   browser `run`, `testui.open`, `host.Application` and `Hosted_Runtime_Config`.

## 3. Measurements

Harness: [`benchmarks/wake_invalidation`](../../benchmarks/wake_invalidation/main.odin),
headless through `testui.wake` (no GPU), 300 turns per row after 20 warm-up
turns, `-o:speed`, pinned Odin `dev-2026-12-nightly:709b1cf`, Windows 10, median
of seven consecutive runs (min–max across the runs in parentheses). Wall time is
one wake turn including description, layout and paint bookkeeping.

### 3.1 Worker adoption: changed result

| Scene | Adoption | Policy | Turn p50 | Stale output |
| --- | --- | --- | ---: | --- |
| Rows 1000 | manual `invalidate_root` | `.Explicit` (before) | 415 µs (407–427) | no |
| Rows 1000 | ordinary (no invalidate) | `.Invalidate_Root` (after) | 409 µs (406–414) | no |
| Rows 1000 | manual `invalidate_root` | `.Invalidate_Root` | 414 µs (409–426) | no, 0 extra invalidations |
| Rows 1000 | ordinary | `.Explicit` (negative control) | 0.1 µs | **yes**, 0 descriptions |
| Regions 50×20, one region changed | manual `invalidate_region` | `.Explicit` (before) | 38.2 µs (38.0–38.5) | no |
| Regions 50×20 | manual `invalidate_region` | `.Invalidate_Root` | 38.5 µs (37.6–38.7) | no, 0 root invalidations |
| Regions 50×20 | ordinary (no invalidate) | `.Invalidate_Root` (after) | 38.5 µs (38.1–39.1) | no |
| Regions 50×20 | ordinary | `.Explicit` (negative control) | 0.1 µs | **yes** |

Adopting a changed result costs the same as the manual form. The policy adds no
measurable work when the callback already invalidated, because it does nothing
then, and an application that relies on the policy does one description (the
region case matches the manual region invalidation because the bumped
revision is the only cache miss). The negative control row is the former
behavior: the data changed, nothing described, the visible text stayed
`Result: N-1`.

### 3.2 No-op wake (callback adopts nothing)

This is the cost the default imposes on applications whose `on_wake` often has
nothing to adopt.

| Scene | `.Explicit` | `.Invalidate_Root` | Nodes described |
| --- | ---: | ---: | ---: |
| Rows 1000 | 0.1 µs (0 descriptions) | 402 µs (395–440) | 2002 |
| Regions 50×20 (all regions cached) | 0.1 µs | 20.8 µs (20.6–22.4) | 52 |
| Scratchpad scene | 0.1 µs | 258 µs (256–259) | 247 |

Per delivered no-op wake the default costs one root description. At a 60 Hz wake
rate that is about 2.4% of one core for the 1000-row scene and 1.5% for the
Scratchpad scene; at a 1 kHz wake rate the 1000-row scene would spend about 40%.
Applications with such a rate should not rely on the default; see section 5.

### 3.3 Burst coalescing

`application_wake_settle` driven directly, one Runtime, invalidation reset
before the burst:

| Burst | `.Explicit` callbacks / invalidations | `.Invalidate_Root` callbacks / invalidations | Added cost |
| ---: | --- | --- | --- |
| 1 | 1 / 0 | 1 / 1 | ~0.1 µs |
| 8 | 8 / 0 | 8 / 1 | ~25 ns per wake |
| 64 | 64 / 0 | 64 / 1 | ~3 ns per wake |
| 1000 | 1000 / 0 | 1000 / 1 | <1 ns per wake |

A burst delivered in one turn invalidates once. The cost of the burst is the
one description that follows, not N descriptions; the N callbacks still run
(the table counts them). The runtime wake tests assert the same on a real
hosted runtime: requests made while one wake is queued merge into one callback
(hosted waker coalescing, not the policy), and two wakes delivered back to back
produce two callbacks and one description.

### 3.4 Idle and presentation-only deadlines

`test_hosted_presentation_only_deadlines_and_scheduled_wakes_describe_nothing`
drives a focused text field through caret blink deadlines and an
`on_scheduled_wake`: every step reports `description_built == false` while the
caret deadline drove presentation, and a settled window stays idle. No
app-description is added for presentation-only deadlines.

Noise: the benchmark is a single-threaded Windows process; rows differ by
about 1–3 µs between runs, so differences below ~3% are not meaningful. All
numbers were collected on one machine and are not a substitute for the
macOS/Linux numbers listed in section 6.

## 4. Acceptance coverage

| Acceptance item | Evidence |
| --- | --- |
| Ordinary async-result fixture updates text with no manual invalidation, plus negative control | `testui/wake_policy_test.odin`: `..._default_updates_visible_text_...` and `..._explicit_policy_is_the_negative_control`; `runtime/wake_policy_test.odin`: hosted default vs Explicit |
| Wake received/adopted once; a burst delivered in one turn costs one description | runtime hosted burst test; native `pump_events` test (5 events, 5 callbacks, 1 invalidation); settle burst test; real browser (section 8.1: 5 requests, 1 host event, 1 callback, 1 description); real native windows (section 8.2: 5 requests, 5 callbacks, 1 description) |
| No-op wake, region opt-out, explicit invalidation | testui no-op test (1 vs 0 descriptions); runtime explicit-region test; testui manual-adoption test (0 policy invalidations) |
| Zero descriptions for presentation-only deadlines and idle | runtime presentation-deadline test |
| No wake storms, duplicate callbacks, cross-window leakage | hosted "no queued wake does no work"; native test shows a host-only wake neither calls `on_wake` nor invalidates; idle phases in both real-host runs build nothing. Cross-window: the policy adds none beyond F4's pre-existing shared-state propagation, which redescribes the other window for any wake or invalidation (section 8.2); so "no leakage" holds for the policy, not for the native shared-state model |
| Native / hosted / browser / TestUI parity | native `pump_events` test; hosted runtime tests (shared by SDL3 WebGPU, browser and plugin); TestUI tests; `ui` adapter tests assert the policy reaches `Application` and `Hosted_Runtime_Config`; browser/js_wasm32 package builds via `tools/check_web_ui_package.ps1` |
| Owner-thread and shutdown regressions, late worker wake | `test_hosted_wake_callback_runs_on_the_owner_thread_and_late_wakes_are_ignored` |
| End to end in a real native window | `examples/03_async_list --smoke` with its manual `ui.invalidate` removed (Windows, SDL_GPU/D3D12): 20 worker wakes, 20 `application_wake_events`, 20 pages adopted, 22 builds, `completed_builds 1`, idle after the last submission, exit 0 |
| M1 contract preserved | hard errors, `Correct_After_Interaction`, identity untouched; the full suite is the check |
| Docs, changelog, fixtures | `docs/guide.md`, `docs/reference.md`, `docs/hosted-runtime.md`, `testui/README.md`, `CHANGELOG.md`; `examples/03_async_list` now relies on the default |

## 5. Using it

An ordinary worker callback needs no invalidate:

```odin
receive_completion :: proc(app: ^App, _: ui.Application_Context) {
	sync.mutex_lock(&app.progress_mutex)
	app.loaded_count = app.worker_loaded
	sync.mutex_unlock(&app.progress_mutex)
}
```

Opt out when the wake rate is high or most wakes adopt nothing:

```odin
ui.run(&app, render, on_wake=receive_samples, wake_update_policy=.Explicit)

receive_samples :: proc(app: ^App, ctx: ui.Application_Context) {
	if drain(app) { ui.invalidate(ctx, "samples arrived") }
}
```

`.Explicit` is also the right choice for a consumer that is region-sparse and
high-frequency: it can call `invalidate_region` for the changed region and
skip the unchanged ones.

## 6. Not validated

- Run here: the full `tools/test.ps1` suite (passes), the `03_async_list`
  smoke in a real Windows SDL_GPU window (passes), and
  `tools/check_web_ui_package.ps1` (the `js_wasm32` build passes).
- Run in the follow-up acceptance pass (section 8): the browser host in the
  Claude desktop app's built-in browser pane (Chromium 156, WebGPU) and a
  primary plus secondary native window on Windows (SDL_GPU/D3D12).
- Not run: the plugin host in a DAW, Firefox and Safari, and macOS/Linux. The
  plugin host shares the hosted-runtime code covered by the runtime tests.
- The benchmark is headless, so it measures description work and not
  presentation or GPU submission.

## 7. Notes for #305 (ui.run lifetime and waker cancellation)

- Nothing here changes lifetime or cancellation semantics. A late worker wake
  after the hosted runtime is destroyed remains inert (tested), and the native
  waker is still retired only by the host after `on_stop`.
- F2: native wakes are not coalesced at the waker, so a producer that never
  stops waking can queue unbounded SDL events. The policy bounds the *work*
  per burst but not the queue; a bounded or coalescing native waker is a
  natural part of #305.
- F6: the hosted loop opens no `.Async_Wake` cause around `on_wake`; native and
  TestUI do. A shared cause in the hosted delivery would make the traces
  match.

## 8. Follow-up acceptance: real browser and real secondary window

Both runs use the shipped `ui.run` / `host.Run` paths. The fixtures adopt a
published value in `on_wake` and never invalidate, so a description can follow
only from `wake_update_policy`. Three counts are kept separately; the browser
run adds a fourth.

- **requests**: `ui.wake` / `host.application_wake` calls made by the producer.
- **callbacks**: `on_wake` invocations.
- **descriptions**: Runtime descriptions built (`render` calls in the browser,
  `begin_frame` builds in the native windows).
- **host events** (browser only): wake events the hosted waker posted to the
  scheduler, identified by `browser_application_post_wake` in the call stack of
  `AlicornDemandScheduler.wake`. Other scheduler wakes (frame completion, input)
  are counted separately and are not wake delivery.

### 8.1 Browser

Fixture: [`tests/fixtures/web_wake_policy`](../../tests/fixtures/web_wake_policy/main.odin)
(`build.ps1 -Variant default|explicit`), served by
`python -m http.server --directory out/web_wake_policy` and loaded in the Claude
desktop app's built-in browser pane (Chromium 156 with WebGPU, Windows). The
page calls the fixture's exported `wake_publish(value, count)` from a timer, as
a promise or worker completion would. Deltas per step, after a 500 ms settle:

| Step | requests | host events | callbacks | descriptions | visible text |
| --- | ---: | ---: | ---: | ---: | --- |
| `.Invalidate_Root`: startup, no wake | 0 | 0 | 0 | 0 | `result=[0]` |
| async result via timer, 1 request | 1 | 1 | 1 | 1 | `result=[7]` |
| burst, 5 requests in one turn | 5 | 1 | 1 | 1 | `result=[8]` |
| two results in separate turns | 2 | 2 | 2 | 2 | `result=[10]` |
| idle 1.5 s | 0 | 0 | 0 | 0 | `result=[10]` |
| `.Explicit` (negative control): 1 request | 1 | 1 | 1 | **0** | `result=[0]` |
| `.Explicit`: burst of 5 | 5 | 1 | 1 | **0** | `result=[0]` |
| `.Explicit`: two results in separate turns | 2 | 2 | 2 | **0** | `result=[0]` |

The adopted value reaches the visible canvas (a screenshot after
`wake_publish(42, 3)` shows `result=[42]`; the semantic text agrees) with one
callback and no manual invalidate, and the `.Explicit` control leaves
`result=[0]` while its callbacks run, which is the former stale output. The
browser waker merges the five requests of a burst into one host event
(`wake_queued`), so the callback count is 1 here; that is waker coalescing, not
the policy. Each result delivered in its own turn gets its own description.
Chromium-family evidence for one engine only.

### 8.2 Secondary native window

Fixture: [`tests/fixtures/secondary_wake_policy`](../../tests/fixtures/secondary_wake_policy/main.odin),
run with `tools/secondary_wake_policy.ps1 [-Explicit | -Manual]` (Windows,
SDL_GPU/D3D12). A producer thread requests wakes for one window at a time
through that window's own waker. Per phase, the deltas for the target window
and for the other window (descriptions only, since only the target was woken):

| Phase (policy) | target requests | target callbacks | target descriptions | other-window descriptions |
| --- | ---: | ---: | ---: | ---: |
| `.Invalidate_Root`: primary, 1 request | 1 | 1 | 1 | 1 (tool) |
| tool, 1 request | 1 | 1 | 1 | 1 (primary) |
| primary, burst of 5 | 5 | 5 | 1 | 1 (tool) |
| tool, burst of 5 | 5 | 5 | 1 | 1 (primary) |
| idle 1.5 s | 0 | 0 | 0 | 0 |
| `.Explicit`: primary, 1 request | 1 | 1 | 0 | 0 |
| `.Explicit`: tool, 1 request | 1 | 1 | **0** | **1 (primary)** |
| `.Explicit`: primary, burst of 5 | 5 | 5 | 0 | 0 |
| `.Explicit`: tool, burst of 5 | 5 | 5 | **0** | **1 (primary)** |
| `.Explicit` + manual `invalidate_root`: every phase | same as `.Invalidate_Root` row for the phase | | | |

Two runs of the default variant gave identical counts.

What it shows:

- N requests are N delivered events and N callbacks (5 requests, 5 callbacks),
  and the description count is 1 for the burst: the policy coalesces description
  work, not delivery (F2).
- `.Invalidate_Root` and `.Explicit` with a manual `invalidate_root` produce the
  same counts in every phase, so the policy adds nothing a hand-written
  invalidation did not already do.
- A wake in one window is **not** description-free for the other window, with or
  without the policy: the `.Explicit` tool-wake rows rebuild the primary even
  though nothing invalidated, because any queued child event invalidates the
  primary (`application_loop.odin:733`), and a primary invalidation, policy-made
  or manual, invalidates the child (`application_loop.odin:594`). That is F4,
  pre-existing and left unchanged; the policy neither adds nor removes
  cross-window descriptions beyond it. An application that wants a
  description-free wake in one window cannot get it from the native shared-state
  model today.

## 9. Follow-up: host wake delivery and parity (draft issue, not filed)

> **Resolved in [#309](https://github.com/Carnival-Science/Alicorn/issues/309).**
> Items (a) to (d) below are fixed; see
> [the #309 record](issue-309-host-wake-delivery.md). Sections 1 to 8 describe
> delivery as it was measured for #304, before that change.

These are pre-existing host findings made visible by the #304 trace and the
section 8 runs. None was introduced by the policy and none is fixed here; the
scheduler is not redesigned. They are proposed as one bounded follow-up.

**Title:** Host wake delivery and parity: bound native wake events, deliver
semantic requests on native, and align hosted wake attribution

| Item | Priority | Evidence | Proposed bound |
| --- | --- | --- | --- |
| (a) Unbounded native SDL wake-event accumulation | P1 | `native_application_wake` pushes one SDL event per call and never coalesces; 5 requests were 5 events and 5 callbacks (section 8.2). A producer that wakes faster than the loop drains grows the SDL queue without bound; the policy limits description work per turn but not the queue or the callback count | Coalesce at the native waker the way the hosted waker does (`wake_queued` equivalent), keeping one event queued per window; test that N requests while one is queued produce one callback |
| (b) Native SDL_GPU semantic requests are not delivered to `on_wake` | P1 | The AccessKit action drain queues requests, but no `on_wake` delivery follows as in the hosted hosts (`hosted_runtime_deliver_semantic_requests`); guide and reference now state it is hosted-only | Deliver pending semantic requests to `on_wake` at the native safe point with the same settle, or document and diagnose the missing delivery; test with an application-owned accessibility action |
| (c) Potential duplicate hosted wake callbacks | P1 | By code reading: one SDL3 loop iteration can call `hosted_runtime_deliver_wake` (`host/sdl3/application.odin:956`) and `hosted_runtime_deliver_semantic_requests` (`:364`, also from `hosted_runtime_accessibility_action`), and the semantic delivery repeats at each trigger while requests stay unpopped. Not reproduced by a failing test. With the policy each extra call settles against an already invalidated root, so it costs no extra description | Define one delivery per turn (a worker wake and pending semantic requests share one `on_wake` call), and add a counting test across the SDL3, browser and plugin paths |
| (d) Missing hosted `.Async_Wake` cause attribution | P2 | Native and TestUI bracket `on_wake` in an `.Async_Wake` cause; the hosted runtime does not, so its policy invalidation is attributed to a generic `.Application` cause | Open the same cause around `hosted_call_on_wake`; extend the existing hosted attribution test |

Related, observed in section 8.2 and not part of the four items above: any
queued child-window event invalidates the primary window and any primary
invalidation invalidates the child (F4). Whether that shared-state invalidation
should be opt-in per window is a design question for the owners of the
secondary-window model, so it is recorded here rather than proposed as work.
