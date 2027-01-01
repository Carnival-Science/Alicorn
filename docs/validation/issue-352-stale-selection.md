# Issue #352: stale Selected controls after removal

## Root cause

The stale `Selected` control came from the **runtime semantic retention path**,
not from the AccessKit projection or its tree update contract. The platform
adapter already removes semantic IDs reported in `removed_ids` and republishes
parents whose child list changed (`host/sdl3/accessibility/projection.odin`).

Three runtime behaviors retained or leaked the removed item:

1. `runtime/semantics.odin:1625` (`semantic_retire_node_id`) preserved any
   retired visual entity that carried `.Selected` or `.Current`, regardless of
   whether it was an explicitly logical collection item. An ordinary selected
   radio/button (such as Punks' "similar sounds" choice strip) therefore became
   a detached semantic entity with `visual_node = 0` and stayed in snapshots
   forever, accepting logical actions.
2. The preservation block called `semantic_node_set` (`runtime/semantics.odin:1677`),
   which stamped the row with the current frame's touched collection generation
   (`runtime/semantics.odin:524-527`). A filtered-out selected collection row
   was therefore treated as part of the current working set and survived
   `semantic_prune_touched_collections` for that revision instead of being
   removed immediately.
3. `semantic_node_remove` (`runtime/semantics.odin:618-625`) deleted the entity
   without clearing a collection's `selected_id`/`current_id` or the semantic
   focus identity naming it; `semantic_prune_touched_collections` also kept a
   semantic-focus child when its collection had disappeared. Closing a selected
   collection could likewise preserve both the collection and its realized
   selected row because collection retention only checked that the selected
   child existed, not that it was a logical (virtual) member.

## Failing regression (committed before the fix)

Added `runtime/semantic_stale_selection_test.odin` with five tests that failed
on master `8395a08e` (and pass after the fix):

- `test_removed_selected_control_leaves_semantic_snapshot_and_focus`
- `test_filtered_selected_collection_row_is_removed_not_retained_selected`
- `test_removed_selected_control_with_visible_exit_detaches_semantics`
- `test_removing_entity_scrubs_collection_selection_and_focus_references`
- `test_removed_collection_with_selected_realized_row_leaves_no_ghost`

Observed failure mode on master: the removed node stayed in
`semantic_snapshot`, `semantic_node_lookup`, and the latest delta's
`removed_ids` omitted it; the collection kept its dangling `selected_id`;
removal was not scrubbed from semantic focus; and `semantic_action_request`
accepted `.Press` on the removed item and queued an application request. The
same stale entity persisted while a motion-presence exit still painted the
removed button.

`test_reused_key_selected_control_starts_fresh` additionally pins key reuse:
a fresh control described under the same key is not `.Selected` and does not
steal keyboard focus from the surviving row.

## Fix design and the removed-vs-offscreen boundary

`semantic_retire_node_id` now keeps an entity logical only when the application
made it explicitly logical:

- `semantic_collection_virtual_item` / `is_virtual_item` logical entities,
- a realized collection row still named by its live collection's `selected_id`
  or `current_id` (valid offscreen #253 selection/current item), or
- the target of an explicit `semantic_focus_set` identity (application-owned
  logical focus that survives virtualization/LOD unrealization; the app clears
  or retargets it when deleting that entity).

Everything else—including a realized control that merely carries `.Selected`
or `.Current`—is removed with its visual node. A preserved detached entity
keeps its old collection generation, so it participates in the next
`semantic_prune_touched_collections` decision instead of being stamped as newly
described. Detached collections survive only with an explicitly logical
(virtual) selected/current/focused member, and members of a removed collection
are pruned.

`semantic_node_remove` clears `selected_id`/`current_id` references in the
owning collection, republishes that collection, and clears semantic focus when
its entity is removed. Motion presence exits remain presentation-only: the
paint commands linger, while the semantic entity, focus reference, and actions
are gone in the same frame. The AccessKit projection already turns runtime
removals into platform removals; a projection regression now verifies that a
removed selected row leaves no child, selected-item reference, or focus
reference.

Valid offscreen logical selection is preserved and covered by the existing
million-item virtualization tests (`test_virtual_selection_churn_does_not_pin_stale_selected_rows`,
`test_semantic_virtual_collection_horizon_and_pinned_entities`,
`test_detached_collection_keeps_logical_selection_and_drops_incidental_rows`),
plus the Punks selected-row-keeps-its-place test.

## Checks

- `odin test runtime`: 889 passed, 0 failed.
- `odin test ui`: 118 passed, 0 failed.
- `odin test host\sdl3\accessibility` (with AccessKit collection): 45 passed.
- `odin test testui`: 240 passed, 0 failed.
- No pre-existing `test_retained_record_sizes_stay_within_budget` failure was
  observed on this tree.

## Punks restoration

Cloned to a temporary directory and based on Punks `upstream/main`
`27652a6`. Pinned `vendor/alicorn` to this issue-352 branch. In
`punks-standalone/odin/styles.odin`, `key_button` now publishes `.Selected`
for `.Choice` (Radio_Button) controls and keeps `.Checked` for `.Switch`
(Checkbox) toggles. Added
`test_program_choices_publish_selected_and_switches_publish_checked`, updated
the stale rule in `AGENTS.md`, and verified:

- Punks frontend suite (`tools/build.ps1 -Odin <odin> -TestUi`): 62 passed.
- Punks headless smoke with a generated WAV folder: `complete true`.

The Punks change is recorded on branch `semantic/selected-rows` in the Punks
repository.
