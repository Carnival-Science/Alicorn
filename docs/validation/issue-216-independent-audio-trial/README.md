# Independent #216 authoring trial — audio gain control

- Date: 2026-12-02 (Chicago)
- Alicorn source baseline: `bca50846e398f5f8de22adff56daea38f97b5028`
- Compiler: Odin `dev-2026-12-nightly:709b1cf`
- Task: [frozen requirements](task.md)

## Result

**The skill remains a good authoring guide; its effectiveness is inconclusive.**
Both fresh sessions built the requested native app and passed their own four
`testui` test functions. The independently authored acceptance suite then
found two behavioral failures in the skill-led implementation and hit two
segmentation faults in the docs-only implementation. There is not enough clean
matched evidence to claim a productivity or reliability improvement.

No Alicorn or AliKit runtime code changed. The run produced one separately
actionable public input gap: [#286 — expose keyboard modifiers to focused
interaction scopes](https://github.com/Carnival-Science/Alicorn/issues/286).

## Method

Two fresh sessions used the same default model, source checkout, Odin compiler,
tools, task, 25-minute target, and independently prepared acceptance harness.
Condition A could use the public docs and examples; Condition B also received
`.agents/skills/alicorn-odin-ui/SKILL.md`. Sessions started about 13 seconds
apart and ran concurrently. Each logged outer `functions.exec` invocations
before repository inspection.

The task received one identical clarification after launch: Slider semantic
Increment/Decrement use 0.1 dB, while keyboard arrows use 1 dB and Shift-arrows
0.1 dB. The shared acceptance harness was copied byte-identically into each
condition after authoring. Condition A's test adapter supplies its own public
`Binding_Table` and command callback; Condition B's adapter supplies no command
binding. The adapters are harness glue, not counted as authored source.

The acceptance harness was not compile-smoked against both finished
implementations before the sessions ended. Its Condition A execution produced
two segmentation faults without a usable stack trace. This makes that part of
the comparison inconclusive; the failures are preserved here rather than
attributed to the runtime or either author without evidence.

## Results

| Measure | A — existing docs | B — skill-led |
| --- | --- | --- |
| Native app build | Passed with the pinned compiler | Passed with the pinned compiler |
| Author's own `testui` suite | 4/4 test functions passed | 4/4 test functions passed |
| Shared acceptance suite | 6/8 test functions completed without a reported failure; 2 signal with segmentation faults | 6/8 test functions completed without a reported failure; 2 assertions fail |
| Shared-harness defects | Shift+Right semantics and text-entry/focus test terminate with SIGSEGV; no stack trace | Shift+Right does not change the value by 0.1 dB; after entering invalid text `loud`, Escape clears Invalid but leaves `loud` in the field |
| Implementation lines | 297 | 254 |
| Test lines | 159 | 200 |
| Total nonblank, noncomment source lines | 456 | 454 |
| Elapsed time from first to last logged call | 26m39s; 1m39s over the target | 20m13s |
| Logged outer invocations | 54 rows, but only 53 unique sequence numbers (sequence 38 is duplicated) | 37 rows with unique sequence numbers |
| Corrective rounds | About 5, agent-estimated | About 3, agent-estimated |
| Native visual review / saved screenshots | Capture attempt failed; no reviewable image saved | Not completed; no reviewable image saved |

Line counts include only each session's `main.odin` and `main_test.odin`,
excluding blank lines and full-line `//` comments. A has fewer test lines; B
has fewer implementation lines. The two authored totals differ by only two
lines. This does not show a meaningful code-size advantage. The round counts
are retrospective estimates, not a pre-registered measure. A's call log has a
duplicated sequence value, so its exact count is uncertain by one.

The author suites cover pointer capture, Shift-drag, cancellation, keyboard or
semantic updates, text entry, compact geometry, and reduced motion. The named
cancellation tests passed on the unmodified sources:

- A: `test_audio_pointer_capture_shift_drag_and_cancel_restores_start`
- B: `test_output_gain_pointer_capture_shift_drag_and_cancel_seeded_regression`

For the negative control, a temporary copy of A's source disabled restoration
on Pointer.Cancel. The named cancellation test failed on the expected
drag-start restoration assertion. The temporary mutant is outside the
repository; committed condition sources remain unmodified.

The shared harness also checked accessible Slider range/value/actions, focus
order, valid text submission, reset, compact bounds, visible text, motion
settlement, reduced-motion snapping, and settled idle. No additional failed
assertions were logged, though Condition A's two signal-terminated tests mean
its shared-harness coverage is incomplete.

## Discoverability and friction ledger

| Intended result | Condition A: docs-only route | Condition B: skill-led route | Source of friction |
| --- | --- | --- | --- |
| Build a standalone native demo | The first build needed both AccessKit collections; using the repository's public build helper resolved it. | Initially reported a missing AccessKit library; the same helper resolved it. | Tooling / build documentation; not an Alicorn UI API deficiency. |
| Coarse and fine focused keyboard input | Found `Binding_Table` and `on_command`; added global Shift-arrow commands and checked focus in the callback. Its own test resolves the binding and calls the callback directly, rather than asserting end-to-end TestUI delivery. | Could not observe Shift in `Interaction_Event` and did not add the binding workaround. Shared TestUI confirms Shift+Right fails. | Alicorn public API boundary plus discoverability. Tracked separately in [#286](https://github.com/Carnival-Science/Alicorn/issues/286). |
| Restore invalid text on Escape | Uses a text-field key scope and restores the last applied value. The shared malformed-text path was interrupted by a signal before this could be judged there. | Clears Invalid but leaves malformed text visible after Escape in the shared harness. Its own test covers out-of-range numeric input, not malformed text. | Condition B implementation/test coverage. No runtime change proposed. |
| Keep state direct without boilerplate | A uses a single app state and a direct typed recipe. | B uses a compact app state, controlled text field, and direct dial composition; it also has 41 more test lines. | No demonstrated need for a new abstraction. |
| Inspect native visual quality | The capture utility reported it could not create an image from the display. | The binary was built, but the native window was not visually reviewed. | Validation environment / incomplete review. |

The only confirmed public API deficiency in this task is modifier visibility for
focused keyboard interaction. The global command-binding workaround is public
and works when invoked directly in A's test, but the shared harness signal
means this trial does not establish its complete delivery path in this app.

## Reproduction

From the Alicorn checkout root with the pinned compiler available:

```sh
REPO_ROOT="$(pwd -P)"
. tools/common.sh
ODIN=/path/to/odin-dev-2026-12/odin
ACCESSKIT_LINK_FLAGS="$(alicorn_accesskit_linker_flags)"
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" build \
  docs/validation/issue-216-independent-audio-trial/condition-b \
  -collection:alicorn="$REPO_ROOT" -out:/tmp/issue216-audio-b
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" test \
  docs/validation/issue-216-independent-audio-trial/condition-b \
  -collection:alicorn="$REPO_ROOT" -out:/tmp/issue216-audio-b-tests
```

Replace `condition-b` with `condition-a` to build the other app. The full
shared test suite is intentionally retained, including its failures, so they
remain reproducible and visible.

## Native visual review

Both native binaries compile, but there are no screenshots to publish. The
Condition A session's `screencapture` attempt returned “could not create image
from display”. The desktop inventory available during review exposed earlier
Event Filter demo apps, but could not launch the newly built command-line
binaries. Condition B did not receive a separate native visual review. TestUI
checks do not substitute for checking native rasterization, focus appearance,
or text scale.

## Coordination and disposition

- **#216:** Keep open for effectiveness acceptance. The skill's guidance is
  sound, and the added state-simplicity principle is retained, but this trial
  does not establish improved correctness or authoring speed.
- **#214:** Proceed with documentation and copyability review. Keep complete
  examples and state-lifetime guidance easy to reach; do not turn every recipe
  into mandatory reusable-state scaffolding.
- **#261:** Continue external consumer acceptance. A fresh consumer should
  verify the pinned skill/docs bundle and a fully delivered modifier-aware
  interaction path before the skill's impact is treated as established.
- **#281:** The reduced consumer archive has now been coordinated with this
  trial. It includes the version-matched skill, component-authoring guide, and
  complete Alicorn-only examples 12 and 18 with their five focused test files.
  The extracted archive ran both suites: 6/6 tests for example 12 and 16/16
  for example 18 passed. The archive at source revision
  `4ffc006272428448f4d2903d1406293f21e0b4ed` has 477 files (19,370,375
  expanded bytes; 4,275,268 compressed bytes; SHA-256
  `f1c51c981d0a2282e813eccb4bced4fc3a7fcfcbbf566c6e6b075dd7555c43b9`). The
  Control Gallery remains in the full repo because it imports optional AliKit;
  research captures and trial-only task artifacts remain excluded.
- **#286:** Track keyboard modifier propagation as the single concrete API gap
  found. No framework changes are part of this experiment.

No performance comparison was collected. The experiment is an authoring and
correctness trial, not a runtime benchmark.
