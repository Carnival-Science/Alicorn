# #347: Button looks that components own

**Decision: GO.** A component declares its appearance as a named value, the application's
theme may replace it, and neither needs to know what else is in the program. The numbered
variants `Custom_1` to `Custom_8` are removed. They were never in a release.

## The problem

[#245](issue-245-composable-styles.md) gave applications eight numbered variants. Punks used
all eight, and Kit could use none: a package cannot claim a number without knowing the
application. Eleven Kit packages use `presentation=.Custom` instead and paint every state
themselves, or do not. Tree View drew no hover, selection or focus at all, and Punks had
added a focus ring to it by hand.

## What was measured first

| | |
| --- | --- |
| `Button_Recipe` | 1,176 bytes |
| Describing one unchanged button, 1,000 of them | about 220 ns |
| `Node`, budget 2,048 bytes | 2,040 bytes |

So 5% of a button is 11 ns. That excludes copying a recipe or comparing one for each use,
and leaves a node 8 bytes.

## Representations compared

| Candidate | Result |
| --- | --- |
| Enum slots | The baseline. Ownership is the problem, not speed. |
| Pointer to a shared definition | Rejected. A package-scope initializer has no context and cannot allocate, and a retained pointer would bring lifetimes into the API. |
| Look ID in each node | Rejected. 8 bytes per node and a search for every paint. |
| Value at the call, index in the node | **Chosen.** |

`Button_Look` holds an ID, a signature, the name and the recipe. Odin passes it by reference:
three calls deep it cost what a pointer does (2.5 ns each). The ID and the signature are
hashes made once, before `main`. For each button the Runtime looks the ID up and compares the
signature, which is two integers. The first use copies the name and recipe, and the node keeps
a 16-bit index beside its variant. `Node` and `Description` did not grow.

The signature covers the recipe field by field, without the padding between fields. It is how
two declarations of one name are told apart without comparing names in every description.

A theme's `button_looks` is a list that is searched in order when a button is resolved or
painted, not when it is described. It was fast enough with every size measured below, so there
is no index to keep in step.

## Results

[`benchmarks/button_looks`](../../benchmarks/button_looks/main.odin), eight alternating runs of
the revision before (`b5f703ad`) and after, on one Windows PC. Nanoseconds per button, median;
the change is the median of the eight pairs. "Own" is eight looks used in turn, against eight
numbered variants.

| Turn | Buttons | Built-in | Own |
| --- | --- | --- | --- |
| Describe, nothing changed | 1,000 | 218 → 222 (+1.4%) | 218 → 221 (+1.5%) |
| Selection moves | 1,000 | 228 → 228 (−0.2%) | 227 → 228 (+0.2%) |
| Pointer moves | 1,000 | 244 → 245 (+0.2%) | 245 → 246 (+0.4%) |
| Theme replaced | 1,000 | 2,097 → 1,053 (−50%) | 2,098 → 1,060 (−50%) |
| Describe, nothing changed | 10,000 | 611 → 631 (+1.8%) | 600 → 613 (+2.4%) |
| Selection moves | 10,000 | 612 → 612 (−0.7%) | 602 → 620 (+2.7%) |
| Pointer moves | 10,000 | 752 → 675 (−11%) | 680 → 712 (+4.3%) |
| Theme replaced | 10,000 | 3,224 → 2,167 (−32%) | 3,222 → 2,173 (−33%) |

The limits were 3% for built-in buttons and 5% for looks. Runs with 10,000 buttons varied by
several percent, so read those rows as "no large change". Allocations per turn are the same.

A `Style_Theme` went from 18,872 to 9,480 bytes, which is why replacing one costs less. A theme
with 64 overrides, the used ones last, added about 1% to a description and 9% to the repaint
after a theme change.

A paint-only override lays nothing out and shapes no text, and focus, a held press and the
node survive a new look, a new theme and a change back to a variant. These are tests in
`runtime/button_look_test.odin`. `tests/fixtures/button_looks` puts both Kit components, two
components with the same local name, seventeen application looks and three themes in one
window.

## What moved

**Punks.** Eight looks with names, declared from one base recipe. Of 65 review captures, 61 were
identical to the version before, counting one that only matched when both were taken again.
Three are caught in motion and also vary between runs of one version. The last, `search`,
varied in both versions and then matched in six repeats of each. The hand-made focus ring of
its folder tree is gone. It had been drawn 7 units out of place; the look draws it on the row.

**Palette rows.** Three surfaces for each row became none; the owner paints. The hover tint
stopped 8 units short of the right edge and now fills the row. The highlight is 2 units
taller, so rows touch.

**Tree View.** Rows now show hover, selection and keyboard focus.

## Kit

| Package | Now | Why |
| --- | --- | --- |
| `palette_parts`, `tree_view` | A look, `presentation=.Surface` | One surface with the usual states, under content of their own |
| `menu`, `sidebar` | Unchanged | Rows of the same shape. Candidates, one at a time, with captures |
| `radio_group`, `data_grid`, `table_core`, `icon_picker` | Unchanged | Several surfaces for one owner, or cells whose background is the row's |
| `segmented`, `xy_pad`, `number_field` | Unchanged | They draw and move their own parts |

`.Surface` is new because neither existing presentation fits a row: `.Default` also draws the
label, and `.Custom` draws nothing.

## Limits

- An override replaces the whole recipe. There is no merging and no inheritance; derive a
  recipe with a procedure.
- A look's default cannot change while a Runtime uses it. That is reported. Change it in the
  theme.
- A Runtime keeps every look it has met, at most 1,024.
- JSON themes cannot author overrides. They still cover the six built-in variants.
- Checked on Windows. The packages compile for WebAssembly, Linux and macOS but the tests did
  not run there.
