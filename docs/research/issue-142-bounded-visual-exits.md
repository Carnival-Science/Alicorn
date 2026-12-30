# Issue #142: Bounded visual exits and generation-safe presentation ghosts

**Research date:** 2026-12-02

**Source revision:** [`718de61b`](https://github.com/Carnival-Science/Alicorn/commit/718de61b06057dbdb48aed1adbba40ad2000b557) (`master`)
**Decision:** GO, 2026-12-29. The first decision, on 2026-12-02, was NO-GO until a real consumer needed exits. The research below is kept as written then.

## Update: implemented for Punks

Punks, a sample browser, opens its similar sounds by sliding its folders away and bringing a map and a comparison in. It did this with its own animation state: it described both ends of the change, laid out the panes for every frame and kept controls alive that no longer applied. With `ui.motion_presence` and [layout continuity](issue-143-layout-continuity.md) that state is gone.

**What made it small.** The blocker was that paint commands borrow text, geometry and appearance from the node being destroyed. Every option in the table below copies or leases them. There is another: retirement is about to free exactly those resources, so the exit takes ownership of them. They move to a new owner from an identity range that nodes do not use, with a new generation, and the commands are rewritten to it. Nothing is cloned, nothing refers to the retired node, and its identity can be described again in the same update. Everything stays on the CPU, so submissions in flight and device loss need no special care.

**How it runs** (`runtime/motion_presence.odin`):

- Before reconciliation changes anything, each declared node that is about to be retired gives up its contiguous range of the display list, as last presented. Retirement then runs as always.
- Composition draws an exit after the sibling it used to follow, inside its parent's clip and moving with its parent. It belongs to its parent's output.
- Opacity and translation use the motion kernel, clock and scheduling that live nodes use. When no exit is left there is no activity and nothing is retained.
- If the node returns first, the exit ends and the entrance starts from its opacity, position and velocity. This differs from item 4 of the contract below: the live node is new, but what is seen does not jump.
- It fails closed. Limits, Reduced Motion, a missing clock, a new viewport, a retiring parent, a drag, and content that depends on more than its own subtree (backdrops, lighting, material groups, layered effects) drop the exit whole and count it.

**Evidence.** `runtime/motion_presence_test.odin` covers immediate loss of input, focus and accessibility; text and geometry that outlive their node; reversal in both directions; Reduced Motion, also midway; paint order; virtual lists; limits; agreement between incremental and full composition; and 400 updates of churn that end with nothing retained, under the leak-checking test runner. Punks' tests check that no description runs during the transition and that its playback deck does not move.

**Lifecycle acceptance (2026-12-30).** The gates of the issue that were left:

| Gate | Evidence |
| --- | --- |
| A window closes while something is leaving it | Its exits end with it, whether the output or its root goes first. The other window keeps what it shows. 50 rounds end with nothing retained and no frame requested |
| A window with its own Runtime closes | The Runtime is destroyed with an exit under way, under the leak-checking runner |
| A device is lost while something is leaving | The exit draws the same WebGPU pixels on a new device, then ends (`testui/capture/webgpu`, D3D12) |
| No work after the last exit | No motion owner, resource or pending presentation |

An exit that moves an element from one parent to another is outside this issue. It has [its own](https://github.com/Carnival-Science/Alicorn/issues/338).

**Known limits.** An exit keeps its old colors if the theme changes under it. Content that replaces other content in the same place crossfades, and two texts on top of each other are hard to read for that moment; use `ui.motion_cut` there. An element cannot travel from one parent to another.

## Summary

An exit ghost is not a retained widget. It is an inert, short-lived presentation artifact created as a live subtree retires. Focus, input, actions, application callbacks, and accessibility ownership must disappear immediately; only a bounded visual result may remain.

Alicorn already has reusable scalar motion math and deadline-driven host scheduling. The missing capability is safe ownership of a detached render result. Retiring a node currently destroys the node, its paint cache, text run, and associated data. A shallow copy of its paint commands would retain borrowed text spans and handles that resolve through the deleted node. Images can also be released independently. Adding an arbitrary grace period before node destruction would violate the issue's semantic contract.

The issue's correctness and resource bounds are achievable, but they require a deliberate detached-presentation ownership boundary across the Runtime and presenters. No current consumer establishes that this complexity is worthwhile. Scratchpad's documented Quick Open close path deliberately cancels the live presentation immediately and has no tombstone. The parent motion issue also made exit ghosts conditional and required evidence of reduced application code before shipping.

## Current architecture

### Retirement is immediate

`retire_subtree` retires motion/style/effect ownership, updates focus and capture, retires semantics, removes the node and paint cache, destroys its text run, and frees owned node data. That is the right behavior for live UI lifetime and must remain immediate. [Source: `runtime/reconcile.odin`](https://github.com/Carnival-Science/Alicorn/blob/718de61b06057dbdb48aed1adbba40ad2000b557/runtime/reconcile.odin#L1102-L1174)

Semantic retirement disconnects visual nodes and clears their bounds. It intentionally preserves a few logical semantic entities in cases such as selection or virtualized state, but an exit ghost must not publish a semantic node or keep visual focus alive. [Source: `runtime/semantics.odin`](https://github.com/Carnival-Science/Alicorn/blob/718de61b06057dbdb48aed1adbba40ad2000b557/runtime/semantics.odin#L1504-L1565)

### A paint-command copy is not an owned snapshot

Paint commands contain mixed payloads. Text commands carry a generation-checked text-run handle and borrowed spans; text and geometry resolvers require a live owner; surface and effect appearance may be resolved from owner state; image handles refer to separately managed resources. The generation checks reject stale references, but do not keep their resources alive. [Source: `runtime/paint_types.odin`](https://github.com/Carnival-Science/Alicorn/blob/718de61b06057dbdb48aed1adbba40ad2000b557/runtime/paint_types.odin#L51-L85) · [text and geometry payloads](https://github.com/Carnival-Science/Alicorn/blob/718de61b06057dbdb48aed1adbba40ad2000b557/runtime/paint_types.odin#L383-L396) · [resource resolution](https://github.com/Carnival-Science/Alicorn/blob/718de61b06057dbdb48aed1adbba40ad2000b557/runtime/paint_resources.odin#L15-L89) · [image release](https://github.com/Carnival-Science/Alicorn/blob/718de61b06057dbdb48aed1adbba40ad2000b557/runtime/image_assets.odin#L143-L159)

The display list is composed by traversing active nodes, and rebuilding it clears the previous target before walking the current top-level tree. There is no detached ghost composition path. [Source: `runtime/paint.odin`](https://github.com/Carnival-Science/Alicorn/blob/718de61b06057dbdb48aed1adbba40ad2000b557/runtime/paint.odin#L603-L683)

### Motion machinery can be reused, but its owner set cannot

The retained motion owner is keyed by `Node_ID`, and retirement removes the owner and its optional style-transition state. Motion activity and deadlines enumerate live motion owners. The pure scalar response math and reduced-motion handling are reusable for a ghost's opacity, but a detached artifact would need to participate in activity/deadline calculation without being kept as a live node. [Source: `runtime/motion_retained.odin`](https://github.com/Carnival-Science/Alicorn/blob/718de61b06057dbdb48aed1adbba40ad2000b557/runtime/motion_retained.odin#L225-L255) · [owner retirement](https://github.com/Carnival-Science/Alicorn/blob/718de61b06057dbdb48aed1adbba40ad2000b557/runtime/motion_retained.odin#L1808-L1825) · [activity calculation](https://github.com/Carnival-Science/Alicorn/blob/718de61b06057dbdb48aed1adbba40ad2000b557/runtime/motion_retained.odin#L1677-L1710) · [scalar response math](https://github.com/Carnival-Science/Alicorn/blob/718de61b06057dbdb48aed1adbba40ad2000b557/runtime/motion_math.odin#L1-L80)

`Node_ID` is derived from parent/source/key identity, not from an incarnation nonce. Recreating a node with the same key can therefore reuse the same logical ID. An artifact must use its own runtime-scoped, generation-bearing handle and must never resolve retired resources through `Node_ID` alone. [Source: `runtime/identity.odin`](https://github.com/Carnival-Science/Alicorn/blob/718de61b06057dbdb48aed1adbba40ad2000b557/runtime/identity.odin#L19-L70)

### Presentation has output and in-flight GPU lifetimes

Display commands are routed per output/root. A ghost must be scoped to the output that presented it and discarded when that output/root closes; it must not leak into another window. [Source: `runtime/presentation_outputs.odin`](https://github.com/Carnival-Science/Alicorn/blob/718de61b06057dbdb48aed1adbba40ad2000b557/runtime/presentation_outputs.odin#L250-L330)

The SDL_GPU presenter synchronously consumes borrowed display commands during encoding, while submitted work may remain in flight until its fence retires. Any resource lease or copied snapshot must outlive those submissions. [Source: `native/sdl_gpu/presentation.odin`](https://github.com/Carnival-Science/Alicorn/blob/718de61b06057dbdb48aed1adbba40ad2000b557/native/sdl_gpu/presentation.odin#L223-L265) · [submission and fence handling](https://github.com/Carnival-Science/Alicorn/blob/718de61b06057dbdb48aed1adbba40ad2000b557/native/sdl_gpu/presentation.odin#L385-L453)

## Implementation options

| Approach | Benefits | Costs and risks | Assessment |
| --- | --- | --- | --- |
| Shallow-copy `Paint_Command` values | Low apparent implementation cost | Leaves borrowed spans and owner-backed handles; not safe after retirement | Reject |
| Deep-copy a resolved presentation snapshot | Renderer-independent and can preserve vector/text quality | Requires a complete clone/resolve contract for text runs, spans, clips, geometry, styles, ordering, and every supported payload; substantial accounting and validation | Correct general direction if a consumer justifies it |
| Lease all resources referenced by old commands | Avoids copying some large resources | Requires reference-counted lifetime across Runtime, host, and renderer; GPU fence and device-loss paths become part of the contract | Too broad for this conditional feature |
| Render to a temporary texture at retirement | Captures a visually complete result with a simple fade | Backend/output-specific; texture ownership, fence retirement, device recreation, scaling/DPI, and cross-backend parity remain; does not fit the Runtime's renderer-independent paint model cleanly | Do not use as the general Runtime design |

The existing `Motion_Intent` includes `Settle`, `Direct`, `Snap`, and `Reveal`, but not an exit/dismiss intent. Adding an enum value alone would not solve presentation ownership or scheduling. [Source: `runtime/motion_math.odin`](https://github.com/Carnival-Science/Alicorn/blob/718de61b06057dbdb48aed1adbba40ad2000b557/runtime/motion_math.odin#L1-L80)

## Consumer evidence

The Scratchpad Quick Open dogfood record demonstrates live-node Reveal on opening and intentionally discards pending intent on close; it explicitly has no tombstone or exit ghost. This is evidence that entry motion has a consumer, not that exit retention is needed. [Source: motion dogfood record](https://github.com/Carnival-Science/Alicorn/blob/718de61b06057dbdb48aed1adbba40ad2000b557/docs/validation/issue-91-motion-dogfood-2026-11-22.md#L56-L78)

The #146 motion acceptance record treats exit ghosts as optional and says Reveal shipped without tombstones. Its shutdown-during-motion tests cover live motion owners, not detached ghosts, so those tests are not evidence that ghost limits or lifetimes are safe. [Source: #146 acceptance matrix](https://github.com/Carnival-Science/Alicorn/blob/718de61b06057dbdb48aed1adbba40ad2000b557/docs/validation/issue-146-motion-acceptance-matrix-2026-11-21.md#L52-L78) · [prototype status](https://github.com/Carnival-Science/Alicorn/blob/718de61b06057dbdb48aed1adbba40ad2000b557/docs/validation/issue-146-motion-acceptance-matrix-2026-11-21.md#L201-L215)

The parent motion issue requires demonstrably lower application code and correct lifetime behavior before shipping this as a capability. [Issue #91](https://github.com/Carnival-Science/Alicorn/issues/91)

## Recommended contract if a concrete consumer appears

1. Retire the live subtree immediately. Remove focus, pointer capture, action routing, callbacks, hit geometry, and visual semantics before creating any exit artifact.
2. Capture only the last accepted presentation for the specific output being closed/updated. Define “presented” by the host's output acknowledgement; if no safe accepted snapshot is available, snap-discard the exit.
3. Freeze geometry, clip, z-order, and appearance in an owned immutable snapshot. Do not retain an application pointer, live `Node_ID`, or resolver callback into a retired node.
4. Give each artifact a separate `{runtime identity, generation/sequence}` handle. On same-key reappearance, cancel the old artifact and create a fresh live node; do not revive continuity implicitly.
5. Keep the first experiment opacity-only and time-bounded. Use existing scalar motion math and contribute its next deadline to the existing host scheduler; do not create a second animation engine.
6. Scope storage and presentation to one output. Discard artifacts on output/root close, Runtime shutdown, device loss/recreation, unsupported payload, allocation failure, or any configured resource cap. Reduced Motion should snap/discard immediately.
7. Make limits explicit and measurable: maximum artifact count, total owned CPU bytes, command/payload count, resource leases, and lifetime. Overflow fails closed by dropping the artifact and incrementing a diagnostic counter.

Whether theme/font changes invalidate an in-flight snapshot should be chosen with the first real use case. A frozen snapshot guarantees stable pixels but can briefly show the old appearance; resolving against new theme data requires additional owned style state. Avoid defining this policy abstractly before a consumer demonstrates which behavior is expected.

## Acceptance plan for a future prototype

The first prototype should target one real, short-lived overlay that contains the content whose dismissal is expected to benefit. A surface-only leaf experiment could test the ownership seam, but it would not establish the value of a user-facing text-bearing popup. Do not choose a consumer until its close behavior and visual requirement are confirmed.

Required regression coverage:

- The node, semantics, focus, hit target, actions, and app callbacks disappear in the same logical update that retires the subtree.
- The accepted output may show the artifact fading while pointer/accessibility queries prove it is inert.
- Repeated open/close/reopen, same-key recreation, parent reordering, and identity churn never alias generations or leak artifacts between outputs.
- Clips and z-order match the accepted snapshot; changed layout after close does not reflow around the artifact.
- Allocation failure, unsupported payloads, and tiny count/byte/resource caps drop the artifact without partial retained state.
- Reduced Motion, output close, secondary-window destruction, GPU loss/recreation, force quit, and Runtime shutdown release all owned data safely, including while GPU work is in flight.
- Time injection verifies monotonic expiry, interruption/reopen policy, no recurring work after settlement, and bounded stage/paint work.
- Stress tests verify no use-after-free/leaks and report cap-hit diagnostics.
- A consumer A/B shows less application code or a clearly improved interaction without changing its immediate logical state contract.

The existing motion test, hosted Runtime test, and secondary-window test modules are useful starting points, but none currently establishes detached-presentation safety. [Motion tests](https://github.com/Carnival-Science/Alicorn/blob/718de61b06057dbdb48aed1adbba40ad2000b557/runtime/motion_retained_test.odin#L861) · [hosted tests](https://github.com/Carnival-Science/Alicorn/blob/718de61b06057dbdb48aed1adbba40ad2000b557/runtime/hosted_test.odin#L746) · [secondary-window tests](https://github.com/Carnival-Science/Alicorn/blob/718de61b06057dbdb48aed1adbba40ad2000b557/native/sdl_gpu/secondary_window_host_test.odin#L236)

## Decision

**Do not implement a public or general-purpose ghost system now.** The scalar animation and scheduler primitives are reusable, but the required detached render-resource ownership is not present, and no current dogfood demonstrates enough application value to justify it. Keep #142 open as the issue's conditional experiment rather than treating it as a v0.3.0 requirement.

If a product requirement appears, start with one output and one real transient component, build an owned immutable presentation snapshot for a deliberately narrow set of payloads, and stop if useful text/image/effect content requires broad resource-lifetime redesign. Estimate the constrained prototype at several engineering days; production-quality cross-renderer resource ownership could grow into a multi-week effort. These are planning estimates, not measurements.

## Research limits

This assessment is source-level against `master` at `718de61b`. No runtime behavior was changed, and no tests or native/browser sessions were run. The local assessment worktree is six commits behind that revision; its existing layout documentation and screenshot changes were left untouched. The current #142 issue remains open.
