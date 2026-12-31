package alicorn
import "core:mem"

new_runtime :: proc(viewport: Rect, config := Runtime_Config{}) -> Runtime {
	persistent_backing_allocator := config.persistent_allocator
	if persistent_backing_allocator.procedure == nil {
		persistent_backing_allocator = context.allocator
	}
	scratch_backing_allocator := config.scratch_backing_allocator
	if scratch_backing_allocator.procedure == nil {
		scratch_backing_allocator = persistent_backing_allocator
	}
	capacity := config.trace_capacity
	if capacity < 1 { capacity = 1 }
	stats := config.allocation_stats
	stats_owned := false
	if stats == nil {
		stats = new(Runtime_Allocation_Stats, allocator=persistent_backing_allocator)
		stats_owned = true
	}
	persistent_state := new(Runtime_Allocator_State, allocator=persistent_backing_allocator)
	persistent_state^ = Runtime_Allocator_State{backing=persistent_backing_allocator, stats=stats, scratch=false}
	rt := Runtime{
		persistent_backing_allocator = persistent_backing_allocator,
		persistent_allocator = runtime_allocator(persistent_state),
		scratch_backing_allocator = scratch_backing_allocator,
		allocation_stats = stats,
		allocation_stats_owned = stats_owned,
		persistent_allocator_state = persistent_state,
		viewport = viewport,
		presentation_scale_x = 1,
		presentation_scale_y = 1,
		display_scale = 1,
		style_environment = DEFAULT_STYLE_ENVIRONMENT,
		root_text_scale = 1,
		invalidated = true,
	}
	rt.scratch_arena = new(mem.Dynamic_Arena, allocator=rt.persistent_allocator)
	mem.dynamic_arena_init(rt.scratch_arena, block_allocator=scratch_backing_allocator, array_allocator=rt.persistent_allocator)
	rt.scratch_allocator_state = new(Runtime_Allocator_State, allocator=rt.persistent_allocator)
	rt.scratch_allocator_state^ = Runtime_Allocator_State{
		backing=mem.dynamic_arena_allocator(rt.scratch_arena),
		stats=stats,
		scratch=true,
	}
	rt.scratch_allocator = runtime_allocator(rt.scratch_allocator_state)
	rt.nodes = make(map[Node_ID]^Node, allocator=rt.persistent_allocator)
	rt.region_nodes = make(map[string]Region_Index_Entry, allocator=rt.persistent_allocator)
	rt.staged_controls = make([dynamic]Node_ID, 0, allocator=rt.persistent_allocator)
	rt.regions_awaiting_input = make(map[Node_ID]bool, allocator=rt.persistent_allocator)
	rt.region_appearance_revisions = make(map[Node_ID]Style_Appearance_Revision, allocator=rt.persistent_allocator)
	rt.drag_preview_modes = make(map[Node_ID]Drag_Preview_Mode, allocator=rt.persistent_allocator)
	rt.file_drag_sources = make(map[Node_ID]File_Drag_Source, allocator=rt.persistent_allocator)
	rt.drag_tracking_options = make(map[Node_ID]Drag_Tracking_Options, allocator=rt.persistent_allocator)
	rt.controlled_text_fields = make(map[Node_ID]Controlled_Text_Field_State, allocator=rt.persistent_allocator)
	rt.interaction_scopes = make([dynamic]Retained_Interaction_Scope, 0, allocator=rt.persistent_allocator)
	rt.pending_interaction_scopes = make([dynamic]Retained_Interaction_Scope, 0, allocator=rt.persistent_allocator)
	rt.interaction_events = make([dynamic]Interaction_Event_Record, 0, allocator=rt.persistent_allocator)
	rt.interaction_semantic_actions = make([dynamic]Interaction_Semantic_Action_Record, 0, allocator=rt.persistent_allocator)
	rt.interaction_after_frame = make([dynamic]Retained_After_Frame_Callback, 0, allocator=rt.persistent_allocator)
	rt.modal_focus = make([dynamic]Modal_Focus_Entry, 0, allocator=rt.persistent_allocator)
	rt.modal_initial_focus_requests = make([dynamic]Node_ID, 0, allocator=rt.persistent_allocator)
	rt.dispatching_after_frame = make([dynamic]Retained_After_Frame_Callback, 0, allocator=rt.persistent_allocator)
	rt.restore_controls = make(map[Restore_Target]^Restore_Control_State, allocator=rt.persistent_allocator)
	rt.measure_states = make(map[Node_ID]Measure_State, allocator=rt.persistent_allocator)
	rt.measure_queue = make([dynamic]Measure_Queue_Entry, 0, allocator=rt.persistent_allocator)
	rt.finalized_geometry = make(map[Node_ID]Finalized_Geometry, allocator=rt.persistent_allocator)
	rt.computed_styles = make(map[Node_ID]Computed_Style, allocator=rt.persistent_allocator)
	rt.semantic_surfaces = make(map[Node_ID]Semantic_Surface_Style, allocator=rt.persistent_allocator)
	rt.pointer_hit_shapes = make(map[Node_ID]Pointer_Hit_Shape, allocator=rt.persistent_allocator)
	rt.surface_top_edge_links = make(map[Node_ID]Node_ID, allocator=rt.persistent_allocator)
	rt.visual_parts = make(map[Node_ID]Visual_Part_Style, allocator=rt.persistent_allocator)
	rt.semantic_entities = make(map[Semantic_ID]Semantic_Entity, allocator=rt.persistent_allocator)
	rt.semantic_tree_orders = make(map[Node_ID]u64, allocator=rt.persistent_allocator)
	rt.adaptive_semantic_descriptors = make(map[Node_ID]Semantic_Descriptor, allocator=rt.persistent_allocator)
	rt.adaptive_semantic_previous_ids = make(map[Node_ID]Semantic_ID, allocator=rt.persistent_allocator)
	rt.semantic_pending_changed = make(map[Semantic_ID]bool, allocator=rt.persistent_allocator)
	rt.semantic_pending_added = make(map[Semantic_ID]bool, allocator=rt.persistent_allocator)
	rt.semantic_pending_structure = make(map[Semantic_ID]bool, allocator=rt.persistent_allocator)
	rt.semantic_pending_removed = make(map[Semantic_ID]bool, allocator=rt.persistent_allocator)
	rt.semantic_last_changed = make([dynamic]Semantic_ID, 0, allocator=rt.persistent_allocator)
	rt.semantic_last_removed = make([dynamic]Semantic_ID, 0, allocator=rt.persistent_allocator)
	rt.semantic_collection_touched = make(map[Semantic_ID]u64, allocator=rt.persistent_allocator)
	rt.semantic_requests = make([dynamic]Semantic_Request_Event, 0, allocator=rt.persistent_allocator)
	rt.order = make([dynamic]Node_ID, 0, allocator=rt.persistent_allocator)
	rt.top_level = make([dynamic]Node_ID, 0, allocator=rt.persistent_allocator)
	rt.pending = make([dynamic]Pending_Item, 0, allocator=rt.persistent_allocator)
	rt.applied_structure = make([dynamic]Applied_Structure_Entry, 0, allocator=rt.persistent_allocator)
	rt.motion_intent_requests = make([dynamic]Motion_Intent_Request, 0, allocator=rt.persistent_allocator)
	rt.scroll_visibility_requests = make([dynamic]Scroll_Visibility_Request, 0, allocator=rt.persistent_allocator)
	rt.seen = make(map[Node_ID]Identity_First_Node, allocator=rt.persistent_allocator)
	rt.identity_scopes = make(map[Node_ID]Identity_Declaration, allocator=rt.persistent_allocator)
	rt.semantic_publication_generation = 1
	rt.source_hash_memo = new(Source_Hash_Memo, rt.persistent_allocator)
	rt.grid_pending_scopes = make(map[Node_ID]bool, allocator=rt.persistent_allocator)
	rt.stack = make([dynamic]Node_ID, 0, allocator=rt.persistent_allocator)
	rt.identity_stack = make([dynamic]Node_ID, 0, allocator=rt.persistent_allocator)
	rt.identity_labels = make([dynamic]string, 0, allocator=rt.persistent_allocator)
	rt.identity_key_u64 = make([dynamic]u64, 0, allocator=rt.persistent_allocator)
	rt.identity_key_numeric = make([dynamic]bool, 0, allocator=rt.persistent_allocator)
	rt.identity_key_kind = make([dynamic]u8, 0, allocator=rt.persistent_allocator)
	rt.identity_key_pair = make([dynamic]UI_Key_Pair, 0, allocator=rt.persistent_allocator)
	rt.style_themes = make([dynamic]Style_Theme, 0, allocator=rt.persistent_allocator)
	append(&rt.style_themes, DEFAULT_STYLE_THEME)
	rt.button_looks = make([dynamic]Runtime_Button_Look, 0, allocator=rt.persistent_allocator)
	rt.button_look_index = make(map[Button_Look_ID]Button_Look_Index, allocator=rt.persistent_allocator)
	rt.style_theme_appearance_generations = make([dynamic]u64, 0, allocator=rt.persistent_allocator)
	append(&rt.style_theme_appearance_generations, 1)
	rt.style_materials = make([dynamic]Style_Material, 0, allocator=rt.persistent_allocator)
	rt.style_scope_stack = make([dynamic]Style_Environment_Scope, 0, allocator=rt.persistent_allocator)
	rt.adaptive_description_scopes = make([dynamic]Adaptive_Description_Scope, 0, allocator=rt.persistent_allocator)
	rt.layout_roots = make([dynamic]Node_ID, 0, allocator=rt.persistent_allocator)
	rt.paint_queue = make([dynamic]Node_ID, 0, allocator=rt.persistent_allocator)
	rt.presentation_need.present_every_frame = PRESENT_EVERY_FRAME
	rt.display = make([dynamic]Paint_Command, 0, allocator=rt.persistent_allocator)
	rt.display_target = make([dynamic]Paint_Command, 0, allocator=rt.persistent_allocator)
	rt.presentation_outputs = make([dynamic]Presentation_Output_State, 0, allocator=rt.persistent_allocator)
	rt.images = make(map[u64]Image_Resource, allocator=rt.persistent_allocator)
	rt.gpu_surface_images = make(map[Node_ID][dynamic]GPU_Surface_Image, allocator=rt.persistent_allocator)
	rt.gpu_surface_point_markers = make(map[Node_ID][dynamic]GPU_Surface_Point_Marker, allocator=rt.persistent_allocator)
	rt.gpu_surface_stroke_paths = make(map[Node_ID]GPU_Surface_Retained_Stroke_Path, allocator=rt.persistent_allocator)
	gpu_surface_drawing_init(&rt)
	rt.trace = Trace_Ring{events = make([dynamic]Trace_Event, capacity, allocator=rt.persistent_allocator)}
	when APP_MUTATION_DIAGNOSTICS_ENABLED {
		rt.application_mutation_tracking.entries = make([dynamic]Application_Mutation_Entry, 0, allocator=rt.persistent_allocator)
	}
	rt.actions = make([dynamic]Action_Entry, 0, allocator=rt.persistent_allocator)
	when LAYOUT_OVERFLOW_DIAGNOSTICS_ENABLED { layout_overflow_init(&rt) }
	rt.text_engine = new_text_engine("runtime text", false, rt.persistent_allocator)
	return rt
}

