package alicorn

// Style_Inspection_Cache_State describes whether the retained cache entry is
// suitable for the current node state. Inspection never creates or repairs
// these entries.
Style_Inspection_Cache_State :: enum u8 { Not_Applicable, Missing, Current, Stale }

// Style_Inspection_Transition is a bounded, passive copy of transition
// presentation for a Button. Presented values are Alicorn's latest retained
// samples; they do not claim that a native compositor has displayed them.
Style_Inspection_Transition :: struct {
	valid: bool,
	surface_active: bool,
	surface_presented: Color,
	surface_response: Style_Transition_Response,
	surface_duration_ns: u64,
	surface_easing: Style_Transition_Easing,
	opacity_active: bool,
	opacity_target: f64,
	opacity_presented: f64,
	opacity_response: Style_Transition_Response,
	opacity_duration_ns: u64,
	opacity_easing: Style_Transition_Easing,
	translation_active: bool,
	translation_target: Motion_Vector2,
	translation_presented: Motion_Vector2,
	translation_response: Style_Transition_Response,
	translation_duration_ns: u64,
	translation_easing: Style_Transition_Easing,
}

// Style_Inspection_Presented records paint values from the retained display
// list. They are the last Runtime presentation values, not a GPU/display-server
// presentation timestamp.
Style_Inspection_Presented :: struct {
	has_surface_fill: bool,
	surface_fill: Color,
	has_text_color: bool,
	text_color: Color,
	has_border_color: bool,
	border_color: Color,
	has_track_fill: bool,
	track_fill: Color,
	has_fill_color: bool,
	fill_color: Color,
	has_thumb_fill: bool,
	thumb_fill: Color,
	has_semantic_surface_fill: bool,
	semantic_surface_fill: Color,
}

// Style_Node_Inspection is a fixed-size, per-node diagnostic value. Its
// computed target is resolved from current retained inputs without touching
// Runtime caches, counters, motion state, dirty queues, or scheduling. Source
// strings are borrowed from the Runtime and remain valid while their node does.
Style_Node_Inspection :: struct {
	valid: bool,
	node: Node_ID,
	kind: Node_Kind,
	source: Source_Site,
	has_style: bool,
	family: Computed_Style_Family,
	cache_state: Style_Inspection_Cache_State,
	target: Computed_Style,
	has_cached_style: bool,
	cached_style: Computed_Style,
	has_semantic_surface: bool,
	semantic_surface_cache_state: Style_Inspection_Cache_State,
	semantic_surface_target: Computed_Style,
	presented: Style_Inspection_Presented,
	motion: Motion_Diagnostic_Owner_Snapshot,
	transition: Style_Inspection_Transition,
}

// Style_Node_Inspect resolves the authoritative style target and copies the
// existing retained presentation. It is intentionally bounded to one node.
Style_Node_Inspect :: proc(rt: ^Runtime, node_id: Node_ID) -> Style_Node_Inspection {
	if rt == nil { return {} }
	node, found := rt.nodes[node_id]
	if !found || node == nil { return {} }
	snapshot := Style_Node_Inspection{
		valid=true,
		node=node_id,
		kind=node.kind,
		source=node.site,
		cache_state=.Not_Applicable,
	}
	target: Computed_Style
	state: Button_Visual_State
	#partial switch node.kind {
	case .Button:
		state = style_button_visual_state_resolve(rt, node)
		drop_target := node.drop_position == .On
		target = style_node_inspection_button_target(rt, node, state, drop_target)
		snapshot.transition = style_node_inspection_button_transition(rt, node, target, state)
		snapshot.motion = motion_diagnostics_owner_snapshot(rt, node_id)
	case .Checkbox:
		control_state := Checkbox_Visual_State{
			checked=node.paint_value&1 != 0,
			hovered=node.hovered,
			pressed=node.pressed,
			disabled=node.disabled,
			focused=rt.focused == node.id,
		}
		target = style_node_inspection_checkbox_target(rt, node, control_state)
	case .Slider:
		control_state := Slider_Visual_State{
			hovered=node.hovered,
			pressed=node.pressed,
			disabled=node.disabled,
			focused=rt.focused == node.id,
		}
		target = style_node_inspection_slider_target(rt, node, control_state)
	case .Text_Field:
		control_state := Text_Field_Visual_State{hovered=node.hovered, focused=rt.focused == node.id}
		target = style_node_inspection_text_field_target(rt, node, control_state)
	case .Scroll_Region:
		control_state := Scrollbar_Visual_State{hovered=node.hovered, pressed=rt.scrollbar_drag_node == node.id}
		target = style_node_inspection_scrollbar_target(rt, node, control_state)
	case:
		if style, has_style := rt.semantic_surfaces[node_id]; has_style && style.defined {
			target = style_node_inspection_surface_target(rt, node, style)
		}
	}
	if !target.valid { return snapshot }
	snapshot.has_style = true
	snapshot.family = target.family
	snapshot.target = target
	snapshot.cache_state, snapshot.has_cached_style, snapshot.cached_style =
		style_node_inspection_cache_state(rt, node, target)
	if surface, has_surface := rt.semantic_surfaces[node_id]; has_surface && surface.defined {
		surface_target := style_node_inspection_surface_target(rt, node, surface)
		if surface_target.valid {
			snapshot.has_semantic_surface = true
			snapshot.semantic_surface_target = surface_target
			snapshot.semantic_surface_cache_state, _, _ =
				style_node_inspection_cache_state(rt, node, surface_target)
		}
	}
	snapshot.presented = style_node_inspection_presented(rt, node)
	return snapshot
}

style_node_inspection_presented :: proc(rt: ^Runtime, node: ^Node) -> Style_Inspection_Presented {
	if rt == nil || node == nil { return {} }
	presented := Style_Inspection_Presented{}
	surface_index := 0
	for command in rt.display {
		if command.owner != node.id { continue }
		if surface, is_surface := command.payload.(Surface_Paint); is_surface {
			if command.semantic_surface_fill {
				presented.has_semantic_surface_fill = true
				presented.semantic_surface_fill = surface.fill
			}
			#partial switch node.kind {
			case .Button:
				if !presented.has_surface_fill {
					presented.has_surface_fill = true
					presented.surface_fill = surface.fill
				}
			case .Checkbox:
				if surface_index == 0 {
					presented.has_border_color = true
					presented.border_color = surface.fill
				} else if surface_index == 1 {
					presented.has_surface_fill = true
					presented.surface_fill = surface.fill
				}
			case .Slider:
				if surface_index == 0 {
					presented.has_track_fill = true
					presented.track_fill = surface.fill
				} else if surface_index == 1 {
					presented.has_fill_color = true
					presented.fill_color = surface.fill
				} else if surface_index == 2 {
					presented.has_thumb_fill = true
					presented.thumb_fill = surface.fill
				}
			case .Text_Field:
				if !presented.has_surface_fill {
					presented.has_surface_fill = true
					presented.surface_fill = surface.fill
				}
			case .Scroll_Region:
				if command.bounds == node.scrollbar_vertical_track || command.bounds == node.scrollbar_horizontal_track {
					presented.has_track_fill = true
					presented.track_fill = surface.fill
				} else if command.bounds == node.scrollbar_vertical_thumb || command.bounds == node.scrollbar_horizontal_thumb {
					presented.has_thumb_fill = true
					presented.thumb_fill = surface.fill
				}
			}
			surface_index += 1
		} else if text, is_text := command.payload.(Text_Paint); is_text {
			if !presented.has_text_color {
				presented.has_text_color = true
				presented.text_color = text.color
			}
		}
	}
	return presented
}

style_node_inspection_cache_state :: proc(
	rt: ^Runtime,
	node: ^Node,
	target: Computed_Style,
) -> (state: Style_Inspection_Cache_State, has_cached: bool, cached: Computed_Style) {
	if rt == nil || node == nil || !target.valid { return .Not_Applicable, false, {} }
	state = .Missing
	cached, has_cached = rt.computed_styles[node.id]
	if !has_cached { return }
	state = .Stale
	if cached.valid && cached.family == target.family && cached.provenance == target.provenance &&
		cached.dependencies == target.dependencies &&
		style_generations_match(node.style_generations, cached.generations, cached.dependencies) {
		state = .Current
	}
	return
}

style_node_inspection_button_target :: proc(
	rt: ^Runtime,
	node: ^Node,
	state: Button_Visual_State,
	drop_target_on: bool,
) -> Computed_Style {
	recipe := style_button_recipe(rt, node.style_environment, node.button_variant, node.button_look)
	dependencies := BUTTON_STYLE_DEPENDENCIES
	if recipe.rest_surface.defined || recipe.pressed_surface.defined { dependencies += {.Material} }
	resolved := style_button_resolve(rt, node.style_environment, node.button_variant, state, drop_target_on, node.button_look)
	return Computed_Style{
		family=.Button,
		payload=resolved,
		dependencies=dependencies,
		generations=style_generations_snapshot(node.style_generations, dependencies),
		provenance=style_button_provenance(node.style_environment, node.button_variant, state, drop_target_on, node.button_look),
		valid=true,
	}
}

style_node_inspection_checkbox_target :: proc(rt: ^Runtime, node: ^Node, state: Checkbox_Visual_State) -> Computed_Style {
	recipe := style_checkbox_recipe(rt, node.style_environment)
	resolved := style_checkbox_resolve(rt, node.style_environment, recipe, state)
	return Computed_Style{
		family=.Checkbox, payload=resolved, dependencies=CHECKBOX_STYLE_DEPENDENCIES,
		generations=style_generations_snapshot(node.style_generations, CHECKBOX_STYLE_DEPENDENCIES),
		provenance=style_checkbox_provenance(node.style_environment, state), valid=true,
	}
}

style_node_inspection_slider_target :: proc(rt: ^Runtime, node: ^Node, state: Slider_Visual_State) -> Computed_Style {
	recipe := style_slider_recipe(rt, node.style_environment)
	resolved := style_slider_resolve(rt, node.style_environment, recipe, state)
	return Computed_Style{
		family=.Slider, payload=resolved, dependencies=SLIDER_STYLE_DEPENDENCIES,
		generations=style_generations_snapshot(node.style_generations, SLIDER_STYLE_DEPENDENCIES),
		provenance=style_slider_provenance(node.style_environment, state), valid=true,
	}
}

style_node_inspection_text_field_target :: proc(rt: ^Runtime, node: ^Node, state: Text_Field_Visual_State) -> Computed_Style {
	recipe := style_text_field_recipe(rt, node.style_environment)
	resolved := style_text_field_resolve(rt, node.style_environment, recipe, state)
	return Computed_Style{
		family=.Text_Field, payload=resolved, dependencies=TEXT_FIELD_STYLE_DEPENDENCIES,
		generations=style_generations_snapshot(node.style_generations, TEXT_FIELD_STYLE_DEPENDENCIES),
		provenance=style_text_field_provenance(node.style_environment, state), valid=true,
	}
}

style_node_inspection_scrollbar_target :: proc(rt: ^Runtime, node: ^Node, state: Scrollbar_Visual_State) -> Computed_Style {
	recipe := style_scrollbar_recipe(rt, node.style_environment)
	resolved := style_scrollbar_resolve(rt, node.style_environment, recipe, state, node.scrollbar_thumb_role)
	return Computed_Style{
		family=.Scrollbar, payload=resolved, dependencies=SCROLLBAR_STYLE_DEPENDENCIES,
		generations=style_generations_snapshot(node.style_generations, SCROLLBAR_STYLE_DEPENDENCIES),
		provenance=style_scrollbar_provenance(node.style_environment, state, node.scrollbar_thumb_role), valid=true,
	}
}

style_node_inspection_surface_target :: proc(
	rt: ^Runtime,
	node: ^Node,
	style: Semantic_Surface_Style,
) -> Computed_Style {
	resolved, ok := style_semantic_surface_resolve(rt, node.style_environment, style)
	if !ok { return {} }
	return Computed_Style{
		family=.Semantic_Surface, payload=resolved, dependencies=SEMANTIC_SURFACE_STYLE_DEPENDENCIES,
		generations=style_generations_snapshot(node.style_generations, SEMANTIC_SURFACE_STYLE_DEPENDENCIES),
		provenance=style_semantic_surface_provenance(node.style_environment, style), valid=true,
	}
}

style_node_inspection_button_transition :: proc(
	rt: ^Runtime,
	node: ^Node,
	target: Computed_Style,
	state: Button_Visual_State,
) -> Style_Inspection_Transition {
	if rt == nil || node == nil || !target.valid { return {} }
	motion_owner, found := rt.motion_owners[node.id]
	if !found || motion_owner.style_transition == nil { return {} }
	style := motion_owner.style_transition^
	if !style.initialized { return {} }
	resolved := target.payload.(Button_Resolved_Style)
	recipe := style_button_recipe(rt, node.style_environment, node.button_variant, node.button_look)
	opacity_target, translation_target, has_opacity, has_translation := style_transition_visual_targets(recipe, state)
	transition := Style_Inspection_Transition{valid=true}
	transition.surface_presented = resolved.surface
	transition.surface_response = .Immediate
	if style.surface.initialized {
		transition.surface_presented = style.surface.presented
		transition.surface_active = style.surface.active ||
			(style.surface_mode == .Motion && style.surface_motion_owned && motion_owner.surface_color_active)
		if style.surface_mode == .Timed {
			transition.surface_response = .Timed
			transition.surface_duration_ns = style.surface.segment.duration_ns
			transition.surface_easing = style.surface.segment.easing
		} else if style.surface_mode == .Motion {
			transition.surface_response = .Spring
			if style.surface_motion_owned && motion_owner.has_surface_color {
				transition.surface_presented = motion_owner.presented_surface_color
			}
		}
	}
	transition.opacity_target = opacity_target
	transition.opacity_presented = opacity_target
	transition.opacity_response = .Immediate
	if has_opacity && style.opacity.initialized {
		transition.opacity_presented = style.opacity.presented
		transition.opacity_active = style.opacity.active ||
			(style.opacity_mode == .Motion && style.opacity_motion_owned && motion_owner.opacity_active)
		if style.opacity_mode == .Timed {
			transition.opacity_response = .Timed
			transition.opacity_duration_ns = style.opacity.segment.duration_ns
			transition.opacity_easing = style.opacity.segment.easing
		} else if style.opacity_mode == .Motion {
			transition.opacity_response = .Spring
			if style.opacity_motion_owned && motion_owner.has_opacity {
				transition.opacity_presented = f64(motion_owner.presented_opacity)
			}
		}
	}
	transition.translation_target = translation_target
	transition.translation_presented = translation_target
	transition.translation_response = .Immediate
	if has_translation && style.translation.initialized {
		transition.translation_presented = style.translation.presented
		transition.translation_active = style.translation.active ||
			(style.translation_mode == .Motion && style.translation_motion_owned && motion_owner.translation_active)
		if style.translation_mode == .Timed {
			transition.translation_response = .Timed
			transition.translation_duration_ns = style.translation.segment.duration_ns
			transition.translation_easing = style.translation.segment.easing
		} else if style.translation_mode == .Motion {
			transition.translation_response = .Spring
			if style.translation_motion_owned && motion_owner.has_translation {
				transition.translation_presented = Motion_Vector2{
					f64(motion_owner.presented_translation[0]),
					f64(motion_owner.presented_translation[1]),
				}
			}
		}
	}
	return transition
}
