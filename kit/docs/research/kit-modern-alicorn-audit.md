# Kit audit against modern Alicorn capabilities

Audit of the consolidated `kit/` packages against the Alicorn master revision in
this checkout (`2fc26a85`). Scope: semantic roles, `testui` pattern checks,
public interaction/status primitives, layout/style contracts, and the unified
component catalog.

## Capability baseline checked on master

| Capability | Status on this checkout |
| --- | --- |
| `.Radio_Group`, `.Table`, `.Data_Grid` semantic roles and TestUI pattern kinds (#238) | Present; `.Radio_Group`, `.Table`, and `.Data_Grid` checks wired in this audit |
| `.Grid` / `.Grid_Cell` semantic roles (#242) | Present; the v1 `.Data_Grid` pattern still uses the `Table` role carrier |
| `.Menu` collection support (#241) | Present; Menu now publishes a real `Menu` collection |
| Per-region `scrollbar_thumb_role` (#242) | Present; exposed through `scroll_area.Recipe` |
| Runtime-owned focused Scroll_Region keys and `Scroll_View` paging actions (#242) | Present; Scroll Area no longer installs a second key controller |
| Modal focus entry/restoration (`ui.initial_focus`, runtime lineage) | Present; Dialog uses `ui.initial_focus` and no longer saves an opener retry |
| `semantic_live_region` (#239) | Present; Notices cards and Dialog Alert publish live policies |
| `notice_set_presentation` and `runtime_monotonic_now_ns` (#239) | Present; re-exported as `notices.set_presentation` and `notices.now` |
| Fit-content composition (#240/#276) | Present in layout boundaries; Scroll Area still computes its bounded viewport for fixed Columns |
| `semantic_numeric_range` | Already used by Progress |
| `focusable_descendants` (#241) | Public; not needed by a Kit component after runtime modal focus restoration |

## Component audit

| Component | Capabilities adopted | Stale workarounds/claims removed | Pattern coverage |
| --- | --- | --- | --- |
| `radio_group` | Active radio owner is the single focusable Tab stop; semantic `Focus` moves roving identity; reduced `Focus` action advertised only on the active radio; `semantic_collection_item` remains | Removed "no Radio_Group pattern" claims and root-focus ownership workaround | `.Radio_Group` positive run in `radio_group_parts_test.odin` |
| `progress` | Already used `semantic_numeric_range`; no gap found | Removed stale revision pin note from catalog compatibility section | No pattern kind for non-interactive progress |
| `segmented` | Uses `Tab_List`/`Tab` collection and shared selection; no gap found | Removed old pin notes; completed 11-section catalog page | No pattern kind (`Roving_List` requires `List_Box`); explicit drives retained |
| `notices` | `semantic_live_region` for inline cards; `set_presentation` bridge; `now(rt)` clock; runtime action validation retained | Removed "toast card is not replaceable/no live-region annotation" core-gap claims | No notice pattern kind; explicit assertions incl. hook and live policy |
| `sidebar` | Already adopts `.Roving_List` pattern in wrapper and parts tests | Kept the recorded runtime Focus-action core limit; removed old pin notes | `.Roving_List` (existing positive runs) |
| `menu` | Real `.Menu` collection with actionable `Menu_Item` positions/count and item parenting; nested groups remain `Menu` sections | Removed all `#241` "runtime rejects .Menu" comments, docs, and test assertions | No menu pattern kind; explicit drives retained |
| `table` | `.Table` static contract verified by `pattern_check` (rows, header, cells, counts) | Removed "no static-table pattern" claims and clarified no managed focus owner | `.Table` positive run in `table_test.odin` |
| `data_grid` | `.Data_Grid` positive check over a fully realized headerless fixture; enabled cells publish `Press`/`Focus` and are focusable; active cell owns focus with root fallback; collection `selected_id` names the selected cell | Removed stale "no Grid role / no data-grid pattern" claims; recorded the `#242` Grid-role vs `#238` Table-carrier mismatch | `.Data_Grid` positive run in `data_grid_test.odin` |
| `dialog` | Alert uses `semantic_live_region(.Assertive)` on the Dialog; `ui.initial_focus` nominates primary/first-action/panel; runtime modal focus restoration replaces manual opener retry | Removed manual restore state/after-frame path, stale `Semantic_Node_Description` live workaround, and old pin/fit-content claims | `.Modal_Dialog` positive run (existing) |
| `scroll_area` | Removed duplicate interaction key scope; runtime handles focused-region arrows/Page/Home/End; per-region `scrollbar_thumb_role` added; Scroll_View paging actions documented/tested | Removed "runtime does not bind keys" and "no per-node scrollbar color override" claims; clarified fixed-Column fit-content computation | No pattern kind for Scroll_View; explicit assertions incl. paging actions |
| `icon_picker` | Already uses `.Modal_Dialog` and `.Roving_Grid` pattern checks | Removed old revision pin note from catalog | `.Modal_Dialog` + `.Roving_Grid` (existing positive runs) |
| `palette_parts` | List_Box roving result list remains compatible; no new role gap | Removed old pin note and stale revision wording | No palette-result pattern kind; explicit drives retained |
| `command_palette` | Modal + List_Box semantics; no new role gap | Corrected docs that falsely claimed a `.Modal_Dialog` pattern run; removed old pin note | Explicit drive assertions; Dialog/Icon Picker own the `.Modal_Dialog` runs |
| `tree_view` | Tree/Tree_Item semantics and model; no new pattern kind | Removed old pin note and "this revision" wording | No tree pattern kind; explicit drives retained |
| `selection` | Pure policy package unchanged | None | Pure unit tests |
| `table_core` | Shared cell description now carries actions for Data Grid cells | Removed shared-helper limitation (actions parameter added) | Exercised by Table and Data Grid pattern runs |
| `theme_contract` | Theme role validation unchanged | None | Unit tests |

## Catalog completion

All 14 user-facing Kit packages have catalog pages under `/components/` with the
11-section standard: Runnable example/Examples, Responsibility split, Package
example and source-copy recipe, Parts and identities, Styling, motion, and
theme, Keyboard and accessibility contract, Conformance tests, API reference,
Limits, Compatibility, and Source map. Dialog and Scroll Area were rewritten
from shorter legacy layouts; Table and Data Grid now state the static vs
interactive split and the `.Table` vs `.Data_Grid` pattern distinction; pin
notes were replaced with the unified one-checkout compatibility statement.
Previews are authored SVG references; no committed desktop capture assets
changed.

## Validation

- `python kit/tools/validate_registry.py --root .` — PASS (14/14 components,
  5 supporting packages, 14/14 copy recipes).
- `./kit/tools/test.ps1 -Odin C:\odin\odin.exe` — all Kit packages and examples
  compiled and passed.
- `./tools/test.ps1 runtime`, `testui`, `ui` — passed (816, 230, 118 tests).
- `cd kit/website && npm ci && npm run build` — 19 pages built; internal link
  crawl of `dist/` found 658 links, 0 missing.
