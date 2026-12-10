# Issue #308 independent authoring trial

**Trial date:** 2026-12-10
**Decision:** NO-GO to close parent issue #261. The trial is complete, but the
current evidence does not show reliable end-to-end ordinary authoring.

This was a negative acceptance result, not a failure of the trial protocol.
Two fresh Luna agents produced working native applications and passed their own
small TestUI suites. Independent replay found several requirements that those
suites did not catch. Keep the first versions and maintenance versions intact;
the source, prompts, notes, evaluator and logs are in this directory.

## Frozen conditions

- Alicorn candidate: `37c625e72c3aa95cce525ab0d4672665453f3259`.
- External source archive: 525 files, 4,523,810 bytes; SHA-256
  `f3a3a3b13fcd5818b6a2e6c2c838b2959b4db1a13d94a8691d483a03a92ea932`.
  The archive has no `.git` directory or private repository history.
- Odin: official macOS arm64 `dev-2026-12-nightly:709b1cf`.
- Host used for builds and TestUI: macOS 27.2.1, arm64. Exact hardware model
  was not recorded.
- AliKit was not used by either app. The current upstream AliKit pin examined
  for #307 is `9ae03590d19689406647ed01c984af8dab7732b3`; it was not bundled as
  a trial dependency.
- Both agents were launched with empty conversation history and received the
  same product requirements, archive, public docs and versioned UI skill. They
  did not receive the #261 audit or its hidden acceptance tests. Stage A was
  time-boxed to 12 minutes; A completed in about 8 minutes, while B completed
  within the 12-minute window. Both then received the same six-minute
  maintenance task. A recorded 5 minutes 27 seconds; exact B elapsed time was
  not recorded. This is not a matched productivity comparison.
- No live consumer checkout was edited. Disposable builds and TestUI runs used
  separate copies. Agent source snapshots are preserved under `a-initial/`,
  `b-initial/`, `a-maintained/`, and `b-maintained/`.

The frozen tasks are [Stage A](task.md) and [maintenance](maintenance.md).
The archive manifest and #307 report are the basis for the candidate and
consumer revisions.

## Outcome by variant

| Evidence | A — context menu and modal | B — inline actions and modal |
| --- | --- | --- |
| Agent's initial app tests | 3 passed | 3 passed |
| Agent's maintenance tests | 5 passed | 6 passed |
| Native build/check | Passed | Passed |
| Independent Stage A replay | 3 of 4 added checks passed; menu roles failed | 2 of 4 added checks passed; default and menu semantics failed |
| Independent maintained replay | 9 total tests; 2 failed | 10 total tests; 2 failed |
| Native visual inspection | Build completed; no window inspection | Launched and inspected; 1,000-item status and list appeared |
| Browser | Wasm artifact compiled; no browser session run | Wasm artifact compiled; no browser session run |

The independent replay added checks for retained identity and row order,
visible text and virtualized realization, Unicode text entry with IME preedit,
menu/dialog semantics and focus return, compact layout, Monitoring defaults and
keyboard behavior, worker completion, and settled-frame work. The source is in
[evaluation](evaluation/README.md); raw output is in `evaluation/logs/`.

### Confirmed findings

1. **Context-menu semantics are incomplete.** Variant A opens the actual
   retained popup (`context_menu_is_open == true`) and its command/confirmation
   flow works, but the published accessibility tree contains neither
   `Menu` nor `Menu_Item`. The dialog role is present. This conflicts with the
   accessibility-roles acceptance written for the now-closed #297. Variant B
   does not open a retained popup (`context_menu_is_open == false`) and its
   confirmation surface is not published as a `Dialog`.
2. **Monitoring defaults differ.** A starts in Stereo. B's ordinary app entry
   point omits `stereo=true`, so it starts in Mono even though the required
   product default is Stereo. B's selected semantic state is carried on its
   buttons, but its dynamic checkmark text is inconsistent with that state.
3. **The maintained A keyboard contract is narrower than requested.** With
   Mono focused, Home selects Mono but End does not select Stereo. The
   maintenance requirement was to make Home and End select their values while
   the Monitoring control has focus, regardless of which option currently has
   focus. The app's own tests covered Home on Mono and End on Stereo, so they
   missed this case. B's two-key behavior passed the focused-option probe, but
   its handler reads `rt.focused` directly, an undocumented runtime field.
   Alicorn already documents the public `focused_node` query.
4. **Compact confirmation reachability remains uncertain.** A's maintenance
   notes explicitly say the compact replay did not open Restore defaults.
   B's compact TestUI replay passed its own assertions, but the independent
   findings above still reject its action/dialog semantics.
5. **Browser lifetime is not accepted.** Both app entry points keep `App` and
   the text buffer on the stack and defer destruction around `ui.run`. The
   browser build produced Wasm artifacts, but neither app was run in a browser.
   The public #305 contract says browser `ui.run` returns immediately and
   browser builds have no Odin worker threads. A documents that its native
   worker needs a browser-specific path; neither implementation supplies one.
   This is source-level incompatibility evidence, not a claimed observed
   browser crash.
6. **Appearance/accessibility review is incomplete.** TestUI exercised 1.5x
   text scale. Neither agent nor evaluator performed a physical light/dark,
   high-contrast, reduced-transparency, VoiceOver, or OS IME session. The
   Unicode preedit/commit probe is TestUI evidence only.

A seeded duplicate profile identity in A failed with Alicorn's hard
`Repeated widget identity` error. The explicit-wake negative probe failed to
publish `Presets ready: 1000`; it remains a failure result rather than evidence
of stale-update detection. The logs are preserved. No claim is made that the
runtime can detect arbitrary direct app-state mutation.

## Work and maintenance counters

After a settled TestUI turn, both maintained variants reported zero
re-description, reconcile, layout, and paint visits.

| Maintained variant | Reorder sample p50 / p95 | Active turn counters (description / reconcile / layout / paint) | Settled idle counters |
| --- | ---: | ---: | ---: |
| A | 0.782 / 0.885 ms | 52 / 52 / 13 / 6 | 0 / 0 / 0 / 0 |
| B | 1.593 / 1.962 ms | 68 / 68 / 37 / 13 | 0 / 0 / 0 / 0 |

These are 21 in-process TestUI reorder observations in a test suite, not
physical app latency or a controlled cross-agent benchmark. They establish
only that these particular runs reached a zero-work settled state. Do not use
the timing difference to rank A and B.

Maintenance changed A's `main.odin` by 24 added and 6 removed lines and B's by
68 added and 35 removed lines, excluding tests and notes. Code size is context,
not a quality score. A's original layout, reused profile row, stable keys and
state ownership survived maintenance. B's profile order/state test also passed
in the maintained run.

## Interpretation and follow-ups

- Ordinary procedures, keyed rows, nested fit-content composition, a virtual
  list, one-shot native result adoption and basic TestUI editing are achievable
  from the archive and public docs. Both apps compiled and their authored
  suites passed.
- The full acceptance question remains **NO-GO**. Neither maintained app
  satisfied the complete documented contract without omissions: menu semantics
  are absent, B's initial mode is wrong, A's Home/End behavior is too narrow,
  B reaches into a private runtime field, and browser lifecycle is unresolved.
- Reopen the existing #297 work rather than create a duplicate issue: its
  acceptance explicitly requires accessible roles for the shared transient
  menu implementation. Record that the generic context-menu replay did not
  expose `Menu`/`Menu_Item` despite the issue being closed.
- Keep #261 open. Track B's `focused_node` discovery and the Home/End behavior
  in the #306 authoring/documentation work; they do not justify a new widget
  framework or a new retained behavior subsystem.
- Keep #305 open for a browser-safe `ui.run` lifetime and catalog-result path.
  Existing `ui.run` differs by host, so Wasm compilation alone is not browser
  acceptance.

## #307 dependency disposition

#307 is implemented at the documentation and release-check level by the
compatibility policy, v0.3 migration guide, public GPU-upgrade example,
archive-only consumer test, and [current-upstream matrix](../../research/issue-307-consumer-upgrade-matrix.md).
The policy does not claim ABI stability or universal backwards compatibility.
The external archive built from candidate `37c625e7` passed its Hello app and
versioned GPU-surface tests. The full macOS `./tools/test.sh` run passed at that
candidate. The matrix gap pass has now completed with declared-pin baselines for
Scratchpad, Punks, Scope, Acetate, AliKit and Monitor. The History gitlink is
unavailable from its declared upstream, and several native app smokes are
blocked by this environment. Review exact-head CI before closing #307.

#301/#302 and #303–#305 have documented or landed dispositions. #306 remains
open. This trial does not satisfy the final parent gate in #308, and #261 stays
open.
