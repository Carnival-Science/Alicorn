package alicorn

import "core:mem"
import "core:slice"
import runa "../third_party/Runa"

Semantic_Role :: enum {
	None,
	Window,
	Group,
	Static_Text,
	Button,
	Checkbox,
	Slider,
	Text_Field,
	Text_Area,
	Text_Run,
	Tab_List,
	Tab,
	List,
	List_Item,
	Tree,
	Tree_Item,
	Menu,
	Menu_Item,
	Dialog,
	Tooltip,
	Scroll_View,
	Combo_Box,
	List_Box,
	List_Box_Option,
	Status,
	Alert,
	// Compound-control roles. Radio groups and tables are collections whose
	// items use the ordinary parent/collection fields; a table row and cell
	// nest by naming their owner in item.parent.
	Radio_Button,
	Radio_Group,
	Progress,
	Table,
	Table_Row,
	Table_Cell,
	Table_Column_Header,
	Table_Row_Header,
	// Grid is a collection owner; Grid_Cell identifies logical cells without
	// claiming the stronger static-table semantics of Table/Table_Cell.
	Grid,
	Grid_Cell,
}

Semantic_Live_Announcement :: enum {
	Off,
	Polite,
	Assertive,
}

Semantic_State :: enum {
	Disabled,
	Selected,
	Checked,
	Expanded,
	Read_Only,
	Required,
	Invalid,
	Busy,
	Modified,
	Current,
}

Semantic_States :: distinct bit_set[Semantic_State; u32]

semantic_states_add :: proc(states: Semantic_States, state: Semantic_State) -> Semantic_States {
	result := states
	result += {state}
	return result
}

semantic_states_remove :: proc(states: Semantic_States, state: Semantic_State) -> Semantic_States {
	result := states
	result -= {state}
	return result
}

semantic_states_has :: proc(states: Semantic_States, state: Semantic_State) -> bool {
	return state in states
}

Semantic_Action :: enum {
	None,
	Press,
	Focus,
	Set_Value,
	Set_Text_Selection,
	Replace_Selected_Text,
	Increment,
	Decrement,
	Select,
	Expand,
	Collapse,
	Scroll_Into_View,
	Scroll_Forward,
	Scroll_Backward,
	Dismiss,
}

Semantic_Actions :: distinct bit_set[Semantic_Action; u32]

// Text positions address selectable units in a semantic Text_Run. character_index
// is not a UTF-8 byte offset; adapters translate it using the run's byte lengths.
Semantic_Text_Position :: struct {
	run_id: Semantic_ID,
	character_index: u64,
}

Semantic_Text_Selection :: struct {
	anchor: Semantic_Text_Position,
	focus: Semantic_Text_Position,
	valid: bool,
}

// Semantic_Descriptor travels with a pending application description. Keeping
// it out of Description and Node protects their fixed-size budgets; resolved
// semantic entities live in Runtime.semantic_entities instead.
Semantic_Descriptor :: struct {
	role: Semantic_Role,
	label: string,
	description: string,
	value: string,
	states: Semantic_States,
	actions: Semantic_Actions,
	parent: Semantic_ID,
	is_collection: bool,
	logical_count: u64,
	realized_first: u64,
	realized_last: u64,
	selected_id: Semantic_ID,
	current_id: Semantic_ID,
	collection_id: Semantic_ID,
	collection_index: u64,
	numeric_value: f64,
	numeric_minimum: f64,
	numeric_maximum: f64,
	numeric_step: f64,
	has_numeric_value: bool,
	// For Text_Run, each entry is the UTF-8 byte length of one selectable unit.
	// The entries must be positive and sum to len(value).
	text_run_character_lengths: []u8,
// Editable text roles own the current selection; endpoints refer to Text_Run children.
	text_selection: Semantic_Text_Selection,
	// Live regions are announced without changing keyboard focus.
	live: Semantic_Live_Announcement,
	live_atomic: bool,
}

semantic_actions_add :: proc(actions: Semantic_Actions, action: Semantic_Action) -> Semantic_Actions {
	result := actions
	result += {action}
	return result
}

semantic_actions_has :: proc(actions: Semantic_Actions, action: Semantic_Action) -> bool {
	return action in actions
}

// The reserved namespace is used only for semantic IDs derived from stable
// retained node identities. Applications should use their own nonzero
// namespace when supplying logical IDs.
ALICORN_SEMANTIC_NAMESPACE :: u64(0x414C49434F524E01)
// The second reserved namespace supplies stable generated text-run IDs for
// built-in single-line fields; application code should not publish IDs here.
ALICORN_TEXT_RUN_NAMESPACE :: u64(0x414C49434F525402)

semantic_visual_id :: proc(node: Node_ID) -> Semantic_ID {
	if node == 0 { return {} }
	return Semantic_ID{namespace=ALICORN_SEMANTIC_NAMESPACE, value=u64(node)}
}

semantic_text_field_run_id :: proc(node: Node_ID) -> Semantic_ID {
	if node == 0 { return {} }
	return Semantic_ID{namespace=ALICORN_TEXT_RUN_NAMESPACE, value=u64(node)}
}

Semantic_Node :: struct {
	id: Semantic_ID,
	role: Semantic_Role,
	label: string,
	description: string,
	value: string,
	states: Semantic_States,
	actions: Semantic_Actions,
	parent: Semantic_ID,
	visual_node: Node_ID,
	bounds: Rect,
	has_bounds: bool,
	tree_order: u64,
	is_collection: bool,
	logical_count: u64,
	realized_first: u64,
	realized_last: u64,
	selected_id: Semantic_ID,
	current_id: Semantic_ID,
	collection_id: Semantic_ID,
	position_in_set: u64,
	size_of_set: u64,
	is_virtual_item: bool,
	numeric_value: f64,
	numeric_minimum: f64,
	numeric_maximum: f64,
	numeric_step: f64,
	has_numeric_value: bool,
	text_run_character_lengths: []u8,
	text_selection: Semantic_Text_Selection,
	live: Semantic_Live_Announcement,
	live_atomic: bool,
	// scroll is resolved from the visual Scroll_Region, never authored.
	scroll: Semantic_Scroll,
}

Semantic_Node_Description :: struct {
	id: Semantic_ID,
	role: Semantic_Role,
	label: string,
	description: string,
	value: string,
	states: Semantic_States,
	actions: Semantic_Actions,
	parent: Semantic_ID,
	visual_node: Node_ID,
	bounds: Rect,
	has_bounds: bool,
	tree_order: u64,
	is_collection: bool,
	logical_count: u64,
	realized_first: u64,
	realized_last: u64,
	selected_id: Semantic_ID,
	current_id: Semantic_ID,
	collection_id: Semantic_ID,
	position_in_set: u64,
	size_of_set: u64,
	is_virtual_item: bool,
	numeric_value: f64,
	numeric_minimum: f64,
	numeric_maximum: f64,
	numeric_step: f64,
	has_numeric_value: bool,
	text_run_character_lengths: []u8,
	text_selection: Semantic_Text_Selection,
	live: Semantic_Live_Announcement,
	live_atomic: bool,
}

Semantic_Entity :: struct {
	node: Semantic_Node,
	collection_generation: u64,
}

// Semantic_Update_View borrows the runtime's single most-recent delta. Its
// changed_ids/removed_ids slices remain valid only until the next semantic
// commit or runtime destruction. A consumer with any other base revision must
// request a full semantic_snapshot instead of applying a gap.
Semantic_Update_View :: struct {
	from_revision: u64,
	to_revision: u64,
	keyboard_focus: Semantic_ID,
	changed_ids: []Semantic_ID,
	removed_ids: []Semantic_ID,
	requires_snapshot: bool,
}

Semantic_Request_Kind :: enum {
	Perform,
	Reveal,
}

Semantic_Request_Event :: struct {
	kind: Semantic_Request_Kind,
	id: Semantic_ID,
	action: Semantic_Action,
	text_value: string,
	numeric_value: f64,
	has_numeric_value: bool,
	text_selection: Semantic_Text_Selection,
}

SEMANTIC_REQUEST_QUEUE_CAPACITY :: 256

Semantic_Snapshot :: struct {
	revision: u64,
	keyboard_focus: Semantic_ID,
	// keyboard_focus_indicator_hidden is true when the focused entity is a
	// Text_Field that draws focus through its content; a host that draws its
	// own focus marker omits it.
	keyboard_focus_indicator_hidden: bool,
	nodes: [dynamic]Semantic_Node,
	allocator: mem.Allocator,
}

Semantic_Collection_Handle :: struct {
	id: Semantic_ID,
	generation: u64,
	logical_count: u64,
	selected_id: Semantic_ID,
	current_id: Semantic_ID,
}

semantic_node_from_description :: proc(d: Semantic_Node_Description) -> Semantic_Node {
	return Semantic_Node{
		id=d.id,
		role=d.role,
		label=d.label,
		description=d.description,
		value=d.value,
		states=d.states,
		actions=d.actions,
		parent=d.parent,
		visual_node=d.visual_node,
		bounds=d.bounds,
		has_bounds=d.has_bounds,
		tree_order=d.tree_order,
		is_collection=d.is_collection,
		logical_count=d.logical_count,
		realized_first=d.realized_first,
		realized_last=d.realized_last,
		selected_id=d.selected_id,
		current_id=d.current_id,
		collection_id=d.collection_id,
		position_in_set=d.position_in_set,
		size_of_set=d.size_of_set,
		is_virtual_item=d.is_virtual_item,
		numeric_value=d.numeric_value,
		numeric_minimum=d.numeric_minimum,
		numeric_maximum=d.numeric_maximum,
		numeric_step=d.numeric_step,
		has_numeric_value=d.has_numeric_value,
		text_run_character_lengths=d.text_run_character_lengths,
		text_selection=d.text_selection,
		live=d.live,
		live_atomic=d.live_atomic,
	}
}

semantic_node_equal :: proc(a, b: Semantic_Node) -> bool {
	return a.id == b.id &&
		a.role == b.role && a.label == b.label && a.description == b.description && a.value == b.value &&
		a.states == b.states && a.actions == b.actions && a.parent == b.parent &&
		a.visual_node == b.visual_node && a.bounds == b.bounds && a.has_bounds == b.has_bounds &&
		a.tree_order == b.tree_order && a.is_collection == b.is_collection &&
		a.logical_count == b.logical_count && a.realized_first == b.realized_first && a.realized_last == b.realized_last &&
		a.selected_id == b.selected_id && a.current_id == b.current_id && a.collection_id == b.collection_id &&
		a.position_in_set == b.position_in_set && a.size_of_set == b.size_of_set &&
		a.is_virtual_item == b.is_virtual_item && a.numeric_value == b.numeric_value &&
		a.numeric_minimum == b.numeric_minimum && a.numeric_maximum == b.numeric_maximum &&
		a.numeric_step == b.numeric_step && a.has_numeric_value == b.has_numeric_value &&
		semantic_byte_lengths_equal(a.text_run_character_lengths, b.text_run_character_lengths) &&
		a.text_selection == b.text_selection && a.live == b.live && a.live_atomic == b.live_atomic &&
		a.scroll == b.scroll
}

semantic_byte_lengths_equal :: proc(a, b: []u8) -> bool {
	if len(a) != len(b) { return false }
	if raw_data(a) == raw_data(b) { return true }
	for i in 0..<len(a) { if a[i] != b[i] { return false } }
	return true
}

// semantic_text_character_lengths returns the UTF-8 byte length of each
// extended grapheme cluster in value. Empty text is valid and returns an
// empty slice. A selectable unit larger than the AccessKit u8 byte-length
// contract is rejected; any allocated output is released before returning.
semantic_text_character_lengths :: proc(
	value: string,
	allocator: mem.Allocator,
) -> (lengths: []u8, ok: bool) {
	if len(value) == 0 { return nil, true }

	// Accumulate byte lengths in one pass so multibyte text does not reserve
	// one output byte for every source byte.
	result := make([dynamic]u8, 0, min(len(value), 64), allocator=allocator)
	iterator := runa.grapheme_iter_make(value)
	for {
		start, end, found := runa.grapheme_iter_next(&iterator)
		if !found { break }
		byte_length := end - start
		if byte_length > 255 {
			delete(result)
			return nil, false
		}
		append(&result, u8(byte_length))
	}
	return result[:], true
}

semantic_text_run_payload_valid :: proc(value: string, character_lengths: []u8) -> bool {
	// An empty Text_Run still supplies the position-zero caret for an empty
	// document. Nonempty runs need one byte length per selectable unit.
	if len(value) == 0 { return len(character_lengths) == 0 }
	if len(character_lengths) == 0 { return false }
	byte_count: u64 = 0
	for length in character_lengths {
		if length == 0 { return false }
		byte_count += u64(length)
	}
	return byte_count == u64(len(value))
}

// semantic_text_run_byte_offset converts an AccessKit selectable-unit index
// into a UTF-8 byte offset within one semantic run.
semantic_text_run_byte_offset :: proc(run: Semantic_Node, character_index: u64) -> (byte_offset: u64, ok: bool) {
	if run.role != .Text_Run || character_index > u64(len(run.text_run_character_lengths)) { return 0, false }
	for index in 0..<int(character_index) { byte_offset += u64(run.text_run_character_lengths[index]) }
	return byte_offset, true
}

// semantic_text_run_character_index converts a UTF-8 byte offset within a run
// into its exact selectable-unit boundary. Offsets inside a unit are rejected.
semantic_text_run_character_index :: proc(run: Semantic_Node, byte_offset: u64) -> (character_index: u64, ok: bool) {
	if run.role != .Text_Run || byte_offset > u64(len(run.value)) { return 0, false }
	if byte_offset == 0 { return 0, true }
	current: u64 = 0
	for length, index in run.text_run_character_lengths {
		current += u64(length)
		if current == byte_offset { return u64(index+1), true }
		if current > byte_offset { return 0, false }
	}
	return 0, false
}

semantic_text_position_valid_for_area :: proc(
	rt: ^Runtime,
	area_id: Semantic_ID,
	position: Semantic_Text_Position,
) -> bool {
	if rt == nil || !semantic_id_is_valid(position.run_id) { return false }
	run, found := rt.semantic_entities[position.run_id]
	if !found || run.node.role != .Text_Run || run.node.parent != area_id ||
	   position.character_index > u64(len(run.node.text_run_character_lengths)) { return false }
	return true
}

semantic_text_selection_valid_for_area :: proc(
	rt: ^Runtime,
	area_id: Semantic_ID,
	selection: Semantic_Text_Selection,
) -> bool {
	return selection.valid &&
		semantic_text_position_valid_for_area(rt, area_id, selection.anchor) &&
		semantic_text_position_valid_for_area(rt, area_id, selection.focus)
}

@(private)
semantic_text_selection_references_run :: proc(selection: Semantic_Text_Selection, run_id: Semantic_ID) -> bool {
	return selection.valid && (selection.anchor.run_id == run_id || selection.focus.run_id == run_id)
}

semantic_text_run_lengths_clone :: proc(source: []u8, allocator: mem.Allocator) -> (result: []u8, ok: bool) {
	if len(source) == 0 { return nil, true }
	result = make([]u8, len(source), allocator=allocator)
	if result == nil { return nil, false }
	copy(result, source)
	return result, true
}

@(private)
semantic_text_owner_role_is_valid :: proc(role: Semantic_Role) -> bool {
	return role == .Text_Area || role == .Text_Field
}

// semantic_collection_role_is_valid lists the roles that own a collection.
// Radio groups and tables are also collections; a Table_Row is a collection so
// its cells can name the row as their parent without a separate coordinate
// model.
@(private)
semantic_collection_role_is_valid :: proc(role: Semantic_Role) -> bool {
	return role == .List || role == .Tree || role == .Tab_List || role == .List_Box ||
		role == .Radio_Group || role == .Table || role == .Table_Row || role == .Menu || role == .Grid
}

@(private)
semantic_pending_text_owner :: proc(rt: ^Runtime, owner_id: Semantic_ID) -> ^Semantic_Descriptor {
	if rt == nil || !semantic_id_is_valid(owner_id) { return nil }
	for index := len(rt.pending)-1; index >= 0; index -= 1 {
		pending := &rt.pending[index]
		if pending.kind != .Description || !semantic_text_owner_role_is_valid(pending.semantic.role) { continue }
		pending_id := pending.description.semantic_id
		if !semantic_id_is_valid(pending_id) { pending_id = semantic_visual_id(pending.description.id) }
		if pending_id == owner_id { return &pending.semantic }
	}
	return nil
}

semantic_pending_text_area :: proc(rt: ^Runtime, area_id: Semantic_ID) -> ^Semantic_Descriptor {
	return semantic_pending_text_owner(rt, area_id)
}

semantic_node_set :: proc(rt: ^Runtime, description: Semantic_Node_Description) -> bool {
	if rt == nil || !semantic_id_is_valid(description.id) || description.role == .None { return false }
	if description.role == .Text_Run &&
	   (!semantic_id_is_valid(description.parent) || !semantic_text_run_payload_valid(description.value, description.text_run_character_lengths)) { return false }
	if description.role != .Text_Run && len(description.text_run_character_lengths) > 0 { return false }
	if !semantic_text_owner_role_is_valid(description.role) && description.text_selection.valid { return false }
	if description.role == .Text_Run {
		parent, parent_found := rt.semantic_entities[description.parent]
		if (!parent_found || !semantic_text_owner_role_is_valid(parent.node.role)) &&
			semantic_pending_text_owner(rt, description.parent) == nil { return false }
	}
	if description.role == .Text_Area && description.text_selection.valid &&
	   !semantic_text_selection_valid_for_area(rt, description.id, description.text_selection) { return false }
	if description.role == .Text_Field && description.text_selection.valid &&
	   !semantic_text_selection_valid_for_area(rt, description.id, description.text_selection) { return false }
	if semantic_actions_has(description.actions, .Set_Text_Selection) &&
	   !semantic_text_owner_role_is_valid(description.role) { return false }
	if semantic_actions_has(description.actions, .Replace_Selected_Text) && description.role != .Text_Area { return false }
	if description.collection_id.namespace != 0 && description.size_of_set != 0 && description.position_in_set >= description.size_of_set {
		return false
	}
	if description.is_collection && !semantic_collection_role_is_valid(description.role) {
		return false
	}
	next := semantic_node_from_description(description)
	if visual, visual_found := rt.nodes[description.visual_node]; visual_found { next.scroll = semantic_scroll_from_node(visual) }
	// The row a field points at comes from the list, not from the field.
	if semantic_text_owner_role_is_valid(next.role) && !semantic_id_is_valid(next.current_id) { next.current_id = rt.field_rows[next.id] }
	collection_generation: u64 = 0
	if description.collection_id.namespace != 0 {
		collection_generation = rt.semantic_collection_touched[description.collection_id]
	}
	// Compare and update an unchanged entity in place (#284): copying the
	// entity out and storing it back cost two full entity copies per node.
	if retained, retained_found := &rt.semantic_entities[description.id]; retained_found && semantic_node_equal(retained.node, next) {
		retained.collection_generation = collection_generation
		return false
	}
	previous, found := rt.semantic_entities[description.id]
	// Descendants inherit Scroll_Into_View from their semantic parent, so a
	// change to either source must also send them down the reference path.
	if !found || previous.node.visual_node != next.visual_node ||
	   (previous.node.role == .Scroll_View) != (next.role == .Scroll_View) ||
	   semantic_actions_has(previous.node.actions, .Scroll_Into_View) != semantic_actions_has(next.actions, .Scroll_Into_View) {
		rt.semantic_publication_generation += 1
	}
	was_removed := rt.semantic_pending_removed[description.id]
	label_copy := owned_with_allocator(next.label, rt.persistent_allocator)
	description_copy := owned_with_allocator(next.description, rt.persistent_allocator)
	value_copy := owned_with_allocator(next.value, rt.persistent_allocator)
	lengths_copy, lengths_ok := semantic_text_run_lengths_clone(next.text_run_character_lengths, rt.persistent_allocator)
	if (len(next.label) > 0 && len(label_copy) == 0) ||
	   (len(next.description) > 0 && len(description_copy) == 0) ||
	   (len(next.value) > 0 && len(value_copy) == 0) || !lengths_ok {
		if len(label_copy) > 0 { delete(label_copy, rt.persistent_allocator) }
		if len(description_copy) > 0 { delete(description_copy, rt.persistent_allocator) }
		if len(value_copy) > 0 { delete(value_copy, rt.persistent_allocator) }
		if len(lengths_copy) > 0 { delete(lengths_copy, rt.persistent_allocator) }
		return false
	}
	if found {
		if rt.stale_probe != nil { stale_probe_note_semantics(rt, previous.node, next) }
		semantic_entity_strings_destroy(&previous, rt.persistent_allocator)
	}
	next.label = label_copy
	next.description = description_copy
	next.value = value_copy
	next.text_run_character_lengths = lengths_copy
	rt.semantic_entities[description.id] = Semantic_Entity{node=next, collection_generation=collection_generation}
	delete_key(&rt.semantic_pending_removed, description.id)
	rt.semantic_pending_changed[description.id] = true
	if !found && !was_removed { rt.semantic_pending_added[description.id] = true }
	structural_change := !found && !was_removed
	if found {
		structural_change = previous.node.role != next.role || previous.node.parent != next.parent ||
			previous.node.is_collection != next.is_collection || previous.node.logical_count != next.logical_count ||
			previous.node.collection_id != next.collection_id || previous.node.position_in_set != next.position_in_set ||
			previous.node.size_of_set != next.size_of_set
	}
	if structural_change { rt.semantic_pending_structure[description.id] = true }
	rt.stats.semantic_entities_resolved += 1
	return true
}

semantic_entity_strings_destroy :: proc(entity: ^Semantic_Entity, allocator: mem.Allocator) {
	if len(entity.node.label) > 0 { delete(entity.node.label, allocator) }
	if len(entity.node.description) > 0 { delete(entity.node.description, allocator) }
	if len(entity.node.value) > 0 { delete(entity.node.value, allocator) }
	if len(entity.node.text_run_character_lengths) > 0 { delete(entity.node.text_run_character_lengths, allocator) }
	entity.node.label = ""
	entity.node.description = ""
	entity.node.value = ""
	entity.node.text_run_character_lengths = nil
}

semantic_node_remove :: proc(rt: ^Runtime, id: Semantic_ID) -> bool {
	if rt == nil || !semantic_id_is_valid(id) { return false }
	entity, found := rt.semantic_entities[id]
	if !found { return false }
	if entity.node.is_collection { rt.semantic_collection_prune_pending = true }
	if semantic_text_owner_role_is_valid(entity.node.role) {
		child_ids := make([dynamic]Semantic_ID, 0, allocator=rt.scratch_allocator)
		defer delete(child_ids)
		for child_id, child in rt.semantic_entities {
			if child.node.role == .Text_Run && child.node.parent == id { append(&child_ids, child_id) }
		}
		for child_id in child_ids { _ = semantic_node_remove(rt, child_id) }
	}
	if entity.node.role == .Text_Run && semantic_id_is_valid(entity.node.parent) {
		parent_id := entity.node.parent
		if parent, parent_found := rt.semantic_entities[parent_id]; parent_found && semantic_text_owner_role_is_valid(parent.node.role) &&
		   semantic_text_selection_references_run(parent.node.text_selection, id) {
			parent.node.text_selection = {}
			rt.semantic_entities[parent_id] = parent
			rt.semantic_pending_changed[parent_id] = true
			rt.stats.semantic_entities_resolved += 1
		}
		if pending := semantic_pending_text_owner(rt, parent_id); pending != nil &&
		   semantic_text_selection_references_run(pending.text_selection, id) {
			pending.text_selection = {}
		}
	}
	// Removing an entity severs every selection/focus reference to it. A
	// collection's selected_id/current_id must not keep naming an item that is
	// no longer exported, or assistive technology receives a dangling selected
	// reference even though the item itself is gone.
	if semantic_id_is_valid(entity.node.collection_id) {
		if collection, collection_found := &rt.semantic_entities[entity.node.collection_id]; collection_found {
			reference_changed := false
			if collection.node.selected_id == id {
				collection.node.selected_id = {}
				reference_changed = true
			}
			if collection.node.current_id == id {
				collection.node.current_id = {}
				reference_changed = true
			}
			if reference_changed {
				rt.semantic_publication_generation += 1
				rt.semantic_pending_changed[entity.node.collection_id] = true
				rt.stats.semantic_entities_resolved += 1
			}
		}
	}
	if rt.semantic_focus.id == id {
		_ = semantic_focus_clear(rt)
	}
	semantic_entity_strings_destroy(&entity, rt.persistent_allocator)
	delete_key(&rt.semantic_entities, id)
	rt.semantic_publication_generation += 1
	delete_key(&rt.semantic_pending_changed, id)
	delete_key(&rt.semantic_pending_structure, id)
	if !rt.semantic_pending_added[id] { rt.semantic_pending_removed[id] = true }
	delete_key(&rt.semantic_pending_added, id)
	return true
}

// semantic_text_run_set publishes an editable text fragment without binding it
// to a visual row. The character lengths describe AccessKit-selectable units
// as UTF-8 byte lengths; consumers map their own cursor model to these units.
semantic_text_run_set :: proc(
	rt: ^Runtime,
	id, parent: Semantic_ID,
	value: string,
	character_lengths: []u8,
	tree_order: u64 = 0,
) -> bool {
	if rt == nil { return false }
	return semantic_node_set(rt, Semantic_Node_Description{
		id=id,
		role=.Text_Run,
		value=value,
		parent=parent,
		tree_order=tree_order,
		text_run_character_lengths=character_lengths,
	})
}

@(private)
semantic_text_field_value_set :: proc(rt: ^Runtime, field_id: Semantic_ID, value: string) -> bool {
	if rt == nil { return false }
	entity, found := rt.semantic_entities[field_id]
	if !found || entity.node.role != .Text_Field || entity.node.value == value { return false }
	copy := owned_with_allocator(value, rt.persistent_allocator)
	if len(value) > 0 && len(copy) == 0 { return false }
	if len(entity.node.value) > 0 { delete(entity.node.value, rt.persistent_allocator) }
	entity.node.value = copy
	rt.semantic_entities[field_id] = entity
	rt.semantic_pending_changed[field_id] = true
	rt.stats.semantic_entities_resolved += 1
	return true
}

// semantic_text_field_selection_set publishes the built-in field's current
// caret or selection. Endpoints refer to its stable generated Text_Run.
semantic_text_field_selection_set :: proc(
	rt: ^Runtime,
	field_id: Semantic_ID,
	selection: Semantic_Text_Selection,
) -> bool {
	if rt == nil || !semantic_id_is_valid(field_id) { return false }
	entity, found := rt.semantic_entities[field_id]
	if !found || entity.node.role != .Text_Field { return false }
	if selection.valid && !semantic_text_selection_valid_for_area(rt, field_id, selection) { return false }
	if entity.node.text_selection == selection { return false }
	entity.node.text_selection = selection
	rt.semantic_entities[field_id] = entity
	rt.semantic_pending_changed[field_id] = true
	rt.stats.semantic_entities_resolved += 1
	return true
}

// semantic_text_field_accessibility_sync copies the retained field's committed
// text and grapheme-based caret into its semantic representation. IME preedit
// is intentionally excluded; it remains transient until SDL commits it.
semantic_text_field_accessibility_sync :: proc(rt: ^Runtime, node: ^Node) -> bool {
	if rt == nil || node == nil || node.kind != .Text_Field { return false }
	field_id := node.semantic_id
	if !semantic_id_is_valid(field_id) { field_id = semantic_visual_id(node.id) }
	field, found := rt.semantic_entities[field_id]
	if !found || field.node.role != .Text_Field { return false }

	run_id := semantic_text_field_run_id(node.id)
	run_entity, run_found := rt.semantic_entities[run_id]
	lengths: []u8
	owned_lengths := false
	if run_found && run_entity.node.value == node.text {
		lengths = run_entity.node.text_run_character_lengths
	} else {
		generated_lengths, lengths_ok := semantic_text_character_lengths(node.text, rt.scratch_allocator)
		lengths = generated_lengths
		if !lengths_ok {
			if run_found { _ = semantic_node_remove(rt, run_id) }
			_ = semantic_text_field_selection_set(rt, field_id, {})
			return false
		}
		owned_lengths = true
	}
	if owned_lengths { defer delete(lengths, rt.scratch_allocator) }

	changed := semantic_text_field_value_set(rt, field_id, node.text)
	changed = semantic_text_run_set(rt, run_id, field_id, node.text, lengths) || changed
	run_entity, run_found = rt.semantic_entities[run_id]
	if !run_found { return changed }
	anchor_index, anchor_ok := semantic_text_run_character_index(run_entity.node, u64(max(node.selection_anchor.byte, 0)))
	focus_index, focus_ok := semantic_text_run_character_index(run_entity.node, u64(max(node.selection_focus.byte, 0)))
	if !anchor_ok || !focus_ok {
		return semantic_text_field_selection_set(rt, field_id, {}) || changed
	}
	selection := Semantic_Text_Selection{
		anchor={run_id=run_id, character_index=anchor_index},
		focus={run_id=run_id, character_index=focus_index},
		valid=true,
	}
	return semantic_text_field_selection_set(rt, field_id, selection) || changed
}

// semantic_realized_action_owner_is_eligible centralizes the checks for
// actions on realized owners. Logical-only semantic entities remain eligible
// for application handling; their provider owns realization and policy.
@(private)
semantic_realized_action_owner_is_eligible :: proc(
	rt: ^Runtime,
	owner: Semantic_Node,
	action: Semantic_Action,
) -> bool {
	if rt == nil { return false }
	if owner.visual_node == 0 { return true }
	visual, visual_found := rt.nodes[owner.visual_node]
	if !visual_found || visual == nil || !node_is_presentation_active(rt, visual.id) || visual.disabled { return false }
	overlay_root := modal_overlay_root(rt)
	inside_modal := node_is_in_modal_overlay(rt, visual.id, overlay_root)
	select_owns_popup_action := owner.role == .Combo_Box &&
		owner.id == rt.select.trigger_semantic_id && select_open_owned(rt, &rt.select) &&
		overlay_root == rt.context_menu.overlay && (action == .Expand || action == .Collapse)
	return inside_modal || select_owns_popup_action
}

// semantic_text_selection_apply routes native selections to the correct owner:
// a built-in single-line field updates its retained caret directly, while a
// Text_Area leaves editing policy with its application as before.
semantic_text_selection_apply :: proc(
	rt: ^Runtime,
	owner_id: Semantic_ID,
	selection: Semantic_Text_Selection,
) -> bool {
	if rt == nil || !selection.valid { return false }
	owner, found := rt.semantic_entities[owner_id]
	if !found || !semantic_actions_has(owner.node.actions, .Set_Text_Selection) ||
	   !semantic_text_selection_valid_for_area(rt, owner_id, selection) { return false }
	if owner.node.role == .Text_Area {
		return semantic_text_selection_request(rt, owner_id, selection)
	}
	if owner.node.role != .Text_Field || selection.anchor.run_id != selection.focus.run_id ||
	   owner.node.visual_node == 0 ||
	   !semantic_realized_action_owner_is_eligible(rt, owner.node, .Set_Text_Selection) { return false }
	run, run_found := rt.semantic_entities[selection.anchor.run_id]
	if !run_found { return false }
	anchor_byte, anchor_ok := semantic_text_run_byte_offset(run.node, selection.anchor.character_index)
	focus_byte, focus_ok := semantic_text_run_byte_offset(run.node, selection.focus.character_index)
	if !anchor_ok || !focus_ok { return false }
	return set_text_selection(rt, owner.node.visual_node, int(anchor_byte), int(focus_byte))
}

// semantic_text_area_selection_set publishes the editor's current selection
// after its text runs have been synchronized. A valid collapsed selection is
// a caret; valid=false clears selection metadata.
semantic_text_area_selection_set :: proc(
	rt: ^Runtime,
	area_id: Semantic_ID,
	selection: Semantic_Text_Selection,
) -> bool {
	if rt == nil || !semantic_id_is_valid(area_id) { return false }
	entity, found := rt.semantic_entities[area_id]
	if !found {
		pending := semantic_pending_text_area(rt, area_id)
		if pending == nil || pending.role != .Text_Area { return false }
		if selection.valid && (!semantic_actions_has(pending.actions, .Set_Text_Selection) ||
		   !semantic_text_selection_valid_for_area(rt, area_id, selection)) { return false }
		if pending.text_selection == selection { return false }
		pending.text_selection = selection
		return true
	}
	if entity.node.role != .Text_Area { return false }
	if selection.valid && !semantic_text_selection_valid_for_area(rt, area_id, selection) { return false }
	if entity.node.text_selection == selection { return false }
	entity.node.text_selection = selection
	rt.semantic_entities[area_id] = entity
	rt.semantic_pending_changed[area_id] = true
	rt.stats.semantic_entities_resolved += 1
	return true
}

// semantic_text_selection_request queues a selection change requested by an
// assistive technology. It never mutates application/editor state directly.
semantic_text_selection_request :: proc(
	rt: ^Runtime,
	area_id: Semantic_ID,
	selection: Semantic_Text_Selection,
) -> bool {
	if rt == nil || !semantic_id_is_valid(area_id) || !selection.valid { return false }
	entity, found := rt.semantic_entities[area_id]
	if !found || entity.node.role != .Text_Area ||
	   !semantic_actions_has(entity.node.actions, .Set_Text_Selection) ||
	   !semantic_realized_action_owner_is_eligible(rt, entity.node, .Set_Text_Selection) ||
	   !semantic_text_selection_valid_for_area(rt, area_id, selection) ||
	   len(rt.semantic_requests)-rt.semantic_request_read_index >= SEMANTIC_REQUEST_QUEUE_CAPACITY { return false }
	rt.semantic_request_sequence += 1
	append(&rt.semantic_requests, Semantic_Request_Event{
		kind=.Perform,
		id=area_id,
		action=.Set_Text_Selection,
		text_selection=selection,
	})
	rt.stats.accessibility_action_wakes += 1
	invalidate_window(rt, "semantic text selection requested")
	record_trace(rt, .Action, entity.node.visual_node, "text selection queued for application")
	return true
}

// semantic_text_area_remove removes its direct Text_Run children and the area.
// Applications should use this when retiring an editor document so stale
// virtual text nodes cannot survive after their owner closes.
semantic_text_area_remove :: proc(rt: ^Runtime, area_id: Semantic_ID) -> bool {
	if rt == nil || !semantic_id_is_valid(area_id) { return false }
	area, found := rt.semantic_entities[area_id]
	if !found || area.node.role != .Text_Area { return false }
	remove_ids := make([dynamic]Semantic_ID, 0, allocator=rt.scratch_allocator)
	defer delete(remove_ids)
	for id, entity in rt.semantic_entities {
		if entity.node.role == .Text_Run && entity.node.parent == area_id { append(&remove_ids, id) }
	}
	for id in remove_ids { _ = semantic_node_remove(rt, id) }
	return semantic_node_remove(rt, area_id)
}

// semantic_node_lookup returns a borrowed entity. Its string fields remain
// valid until that entity is updated/removed or the runtime is destroyed. Use
// semantic_snapshot when data must outlive the current runtime publication.
semantic_node_lookup :: proc(rt: ^Runtime, id: Semantic_ID) -> (node: Semantic_Node, found: bool) {
	if rt == nil { return }
	entity, exists := rt.semantic_entities[id]
	found = exists
	if found { node = entity.node }
	return
}

// semantic_commit publishes all semantic changes made during one application
// reconciliation as a single revision. Only the newest delta is retained; a
// consumer that missed its base revision must request a full snapshot.
semantic_commit :: proc(rt: ^Runtime) -> bool {
	if rt != nil { virtual_list_field_rows_resolve(rt) }
	if rt == nil || (len(rt.semantic_pending_changed) == 0 && len(rt.semantic_pending_removed) == 0 && !rt.semantic_keyboard_focus_pending) { return false }
	delete(rt.semantic_last_changed)
	delete(rt.semantic_last_removed)
	rt.semantic_last_changed = make([dynamic]Semantic_ID, 0, len(rt.semantic_pending_changed), allocator=rt.persistent_allocator)
	rt.semantic_last_removed = make([dynamic]Semantic_ID, 0, len(rt.semantic_pending_removed), allocator=rt.persistent_allocator)
	for id in rt.semantic_pending_changed { append(&rt.semantic_last_changed, id) }
	for id in rt.semantic_pending_removed { append(&rt.semantic_last_removed, id) }
	rt.semantic_last_from_revision = rt.semantic_revision
	rt.semantic_revision += 1
	if rt.semantic_revision == 0 { rt.semantic_revision = 1 }
	rt.semantic_last_to_revision = rt.semantic_revision
	for id in rt.semantic_last_changed {
		if rt.semantic_pending_added[id] { rt.stats.semantic_projection_nodes_added += 1 }
		else { rt.stats.semantic_projection_nodes_updated += 1 }
		if rt.semantic_pending_structure[id] { rt.stats.semantic_structure_changes += 1 }
		else { rt.stats.semantic_property_changes += 1 }
	}
	rt.stats.semantic_structure_changes += u64(len(rt.semantic_last_removed))
	rt.stats.semantic_projection_nodes_removed += u64(len(rt.semantic_last_removed))
	clear(&rt.semantic_pending_added)
	clear(&rt.semantic_pending_structure)
	clear(&rt.semantic_pending_changed)
	clear(&rt.semantic_pending_removed)
	rt.semantic_keyboard_focus_pending = false
	return true
}

semantic_revision :: proc(rt: ^Runtime) -> u64 {
	if rt == nil { return 0 }
	return rt.semantic_revision
}

semantic_update_since :: proc(rt: ^Runtime, from_revision: u64) -> Semantic_Update_View {
	if rt == nil { return Semantic_Update_View{requires_snapshot=true} }
	if from_revision == rt.semantic_revision {
		return Semantic_Update_View{from_revision=from_revision, to_revision=from_revision, keyboard_focus=rt.semantic_keyboard_focus}
	}
	if from_revision == rt.semantic_last_from_revision && rt.semantic_revision == rt.semantic_last_to_revision {
		return Semantic_Update_View{
			from_revision=rt.semantic_last_from_revision,
			to_revision=rt.semantic_last_to_revision,
			keyboard_focus=rt.semantic_keyboard_focus,
			changed_ids=rt.semantic_last_changed[:],
			removed_ids=rt.semantic_last_removed[:],
		}
	}
	return Semantic_Update_View{from_revision=from_revision, to_revision=rt.semantic_revision, requires_snapshot=true}
}

// semantic_keyboard_focus_indicator_hidden reports whether the keyboard-focused
// semantic entity belongs to a field that shows focus through its content.
semantic_keyboard_focus_indicator_hidden :: proc(rt: ^Runtime) -> bool {
	entity, found := rt.semantic_entities[rt.semantic_keyboard_focus]
	if !found || entity.node.visual_node == 0 { return false }
	node, node_found := rt.nodes[entity.node.visual_node]
	return node_found && node.kind == .Text_Field && node.text_field_focus_content
}

semantic_snapshot :: proc(rt: ^Runtime, allocator := context.allocator) -> Semantic_Snapshot {
	result := semantic_snapshot_borrow(rt, allocator)
	for &node in result.nodes {
		node.label = owned_with_allocator(node.label, allocator)
		node.description = owned_with_allocator(node.description, allocator)
		node.value = owned_with_allocator(node.value, allocator)
		node.text_run_character_lengths, _ = semantic_text_run_lengths_clone(node.text_run_character_lengths, allocator)
	}
	return result
}

// semantic_snapshot_borrow is semantic_snapshot without copying text: labels,
// descriptions, values and character lengths stay owned by the runtime, so its
// cost follows the number of nodes and not the size of a document. Read it
// before the runtime changes again. Release it with delete(snapshot.nodes), never
// with semantic_snapshot_destroy.
semantic_snapshot_borrow :: proc(rt: ^Runtime, allocator := context.allocator) -> Semantic_Snapshot {
	if rt == nil { return Semantic_Snapshot{allocator=allocator} }
	result := Semantic_Snapshot{revision=rt.semantic_revision, keyboard_focus=rt.semantic_keyboard_focus, allocator=allocator}
	result.keyboard_focus_indicator_hidden = semantic_keyboard_focus_indicator_hidden(rt)
	result.nodes = make([dynamic]Semantic_Node, 0, len(rt.semantic_entities), allocator=allocator)
	for _, entity in rt.semantic_entities {
		append(&result.nodes, entity.node)
	}
	// Map iteration is intentionally unordered. Sort by stable order and ID for
	// deterministic snapshots without quadratic work on large ordinary trees.
	slice.sort_by(result.nodes[:], proc(a, b: Semantic_Node) -> bool {
		if a.tree_order != b.tree_order { return a.tree_order < b.tree_order }
		if a.id.namespace != b.id.namespace { return a.id.namespace < b.id.namespace }
		return a.id.value < b.id.value
	})
	return result
}

// semantic_snapshot_bounded returns at most max_nodes semantic entities,
// retaining the earliest nodes in deterministic tree order. It scans the
// working map but allocates/clones no more than the requested node bound. A
// nonnegative max_text_bytes additionally bounds cloned label, description,
// and value storage; -1 leaves those strings uncapped. truncated is true when
// either limit omits data, and complete-tree consumers should fail closed.
semantic_snapshot_bounded :: proc(
	rt: ^Runtime,
	max_nodes: int,
	max_text_bytes: int = -1,
	allocator := context.allocator,
) -> (result: Semantic_Snapshot, truncated: bool) {
	result = Semantic_Snapshot{allocator=allocator}
	if rt == nil { return result, true }
	limit := max(max_nodes, 0)
	if limit == 0 {
		return result, len(rt.semantic_entities) > 0
	}
	selected := make([dynamic]Semantic_Node, 0, min(limit, len(rt.semantic_entities)), allocator=allocator)
	heap_ready := false
	for _, entity in rt.semantic_entities {
		node := entity.node
		if len(selected) < limit {
			append(&selected, node)
			if len(selected) == limit {
				for parent := len(selected)/2; parent > 0; parent -= 1 {
					semantic_snapshot_heap_sift_down(selected[:], parent-1)
				}
				heap_ready = true
			}
			continue
		}
		truncated = true
		if heap_ready && semantic_snapshot_node_before(node, selected[0]) {
			selected[0] = node
			semantic_snapshot_heap_sift_down(selected[:], 0)
		}
	}
	slice.sort_by(selected[:], semantic_snapshot_node_before)
	if max_text_bytes >= 0 {
		text_bytes := 0
		for node in selected {
			texts := [3]string{node.label, node.description, node.value}
			for text in texts {
				if len(text) > max_text_bytes-text_bytes {
					delete(selected)
					return Semantic_Snapshot{allocator=allocator}, true
				}
				text_bytes += len(text)
			}
		}
	}
	result.revision = rt.semantic_revision
	result.keyboard_focus = rt.semantic_keyboard_focus
	result.keyboard_focus_indicator_hidden = semantic_keyboard_focus_indicator_hidden(rt)
	result.nodes = selected
	for i in 0..<len(result.nodes) {
		node := &result.nodes[i]
		node.label = owned_with_allocator(node.label, allocator)
		node.description = owned_with_allocator(node.description, allocator)
		node.value = owned_with_allocator(node.value, allocator)
		node.text_run_character_lengths, _ = semantic_text_run_lengths_clone(node.text_run_character_lengths, allocator)
	}
	return
}

@(private)
semantic_snapshot_node_before :: proc(a, b: Semantic_Node) -> bool {
	if a.tree_order != b.tree_order { return a.tree_order < b.tree_order }
	if a.id.namespace != b.id.namespace { return a.id.namespace < b.id.namespace }
	return a.id.value < b.id.value
}

@(private)
semantic_snapshot_heap_sift_down :: proc(nodes: []Semantic_Node, root: int) {
	index := root
	for {
		left := index*2+1
		if left >= len(nodes) { break }
		largest := left
		right := left+1
		if right < len(nodes) && semantic_snapshot_node_before(nodes[largest], nodes[right]) {
			largest = right
		}
		if !semantic_snapshot_node_before(nodes[index], nodes[largest]) { break }
		nodes[index], nodes[largest] = nodes[largest], nodes[index]
		index = largest
	}
}

semantic_snapshot_destroy :: proc(snapshot: ^Semantic_Snapshot) {
	if snapshot == nil { return }
	for node in snapshot.nodes {
		if len(node.label) > 0 { delete(node.label, snapshot.allocator) }
		if len(node.description) > 0 { delete(node.description, snapshot.allocator) }
		if len(node.value) > 0 { delete(node.value, snapshot.allocator) }
		if len(node.text_run_character_lengths) > 0 { delete(node.text_run_character_lengths, snapshot.allocator) }
	}
	delete(snapshot.nodes)
	snapshot^ = Semantic_Snapshot{}
}

// semantic_collection_begin publishes a collection owned by a visual node. An
// explicit parent names the collection's semantic parent directly, which is how
// a popup list can belong to its trigger's semantic entity when the visual
// ancestry does not express that relationship. Zero keeps the default nearest
// described semantic ancestor.
semantic_collection_begin :: proc(
	ui: ^UI,
	owner: Node_ID,
	id: Semantic_ID,
	role: Semantic_Role,
	label: string,
	logical_count: u64,
	selected_id := Semantic_ID{},
	current_id := Semantic_ID{},
	realized_first: u64 = 0,
	realized_last: u64 = 0,
	actions := Semantic_Actions{},
	parent := Semantic_ID{},
) -> Semantic_Collection_Handle {
	if ui == nil || ui.runtime == nil || !semantic_id_is_valid(id) ||
	   !semantic_collection_role_is_valid(role) ||
	   realized_first > realized_last || realized_last > logical_count { return {} }
	rt := ui.runtime
	rt.semantic_collection_generation += 1
	if rt.semantic_collection_generation == 0 { rt.semantic_collection_generation = 1 }
	generation := rt.semantic_collection_generation
	rt.semantic_collection_touched[id] = generation
	for index := len(rt.pending)-1; index >= 0; index -= 1 {
		pending := &rt.pending[index]
		if pending.kind != .Description || pending.description.id != owner { continue }
		pending.description.semantic_id = id
		if pending.semantic.role == .None { rt.stats.semantic_descriptions_emitted += 1 }
		pending.semantic.role = role
		pending.semantic.label = described_text(rt, label)
		pending.semantic.is_collection = true
		pending.semantic.logical_count = logical_count
		pending.semantic.realized_first = realized_first
		pending.semantic.realized_last = realized_last
		pending.semantic.selected_id = selected_id
		pending.semantic.current_id = current_id
		pending.semantic.actions = semantic_actions_add(actions, .Focus)
		if semantic_id_is_valid(parent) { pending.semantic.parent = parent }
		return Semantic_Collection_Handle{id, generation, logical_count, selected_id, current_id}
	}
	delete_key(&rt.semantic_collection_touched, id)
	return {}
}

// semantic_collection_item attaches one realized row to a collection. An
// explicit item.parent names a semantic subgroup (for example a labeled Select
// group); otherwise the collection itself is the parent.
semantic_collection_item :: proc(
	ui: ^UI,
	collection: Semantic_Collection_Handle,
	position: u64,
	item: Semantic_Node_Description,
) -> bool {
	if ui == nil || ui.runtime == nil || !semantic_id_is_valid(collection.id) ||
	   !semantic_id_is_valid(item.id) || item.role == .None || position >= collection.logical_count || len(ui.runtime.pending) == 0 ||
	   ui.runtime.semantic_collection_touched[collection.id] != collection.generation { return false }
	last := len(ui.runtime.pending)-1
	if ui.runtime.pending[last].kind != .Description { return false }
	pending := &ui.runtime.pending[last]
	pending.description.semantic_id = item.id
	if pending.semantic.role == .None { ui.runtime.stats.semantic_descriptions_emitted += 1 }
	pending.semantic.role = item.role
	pending.semantic.label = described_text(ui.runtime, item.label)
	pending.semantic.description = described_text(ui.runtime, item.description)
	pending.semantic.value = described_text(ui.runtime, item.value)
	pending.semantic.states = item.states
	pending.semantic.actions = item.actions
	pending.semantic.parent = collection.id
	if semantic_id_is_valid(item.parent) { pending.semantic.parent = item.parent }
	pending.semantic.collection_id = collection.id
	pending.semantic.collection_index = position
	ui.runtime.semantic_collection_touched[collection.id] = collection.generation
	return true
}

semantic_collection_selection_set :: proc(ui: ^UI, owner: Node_ID, selected_id, current_id: Semantic_ID) -> bool {
	if ui == nil || ui.runtime == nil { return false }
	for index := len(ui.runtime.pending)-1; index >= 0; index -= 1 {
		pending := &ui.runtime.pending[index]
		if pending.kind != .Description || pending.description.id != owner { continue }
		if !pending.semantic.is_collection { return false }
		pending.semantic.selected_id = selected_id
		pending.semantic.current_id = current_id
		return true
	}
	return false
}

semantic_collection_virtual_item :: proc(
	ui: ^UI,
	collection: Semantic_Collection_Handle,
	position: u64,
	item: Semantic_Node_Description,
) -> bool {
	if ui == nil || ui.runtime == nil || !semantic_id_is_valid(collection.id) ||
	   !semantic_id_is_valid(item.id) || item.role == .None || position >= collection.logical_count ||
	   ui.runtime.semantic_collection_touched[collection.id] != collection.generation { return false }
	ui.runtime.stats.semantic_descriptions_emitted += 1
	node := semantic_node_from_description(item)
	node.parent = collection.id
	node.collection_id = collection.id
	node.position_in_set = position
	node.size_of_set = collection.logical_count
	node.is_virtual_item = true
	node.visual_node = 0
	description := Semantic_Node_Description{
		id=node.id,
		role=node.role,
		label=node.label,
		description=node.description,
		value=node.value,
		states=node.states,
		actions=node.actions,
		parent=node.parent,
		visual_node=0,
		tree_order=node.tree_order,
		is_collection=node.is_collection,
		logical_count=node.logical_count,
		realized_first=node.realized_first,
		realized_last=node.realized_last,
		selected_id=node.selected_id,
		current_id=node.current_id,
		collection_id=node.collection_id,
		position_in_set=node.position_in_set,
		size_of_set=node.size_of_set,
		is_virtual_item=true,
		numeric_value=node.numeric_value,
		numeric_minimum=node.numeric_minimum,
		numeric_maximum=node.numeric_maximum,
		numeric_step=node.numeric_step,
		has_numeric_value=node.has_numeric_value,
		text_run_character_lengths=node.text_run_character_lengths,
		text_selection=node.text_selection,
	}
	changed := semantic_node_set(ui.runtime, description)
	if changed {
		entity, found := ui.runtime.semantic_entities[item.id]
		if found {
			entity.collection_generation = collection.generation
			ui.runtime.semantic_entities[item.id] = entity
		}
	}
	ui.runtime.semantic_collection_touched[collection.id] = collection.generation
	_ = changed
	return true
}

semantic_description_defaults :: proc(d: ^Description, semantic: ^Semantic_Descriptor) {
	if d == nil || semantic == nil || semantic.role != .None { return }
	states := Semantic_States{}
	actions := Semantic_Actions{}
	if d.disabled { states = semantic_states_add(states, .Disabled) }
	// AccessKit's UIA adapter reports IsKeyboardFocusable from the node's
	// Focus action (or its current tree focus). Any control the runtime can
	// focus from the keyboard must advertise Focus, or assistive technology
	// is told that a Tab-reachable control cannot take focus.
	if d.focusable && !d.disabled { actions = semantic_actions_add(actions, .Focus) }
	#partial switch d.kind {
	case .Button:
		semantic.role = .Button
		semantic.label = d.label
		if d.selected { states = semantic_states_add(states, .Selected) }
		if !d.disabled { actions = semantic_actions_add(actions, .Press) }
	case .Tab:
		semantic.role = .Tab
		semantic.label = d.label
		if d.selected { states = semantic_states_add(states, .Selected) }
		actions = semantic_actions_add(actions, .Select)
	case .Tab_Close:
		semantic.role = .Button
		semantic.label = d.label
		if !d.disabled { actions = semantic_actions_add(actions, .Press) }
	case .Checkbox:
		semantic.role = .Checkbox
		semantic.label = d.label
		if d.paint_value != 0 { states = semantic_states_add(states, .Checked) }
		if !d.disabled { actions = semantic_actions_add(actions, .Press) }
	case .Slider:
		semantic.role = .Slider
		semantic.label = d.label
		semantic.numeric_value = f64(d.control_value)
		semantic.numeric_minimum = f64(d.control_minimum)
		semantic.numeric_maximum = f64(d.control_maximum)
		semantic.numeric_step = f64(slider_effective_step(
			d.control_minimum, d.control_maximum, d.control_step,
		))
		semantic.has_numeric_value = true
		if !d.disabled {
			actions = semantic_actions_add(actions, .Set_Value)
			actions = semantic_actions_add(actions, .Increment)
			actions = semantic_actions_add(actions, .Decrement)
		}
	case .Text_Field:
		semantic.role = .Text_Field
		semantic.value = d.text
		actions = semantic_actions_add(actions, .Focus)
		if !d.disabled {
			actions = semantic_actions_add(actions, .Set_Value)
			actions = semantic_actions_add(actions, .Set_Text_Selection)
		}
	case:
		return
	}
	semantic.states = states
	semantic.actions = actions
	if d.semantic_id.namespace == 0 { d.semantic_id = semantic_visual_id(d.id) }
}

semantic_description :: proc(
	ui: ^UI,
	role: Semantic_Role,
	label: string,
	description := "",
	value := "",
	states := Semantic_States{},
	actions := Semantic_Actions{},
	loc := #caller_location,
) -> bool {
	_ = loc
	if ui == nil || ui.runtime == nil || len(ui.runtime.pending) == 0 { return false }
	last := len(ui.runtime.pending)-1
	if ui.runtime.pending[last].kind != .Description || role == .None { return false }
	pending := &ui.runtime.pending[last]
	d := &pending.description
	if pending.semantic.role == .None { ui.runtime.stats.semantic_descriptions_emitted += 1 }
	pending.semantic.role = role
	pending.semantic.label = described_text(ui.runtime, label)
	pending.semantic.description = described_text(ui.runtime, description)
	pending.semantic.value = described_text(ui.runtime, value)
	pending.semantic.states = states
	pending.semantic.actions = actions
	// Paging is added once layout knows whether the content overflows (see
	// semantic_scroll_view_actions).
	if role == .Scroll_View && d.kind == .Scroll_Region && d.focusable && !d.disabled {
		pending.semantic.actions += {.Focus}
	}
	// A scope registered on this owner earlier in the description publishes
	// the value actions it accepts (interaction_scope_register handles the
	// other order).
	for scope in ui.runtime.pending_interaction_scopes {
		if scope.owner == d.id { pending.semantic.actions += scope.options.semantic_actions }
	}
	if d.semantic_id.namespace == 0 { d.semantic_id = semantic_visual_id(d.id) }
	return true
}

// semantic_live_region annotates the most recently described semantic node
// with an accessibility announcement policy. The node must already have a
// semantic role; Status and Alert are the conventional roles for custom live
// announcement surfaces. This updates the pending description only and does
// not move keyboard focus.
semantic_live_region :: proc(
	ui: ^UI,
	announcement: Semantic_Live_Announcement,
	atomic := true,
) -> bool {
	if ui == nil || ui.runtime == nil || len(ui.runtime.pending) == 0 { return false }
	last := len(ui.runtime.pending)-1
	if ui.runtime.pending[last].kind != .Description ||
		ui.runtime.pending[last].semantic.role == .None ||
		(announcement != .Off && announcement != .Polite && announcement != .Assertive) {
		return false
	}
	ui.runtime.pending[last].semantic.live = announcement
	ui.runtime.pending[last].semantic.live_atomic = atomic
	return true
}

// semantic_augment adds optional presentation metadata to the most recently
// described semantic node without replacing its role, label, value, states,
// or actions. Built-in control semantics are derived first when the node has
// not yet opted into an explicit semantic role. Empty description is a no-op;
// state and action sets are unioned, so this helper cannot remove guarantees
// supplied by the control itself. Press is not appended when the description
// or its semantic state already marks the control disabled.
semantic_augment :: proc(
	ui: ^UI,
	description := "",
	states_add := Semantic_States{},
	actions_add := Semantic_Actions{},
) -> bool {
	if ui == nil || ui.runtime == nil || len(ui.runtime.pending) == 0 { return false }
	last := len(ui.runtime.pending)-1
	if ui.runtime.pending[last].kind != .Description { return false }
	pending := &ui.runtime.pending[last]
	if pending.semantic.role == .None {
		semantic_description_defaults(&pending.description, &pending.semantic)
	}
	if pending.semantic.role == .None { return false }
	if len(description) > 0 { pending.semantic.description = described_text(ui.runtime, description) }
	for state in Semantic_State {
		if state in states_add { pending.semantic.states = semantic_states_add(pending.semantic.states, state) }
	}
	for action in Semantic_Action {
		if action not_in actions_add { continue }
		if action == .Press && (pending.description.disabled || semantic_states_has(pending.semantic.states, .Disabled)) {
			continue
		}
		pending.semantic.actions = semantic_actions_add(pending.semantic.actions, action)
	}
	if pending.description.semantic_id.namespace == 0 {
		pending.description.semantic_id = semantic_visual_id(pending.description.id)
	}
	return true
}

// semantic_static_text opts the immediately preceding text() description into
// accessibility as standalone informational text. Its source text is exported
// as the semantic value (the AccessKit Label convention).
semantic_static_text :: proc(ui: ^UI) -> bool {
	if ui == nil || ui.runtime == nil || len(ui.runtime.pending) == 0 { return false }
	last := len(ui.runtime.pending)-1
	if ui.runtime.pending[last].kind != .Description { return false }
	pending := &ui.runtime.pending[last]
	d := &pending.description
	if d.kind != .Text || len(d.text) == 0 || pending.semantic.role != .None { return false }
	ui.runtime.stats.semantic_descriptions_emitted += 1
	pending.semantic.role = .Static_Text
	pending.semantic.value = d.text
	if d.semantic_id.namespace == 0 { d.semantic_id = semantic_visual_id(d.id) }
	return true
}

// semantic_text_field_label names the most recently described text field
// without replacing its automatically derived value, states, or actions.
semantic_text_field_label :: proc(ui: ^UI, label: string) -> bool {
	if ui == nil || ui.runtime == nil || len(label) == 0 || len(ui.runtime.pending) == 0 { return false }
	last := len(ui.runtime.pending)-1
	if ui.runtime.pending[last].kind != .Description { return false }
	pending := &ui.runtime.pending[last]
	if pending.semantic.role != .Text_Field { return false }
	pending.semantic.label = described_text(ui.runtime, label)
	return true
}

// semantic_range_value_text supplies the human-readable value for the most
// recently described Slider while preserving its numeric range properties.
// Applications own formatting (units, precision, and locale).
semantic_range_value_text :: proc(ui: ^UI, value: string) -> bool {
	if ui == nil || ui.runtime == nil || len(ui.runtime.pending) == 0 { return false }
	last := len(ui.runtime.pending)-1
	if ui.runtime.pending[last].kind != .Description { return false }
	pending := &ui.runtime.pending[last]
	if pending.semantic.role != .Slider || !pending.semantic.has_numeric_value { return false }
	pending.semantic.value = described_text(ui.runtime, value)
	return true
}

// semantic_numeric_range supplies the numeric properties of the most recently
// described range-like control. Slider uses it through its built-in defaults;
// components that publish a Progress role explicitly call it directly. The
// human-readable value stays separate: use semantic_range_value_text for a
// Slider or pass `value` to semantic_describe_as.
semantic_numeric_range :: proc(
	ui: ^UI,
	value, minimum, maximum, step: f64,
) -> bool {
	if ui == nil || ui.runtime == nil || len(ui.runtime.pending) == 0 { return false }
	last := len(ui.runtime.pending)-1
	if ui.runtime.pending[last].kind != .Description { return false }
	pending := &ui.runtime.pending[last]
	if pending.semantic.role != .Slider && pending.semantic.role != .Progress { return false }
	pending.semantic.numeric_value = value
	pending.semantic.numeric_minimum = minimum
	pending.semantic.numeric_maximum = maximum
	pending.semantic.numeric_step = step
	pending.semantic.has_numeric_value = true
	return true
}

semantic_describe_as :: proc(
	ui: ^UI,
	id: Semantic_ID,
	role: Semantic_Role,
	label: string,
	description := "",
	value := "",
	states := Semantic_States{},
	actions := Semantic_Actions{},
) -> bool {
	if !semantic_id_is_valid(id) || !semantic_description(ui, role, label, description, value, states, actions) { return false }
	ui.runtime.pending[len(ui.runtime.pending)-1].description.semantic_id = id
	return true
}

// semantic_sync_node publishes only nodes with an explicit or built-in
// semantic role. Visual identity is a fallback for ordinary controls; logical
// collection items should supply a durable application Semantic_ID.
semantic_sync_node :: proc(rt: ^Runtime, node: ^Node, semantic: Semantic_Descriptor, previous_id: Semantic_ID) {
	if rt == nil || node == nil { return }
	if semantic.role == .None {
		if old, found := rt.semantic_entities[previous_id]; found && old.node.visual_node == node.id {
			_ = semantic_node_remove(rt, previous_id)
		}
		return
	}
	id := node.semantic_id
	if !semantic_id_is_valid(id) { id = semantic_visual_id(node.id) }
	if semantic_id_is_valid(previous_id) && previous_id != id {
		if old, found := rt.semantic_entities[previous_id]; found && old.node.visual_node == node.id {
			_ = semantic_node_remove(rt, previous_id)
		}
	}
	if semantic.role != .Text_Field {
		if old, found := &rt.semantic_entities[id]; found && old.node.role == .Text_Field && old.node.visual_node == node.id {
			_ = semantic_node_remove(rt, semantic_text_field_run_id(node.id))
		}
	}
	parent := semantic.parent
	if !semantic_id_is_valid(parent) && semantic_id_is_valid(semantic.collection_id) {
		parent = semantic.collection_id
	}
	node.semantic_parent_implicit = !semantic_id_is_valid(parent)
	if !semantic_id_is_valid(parent) {
		ancestor_id := node.parent
		for ancestor_id != 0 {
			rt.stats.semantic_parent_walk_steps += 1
			ancestor, found := rt.nodes[ancestor_id]
			if !found { break }
			if entity, semantic_found := &rt.semantic_entities[ancestor.semantic_id]; semantic_found && entity.node.visual_node == ancestor_id {
				parent = ancestor.semantic_id
				break
			}
			ancestor_id = ancestor.parent
		}
	}
	tree_order: u64 = 0
	if order, found := rt.semantic_tree_orders[node.id]; found { tree_order = order }
	if previous, found := &rt.semantic_entities[id]; found && previous.node.visual_node == node.id {
		tree_order = previous.node.tree_order
	}
	description := Semantic_Node_Description{
		id=id,
		role=semantic.role,
		label=semantic.label,
		description=semantic.description,
		value=semantic.value,
		states=semantic.states,
		actions=semantic_actions_resolve(rt, node, semantic, parent),
		parent=parent,
		visual_node=node.id,
		// Accessibility geometry shares the exact finalized edge grid used by
		// paint and hit testing. Re-describing an unchanged node must not briefly
		// publish its unsnapped solver target as a semantic bounds change.
		bounds=layout_node_finalized_geometry(rt, node.id).bounds,
		has_bounds=node.active && node.present,
		tree_order=tree_order,
		is_collection=semantic.is_collection,
		logical_count=semantic.logical_count,
		realized_first=semantic.realized_first,
		realized_last=semantic.realized_last,
		selected_id=semantic.selected_id,
		current_id=semantic.current_id,
		collection_id=semantic.collection_id,
		position_in_set=semantic.collection_index,
		numeric_value=semantic.numeric_value,
		numeric_minimum=semantic.numeric_minimum,
		numeric_maximum=semantic.numeric_maximum,
		numeric_step=semantic.numeric_step,
		has_numeric_value=semantic.has_numeric_value,
		text_run_character_lengths=semantic.text_run_character_lengths,
		text_selection=semantic.text_selection,
		live=semantic.live,
		live_atomic=semantic.live_atomic,
	}
	if semantic_id_is_valid(semantic.collection_id) {
		// Prefer the current description when the collection's new logical
		// count has not yet been reconciled. This also handles a retained
		// transient menu whose row count changed since its previous opening.
		pending_collection_found := false
		for pending in rt.pending {
			if pending.kind == .Description && pending.semantic.is_collection &&
			   pending.description.semantic_id == semantic.collection_id {
				description.size_of_set = pending.semantic.logical_count
				pending_collection_found = true
				break
			}
		}
		if !pending_collection_found {
			if collection, found := rt.semantic_entities[semantic.collection_id]; found {
				description.size_of_set = collection.node.logical_count
			}
		}
	}
	_ = semantic_node_set(rt, description)
	if semantic.role == .Text_Field && node.kind == .Text_Field {
		_ = semantic_text_field_accessibility_sync(rt, node)
	}
}

// semantic_reuse_unchanged reports whether semantic_sync_node, called for an
// exactly reused node, would leave every semantic product unchanged (#284).
// It covers ordinary controls only: text owners and runs, collections and
// their items, explicit parents, role removal and semantic-id changes keep the
// reference path, and the caller excludes adaptive alternatives.
//
// The reference path would resolve the same id, find the entity bound to
// this node, and compare a description built from the descriptor, the
// resolved parent, finalized geometry and visibility. All of those are
// compared here except the parent. The implicit parent is the first visual
// ancestor with a bound entity; it can only change if the visual parent chain
// changes or an entity is added, removed or rebound. structure-matching
// passes keep the chain, and the publication generation proves that no
// entity changed since a pass that resolved every parent under the same
// publication state.
semantic_reuse_unchanged :: proc(rt: ^Runtime, node: ^Node, semantic: Semantic_Descriptor, previous_id: Semantic_ID) -> bool {
	if !rt.semantic_reuse_pass_ready || rt.semantic_publication_generation != rt.semantic_reuse_clean_generation { return false }
	if semantic.role == .None || semantic.role == .Text_Field || semantic.role == .Text_Area || semantic.role == .Text_Run ||
	   node.kind == .Text_Field || !node.semantic_parent_implicit { return false }
	if semantic.is_collection || semantic_id_is_valid(semantic.collection_id) || semantic_id_is_valid(semantic.parent) ||
	   len(semantic.text_run_character_lengths) > 0 || semantic.text_selection.valid { return false }
	id := node.semantic_id
	if !semantic_id_is_valid(id) { id = semantic_visual_id(node.id) }
	if previous_id != id { return false }
	entity, found := &rt.semantic_entities[id]
	if !found || entity.collection_generation != 0 { return false }
	e := &entity.node
	if e.visual_node != node.id || e.role != semantic.role || e.is_virtual_item || e.is_collection ||
	   semantic_id_is_valid(e.collection_id) || e.position_in_set != semantic.collection_index || e.size_of_set != 0 ||
	   e.states != semantic.states ||
	   (e.actions != semantic.actions && e.actions != semantic_actions_resolve(rt, node, semantic, e.parent)) ||
	   e.scroll != semantic_scroll_from_node(node) ||
	   e.logical_count != semantic.logical_count || e.realized_first != semantic.realized_first ||
	   e.realized_last != semantic.realized_last || e.selected_id != semantic.selected_id || e.current_id != semantic.current_id ||
	   e.has_numeric_value != semantic.has_numeric_value || e.numeric_value != semantic.numeric_value ||
	   e.numeric_minimum != semantic.numeric_minimum || e.numeric_maximum != semantic.numeric_maximum ||
	   e.numeric_step != semantic.numeric_step || e.live != semantic.live || e.live_atomic != semantic.live_atomic ||
	   e.text_selection.valid || len(e.text_run_character_lengths) > 0 ||
	   e.has_bounds != (node.active && node.present) { return false }
	if e.label != semantic.label || e.description != semantic.description || e.value != semantic.value { return false }
	return e.bounds == layout_node_finalized_geometry(rt, node.id).bounds
}

// Called from the retained preorder rebuild, where the runtime is already
// walking every realized node after a structural change. This keeps semantic
// order aligned with keyed visual reorder without an extra per-frame scan.
semantic_sync_tree_order :: proc(rt: ^Runtime, node_id: Node_ID, tree_order: u64) {
	if rt == nil { return }
	rt.stats.semantic_order_nodes_examined += 1
	node, found := rt.nodes[node_id]
	if found && adaptive_node_has_alternative_ancestor(rt, node_id) { rt.semantic_tree_orders[node_id] = tree_order }
	else { delete_key(&rt.semantic_tree_orders, node_id) }
	if !found || !semantic_id_is_valid(node.semantic_id) { return }
	entity, semantic_found := rt.semantic_entities[node.semantic_id]
	if !semantic_found || entity.node.visual_node != node_id || entity.node.tree_order == tree_order { return }
	entity.node.tree_order = tree_order
	rt.semantic_entities[node.semantic_id] = entity
	rt.semantic_pending_changed[node.semantic_id] = true
	rt.semantic_pending_structure[node.semantic_id] = true
	rt.stats.semantic_entities_resolved += 1
}

// semantic_retire_node severs the visual lifetime without discarding an
// explicitly logical entity. The entity can be rebound to a later realization
// with the same Semantic_ID.
//
// Issue #352 boundary: "not currently materialized" is not the same as
// "removed from the UI".
//   - A virtual item (semantic_collection_virtual_item) is a logical
//     description with no visual lifetime; it stays until its collection is
//     pruned or the item is removed from the working set.
//   - A realized collection row that the live collection still names in
//     selected_id/current_id is a valid offscreen logical selection/current
//     item (#253); it stays detached with visual_node=0.
//   - An explicit semantic-focus identity (semantic_focus_set) is owned by
//     the application and survives visual unrealization so virtualization and
//     LOD changes reconnect it to a later realization.
//   - Everything else, including an ordinary control that merely carries the
//     .Selected or .Current state bit, is removed from the UI when its visual
//     node retires. Its Selected state must not turn into a detached ghost,
//     and its semantic entity must reject stale actions immediately (including
//     while a motion-presence exit still paints its picture).
semantic_retire_node :: proc(rt: ^Runtime, node: ^Node) {
	if node == nil { return }
	semantic_retire_node_id(rt, node, node.semantic_id)
}

semantic_retire_node_id :: proc(rt: ^Runtime, node: ^Node, id: Semantic_ID) {
	if rt == nil || node == nil || !semantic_id_is_valid(id) { return }
	entity, found := rt.semantic_entities[id]
	if !found || entity.node.visual_node != node.id { return }
	preserve := entity.node.is_virtual_item || rt.semantic_focus.id == id
	if !preserve && semantic_id_is_valid(entity.node.collection_id) {
		if collection, collection_found := rt.semantic_entities[entity.node.collection_id]; collection_found {
			preserve = collection.node.selected_id == id || collection.node.current_id == id
		}
	}
	if entity.node.is_collection {
		selected, selected_found := rt.semantic_entities[entity.node.selected_id]
		current, current_found := rt.semantic_entities[entity.node.current_id]
		focused_child, focused_found := rt.semantic_entities[rt.semantic_focus.id]
		// A detached collection remains logical truth only while a logical
		// (virtual) selected/current/focused member remains. A realized row that
		// was merely preserved because the collection named it does not keep a
		// closed collection alive.
		preserve = preserve ||
			(semantic_id_is_valid(entity.node.selected_id) && selected_found && selected.node.is_virtual_item) ||
			(semantic_id_is_valid(entity.node.current_id) && current_found && current.node.is_virtual_item) ||
			(focused_found && focused_child.node.collection_id == id && focused_child.node.is_virtual_item)
	}
	// A Select describes every option while it is open, so one that goes away was
	// removed or the popup closed. Neither leaves a logical row to come back to.
	if id.namespace == select_semantic_namespace { preserve = false }
	// What a canvas draws is nowhere else once the canvas is gone.
	if node.id in rt.canvas_targets { preserve = false }
	if preserve {
		preserved_generation := entity.collection_generation
		description := Semantic_Node_Description{
			id=entity.node.id,
			role=entity.node.role,
			label=entity.node.label,
			description=entity.node.description,
			value=entity.node.value,
			states=entity.node.states,
			actions=entity.node.actions,
			parent=entity.node.parent,
			visual_node=0,
			tree_order=entity.node.tree_order,
			is_collection=entity.node.is_collection,
			logical_count=entity.node.logical_count,
			realized_first=entity.node.realized_first,
			realized_last=entity.node.realized_last,
			selected_id=entity.node.selected_id,
			current_id=entity.node.current_id,
			collection_id=entity.node.collection_id,
			position_in_set=entity.node.position_in_set,
			size_of_set=entity.node.size_of_set,
			is_virtual_item=entity.node.is_virtual_item,
			numeric_value=entity.node.numeric_value,
			numeric_minimum=entity.node.numeric_minimum,
			numeric_maximum=entity.node.numeric_maximum,
			numeric_step=entity.node.numeric_step,
			has_numeric_value=entity.node.has_numeric_value,
			text_run_character_lengths=entity.node.text_run_character_lengths,
			text_selection=entity.node.text_selection,
			live=entity.node.live,
			live_atomic=entity.node.live_atomic,
		}
		_ = semantic_node_set(rt, description)
		entity, found = rt.semantic_entities[id]
		if found {
			entity.node.has_bounds = false
			entity.node.bounds = {}
			// semantic_node_set stamps the current touched collection generation.
			// A retiring row is not part of this frame's described working set
			// unless the collection explicitly re-describes or pins it; keeping
			// its old generation lets prune_touched_collections apply that boundary
			// instead of turning every retired Selected row into a one-frame ghost.
			entity.collection_generation = preserved_generation
			rt.semantic_entities[id] = entity
		}
		if found && entity.node.is_collection {
			// The collection remains logical truth only while it has a selected,
			// current, or semantically focused item. Advance its working-set
			// generation so detaching the visual owner drops incidental rows.
			rt.semantic_collection_generation += 1
			if rt.semantic_collection_generation == 0 { rt.semantic_collection_generation = 1 }
			rt.semantic_collection_touched[id] = rt.semantic_collection_generation
		}
	} else {
		_ = semantic_node_remove(rt, id)
	}
}

// semantic_prune_touched_collections bounds virtual semantics by the entities
// described for each collection explicitly rebuilt in this frame. An omitted
// collection in a reused subtree keeps its prior working set. Current,
// selected, and logical semantic-focus entities stay pinned beyond the range.
semantic_prune_touched_collections :: proc(rt: ^Runtime) {
	if rt == nil { return }
	if len(rt.semantic_collection_touched) == 0 && !rt.semantic_collection_prune_pending { return }
	// Consume the pending cleanup before removing rows. If removal of a nested
	// collection schedules another orphan pass, leave that request pending.
	rt.semantic_collection_prune_pending = false
	remove_ids := make([dynamic]Semantic_ID, 0, allocator=rt.scratch_allocator)
	for id, &entity in rt.semantic_entities {
		collection_id := entity.node.collection_id
		if !semantic_id_is_valid(collection_id) { continue }
		generation, touched := rt.semantic_collection_touched[collection_id]
		collection, collection_found := rt.semantic_entities[collection_id]
		if !collection_found {
			// The collection itself is gone: its members have no logical owner
			// left to be offscreen within.
			append(&remove_ids, id)
			continue
		}
		// A collection omitted from this build may live in an intentionally
		// reused retained subtree. Its previous semantic working set remains
		// authoritative until that collection is explicitly re-described.
		if !touched { continue }
		if entity.collection_generation == generation { continue }
		// The collection descriptor is authoritative for its members. State bits
		// on rows outside the described working set may be stale after selection
		// changes, because those rows are not necessarily emitted again.
		pinned := id == rt.semantic_focus.id || id == collection.node.selected_id || id == collection.node.current_id
		if pinned {
			entity.collection_generation = generation
		} else {
			append(&remove_ids, id)
		}
	}
	for id in remove_ids { _ = semantic_node_remove(rt, id) }
	delete(remove_ids)
}

semantic_keyboard_focus_resolve :: proc(rt: ^Runtime) -> Semantic_ID {
	if rt == nil { return {} }
	current := rt.focused
	for current != 0 {
		node, found := rt.nodes[current]
		if !found { return {} }
		if entity, semantic_found := rt.semantic_entities[node.semantic_id]; semantic_found && entity.node.visual_node == current {
			return node.semantic_id
		}
		current = node.parent
	}
	return {}
}

semantic_keyboard_focus_refresh :: proc(rt: ^Runtime) {
	if rt == nil { return }
	next := semantic_keyboard_focus_resolve(rt)
	if next != rt.semantic_keyboard_focus {
		rt.semantic_keyboard_focus = next
		rt.semantic_keyboard_focus_pending = true
	}
}

// semantic_action_request routes realized Press/Select/Focus actions through
// the same activation/focus machinery used by keyboard and pointer input. Press
// and Select focus the control they activate, as a click does.
// Actions on logical-only entities are queued for the next application build;
// callers decide whether to reveal or realize them.
semantic_action_request :: proc(
	rt: ^Runtime,
	id: Semantic_ID,
	action: Semantic_Action,
	text_value := "",
	numeric_value: f64 = 0,
	has_numeric_value := false,
) -> bool {
	if rt == nil || !semantic_id_is_valid(id) { return false }
	entity, found := rt.semantic_entities[id]
	if !found || !semantic_actions_has(entity.node.actions, action) { return false }
	if action == .None { return false }
	visual: ^Node
	if entity.node.visual_node != 0 {
		visual_found: bool
		visual, visual_found = rt.nodes[entity.node.visual_node]
		if !visual_found || visual == nil || !semantic_realized_action_owner_is_eligible(rt, entity.node, action) { return false }
	}
	if canvas_semantic_action(rt, id, entity.node, action) { return true }
	// Validate realized controls before specialized handlers mutate transient
	// state. Select Expand/Collapse otherwise bypass the modal-scope guard below.
	if select_semantic_action(rt, id, action) { return true }
	// Selection carries two text-run positions and must use the typed API above.
	if action == .Set_Text_Selection { return false }
	if visual != nil {
		#partial switch action {
		case .Press:
			// A button publishes whatever role suits it (a tree item, a list
			// option, a menu item). The visual node decides, not the role.
			if visual.kind != .Button && entity.node.role != .Button && entity.node.role != .Checkbox &&
			   entity.node.role != .Radio_Button { break }
			_ = focus_from_press(rt, visual)
			rt.activation_sequence += 1
			rt.activation_node = visual.id
			rt.stats.accessibility_action_wakes += 1
			invalidate_window(rt, "semantic action requested")
			record_trace(rt, .Action, visual.id, "semantic Press/Select routed as control activation")
			text_menu_activate(rt)
			return true
		case .Select:
			if entity.node.role != .Tab && entity.node.role != .List_Box_Option { break }
			_ = focus_from_press(rt, visual)
			rt.activation_sequence += 1
			rt.activation_node = visual.id
			rt.stats.accessibility_action_wakes += 1
			invalidate_window(rt, "semantic action requested")
			record_trace(rt, .Action, visual.id, "semantic Select routed as selection activation")
			return true
		case .Focus:
			if visual.focusable && focus(rt, visual.id) {
				rt.stats.accessibility_action_wakes += 1
				record_trace(rt, .Action, visual.id, "semantic Focus routed as keyboard focus")
				return true
			}
		case .Scroll_Forward, .Scroll_Backward:
			// The runtime owns a Scroll_View's offset. A scrolling collection
			// still queues, because its application owns realization.
			if !semantic_node_is_scroll_view(rt, &entity.node) { break }
			if semantic_scroll_view_page(rt, visual, action == .Scroll_Forward) {
				rt.stats.accessibility_action_wakes += 1
				record_trace(rt, .Action, visual.id, "semantic scroll paged the retained region")
			}
			return true
		case .Increment, .Decrement, .Set_Value:
			if visual.kind == .Slider {
				// ui.run owns the built-in slider interaction contract: stage the
				// requested value now so its next slider_f32 description reports
				// the change. Only its default visual identity is runtime-owned;
				// applications may assign custom semantics to the same control.
				is_builtin_slider := entity.node.role == .Slider &&
					id == semantic_visual_id(visual.id)
				if rt.ui_run_handles_slider_value_actions && is_builtin_slider {
					handled, changed := slider_apply_semantic_value_action(
						rt, visual, action, numeric_value, has_numeric_value,
					)
					if !handled { return false }
					if changed {
						rt.stats.accessibility_action_wakes += 1
						record_trace(rt, .Action, visual.id,
							"semantic slider value action staged for ui.run")
					}
					return true
				}
				break
			}
			// A custom control receives value actions through its interaction
			// scope when it opted in; otherwise they reach the application queue.
			switch interaction_scope_queue_semantic_action(rt, visual.id, action, numeric_value, has_numeric_value) {
			case .Queued:
				rt.stats.accessibility_action_wakes += 1
				record_trace(rt, .Action, visual.id, "semantic value action routed to interaction scope")
				return true
			case .Rejected:
				// The owner accepts this action but cannot receive this request.
				// Never fall through to the application queue in its place.
				return false
			case .Not_Routed:
			}
		case:
			// Collection actions are delivered as domain events even when a
			// visual node is present; they are not synthetic pointer input.
		}
	}
	if len(rt.semantic_requests)-rt.semantic_request_read_index >= SEMANTIC_REQUEST_QUEUE_CAPACITY { return false }
	copy := owned_with_allocator(text_value, rt.persistent_allocator)
	if len(text_value) > 0 && len(copy) == 0 { return false }
	rt.semantic_request_sequence += 1
	append(&rt.semantic_requests, Semantic_Request_Event{
		kind=.Perform,
		id=id,
		action=action,
		text_value=copy,
		numeric_value=numeric_value,
		has_numeric_value=has_numeric_value,
	})
	rt.stats.accessibility_action_wakes += 1
	invalidate_window(rt, "logical semantic action requested")
	record_trace(rt, .Action, entity.node.visual_node, "logical semantic action queued for application")
	return true
}

// semantic_reveal_request is deliberately separate from performing an action.
// It asks the owning application to reveal a logical collection item; that may
// change scroll position and realization, but does not synthesize a click. Any
// other realized node is scrolled into view by the runtime directly.
semantic_reveal_request :: proc(rt: ^Runtime, id: Semantic_ID) -> bool {
	if rt == nil || !semantic_id_is_valid(id) { return false }
	entity, found := rt.semantic_entities[id]
	if !found { return false }
	if !semantic_id_is_valid(entity.node.collection_id) { return semantic_reveal_realized(rt, entity.node) }
	if len(rt.semantic_requests)-rt.semantic_request_read_index >= SEMANTIC_REQUEST_QUEUE_CAPACITY { return false }
	if _, collection_found := rt.semantic_entities[entity.node.collection_id]; !collection_found { return false }
	rt.semantic_request_sequence += 1
	append(&rt.semantic_requests, Semantic_Request_Event{kind=.Reveal, id=id})
	rt.stats.accessibility_reveal_wakes += 1
	invalidate_window(rt, "logical semantic reveal requested")
	record_trace(rt, .Action, entity.node.visual_node, "logical semantic reveal queued for application")
	return true
}

// semantic_request_pop transfers ownership of one queued text value to the
// caller. Drain requests during the bounded application wake; do not poll while
// idle. Reveal is distinct from perform and can be handled without a visual node.
semantic_request_pop :: proc(rt: ^Runtime) -> (event: Semantic_Request_Event, found: bool) {
	if rt == nil || rt.semantic_request_read_index >= len(rt.semantic_requests) { return }
	event = rt.semantic_requests[rt.semantic_request_read_index]
	rt.semantic_requests[rt.semantic_request_read_index].text_value = ""
	rt.semantic_request_read_index += 1
	found = true
	if rt.semantic_request_read_index >= len(rt.semantic_requests) {
		clear(&rt.semantic_requests)
		rt.semantic_request_read_index = 0
	}
	return
}

semantic_request_event_destroy :: proc(rt: ^Runtime, event: ^Semantic_Request_Event) {
	if rt == nil || event == nil { return }
	if len(event.text_value) > 0 { delete(event.text_value, rt.persistent_allocator) }
	event^ = Semantic_Request_Event{}
}

semantic_sync_bounds :: proc(rt: ^Runtime, node: ^Node) {
	if rt == nil || node == nil || !semantic_id_is_valid(node.semantic_id) { return }
	entity, found := rt.semantic_entities[node.semantic_id]
	if !found || entity.node.visual_node != node.id { return }
	if !node.active || !node.present {
		if entity.node.has_bounds {
			entity.node.bounds = {}
			entity.node.has_bounds = false
			rt.semantic_entities[node.semantic_id] = entity
			rt.semantic_pending_changed[node.semantic_id] = true
			rt.stats.semantic_entities_resolved += 1
		}
		return
	}
	bounds := node.bounds
	if geometry, ok := rt.finalized_geometry[node.id]; ok && geometry.valid { bounds = geometry.bounds }
	if len(rt.canvas_targets) > 0 { canvas_targets_sync_bounds(rt, node) }
	if entity.node.visual_node != node.id || (entity.node.has_bounds && entity.node.bounds == bounds) { return }
	entity.node.visual_node = node.id
	entity.node.bounds = bounds
	entity.node.has_bounds = true
	rt.semantic_entities[node.semantic_id] = entity
	rt.semantic_pending_changed[node.semantic_id] = true
	rt.stats.semantic_entities_resolved += 1
}
