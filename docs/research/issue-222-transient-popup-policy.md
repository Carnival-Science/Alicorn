# Issue #222/#224: transient popup policy

Date: 2026-11-30  
Scope: Alicorn runtime and Example 18, with the AliKit Command Palette and Menu sources cited by the issues as adjacent consumers. The bounded runtime policy and its two in-repo consumers are implemented; AliKit is documented as a prospective consumer, not changed in this pass.

## Status and prerequisite

[#222](https://github.com/Carnival-Science/Alicorn/issues/222) and [#224](https://github.com/Carnival-Science/Alicorn/issues/224) are open. The cited [#218](https://github.com/Carnival-Science/Alicorn/issues/218) pilot recorded a NO-GO on shared behavior extraction because the consumers had different item models and text-routing paths; its [completion comment](https://github.com/Carnival-Science/Alicorn/issues/218#issuecomment-7066485282) also says to extract only with demonstrated consumers.

The roving-focus prerequisite **has landed**. [#225](https://github.com/Carnival-Science/Alicorn/issues/225) is closed as completed; commit `1ff9c30` is an ancestor of this checkout and `origin/master`. [`Roving_View` and `roving_propose`](../../runtime/roving.odin#L3-L17) are pure index policy: callers retain focus/selection state, reveal, activation, and invalidation ([proposal contract](../../runtime/roving.odin#L172-L210)). Example 18's `select_parts` uses it with `wrap=true` ([`select_parts_roving_view` / `select_parts_move_active`](../../examples/18_composable_select_parts/select_parts/select_parts.odin#L290-L330)); testui has list/grid checks, including positive and negative controls ([`Pattern_Roving_Config`](../../testui/pattern_checks.odin#L204-L227), [`test_pattern_check_roving_grid_conforms`](../../testui/roving_pattern_test.odin#L304-L344)). The #225 completion comment records AliKit `icon_picker` as another adopter ([comment](https://github.com/Carnival-Science/Alicorn/issues/225#issuecomment-7067971558)). This clears the prerequisite; it does not establish that a popup controller should be extracted.

## Verified policies

| Surface | Current interaction policy | Ownership boundary |
|---|---|---|
| Stock `Select` | Up/Down wrap and skip disabled options; Home/End choose first/last enabled; Activate chooses the active option; Cancel closes. Tab/Shift+Tab closes and traverses ordinary focus. Type-ahead is bounded, case-insensitive Unicode prefix matching over enabled options. | Runtime owns its transient overlay by reusing `Context_Menu` state; Select adapts options to common roving and type-ahead policies, then returns a controlled selection proposal. See [`select_handle_key`, `select_handle_tab`, `select_typeahead`](../../runtime/select.odin#L578-L644). |
| Example 18 `select_parts` | Same list movement shape through the landed roving model; Return/Space activates; Escape closes; Tab/Shift+Tab closes and traverses after reconciliation. It adapts its option groups to the common bounded type-ahead policy and generic text-input path. | The example owns its state, modal overlay/scope, outside-click handling, focus timing, and virtual reveal. See [`select_parts_process_input` through `select_parts_text_key`](../../examples/18_composable_select_parts/select_parts/select_parts.odin#L545-L638) and the [composition map](../../examples/18_composable_select_parts/README.md#L52-L75). |
| Alicorn Command Palette support | Alicorn provides the normalized `.Open_Command_Palette` key and generic interaction-scope/text-preemption facilities; the built-in overlay dispatcher is explicitly for stock Select and Context Menu ([key vocabulary](../../runtime/application_input.odin#L6-L34), [overlay dispatch](../../runtime/application_input.odin#L197-L212)). There is no Alicorn runtime Command Palette component in this checkout. | The current adjacent implementation is AliKit's [`command_palette`](https://github.com/samanshaiza004/alicorn-kit/blob/58e8e0166d8e3f2fc414326ca7fc92c362cfb033/command_palette/command_palette.odin#L316-L401): Up/Down moves a stable-ID selection through visible matches, Return activates, and Escape or the open-palette key closes. Its text field edits a query; [`palette_model.filter`](https://github.com/samanshaiza004/alicorn-kit/blob/58e8e0166d8e3f2fc414326ca7fc92c362cfb033/palette_model/model.odin#L73-L100) does multi-token ASCII-folded substring search. That is search/filtering, not Select-style type-ahead. The palette focuses the query, restores prior focus after the modal retires, and reveals the moved result ([scope/build](https://github.com/samanshaiza004/alicorn-kit/blob/58e8e0166d8e3f2fc414326ca7fc92c362cfb033/command_palette/command_palette.odin#L509-L570)). |
| Anchored Dropdown/Menu | AliKit's [`menu`](https://github.com/samanshaiza004/alicorn-kit/blob/58e8e0166d8e3f2fc414326ca7fc92c362cfb033/menu/menu.odin#L467-L581) wraps Up/Down over enabled non-separator rows, supports Home/End, Return/Space, Escape, outside dismissal, and active-row reveal. It can keep open after selection. | It uses an AliKit stable-key selection model, a modal interaction scope, and after-frame panel/trigger focus ([selection and focus](https://github.com/samanshaiza004/alicorn-kit/blob/58e8e0166d8e3f2fc414326ca7fc92c362cfb033/menu/menu.odin#L254-L390)). It is separate from Alicorn's runtime `Context_Menu` path. |
| Alicorn `Context_Menu` | Up/Down wrap among enabled **direct Button children**; Home/End choose the first/last such child; Activate invokes the focused item's one-shot action; Cancel closes. Other keys are consumed. Outside pointer-down closes, consumes the event, and restores the supplied/current focus owner. | Runtime owns retained-node focus, placement, dismissal shielding, and action handoff ([focus/navigation](../../runtime/context_menu.odin#L96-L138), [direct-child/key policy](../../runtime/context_menu.odin#L304-L368), [outside-click handling](../../runtime/input.odin#L533-L567)). Its enabled-item navigation now uses `Roving_View`. The key enum has no Tab case; host dispatch special-cases Tab only for Select, otherwise Context Menu receives `.Other` ([dispatch](../../runtime/application_input.odin#L197-L212), [`Context_Menu_Key`](../../runtime/runtime.odin#L1840-L1848)). |
| Alicorn `Menu` | `runtime/menus.odin` describes host-native menu items, submenus, shortcuts, and enabled-command matching. It is not an in-window dropdown interaction controller ([model](../../runtime/menus.odin#L5-L61), [shortcut/enabled matching](../../runtime/menus.odin#L103-L168)). |

## Shared behavior and intentional differences

- The verified common list policy is enabled-item navigation: wrap and skip disabled/non-actionable rows; Home/End are endpoints for Select, `select_parts`, AliKit Menu, and Context Menu. Command Palette uses wrapping Up/Down but has no Home/End branch in its key handler. The same outcome is implemented over different identities and focus models: indices/keys in Select and `select_parts`, stable IDs in palettes, and retained child nodes in Context Menu.
- Enter/Return accepts and Escape cancels across these popup examples, but the action result and focus owner differ. Context Menu keeps actual retained focus on direct buttons; Command Palette keeps focus in its query field; AliKit Menu focuses its panel while tracking an active row; Select and `select_parts` focus the active option.
- Outside dismissal is a shared user-visible outcome, not a shared controller: Context Menu consumes/shields the pointer through runtime state; the userland components inspect events delivered to their own modal scopes. Focus restoration also has distinct owners and after-frame timing.
- Stock Select and `select_parts` now share bounded prefix storage, Unicode-lowercase matching, disabled-item skipping, wrapping, and prefix-restart behavior. Their text delivery and timing remain different. Palette query filtering is a separate feature; neither AliKit Menu nor Context Menu has this prefix behavior. Reveal likewise remains owner-specific (`scroll_region` versus `virtual_list_ensure_visible`).
- Tab is deliberately not one universal popup action: Select has an explicit focus-traversal path; `select_parts` closes and traverses after reconciliation; Context Menu consumes the generic key. AliKit Command Palette and Menu do not register Tab in their popup key scopes, so their sources do not establish a shared close-on-Tab policy.

## Implementation decision

The implementation extends the already-public `Roving_View`; it does not add a
second popup state machine. Built-in Select and Context Menu now use the same
wrap, disabled-item skip, and endpoint movement procedures that `select_parts`
already used. Context Menu projects retained order through an enabled-item
predicate that admits only active, focusable direct Button children, preserving
its existing ownership boundary and its special initial focus on a Select's
current option.

For #224, `runtime/transient_popup.odin` adds `Popup_Item_View`,
`Popup_Typeahead_State`, and allocation-free prefix matching/input/reset
procedures. Built-in Select and `select_parts` adapt their current item models
to this view. The helper owns only the bounded prefix buffer and index lookup;
each consumer still applies focus, reveal, invalidation, and activation.

One behavior is intentionally normalized: stock Select restarts a failed
accumulated prefix only when the latest committed text itself matches an
enabled item. Before this change, `select_parts` restarted after every failed
extension. It now follows the stock Select rule, retaining normal
multi-character search while avoiding a prefix that cannot identify an item.
Unicode matching lowercases code points but does not normalize canonically or
perform locale-aware collation.

The shared boundary stops at item policy. Open/close, anchoring, input scopes,
outside-click shielding, Tab traversal, focus restoration timing, identity, and
scroll reveal remain owner-specific. Built-in Select and Context Menu share
the retained Context Menu layer; `select_parts` uses its modal overlay and
after-frame focus repair. Command Palette's filtered/fuzzy query is search, not
prefix type-ahead, and no AliKit source was changed.

## Validation and correctness follow-up

Follow-up review found two issues and fixed them without widening the
abstraction:

- When the 64-byte query buffer was full, `popup_typeahead_input` returned
  before trying a valid prefix restart. It now tries the restart even when an
  appended complete UTF-8 code point cannot fit. If neither append nor restart
  can be accepted, it preserves the old bytes and length.
- Stock Select previously deferred applying a match until description, so an
  activation delivered before that description used the prior active item.
  `select_parts` applied the match immediately but replayed the pending prefix
  before a queued key, advancing twice among duplicate matches. Both consumers
  now apply each successful match exactly once; their pending flags request
  only fresh-description reveal. Unmatched or capacity-ignored input does not
  move focus during reconciliation.

The former `select_parts_text_has_prefix` test target had been removed during
the extraction. Its tests now exercise the shared `popup_typeahead_match`
through the component's item projection, so the Example 18 test package no
longer references an undeclared symbol.

Added runtime coverage exercises case-insensitive Unicode matching, duplicate
prefix cycling and wraparound, disabled and empty collections, stale active
indices, successful and unsuccessful restarts, exactly 64 bytes, split
multibyte boundaries, restart after capacity exhaustion, reset/reuse, and a
tracking-allocator assertion that the policy makes no allocations. Consumer
regressions cover input followed by activation before another description,
batched duplicate-prefix cycling, dynamic disabling of the active item,
capacity-ignored input, and popup close/reopen reset.

Local validation:

| Command | Result |
| --- | --- |
| `odin test runtime` | Passed (575 runtime tests). |
| `odin test examples/18_composable_select_parts` with the pinned Alicorn and AccessKit collections | Passed (16 tests, including TestUI consumer parity). |
| `odin test examples/18_composable_select_parts/select_parts` with the pinned collections | Passed (5 component tests). |
| `CLANG_MODULE_CACHE_PATH=/private/tmp/alicorn-clang-modules ./tools/test.sh` | AccessKit ABI/consumer checks, foundation tests, native entry compilation, runtime tests, and font tests passed. The script then stopped when the macOS SDL3 host test could not load the absent `libwgpu_native.dylib`; its binary also reports an OS 28.0 build target newer than this host. Remaining native host checks and tail checks were not reached. |
| `git diff --check` | Passed. |

AliKit's Command Palette and Menu remain separate consumers with their own
tests. The Context Menu's retained-order scan over unrelated nodes also
remains a performance follow-up; it is unchanged by this correction.

The full script's native-host failure is an environment dependency issue, not a
type-ahead assertion: this checkout has no `vendor/wgpu` runtime library, and
the generated host-test executable cannot run without a compatible macOS
`wgpu_native` dylib. No dependency was installed or changed to work around it.
