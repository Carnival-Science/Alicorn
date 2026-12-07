# Issue #216 — coding skill and matched authoring trial

- Date: 2026-12-02
- Alicorn source baseline: `d190977c8a438eb259bc13ef4df86d9e1c430271`
- Final post-rebase build/test verification: `0100920`
- Compiler: Odin `dev-2026-12-nightly:709b1cf`

## Result

**GO for the version-aware skill and source map; no runtime/API change.** The
existing controls, public component parts, typed themes, semantic APIs, and
`testui` were sufficient for the trial component. The exercise found a theme
setup mistake and an authoring identity bug, not a missing Alicorn capability.

The skill makes the existing material easier to navigate, but this experiment
does **not** establish that it makes an independent author faster or more
effective. Condition B used 18% more nonblank, noncomment source lines, and the
same author wrote it after learning from Condition A. Treat the comparison as a
copyability and acceptance check, not a causal study.

## Deliverables

- [Version-aware Alicorn Odin UI skill](../../../.agents/skills/alicorn-odin-ui/SKILL.md)
- [Matched task and condition definitions](task.md)
- [Condition A: existing docs implementation](condition-a/main.odin) and
  [tests](condition-a/main_test.odin)
- [Condition B: skill-led implementation](condition-b/main.odin) and
  [tests](condition-b/main_test.odin)
- [Recipes source map](../../recipes.md)

Both `main.odin` files are complete native apps with imports, application-owned
state, initialization, theme registration, UI entry point, and test build
callback. Their test files use `alicorn:testui`; these are not pseudocode
snippets. They compile against the pinned Alicorn source and Odin version above.

## Matched task

Build an Event Filter Bar with Open (12), Warnings (3), Failures (2), and
disabled Trace (0). Open and Failures start checked. Pointer and Space toggle
enabled options; Tab follows displayed order. The app owns values and stable
`u64` keys. A named Group summarizes the selection, and each Checkbox exposes
its correct name, state, and action. Reordering must preserve the semantic ID,
checked value, and retained row identity. The visual target is a warm paper
surface with ink text, legible selection without color alone, clear focus and
disabled states, and no horizontal overflow at 320 logical pixels with 1.5x
text. See the [frozen task](task.md) for complete wording.

## Validation results

| Measure | Condition A: existing docs | Condition B: skill-led | Evidence |
| --- | --- | --- | --- |
| Native app build | Passed | Passed | Odin `build` to a temporary binary |
| Deterministic suite | 3/3 test functions passed | 3/3 test functions passed | Post-rebase `odin test`; runner time 25.1 ms / 29.5 ms |
| Pointer and Space | Passed | Passed | App-owned checked values changed through Checkbox behavior |
| Tab order | Passed | Passed | Open → Warnings → Failures through normal focus traversal |
| Disabled state/action | Passed | Passed | Trace rejects pointer input, reports Disabled, has no Press action |
| Stable reorder | Passed | Passed | Semantic ID, checked state, and retained row ID follow data key |
| Compact layout | Passed | Passed | 320×360 logical viewport, 1.5x text, no group overflow |
| Settled idle | Passed | Passed | 1 s advance: zero emitted descriptions, layout visits, and paint visits |
| Seeded positional semantic ID | Failed as intended | Failed as intended | Isolated reorder test fails when IDs derive from displayed index |

The task suite contains three test functions per condition. Each covers several
assertions, so `3/3` is a function count, not an assertion count. TestUI checks
application semantics and geometry; it does not emulate a physical screen
reader or GPU rasterization.

### Reproduce

From the Alicorn checkout root, with the pinned Odin executable available:

```sh
REPO_ROOT="$(pwd -P)"
. "$REPO_ROOT/tools/common.sh"
ODIN=/path/to/odin-dev-2026-12/odin
ACCESSKIT_LINK_FLAGS="$(alicorn_accesskit_linker_flags)"
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" build \
  docs/validation/issue-216-authoring-trial/condition-b \
  -collection:alicorn="$REPO_ROOT" -out:/tmp/issue216-condition-b
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" test \
  docs/validation/issue-216-authoring-trial/condition-b \
  -collection:alicorn="$REPO_ROOT" -out:/tmp/issue216-condition-b-tests
```

Use `condition-a` in place of `condition-b` to reproduce the documentation-only
condition.

## Authoring comparison

Counts below use source line counts and exclude blank lines and `//` comments.
They include the complete implementation and its tests.

| Measure | A | B | Difference |
| --- | ---: | ---: | ---: |
| Implementation lines | 127 | 175 | +48 (+38%) |
| Test lines | 112 | 107 | −5 |
| Total authored lines | 239 | 282 | +43 (+18%) |
| First full test run | Required compiler/API and compact-layout corrections | Passed on the first test invocation | B followed A and is order-biased |
| Seed regression | Reorder identity test failed | Reorder identity test failed | Both detected the same defect |

Condition A first passed in about 3m46s from the recorded task start. Condition
B passed its first test invocation during a roughly three-minute authoring
window; the test runner itself took 25.8 ms. These are single-session elapsed
times, not controlled productivity measurements. The comparison was sequential,
unblinded, by one author familiar with the repository.

Per-condition tool calls were **not instrumented at task start**. The available
event history does not support a reliable equal-method count, so no call-count
comparison is claimed. Record tool calls prospectively if #261 wants to compare
agent efficiency. This is a negative result of the trial setup.

Condition B separates immutable option descriptions, keyed checked values,
display order, and a typed component recipe. That clearer state boundary costs
48 more implementation lines. Condition A keeps the checked value beside each
option and needs fewer lines. Neither result demonstrates that the skill
reduces code; B's value here is a better source route and a more explicit state
model, not line-count efficiency.

## Native visual review and diagnostics

The actual Condition B macOS window was opened and inspected through CUA in its
default state and after a real Tab key press. Open and Failures show a deep
green checked box, enabled labels use dark ink, Trace is muted, and the focused
Open row receives a blue outline. Accessibility inspection reported a named
Group, four named Checkbox children, counts as help text, and disabled Trace.

The first native capture exposed a contrast defect: the sample used
`DEFAULT_STYLE_THEME`'s light text colors on a warm near-white surface. The
public `Style_Theme.colors` roles were sufficient to build a light palette, and
the typed Checkbox recipe retained its checked mark and focus treatment. The
native recapture was legible. No framework workaround was needed.

The CUA screenshots were visible during review but could not be saved into the
repository: this execution environment has no capturable system display
(`screencapture` returned “could not create image from display”), and the CUA
image API exposes an in-memory capture. Therefore this report records native
review findings, but does not claim persisted screenshot files. The app was
visually inspected at its desktop size; compact width and text scaling were
validated through TestUI rather than a second native window resize.

Settled runtime diagnostics are limited to TestUI's `last_turn.work` counts.
No frame-time percentiles, allocation profile, or GPU timing comparison was
collected; this is a component-authoring trial, not a performance benchmark.

## Friction ledger

| Intended result | API/docs consulted | Public capability sufficient? | Workaround or rewrite | Smallest improvement | Origin |
| --- | --- | --- | --- | --- | --- |
| Find the complete implementation behind a recipe | `docs/recipes.md`, Control Gallery, component examples | Yes | Added a task-to-source-and-test map; no new gallery | Keep this map current as examples change | Documentation discoverability |
| Use paper colors and readable Checkbox states | `docs/themes.md`, `DEFAULT_STYLE_THEME`, typed Checkbox recipe | Yes | Set the public theme color roles and selected box mix | State plainly that a light custom surface needs matching light text roles | My implementation assumption; mild discoverability gap |
| Preserve semantics and row identity through reorder | `semantic_bind`, `Semantic_ID`, stable `ui.key_u64` | Yes | Seeded positional IDs failed; stable data keys fixed them | Keep stable-key guidance next to reusable component examples | My implementation error |
| Inspect a real native window and save screenshots | CUA native app screenshot; host `screencapture` | Review was possible; persistence was not | No screenshot-file workaround used | Run this capture in an environment with a writable native screenshot target | Validation environment |
| Add motion to this filter | `ui.motion`, reduced-motion examples | Not needed | No motion added; toggles remain immediate | None | Deliberate scope choice |

No concrete public API deficiency was found, so no runtime issue or API request
was opened from this trial.

## Coordination

- **#214:** The skill points to the existing gallery, AliKit, public recipes,
  complete component examples, and tests. It adds no AI-only runtime layer and
  follows the two-consumer rule. This is ready for #214's documentation and
  copyability review.
- **#261:** Keep the independent-consumer evaluation open. This single-author
  trial demonstrates that existing APIs can build the component and catch the
  seeded defect, but it cannot establish that another author or agent benefits
  from the skill. Avoid API expansion until that evidence exists.
