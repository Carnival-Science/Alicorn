# Issue #308 — second independent authoring trial

**Trial date:** 2026-12-10 (America/Chicago)

**Disposition:** NO-GO to close #308 or parent #261.

**#307:** GO — its compatibility process is completed and the issue is closed.

This is the second bounded, independent authoring and maintenance trial. It
supplements, and does not replace, the preserved first trial in
[`issue-308-authoring-trial`](../issue-308-authoring-trial/report.md). Two new
Luna agents received the same archive-only brief without the maintainer audit or
evaluator. They delivered useful applications, passed their own tests, and
reached zero TestUI work at idle. Independent replay still found visible
layout, menu/dialog, and lifecycle failures. Those results do not support the
reliability gate in #308, so #308 and #261 remain open.

## Frozen candidate and protocol

- Alicorn source revision: `f6f824e0211cdc0be205d8b7f8f4b0475d76718a`.
- Exact reduced source archive: [`candidate.tar.gz`](candidate.tar.gz), 525
  files, 4,526,911 bytes, SHA-256
  `6a85dda288c5219fcb9aa672cd9013f1e2210fbaaa65a0849ed5e139a3925493`.
  [`candidate.sha256`](candidate.sha256) is provided for verification.
- Odin: official `dev-2026-12-nightly:709b1cf`.
- Host: Apple Silicon MacBook Air, macOS 27.2.1 (26B131).
- Both agents started in fresh conversations with no repository history. They
  received the same product task, public docs, UI skill, archive, and 12-minute
  Stage A budget, followed by the same six-minute maintenance brief. Their
  initial notes report approximately seven and eight minutes for Stage A; the
  maintenance notes record different actual durations, so the results are not
  used as a speed comparison.
- A copyable status-card starter was not in the reduced archive. The same
  [`task-addendum.md`](task-addendum.md) supplied it to both agents before
  maintenance. It also clarified the documented segmented-control example.
- The pinned AccessKit cache could not be fetched from GitHub in the isolated
  trial environment. The evaluator provisioned the exact pinned dependency as
  local copies, after which both variants' public package checks and tests
  ran. The initial failed setup attempts and notes are preserved in the source
  snapshots.
- Neither app used AliKit. Condition A used the public Select control and
  explained why it fit the choice; Condition B composed ordinary buttons and an
  interaction scope. This trial therefore does not establish AliKit adoption.
- The task, maintenance brief, addendum, initial submissions, Stage A
  submissions, maintained submissions, evaluator, and captured logs are
  preserved alongside this report. The evaluator was not shown to the agents
  until their maintenance submissions were frozen.

## Results

| Evidence | A — native context-menu attempt | B — composed actions row |
| --- | --- | --- |
| Maintained app tests authored by agent | 4/4 passed | 5/5 passed |
| Public package `check.sh .` | Passed | Passed |
| Native build | Passed | Passed |
| Independent maintained replay | 9 tests; 3 failing tests | 10 tests; 3 failing tests |
| Actual visible native app review | Not completed | Not completed |
| Browser execution | Not completed | Not completed |

### What worked

- Both implementations preserve recording-specific checkbox state through
  reorder and passed the maintained identity/order checks.
- Both passed the independent Home/End, focus-scope, and Tab checks for
  Monitoring.
- The async catalog result was adopted in TestUI and its ready count appeared.
  Both source snapshots use `ui.virtual_list`, but the independent realized-range
  assertion follows the status-note visibility assertion that failed, so this
  trial did not establish the bounded semantic range. The shared reorder/settle
  check did assert zero descriptions, reconcile visits, layout visits, and paint
  visits after idle.
- Both native executables compiled with the pinned toolchain. The existing
  Darwin menu warning and duplicate `-lobjc` linker warning are captured in the
  build logs and originate in the vendored Alicorn build, not trial app code.

These are application-fixture and TestUI results; they are not live GPU,
physical accessibility, or user-perceived performance measurements.

### Independent failures and ownership

**Condition A — layout and menu composition.** At the compact 430 × 540,
1.5× TestUI viewport, the `Actions` button was at `{x=22, y=530, w=110, h=34}`;
its bottom was 564, outside the viewport. The note “Available for this take”
was present in the semantic/text query but had zero visible glyphs. The card
and enclosing fixed-height composition need a compact allocation/overflow
strategy.

The application calls `context_menu_begin` from inside its root `ui.column`.
A diagnostic replay captured the resulting runtime hard error:
`context_menu_begin must follow the ordinary root`. The pointer down and button
hit test succeeded; the activated description failed because the app placed a
root-level transient surface inside the column. This is an application
composition error, not evidence that the shared Menu/Menu_Item semantics
implementation is missing. The menu and confirmation assertions could not be
completed after that hard error. The app also has no Escape handler that clears
its app-owned `confirm_open` flag, so dismissal of that confirmation remains
unimplemented in its source.

**Condition B — menu and dialog semantics.** The app draws its Actions popup
as an ordinary row of buttons and its confirmation as a panel. It does not use
the documented transient menu or modal-dialog APIs and publishes no
`Menu`/`Menu_Item` or `Dialog` roles. Its Escape handler closes its own inline
row, but the evaluator's role-based “reopen” assertion cannot be satisfied by
that row. This is an app implementation/composition failure, not a request for
a new widget framework.

**Both variants — status-card presentation.** The availability note matched
textually (25 glyphs for A and 23 for B) but had zero glyphs inside the visible
bounds at the compact text scale. This is a layout/clipping result, not a
missing string or GPU pixel comparison. Condition A additionally put Actions
below the viewport.

**Browser lifetime.** Both native entry points keep `App` and its text buffer
on the stack and destroy the buffer after `ui.run` returns. That is valid for
the blocking native runner but conflicts with the documented browser contract,
where the entry point returns before later callbacks. The browser builds in
this environment could not be executed, and neither source supplies an
accepted browser-safe lifetime/async path. This is a source-contract finding,
not a claimed observed browser crash.

The independent test and diagnostic logs are preserved in the raw archive
[`logs/trial-2-raw-logs.tar.gz`](logs/trial-2-raw-logs.tar.gz), with a file list
in [`logs/README.md`](logs/README.md). A separate Condition A probe confirms
`testui.click` receives `Hard_Error` on pointer up with the root-scope
diagnostic. The same result reproduces with one test thread; it is not a
parallel-test race. The hard error is caused by the app's menu placement.

## Replaying the original trial

The original frozen Condition A and B sources were replayed unchanged against
the new `f6f824e` candidate, with their original evaluator. This preserves the
first trial's historical report and adds a versioned check after the
#297/#305/#306 work:

- A still had three failing test functions: its old menu-command assertion,
  missing visible availability note, and the old Home/End behavior from Mono.
- B still had three failing test functions: compact content reachability,
  missing visible note, and the incorrect initial Stereo selection. Its custom
  row and confirmation panel also fail the separate semantic-role checks.

These are compatibility replays of the old application submissions, not the
second trial's new task and not a replacement for its evaluator. Their full raw
outputs are included in the `logs/` archive.

## #307 and the three implementation workstreams

#307's compatibility policy, migration guide, consumer matrix, and archive
release check remain intact. The hosted run for the issue candidate
`472a3c344cb9f43b93c1c9fc8dc735b685c20c6d` passed all five workflows; GitHub
now records #307 as completed.

The converged authoring work is on master at this trial's candidate:

- **#297:** `a6812bb0` publishes transient context-menu semantics in native and
  browser projections. Runtime, TestUI, browser-host, and SDL3 accessibility
  suites passed at that revision. Condition B's custom row does not use the
  API. Condition A uses the API at an invalid scope, so this trial does not
  replace the dedicated runtime/browser semantic tests or physical assistive
  technology review.
- **#305:** `7d9acaa5` records the headless browser lifetime validation and the
  supported host contract. The independent applications still authored the
  native stack-lifetime pattern, showing that the contract is not yet reliably
  discovered or applied by an unfamiliar author.
- **#306:** `f6f824e0` improves Getting Started, the guide, TestUI onboarding,
  the Hello example, and the versioned UI skill. Independent apps still missed
  compact visible-geometry failures despite passing their own tests.

The full local `./tools/test.sh` progressed through the runtime/UI/renderer
suites and then stopped at the native Darwin menu smoke because this process
had no SDL display. The local full `./tools/check.sh` stopped at the WebAssembly
link stage because `wasm-ld` is unavailable. Both full-run logs are in the
`logs/` archive. Per-app `check.sh .`, authored `test.sh .`, and native
`build.sh` passed for both variants.

### Exact-head hosted CI — `f6f824e`

| Workflow | Result |
| --- | --- |
| [Alicorn foundation](https://github.com/Carnival-Science/Alicorn/actions/runs/48697031763) | Passed |
| [Alicorn foundation (macOS)](https://github.com/Carnival-Science/Alicorn/actions/runs/48697031788) | Passed |
| [Native packaging](https://github.com/Carnival-Science/Alicorn/actions/runs/48697031717) | Passed |
| [Consumer source distribution](https://github.com/Carnival-Science/Alicorn/actions/runs/48697031744) | Passed |
| [Icon asset reproducibility](https://github.com/Carnival-Science/Alicorn/actions/runs/48697031723) | Passed |
| [WebGPU feasibility (Linux)](https://github.com/Carnival-Science/Alicorn/actions/runs/48697031821) | Passed |
| [WebGPU feasibility (macOS arm64)](https://github.com/Carnival-Science/Alicorn/actions/runs/48697031685) | Passed |
| [WebGPU feasibility (browser)](https://github.com/Carnival-Science/Alicorn/actions/runs/48697031813) | Failed before app acceptance: Chromium did not obtain a WebGPU adapter |

The failed workflow is a backend/tooling blocker, not a failure of either
trial app: it did not reach an app-level browser acceptance run. No claim of
successful trial browser execution is made.

## Bounded disposition and next work

| Issue or capability | Disposition |
| --- | --- |
| #307 compatibility policy | GO — completed and closed |
| #297 transient menu semantics | Implementation and automated checks landed; keep physical assistive-technology acceptance separately tracked |
| #305 cross-target lifecycle | Contract documented and tested in a fixture; the independent app source still demonstrates onboarding friction |
| #306 onboarding | Improvements landed; the compact-layout and test-oracle gaps below remain |
| #308 independent authoring trial | NO-GO — keep open; both authors' own tests missed failures exposed by the independent evaluator |
| #261 ordinary authoring excellence | NO-GO — keep open until a later independent replay satisfies its criteria |

Specific follow-ups are bounded: correct the context-menu placement and app-owned
confirmation Escape state; use real Menu/Menu_Item and Dialog semantics where
actions are intended to be transient; fit the Actions and availability note
inside compact bounds; keep app/buffer lifetime valid after browser entrypoint
return; then rerun the maintained replay on fresh source and obtain actual
native and browser execution. Preserve this trial unchanged. Do not turn its
negative result into a renderer, widget-framework, or general lifecycle
redesign.

No public issue state other than #307 was changed for this report. #308, #261,
#297, #305 and #306 remain open.
