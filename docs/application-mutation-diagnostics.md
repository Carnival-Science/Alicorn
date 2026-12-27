# Application mutation diagnostics

Most applications started with `ui.run` never request an update themselves; the
guide lists [when the interface updates](guide.md#when-the-interface-updates).
These tools find what went wrong when the screen and your data disagree, or when
work ran that you did not expect.

| Question | Tool |
| --- | --- |
| Does the screen show old data, and which line shows it? | [Stale description check](#stale-description-check) |
| Could the window wake for ever while nothing happens? | [`.Repeating_Wake`](../testui/README.md#a-wake-that-repeats) in a test |
| Did a change I bracketed request the work it needs? | [Mutation scopes](#mutation-scopes) |
| Why did this update touch that node? | [Invalidation frontier](#invalidation-frontier-issue-193) |

## Stale description check

Start here. The check describes a settled application once more, with region
reuse turned off, and names whatever changed. It finds a forgotten update request
and a region whose revision did not move, without any annotation in your code.

```odin
h, status := testui.open(&app, ui.Program(App){render = render, on_wake = receive})
if testui.wake(&h) == .Stale_Description {
    fmt.println(testui.stale_text(&h))
}
```

```text
Alicorn: stale application description (1)
  after: application wake

  alicorn.ui.root/search/result-count
    described at .../search.odin:41
    retained Text: "12 results"
    fresh Text:    "19 results"
```

| Where | How |
| --- | --- |
| One test | On by default (`check_stale=false` turns it off), or `testui.check_stale(&h)` at one point |
| A whole suite | On by default; `-define:ALICORN_TESTUI_CHECK_STALE=false` turns it off |
| A running native application, SDL_GPU or WebGPU | `-define:ALICORN_CHECK_STALE=true`; reports go to standard error |
| Your own host | `alicorn.stale_description_check` on a settled Runtime |

The check adds descriptions, so a test that counts them opens its handle with
`check_stale=false`. It repairs what it finds, so each fault is reported once. A finding
marked as differing on every description reads a clock or changes state while
describing; that is a separate problem from a forgotten update.

In a running application the check waits until a window is about to sleep. It
runs at most four times a second and only after input, a wake or another
callback, prints each source line once, and prints a count on exit.

| Host | Main window | Secondary window |
| --- | --- | --- |
| SDL3/WebGPU (`ui/webgpu.run`) | yes | yes |
| SDL_GPU (`ui.run`) | yes | no |
| Browser, plugin | no | no |

Each window is checked after its own events. If one window changes state that
another shows, the other reports it after its next event. With `on_tick`
the WebGPU host checks four times a second, because every tick is a callback;
the SDL_GPU host never sleeps then, so it does not check.

[State and Reuse](../examples/22_state_and_reuse/README.md) has a deliberate
mistake, the test that expects the report, and the fix. The
[research record](research/correctness-by-default.md) has the design and results.

## Mutation scopes

Scopes are for code that requests its own updates: a host that owns its loop, a
callback that must ask, or a set of region revisions. Bracket a synchronous state
change with `application_mutation_begin` and `application_mutation_end`, and a
debug build reports a change that requested nothing. Alicorn does not inspect or
poll application memory, so it checks only what you bracket.

Enable the checker by building with both Odin debug mode and the explicit
define:

```powershell
odin test runtime -debug -define:ALICORN_APP_MUTATION_DIAGNOSTICS=true
```

Use the same flags when building an application that uses the checker. Without
both flags, the scope type and Runtime tracking state are empty, the procedures
compile to no-op paths, and Alicorn performs no mutation tracking allocations.

```odin
scope := alicorn.application_mutation_begin(
    runtime,
    "document projection adoption",
    .Description,
    app.document_revision,
    "worker result became authoritative",
)
app.adopt_projection(result)
app.document_revision += 1
alicorn.invalidate_root(runtime, "document projection changed")
alicorn.application_mutation_end(runtime, &scope, app.document_revision)
```

The scope must cover both the application mutation and the scheduling request.
Scopes belong to the Runtime passed to `application_mutation_begin` and must
end in reverse order. If an outer scope is ended too early, Alicorn records a
misuse diagnostic and leaves the scope stack intact; close the inner scope,
then end the outer scope. Destroying the Runtime releases any still-open
tracking entries, and their handles must not be used afterward. If `end` is
called with a different Runtime, the diagnostic is recorded on the owning
Runtime; a topmost scope is still closed against its owner.

End each scope on every control-flow path. Use stable, concise domain names
such as `document content`, `active selection`, or `search results`; the
optional reason can describe the event that caused the change.

`Application_Mutation_Impact` describes the required work:

| Impact | Satisfying request |
| --- | --- |
| `.Description` | `invalidate_root` or a successful `invalidate_region` |
| `.Presentation` | `request_presentation` or a description invalidation |
| `.Background` | No UI request required |

When the ending revision differs from the starting revision and the required
request did not occur inside the scope, Alicorn adds an advisory
`Mutation_Diagnostic` event to the Runtime inspector trace. It includes the
domain, revision transition, expected request, and reason. This does not set
the Runtime hard-error state or schedule work by itself.

This is a scheduling check, not proof that the affected UI dependency was
invalidated. Any successful `invalidate_region` call while a scope is open
satisfies every open description scope, because the checker does not know
which region a mutation affects. Likewise, a root invalidation satisfies all
open UI scopes. Use the result to find missing scheduling calls; applications
remain responsible for choosing the correct invalidation target.

The checker can only verify scopes the application reports. It does not detect
unbracketed changes, validate that an application's revision covers every
output dependency, or make Runtime thread-safe. For background workers, bracket
the UI-thread adoption of a result, not mutation of worker-owned data. The
instrumentation compiles away when disabled, but normal Odin argument
evaluation still occurs at the call site. Keep domain and reason arguments
cheap; guard expensive diagnostic-string construction with the same compile
time condition used to enable the checker.

## Invalidation frontier (issue #193)

Debug builds also capture a bounded per-cause frontier. It is independent of
the mutation scopes above and is enabled by default in debug builds:

```powershell
odin test runtime -debug
# Explicitly disable:
odin test runtime -debug -define:ALICORN_INVALIDATION_FRONTIER=false
```

For one cause, the capture records the declared region key/revision, the live
region subscribers that `invalidate_region` already resolved, their bounded
ancestor chain, per-stage changed-output counts, up to eight sampled node IDs
per stage from the existing trace ring, and any `global_work_by_reason`
fallback observed while the cause was active. It adds no trace events and
allocates nothing; the trace ring remains the detailed source.

```odin
report := alicorn.frontier_inspect(runtime, cause_id)
defer delete(report)
// "Why did this declared update touch node #42?"
why := alicorn.frontier_why_touched(runtime, cause_id, 42)
defer delete(why)
```

`inspect(runtime)` includes a bounded `frontiers:` inventory, so existing
capture bundles include the same data. The visual inspector Causes tab renders
the capture beside each recent cause. Reports print IDs, counts, and stage
names; application reason strings stay in the local trace ring.

The query explains declared work. It cannot detect a change that was never
declared: use the #106 fresh-runtime oracle (`runtime/invalidation_coherence_test.odin`)
or the [stale description check](#stale-description-check) for a missing
invalidation, and `testui.frontier_check` for an opt-in
per-turn assertion in headless tests. In release builds the query reports that
capture is unavailable and the runtime adds no per-frame work.
