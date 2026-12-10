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
- **F2. Wakes are coalesced by flag, not by the waker.** `native_application_wake`
  pushes one SDL event per call. A burst of N events calls `on_wake` N times.
  The hosted waker does coalesce (`wake_queued`). The policy coalesces *the
  invalidation*: once the root is invalidated, later wakes in the same bounded
  turn add nothing, and the next description serves all of them.
- **F3. One SDL3 WebGPU wake event can call `on_wake` twice** (worker wake and
  semantic delivery). Both calls settle; the second is a no-op against the
  already invalidated root.
- **F4. Pre-existing cross-window propagation.** `application_loop.odin:594`
  invalidates the secondary window's Runtime whenever the primary's
  `rt.invalidated` is set ("primary window changed shared application state").
  A policy-driven primary invalidation therefore also describes the child once,
  exactly as a manual `invalidate_root` in `on_wake` did before. No new
  propagation was added, and a wake delivered to the child (its own event type)
  is settled against the child's Runtime only.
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

A burst invalidates once. The cost of the burst is the one description that
follows, not N descriptions. The runtime wake tests assert the same on a real
hosted runtime: N queued wakes produce one callback (waker coalescing), two
back-to-back wakes produce two callbacks and one description.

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
| Wake received/adopted once, bursts coalesce | runtime hosted burst test; native `pump_events` test (5 events, 5 callbacks, 1 invalidation); settle burst test |
| No-op wake, region opt-out, explicit invalidation | testui no-op test (1 vs 0 descriptions); runtime explicit-region test; testui manual-adoption test (0 policy invalidations) |
| Zero descriptions for presentation-only deadlines and idle | runtime presentation-deadline test |
| No wake storms, duplicate callbacks, cross-window leakage | hosted "no queued wake does no work"; native test shows a host-only wake neither calls `on_wake` nor invalidates; secondary windows settle on their own Runtime (F4 is pre-existing propagation) |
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
- Not run: a secondary window under a wake, the browser host in a browser, the
  plugin host in a DAW, and macOS/Linux. The browser and plugin hosts share the
  hosted-runtime code covered by the runtime tests; the secondary-window path
  shares `pump_events`, covered by the native test with real SDL events.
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
