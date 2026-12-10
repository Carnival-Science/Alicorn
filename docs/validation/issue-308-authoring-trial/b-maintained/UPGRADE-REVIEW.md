# v0.3 GPU geometry caller upgrade review

## Documented route

The caller has a retained geometry surface with an app-supplied revision, and its worker can finish out of order. The v0.3 migration notes say that this is the **versioned** producer case: assign an increasing revision when scheduling work, then pass that revision with the completed result on the UI thread. Alicorn rejects revisions less than or equal to the revision it already retained. This prevents an older completion from replacing newer geometry.

Keep the declaration stable by key and use the current declaration signature. The public example in `examples/04_custom_surface/upgrade_test.odin` declares geometry as `alicorn.gpu_geometry_surface(&ctx, "geometry", alicorn.layout_style(...))`; the extra legacy `0` argument is gone. In this caller, preserve the chosen layout style:

```odin
id := alicorn.gpu_geometry_surface(
    ctx,
    "scope-timeline-geometry",
    style,
)
```

At scheduling time, assign a strictly increasing revision to each request, store it with that request, and return it with the worker's geometry result. After adopting the result on the runtime's owning/UI thread, use:

```odin
revision := alicorn.GPU_Surface_Update_Revision(result.revision)
alicorn.gpu_surface_update_geometry_versioned(
    rt,
    id,
    revision,
    result.segments[:],
    result.circles[:],
)
```

The geometry update is accepted only when its revision is newer than the retained revision. A rejected stale or duplicate result must not replace the current geometry. The docs' `upgrade_test.odin` checks acceptance of a newer revision, rejection of stale/equal work, and retained revision after rejection through the public surface query. The ordinary `gpu_surface_update_geometry(rt, id, segments[:], circles[:])` call is for producers that publish in order on the UI thread; it lets Alicorn advance the revision itself and is not the route for this out-of-order worker.

The old update `alicorn.gpu_surface_update_geometry(rt, id, app.timeline_revision, segments[:], circles[:])` therefore changes to `gpu_surface_update_geometry_versioned`, with `app.timeline_revision` (or the per-request revision carried by the result) wrapped as `GPU_Surface_Update_Revision`. The old declaration's four arguments become the current three argument form; the docs do not explain the meaning of the old `0` parameter, so retain the existing `style` value and remove that positional argument rather than assigning it a new meaning.

## Compatibility and compiler choice

An old consumer should **not** switch to the latest Odin SDK merely to migrate this call. `api-compatibility.md` says to resolve the consumer's Alicorn revision from its lock, submodule, vendored commit, or consumer archive manifest, then install the full Odin release recorded for that pin and reproduce its build first. It says to use the current candidate's supported Odin only in a separate candidate copy. `migrations/v0.3.0.md` specifically says the current candidate uses full Odin `dev-2026-12`, while an older Alicorn pin uses the compiler verified for that revision. The old consumer should upgrade both Alicorn and Odin only as a deliberate candidate upgrade, then record compiler and app check/build/test/native-smoke results separately.

## Details the docs do not specify

- The revision type's integer width, signedness, overflow behavior, and whether revisions should start at zero or one are not stated in the migration note. Do not wrap a monotonically increasing sequence; handle exhaustion in application policy if the type can be exhausted.
- The docs say to assign increasing revisions when scheduling but do not provide a thread-safe allocator or prescribe whether the counter is global, per producer, or per surface. Inference: use one monotonic sequence for all updates that can target this retained surface, allocated under the app's existing synchronization policy. A result must carry the revision of its own scheduled request; do not number it when it completes, because that would let an older request completing later appear newer.
- The migration note does not specify how to cancel obsolete work or whether a rejected update returns a particular diagnostic. It only establishes the boolean acceptance checks in the public example and that stale/equal revisions are rejected.
- The migration note does not describe worker-to-UI result transport, locking, or payload ownership. The reference says update APIs run on the runtime's owning/UI thread. Inference: publish completed data safely to the app thread and call the versioned update there; do not call the runtime API directly from the worker.
- It does not say what the historical declaration's `0` meant. The current public example establishes that declaration takes `(ui, key, style)`.

## Sources read

- `vendor/alicorn/docs/api-compatibility.md`, especially “Reproduce a historical pin.”
- `vendor/alicorn/docs/migrations/v0.3.0.md`, “Retained GPU surfaces and update order.”
- `vendor/alicorn/docs/reference.md`, “Text runtime and presentation,” for UI-thread update and latest-wins behavior.
- `vendor/alicorn/examples/04_custom_surface/upgrade_test.odin`, the public contract regression.
- `vendor/alicorn/examples/04_custom_surface/main.odin`, the ordinary retained geometry producer example.
