# Independent #216 authoring trial — audio gain control

- Date: 2026-12-02 (Chicago)
- Alicorn source baseline: `bca50846e398f5f8de22adff56daea38f97b5028`
- Compiler: Odin `dev-2026-12-nightly:709b1cf`
- Task: [frozen requirements](task.md)

## Result

**The original authoring comparison remains inconclusive as a productivity
study.** Its follow-up now closes the functional gaps: both implementations
use the public scoped-modifier path, malformed-text Escape restores visible
text, and the full shared TestUI package passes for both conditions.

The original sessions exposed a real API gap, now addressed by merged Alicorn
[#286](https://github.com/Carnival-Science/Alicorn/issues/286). No runtime or
AliKit changes were needed for this follow-up.

## Follow-up after Alicorn #291 — 2026-12-03 (Chicago)

Both conditions now read `event.modifiers.shift` from their focused public
interaction scope. The physical modifier snapshot remains separate from the
logical modifiers used for shortcut matching. Shift+Right and Shift+Left use
the 0.1 dB step; unmodified arrows retain the 1 dB step. The global
`Binding_Table` workaround and its command callback were removed from
Condition A. Shortcut matching and text/IME precedence remain Alicorn
responsibilities and were not changed by this trial.

Escape in either text field now restores the last applied numeric value,
clears the Invalid state, and invalidates the root so the restored controlled
text is described and painted. The shared acceptance assertion checks the
field's semantic value and visible text after entering malformed text (`loud`)
and pressing Escape.

| Follow-up check | Condition A | Condition B |
| --- | --- | --- |
| Full package and shared acceptance tests | 8/8 passed | 8/8 passed |
| Native executable build | Passed | Passed |
| Real macOS Shift+Right | `-7.5` → `-7.4 dB` | Scoped path covered by TestUI |
| Native visual review | Reviewed at 960×680; Shift+Right verified | Reviewed at 720×480; found clipped Reset label |

The two original Condition A SIGSEGVs were narrowed to its old TestUI adapter
setup: a helper returned a `Test_Handle` opened with a global binding table
containing nested stroke slices and a command callback. A direct `testui.open`
using that same table passed, as did the helper when it received a caller-owned
table. The crash did not produce a usable stack trace; AddressSanitizer could
not link in this environment and LLDB could not launch the test process. This
isolates the triggering harness path, but does not prove the lowest-level
memory-lifetime fault. Removing that no-longer-needed global binding path made
the shared suite pass without either signal failure.

Native windows were inspected directly at 960×680 (A) and 720×480 (B). Both
showed clear hierarchy and legible readouts; B also showed text-field focus and
a separate dial value marker. The B review found “Reset gain” clipped. Its
button allocation was widened, and its action row now fills the panel so the
field can yield space. The final 8/8 TestUI suite, including compact geometry,
passes. A post-fix B native recapture could not be completed: the standalone
SDL executable reports that no displays are available after the prior app
exits, and Launch Services rejects the temporary wrapper with
`kLSNoExecutableErr` despite its executable being present. The earlier native
screenshot is therefore pre-fix evidence;
no final screenshot artifact was saved. A native macOS Shift+Right on A did
confirm the fine step (`−7.5` → `−7.4 dB`).

## Method

Two fresh sessions used the same default model, source checkout, Odin compiler,
tools, task, 25-minute target, and independently prepared acceptance harness.
Condition A could use the public docs and examples; Condition B also received
`.agents/skills/alicorn-odin-ui/SKILL.md`. Sessions started about 13 seconds
apart and ran concurrently. Each logged outer `functions.exec` invocations
before repository inspection.

The task received one identical clarification after launch: Slider semantic
Increment/Decrement use 0.1 dB, while keyboard arrows use 1 dB and Shift-arrows
0.1 dB. The initial shared acceptance harness was copied byte-identically into
each condition after authoring. Condition A's initial adapter supplied its own
public `Binding_Table` and command callback; Condition B's adapter supplied no
command binding. The adapters were harness glue, not counted as authored
source.

The acceptance harness was not compile-smoked against both finished
implementations before the sessions ended. Its initial Condition A execution
produced two segmentation faults without a usable stack trace. Follow-up
isolation and successful reruns are documented above; the original comparison
still cannot establish relative authoring productivity or skill effectiveness.

## Initial session results

| Measure | A — existing docs | B — skill-led |
| --- | --- | --- |
| Native app build | Passed with the pinned compiler | Passed with the pinned compiler |
| Author's own `testui` suite | 4/4 test functions passed | 4/4 test functions passed |
| Shared acceptance suite | 6/8 test functions completed without a reported failure; 2 signal with segmentation faults | 6/8 test functions completed without a reported failure; 2 assertions fail |
| Initial shared-harness defects | Shift+Right semantics and text-entry/focus tests terminate with SIGSEGV | Shift+Right does not change the value by 0.1 dB; after entering invalid text `loud`, Escape clears Invalid but leaves `loud` in the field |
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

The original shared harness also checked accessible Slider range/value/actions,
focus order, valid text submission, reset, compact bounds, visible text, motion
settlement, reduced-motion snapping, and settled idle. No additional failed
assertions were logged, though Condition A's two signal-terminated tests mean
its shared-harness coverage is incomplete.

## Original discoverability and friction ledger

| Intended result | Condition A: docs-only route | Condition B: skill-led route | Source of friction |
| --- | --- | --- | --- |
| Build a standalone native demo | The first build needed both AccessKit collections; using the repository's public build helper resolved it. | Initially reported a missing AccessKit library; the same helper resolved it. | Tooling / build documentation; not an Alicorn UI API deficiency. |
| Coarse and fine focused keyboard input | Initially used `Binding_Table` and `on_command`, with a direct resolver test rather than end-to-end scoped delivery. | Initially could not observe Shift in `Interaction_Event`. | Alicorn public API gap, now fixed by #286; both conditions now use `event.modifiers.shift` and shared TestUI coverage. |
| Restore invalid text on Escape | Restored the applied value, but initial shared malformed-text coverage crashed before the behavior could be judged. | Initially cleared Invalid but left malformed text visible. | Follow-up fixed both conditions; shared acceptance now checks restored semantic and visible text. |
| Keep state direct without boilerplate | A uses a single app state and a direct typed recipe. | B uses a compact app state, controlled text field, and direct dial composition; it also has 41 more test lines. | No demonstrated need for a new abstraction. |
| Inspect native visual quality | The capture utility reported it could not create an image from the display. | The binary was built, but the native window was not visually reviewed. | Validation environment / incomplete review. |

The modifier API deficiency is resolved. The original productivity comparison
remains inconclusive because it was not pre-registered and had inconsistent
test completion, but the current implementations now satisfy the frozen
functional acceptance suite.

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

Replace `condition-b` with `condition-a` to build the other app. Each package
includes its matching copy of the shared acceptance tests and can be run with
the same `tools/test.sh` command.

## Initial native visual review limitation

The original authoring sessions did not produce reviewable screenshots:
Condition A's capture attempt returned “could not create image from display”
and Condition B was not reviewed. The follow-up native review above used the
running app windows directly, so it does not rely on TestUI as a substitute for
native rasterization, focus appearance or text scale.

## Coordination and disposition

- **#216:** Functional acceptance is complete after the #286 follow-up. The
  trial still does not establish improved authoring speed or skill
  effectiveness.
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
- **#286:** Merged. The audio-control trial now dogfoods its public scoped
  modifier path; no framework changes are part of this follow-up.

No performance comparison was collected. The experiment is an authoring and
correctness trial, not a runtime benchmark.
