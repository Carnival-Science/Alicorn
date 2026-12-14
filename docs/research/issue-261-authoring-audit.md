# Authoring audit for new and existing users — issue #261

Adversarial review, 2026-12-09, against `master` at `121c08b1`. It asks the
[#261](https://github.com/Carnival-Science/Alicorn/issues/261) question directly:
can someone build and change a real Alicorn interface without learning private
retained-runtime machinery? This record ranks the friction found and separates
what was reproduced from what was read in code.

> **Status, 2026-12-13:** completed. The friction below was fixed in #301–#310 and
> checked by the [third #308 trial](../validation/issue-308-independent-trial-3/README.md).
> The text is the audit as written on 2026-12-09.

**Answer today: not reliably.** The most ordinary composition mistakes fail
silently. The flagship application and the canonical examples reach into
private Runtime state. Existing applications break on upgrade.

## Method and limits

- **Applications read:** every Odin consumer in the maintainer's `~/dev`, the
  19 examples, and AliKit at `58e8e01`.
- **Probes:** a small app built from the public docs only, outside the
  repository, using `tools/test.sh` and `tools/run.sh` from the consumer path.
  Its tests probe identity, layout scopes and invalidation through `testui`.
- **Upgrade check:** each consumer's non-test code was compile-checked against
  current `master`.
- **Not an independent trial.** The reviewer is an agent with repository
  history, so this is not the newcomer evidence #261 asks for. It names the
  traps such a trial should be built around.
- **Stale copies.** The `~/dev` copies of Scratchpad (last commit 2026-11-06) and
  Punks (2026-11-09) may lag their upstream branches.
- **Not covered:** Windows, IME, screen readers and visual review.

| Application | Non-test Odin lines | `ui.*` calls | `alicorn.*` calls | `invalidate_root` | Pinned Alicorn |
|---|---|---|---|---|---|
| Scratchpad frontend | 27,784 | 0 | 1,504 | 299 | `6a5a1040`, 790 commits behind |
| Acetate | 7,904 | 74 | 530 | 27 | vendored |
| Punks standalone | 2,167 | 129 | 161 | 8 | `38205de0`, 751 commits behind |
| alicorn-scope | 2,836 | 0 | 263 | 11 | September 2026 |
| alicorn-history | 2,647 | 0 | 139 | 9 | September 2026, vendored |
| alicorn-monitor | 1,113 | 0 | 115 | 3 | September 2026, vendored |
| AliKit | 17,905 (with tests) | | | | `58e8e01` |
| Examples 01–19 | 17,551 | 873 | 1,366 | 58 | in tree |

## Friction ledger

Ranked by how often an ordinary author meets the problem and how bad the
outcome is. **Reproduced** means the probe or compile check showed it;
**read** means it was established from source.

### 1. Repeated identity silently deletes UI — critical, reproduced

Identity is parent plus call site, with an optional key. Any second
declaration at the same site under the same parent is dropped: `emit` returns
`0` and the widget never exists. Three ordinary shapes trigger it:

```odin
for item in app.items { ui.button(ctx, item.name) }   // only the first appears

labeled_toggle(ctx, "Autosave", &app.autosave)       // appears
labeled_toggle(ctx, "Spellcheck", &app.spellcheck)   // silently missing

ui.button(ctx, "One", key=ui.key_string("same"))
ui.button(ctx, "Two", key=ui.key_string("same"))      // silently missing
```

- **How it surfaces.** The runtime builds a good message ("Repeated widget
  identity … Add `key=item.id`") and sets `rt.hard_error`.
- **Who sees it.** Only the opt-in visual inspector shows that message. A
  native `ui.run` app printed nothing and kept rendering one button.
  `testui.open` returned `.Ok` and `last_turn_diagnostic` omitted it, so a test
  suite passes over a broken screen.
- **Docs say otherwise.** The guide says ambiguous declarations "fail with
  Repeated widget identity". To an author they do not fail.
- **Why it ranks first.** A helper procedure called twice is the first
  abstraction every newcomer writes.

### 2. Hello World teaches the wrong identity rule — high, read

[Getting Started](../getting-started.md), the
[consumer guide](../consumer.md) and [`01_hello`](../../examples/01_hello/main.odin)
add `key=ui.key_string("hello.increment")`, saying a key keeps identity "when
its label changes".

- Labels never take part in identity. An unkeyed button keeps its node when its
  label changes.
- The README's Hello World omits the key, so the two first examples disagree.
- The rule a newcomer actually needs, that repeated call sites need keys, is
  absent from the first page, and that is the mistake in item 1.

### 3. `testui` disagrees with `ui.run` and cannot see text — high, reproduced

- **Clicks.** After a click, `ui.run` runs a corrective description
  (`Correct_After_Interaction`). `testui.click` does not, so the Getting Started
  counter still reads "Count: 0" in a test after `app.count` became 1.
- **Text queries.** `testui.Query` matches role, name and key. Static text
  carries its content in `value` with an empty name, so a test cannot find
  visible text by what it says.
- **Errors.** `testui` reports `.Ok` while the Runtime holds a hard error
  (item 1).
- **Scratchpad leakage.** The public `testui.Key` enum contains
  Scratchpad-specific commands: `Open_Repository`, `Workspace_Search`,
  `Workspace_Rename` and `Fit_Selection`.

### 4. Wrapping a layout scope silently flattens layout — high, reproduced

`section :: proc(ctx) -> bool { return ui.panel(ctx, padding=12) }` compiles.
The panel closes when `section` returns, and its "children" lay out as siblings
of the panel. In the probe, text moved from the panel's padded origin (20, 20)
to the column origin (8, 32), with no diagnostic.

- The guide documents this (#206). Documentation is the only defense, and it
  sits in the first section, beside a description of Odin's
  `@(deferred_in_out)` attribute.
- At application scale, authors avoid the documented style. Scratchpad uses 85
  explicit `container_begin`/`container_end` pairs and zero `ui.*` calls, so
  its procedures can own their containers. The public `ui` layer has no
  begin/end form for procedure-structured code.

### 5. Canonical examples need private Runtime state — high, read

#261's acceptance asks for composition "without private runtime access". The
examples meant to teach composition fail it:

| Source | Private access | Public alternative |
|---|---|---|
| `18_composable_select_parts` | `ctx.runtime.pending`, `rt.nodes`, `frame_open`, `rt.style_environment`, `rt.viewport` | partial: `ui.viewport_bounds`, `node_info`; none for pending modals or the style environment |
| `09_retained_motion` | `ctx.runtime.stack[len-1]` to get a row or panel node for `ui.motion` | none from `ui.row`/`ui.panel`, which return `bool` |
| `08_control_gallery` | `ctx.runtime.viewport.w`, `style_environment.accessibility`, `rt.stats`, `rt.text_engine` | `ui.viewport_bounds`; none for accessibility preferences |
| AliKit | `ctx.runtime.viewport`, `style_environment`, `runtime.nodes`, `runtime.display` | as above |
| Punks, alicorn-scope | `rt.focused` | `focused_node` |

Odin has no field privacy. The runtime package has 1,703 non-test top-level
procedures, of which 148 are marked private, and `Runtime` has 226 fields. In
practice the public API is whatever compiles, and the examples model that.

### 6. Invalidation remains a manual duty with no ordinary safety net — medium, read

- **The contract.** Clicks are corrected automatically. Any other mutation
  (worker results, timers, callbacks) needs `ui.invalidate` or
  `invalidate_root`.
- **The failure.** Forgetting it leaves a stale screen; the probe showed zero
  descriptions and no diagnostic.
- **At scale.** Scratchpad calls `invalidate_root` 299 times, about once every
  93 lines, and each call site is a possible stale-UI bug.
- **The checker.** The mutation checker needs a debug build, a define and a
  `begin`/`end` bracket around every mutation. That is more ceremony than the
  call it checks, so it cannot be the ordinary path.
- **What #261 prefers.** It calls for conservative root invalidation, and
  `ui.run` already owns `on_wake`, so the host could invalidate after it by
  default.

### 7. Existing applications break on upgrade, and pins rot — medium, reproduced

- **Release pace.** Four releases from 2026-11-10 to 2026-12-01. The v0.2.2,
  v0.2.3 and v0.2.4 changelog sections alone are about 1,150 lines.
- **Compile check against `master`:**

  | Application | Non-test code | Note |
  |---|---|---|
  | Punks | compiles | |
  | Acetate | compiles | |
  | Scratchpad | compiles | its tests fail: they call internal `host.native_solid_append_rounded_material_surface` and a renamed `Surface_Shape` type |
  | alicorn-scope, alicorn-history, alicorn-monitor | fail | `gpu_surface_update` and `gpu_surface_update_geometry` changed arity, so positional calls now fail with confusing type mismatches across five arguments |

- **Pins rot.** The Alicorn copies vendored by alicorn-history and
  alicorn-monitor no longer compile with the installed Odin `dev-2026-11`,
  because `NS.Application_sharedApplication` and related procedures are
  missing. Pinning does not shield an application from compiler updates.
- **No upgrade help.** No changelog section is a migration guide keyed to old
  call sites.

### 8. The first hour has avoidable cuts — low, reproduced

- **Archive layout.** Getting Started extracts the archive to `alicorn/`, then
  runs `./vendor/alicorn/tools/run.sh`, and never says to move it.
- **Odin pins.** Docs and the skill pin Odin `dev-2026-12`; this machine's
  `dev-2026-11` built everything. The skill also pins Alicorn `d190977c`.
- **Build noise.** `tools/run.sh` printed 12 warnings on a 12-line app. All
  come from Alicorn's own `*_test.odin` files.
- **`--smoke` is not a flag.** `run.sh main.odin -- --smoke` does nothing,
  because `smoke` is a `ui.run` parameter, so a first smoke run never exits.
- **Guide ordering.** The guide's first section covers slider
  semantic-request queues, `on_wake` semantics and deferred attributes before
  state and layout.

## First-principles review

**Call-site identity is right, but its failure mode is wrong.** Implicit
identity by call site keeps the common case keyless. A collision under it,
though, is always a programming error, never a runtime condition to tolerate.
An error that drops UI must be loud by default:

- print once to stderr in debug builds;
- make `testui` fail the turn;
- optionally draw a visible placeholder.

Positional recovery stays rejected, as the guide says, because it would hide
the reorder bug.

**One authoring layer should be enough for a large application.** The `ui`
layer is the documented default. The largest application uses none of it, and
the examples mix both layers freely. If `ui` cannot express procedure-owned
containers, node handles for motion, or theme and accessibility reads, authors
graduate to the runtime layer and its private fields. Those three gaps are
small, and closing them would let the default path scale.

**The test harness is part of the API.** A harness that passes broken screens
and differs from the host on clicks teaches the wrong model faster than the
docs can correct it. `testui` should run the host's correction policy, surface
hard errors as a failing status, and query text by value. App-specific keys
belong in the application's own bindings.

**Stability is a feature old users pay for.** A month-old pin is 750 commits
behind and needs source changes. A deprecation window for public signatures,
plus a migration note per release, would cost less than every consumer
rediscovering each break.

## Recommendations, in order

1. **Make repeated identity loud.** Debug-build stderr from `ui.run`, a failing
   `testui` status, and the guide corrected to describe what the author sees.
   Add the helper-called-twice case to the first identity example.
2. **Fix Hello World's lesson.** Drop the label-change rationale, and show one
   loop with `key=item.id` and one reusable helper with `ui.key_scope`.
3. **Align `testui` with `ui.run`.** Corrective description after clicks, text
   queries by value, hard errors as failures, and Scratchpad keys removed from
   the public enum.
4. **Close three public gaps** so examples stop reading Runtime fields:
   - a node handle from scoped containers, for example `ui.row_id`;
   - a public read of the style environment and accessibility preferences;
   - explicit `ui.begin_*`/`ui.end_*` forms for procedure-structured code.

   Then remove the private reads from examples 08, 09 and 18.
5. **Invalidate after `on_wake` by default** in `ui.run`, with an opt-out for
   region-based applications.
6. **Adopt an upgrade policy:** deprecate before changing public signatures,
   and write a migration note per release. Re-check the `~/dev` consumers
   against each release.
7. **First-hour fixes:** archive placement, one Odin pin, quiet application
   builds, a `--smoke` flag or note, and the guide's first section reordered.

## What the #261 trial should test

An independent newcomer or matched-budget agent trial should be scored on:

- a helper called twice;
- a keyed list that reorders;
- a component wrapped in a procedure;
- a worker result adopted without invalidation;
- a test asserting visible text after a click.

These are the traps above. A trial that avoids them by following an example
closely would not show whether the default path is safe.

## Reproduction

The probe package used `testui.open` with the render procedures in this record,
then read `alicorn.semantic_snapshot`, `alicorn.node_info` and `rt.hard_error`.

| Probe | Observed |
|---|---|
| Unkeyed loop of three buttons | One Button semantic |
| Helper called twice | One Checkbox, `hard_error = true`, status `.Ok` |
| Duplicate explicit key | One Button |
| Wrapped `ui.panel` | Children at (8, 32) instead of (20, 20) |
| Mutation without invalidation | Zero descriptions on the next turn |
| Click on the Getting Started counter in `testui` | Label still "Count: 0" |

## 2026-12-10 — second independent trial

The second archive-only Luna authoring and maintenance trial is recorded in the
[dated #308 report](../validation/issue-308-independent-trial-2/README.md),
including its frozen source archive, both maintained source snapshots, hidden
acceptance tests, raw logs, hosted CI, and failure classifications. Both apps
passed their own tests and reached zero TestUI work at idle; independent replay
still found compact-layout visibility and menu/dialog composition failures.
The result is **NO-GO** to close #308 or #261. #307 is completed and closed.
