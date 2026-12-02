# Issue #279 — Built-in slider accessibility

**Research date:** 2026-12-01
**Baseline inspected:** `e22898ff`
**Scope:** focused design report only. This report did not edit runtime, UI, or test files.

## Finding

[Issue #279](https://github.com/Carnival-Science/Alicorn/issues/279) is a real routing gap. Built-in `slider_f32` descriptions advertise `Set_Value`, `Increment`, and `Decrement`; the native AccessKit projection publishes those actions and numeric range data. But `semantic_action_request` deliberately sends built-in slider value actions to the application semantic queue. An ordinary `ui.run` application has no queue consumer unless it supplies `on_wake`, so the advertised operation is not applied and requests can accumulate.

**Recommendation: let `ui.run` consume value actions for realized built-in sliders in the shared Runtime semantic-action dispatcher.** Enable that policy in the `ui.run` adapter before it accepts accessibility actions, then apply through the existing staged slider input path before the application event queue. Keep raw Runtime users on the existing queue contract; keep custom and application-owned semantic requests on their current routes. This makes the built-in control work without an app callback, avoids duplicate application, and gives native and browser `ui.run` the same policy.

## Existing contract and routing

| Area | Current behavior | Source |
|---|---|---|
| Built-in Slider semantics | `semantic_description_defaults` publishes numeric value, minimum, maximum, and configured step. Enabled sliders advertise all three value actions. | [`runtime/semantics.odin`](../../runtime/semantics.odin#L1193-L1205) |
| Generic action routing | Requests are checked against the current semantic entity and advertised action. Realized nodes are checked for active presentation, disabled state, and modal eligibility. Non-built-in scoped controls get their opted-in queue; other requests fall through to `Semantic_Request_Event`. The built-in `.Slider` case currently intentionally falls through. | [`runtime/semantics.odin`](../../runtime/semantics.odin#L707-L725), [`runtime/semantics.odin`](../../runtime/semantics.odin#L1639-L1725) |
| Slider staging | `slider_stage_value` starts from the pending value when present, normalizes against the current bounds and step, and invalidates only when the presented value changes. Positive steps snap from the minimum and preserve reachable endpoints. | [`runtime/input.odin`](../../runtime/input.odin#L466-L475), [`runtime/layout_widgets.odin`](../../runtime/layout_widgets.odin#L615-L627) |
| Keyboard adjustment | A positive configured step is used; a continuous (`step=0`) slider uses one percent of its range. The adjustment is staged through `slider_stage_value`. | [`runtime/input.odin`](../../runtime/input.odin#L488-L502) |
| App-visible change | On the next description, the built-in slider consumes its pending value and reports it in `Control_Change_F32`; `ui.slider_f32` adopts that result into its caller-owned `^f32`. | [`runtime/layout_widgets.odin`](../../runtime/layout_widgets.odin#L658-L705), [`ui/ui.odin`](../../ui/ui.odin#L690-L721) |
| Hosted queue delivery | `hosted_runtime_accessibility_action` calls the app wake callback only when a request was appended to the application queue. `hosted_runtime_deliver_semantic_requests` likewise only calls it when queued requests exist. | [`runtime/hosted.odin`](../../runtime/hosted.odin#L1590-L1623) |

The `ui.run` native entry point only installs its app `on_wake` callback when one was supplied; it cannot be the required default queue consumer. The native SDL Accessibility callback copies action data into a host queue, then the UI thread drains that queue and calls `semantic_action_request`. See [`ui/run_native.odin`](../../ui/run_native.odin#L419-L437), [`ui/run_native.odin`](../../ui/run_native.odin#L578-L618), and [`host/sdl3/accessibility/accesskit.odin`](../../host/sdl3/accessibility/accesskit.odin#L251-L281), [`host/sdl3/accessibility/accesskit.odin`](../../host/sdl3/accessibility/accesskit.odin#L298-L390), [`host/sdl3/accessibility/accesskit.odin`](../../host/sdl3/accessibility/accesskit.odin#L409-L439).

Browser `ui.run` uses the same hosted Runtime action entry point. Its accessibility proxy creates native DOM range inputs, copies min/max/step, and sends changed slider values back as numeric `Set_Value` requests. `ui/webgpu.run` uses the shared `run_hosted_config` adapter with application-owned roots, so it should also be checked for consistent behavior. Sources: [`ui/run_webgpu_browser.odin`](../../ui/run_webgpu_browser.odin#L19-L24), [`ui/run_webgpu_browser.odin`](../../ui/run_webgpu_browser.odin#L81-L143), [`ui/run_common.odin`](../../ui/run_common.odin#L120-L153), [`ui/webgpu/run.odin`](../../ui/webgpu/run.odin#L67-L112), [`host/web/accessibility_dom.js`](../../host/web/accessibility_dom.js#L16-L24), [`host/web/accessibility_dom.js`](../../host/web/accessibility_dom.js#L53-L83), [`host/web/accessibility_dom.odin`](../../host/web/accessibility_dom.odin#L315-L389).

## Recommended routing design

Have the `ui.run` adapters enable a per-Runtime built-in-slider policy, then handle the three value actions in `semantic_action_request` only when that policy is active and the request resolves to the *current realized built-in slider*: semantic role is `.Slider`, visual kind is `.Slider`, the semantic entity still points to that visual node, and its ID is exactly `semantic_visual_id(visual.id)`. Reuse the existing advertised-action and realized-owner eligibility checks before mutating anything. The exact-ID condition matters: `semantic_describe_as` lets an application assign a custom `Semantic_ID` to the built-in Slider, and that semantic identity must retain application-owned request routing even though the backing visual is a Slider. Do not classify by role or visual kind alone; application-defined or logical-only Slider semantics remain application-owned. The policy should cover native `ui.run`, browser `ui.run`, and `ui/webgpu.run` through their shared adapter; low-level Runtime and Hosted_Runtime consumers keep the documented queue route unless they explicitly opt into the same policy.

1. **Increment / Decrement:** use `control_pending_value` when a prior slider action is pending, otherwise `control_value`. Apply one configured step; for `step=0`, use `(maximum-minimum)/100`, matching the existing keyboard behavior. Stage the result through `slider_stage_value` so clamping, quantization, invalidation, and the ordinary next-description result remain shared.
2. **Numeric Set_Value:** require `has_numeric_value` and a finite numeric payload. Clamp the `f64` to the current finite slider range before converting to `f32`, then stage through `slider_stage_value`; this avoids overflow on a large but finite `f64` and preserves Alicorn's established clamp/snap behavior. Reject missing, textual, NaN, or infinite values.
3. **Bounds:** an enabled and currently advertised action at a bound is handled successfully as a no-op. Do not enqueue an app event or schedule repeated work when normalization leaves the value unchanged. Repeated actions before the next description must build from the already pending value.
4. **Disabled or stale targets:** reject when the current semantic entity is gone, no longer advertises the requested action, is disabled/inactive, fails modal eligibility, or no longer matches its visual node. This keeps an old adapter node from mutating a removed or disabled slider. The native adapter already resolves the current exported node mapping under its lock; the Runtime must make the final eligibility decision after its queued host event reaches the UI thread.
5. **Other routes:** do not enqueue an application `Semantic_Request_Event` for a built-in slider value action once it has been staged. Preserve the interaction-scope route for custom visual controls and the application queue for logical-only semantics and other app-owned actions. An `on_wake` handler that drains that queue then cannot apply the same built-in slider action a second time; it sees only requests still owned by the application.

Under `ui.run`, built-in slider value actions become ordinary staged control interactions, not application-domain queue events. Raw Runtime users retain the current queue behavior. This does not transfer ownership of the model value to the Runtime: `ui.run` applications adopt the change through `Control_Change_F32` / `ui.slider_f32`, just as they do for keyboard and pointer adjustment. Keep `semantic_request_pop` for custom controls, logical collection actions, and other application operations.

## AccessKit and browser details

AccessKit defines `Increment` and `Decrement` as changing a numeric value by one step; `SetValue` requires `ActionData::NumericValue` or a string `Value`. A range node exposes its current value, minimum, maximum, and the amount changed by one step. The native callback currently maps these action kinds and copies the numeric payload before its asynchronous host queue, matching the proposed UI-thread routing point. Primary API references: [AccessKit `Action`](https://docs.rs/accesskit/latest/accesskit/enum.Action.html), [AccessKit `ActionData`](https://docs.rs/accesskit/latest/accesskit/enum.ActionData.html), [AccessKit range properties (`numeric_value_step`)](https://docs.rs/accesskit/latest/accesskit/struct.Node.html#method.numeric_value_step), and [AccessKit `ActionHandler`](https://docs.rs/accesskit/latest/accesskit/trait.ActionHandler.html).

The browser proxy is already a real `<input type="range">`; user changes, including keyboard changes, produce `input` events under the HTML Standard, and Alicorn maps those to numeric `Set_Value`. The proxy currently computes `step` as `String(node.numericStep || 1)`, however. A continuous Alicorn slider therefore becomes `step=1` in the browser, although Alicorn's keyboard and increment/decrement step is one percent of its range. Publish/use the same effective step for a zero-step slider in the semantic range and DOM proxy; preserve continuous `Set_Value` acceptance in the Runtime itself. Verify this behavior in the browser rather than assuming native DOM action parity. Primary source: [WHATWG HTML Standard, range state and common input-event behavior](https://html.spec.whatwg.org/multipage/input.html#range-state-(type=range)).

## Acceptance plan

| Case | Expected result |
|---|---|
| Plain native `ui.run` slider, Increment / Decrement | Value changes one effective step; next description updates app state and semantic numeric value. |
| Plain browser `ui.run` slider, keyboard/AT adjustment and numeric Set_Value | DOM proxy submits numeric Set_Value; Runtime stages it; range metadata and proxy step match native policy. |
| App `on_wake` drains semantic requests | Built-in slider action is absent from the queue, so it cannot be applied twice. An unrelated app-owned request in the same queue still arrives and drains normally. |
| Custom scoped slider-like control | Its accepted value action still arrives through `interaction_semantic_action_next`; rejected/missing payload behavior remains unchanged. |
| Logical/application Slider semantics | Actions continue through `semantic_request_pop`; no built-in slider staging occurs. |
| Built-in Slider with an application-assigned `Semantic_ID` via `semantic_describe_as` | Requests retain the application queue route; visual kind alone must not cause built-in consumption. |
| Positive step, zero step, nonzero minimum, negative range, non-integral range | Increment/decrement and `Set_Value` use the advertised effective step, minimum-relative snapping, and reachable endpoints. |
| Out-of-range finite Set_Value | Clamp to the current range, then apply the built-in slider normalization. |
| Missing, text-only, NaN, infinite, or non-finite-after-conversion payload | Reject without staging or queueing. |
| Bound action, repeated actions before description | Accepted bound action is a no-op; subsequent requests use the pending value and do not overrun range. |
| Disabled, removed, no-longer-advertised, modal-ineligible, or stale semantic target | Reject without mutation or queue growth. |
| Settled idle | No queued duplicate event and no recurring work after the staged value is described. |

The action-mapping and Runtime-dispatch tests should be deterministic. Native Windows/macOS AccessKit smoke checks should verify actual Increment, Decrement, and numeric SetValue requests. Browser acceptance should exercise the real DOM range input and include `step=0`; a type-check alone does not establish browser accessibility behavior.

## Questions to record

1. **Routing scope:** should `ui/webgpu.run` use the `ui.run` default? This report recommends yes: it shares the UI hosted adapter and built-in controlled slider. Keep direct Runtime / low-level Hosted_Runtime callers on the explicit queue contract to avoid changing their ownership policy.
2. **Out-of-range numeric Set_Value:** reject or clamp? This report recommends clamp-then-normalize because built-in slider pointer and keyboard inputs already use `slider_normalize`.
3. **Continuous slider step metadata:** should `step=0` remain advertised as zero, or publish the effective `(maximum-minimum)/100` increment used by Alicorn keyboard adjustment? This report recommends the effective step so AccessKit and the browser proxy can describe the operation they actually perform.
4. **Current stable identity vs. stale range data:** host adapters currently queue a stable semantic ID and action payload, not the semantic tree revision. A request arriving after the same stable slider identity has changed range will be checked and applied against the current node/range. Confirm that this “current identity wins” contract is intended; rejecting same-ID requests based on source-tree revision would require carrying a revision through the host queue.

## Sources inspected

- Alicorn issue [#279](https://github.com/Carnival-Science/Alicorn/issues/279).
- Runtime semantic defaults, action dispatch, eligibility, slider staging/normalization, and controlled UI wrapper: files linked above.
- Native AccessKit request-to-semantic mapping and UI-thread queue drain: files linked above.
- Shared native/browser `ui.run` adapters and browser DOM range projection: files linked above.
- Official AccessKit API docs and WHATWG HTML Standard linked above (accessed 2026-12-01).

## Implementation outcome

The shared `ui.run` description adapter enables built-in Slider value-action
staging. The dispatcher consumes only a realized Slider with the default
`semantic_visual_id`; assigning a custom semantic identity keeps that control
application-owned. Changes use `slider_stage_value` and are adopted through the
next `Control_Change_F32` result. Raw Runtime callers retain the semantic
request queue contract. Continuous sliders publish the same effective
range/100 increment used by keyboard and accessibility Increment/Decrement, and
the browser range proxy derives that fallback for zero-step metadata.

Regression coverage includes the shared hosted path with app-owned roots,
application queue draining/no duplicate action, multiple actions before a
description, numeric Set_Value quantization and clamping, a bound no-op with
settled idle, raw Runtime queue behavior, custom semantic identity routing,
continuous slider metadata, and browser proxy step mapping. The focused tests
passed on 2026-12-01. Full package runs passed: 626 Runtime tests, 66 UI tests,
and 15 browser-host tests. Both JavaScript/WASM Odin package checks passed, and
the browser accessibility DOM suite passed. The repository's `./tools/test.sh`
preflight could not bootstrap the pinned AccessKit binding because this
worktree's `.deps/odin-accesskit` is a non-Git dependency symlink; the script
stopped before running its own suite.

All seven hosted workflows for code commit
[`2c3f9501`](https://github.com/Carnival-Science/Alicorn/commit/2c3f9501a58c4264c31592e58c977f020f343f18)
passed: [Windows foundation](https://github.com/Carnival-Science/Alicorn/actions/runs/46813523116),
[macOS foundation](https://github.com/Carnival-Science/Alicorn/actions/runs/46813523194),
[native packaging](https://github.com/Carnival-Science/Alicorn/actions/runs/46813523139),
[WebGPU Linux](https://github.com/Carnival-Science/Alicorn/actions/runs/46813523130),
[WebGPU Metal](https://github.com/Carnival-Science/Alicorn/actions/runs/46813523128),
[WebGPU browser](https://github.com/Carnival-Science/Alicorn/actions/runs/46813523168),
and [icon reproducibility](https://github.com/Carnival-Science/Alicorn/actions/runs/46813523099).
These workflows validate builds and host-level smoke paths, but do not send
Increment, Decrement, or Set_Value from a live Windows/macOS screen reader; that
physical assistive-technology interaction was not run.

## Review follow-up

The public guide and reference now state explicitly that automatic value-action
handling requires the built-in slider's default semantic identity. When an
application assigns a custom `Semantic_ID`, its slider actions remain
application-owned and are delivered through `on_wake`.

A mixed-action regression describes one built-in slider and a logical
application-owned menu action in the same Runtime. It stages the slider action,
then delivers the app-owned request through `on_wake`, and verifies the callback
does not receive a duplicate slider action. The full 66-test UI package passed
after this change.

Two acceptance checks remain outstanding: browser-native `<input type="range">`
normalization for between-step continuous values and non-divisible stepped
ranges, and physical Increment/Decrement/Set_Value interaction from Windows and
macOS screen readers. This environment's browser surface rejected the local
test page URL before navigation; no alternate route was attempted. The prior
browser-host DOM test uses a fake document and does not establish real browser
range normalization. Windows screen-reader validation is also unavailable from
this macOS environment. Keep #279 open for these checks.
