package alicorn

// Theme-local token IDs are valid only while both their theme and the
// dependency generations that produced the resolved value still match.
BUTTON_STYLE_DEPENDENCIES :: Style_Domains{.Paint}
CHECKBOX_STYLE_DEPENDENCIES :: Style_Domains{.Paint}
SLIDER_STYLE_DEPENDENCIES :: Style_Domains{.Paint}
TEXT_FIELD_STYLE_DEPENDENCIES :: Style_Domains{.Paint}
SCROLLBAR_STYLE_DEPENDENCIES :: Style_Domains{.Paint}
SEMANTIC_SURFACE_STYLE_DEPENDENCIES :: Style_Domains{.Paint, .Material}

style_button_state_bits :: proc(state: Button_Visual_State) -> u8 {
	bits := u8(0)
	if state.selected { bits |= 1 << 0 }
	if state.hovered { bits |= 1 << 1 }
	if state.pressed { bits |= 1 << 2 }
	if state.disabled { bits |= 1 << 3 }
	if state.focused { bits |= 1 << 4 }
	return bits
}

style_button_state_from_bits :: proc(bits: u8) -> Button_Visual_State {
	return Button_Visual_State{
		selected=(bits & (1 << 0)) != 0,
		hovered=(bits & (1 << 1)) != 0,
		pressed=(bits & (1 << 2)) != 0,
		disabled=(bits & (1 << 3)) != 0,
		focused=(bits & (1 << 4)) != 0,
	}
}

style_text_field_state_bits :: proc(state: Text_Field_Visual_State) -> u8 {
	bits := u8(0)
	if state.hovered { bits |= 1 << 0 }
	if state.focused { bits |= 1 << 1 }
	return bits
}

style_checkbox_state_bits :: proc(state: Checkbox_Visual_State) -> u8 {
	bits := u8(0)
	if state.checked { bits |= 1 << 0 }
	if state.hovered { bits |= 1 << 1 }
	if state.pressed { bits |= 1 << 2 }
	if state.disabled { bits |= 1 << 3 }
	if state.focused { bits |= 1 << 4 }
	return bits
}

style_slider_state_bits :: proc(state: Slider_Visual_State) -> u8 {
	bits := u8(0)
	if state.hovered { bits |= 1 << 0 }
	if state.pressed { bits |= 1 << 1 }
	if state.disabled { bits |= 1 << 2 }
	if state.focused { bits |= 1 << 3 }
	return bits
}

style_scrollbar_state_bits :: proc(state: Scrollbar_Visual_State) -> u8 {
	bits := u8(0)
	if state.hovered { bits |= 1 << 0 }
	if state.pressed { bits |= 1 << 1 }
	return bits
}

style_accessibility_state_bits :: proc(environment: Style_Environment) -> u8 {
	preferences := environment.accessibility
	bits := u8(0)
	if preferences.increased_contrast { bits |= 1 << 0 }
	if preferences.reduce_motion { bits |= 1 << 1 }
	if preferences.reduce_transparency { bits |= 1 << 2 }
	if preferences.differentiate_without_color { bits |= 1 << 3 }
	return bits
}

style_button_provenance :: proc(
	environment: Style_Environment,
	variant: Button_Variant,
	state: Button_Visual_State,
	drop_target_on: bool,
	look := Button_Look_Index(0),
) -> Style_Provenance {
	return Style_Provenance{
		theme=environment.theme,
		accent=environment.accent,
		variant=u8(variant),
		look=look,
		state_bits=style_button_state_bits(state),
		accessibility_bits=style_accessibility_state_bits(environment),
		drop_target_on=drop_target_on,
	}
}

// style_button_visual_state_resolve is shared by painting, composed Button
// parts, and diagnostics so focus and context-menu navigation cannot resolve
// to different recipe states.
style_button_visual_state_resolve :: proc(rt: ^Runtime, node: ^Node) -> Button_Visual_State {
	if rt == nil || node == nil { return {} }
	focused := rt.focused == node.id
	parent_is_context_menu := style_node_is_inside_context_menu(rt, node)
	hovered := visual_part_owner_hovered(rt, node.id)
	if parent_is_context_menu { hovered = node.hovered || focused }
	return Button_Visual_State{
		focused=focused,
		selected=node.selected,
		hovered=hovered,
		pressed=node.pressed,
		disabled=node.disabled,
	}
}

@(private)
style_node_is_inside_context_menu :: proc(rt: ^Runtime, node: ^Node) -> bool {
	if rt == nil || node == nil { return false }
	parent_id := node.parent
	for parent_id != 0 {
		parent, found := rt.nodes[parent_id]
		if !found || parent == nil { return false }
		if parent.kind == .Context_Menu_Panel { return true }
		parent_id = parent.parent
	}
	return false
}

@(private)
style_context_menu_button_feedback :: proc(
	rt: ^Runtime,
	node: ^Node,
	state: Button_Visual_State,
	resolved: Button_Resolved_Style,
) -> Button_Resolved_Style {
	if rt == nil || node == nil || node.button_variant != .Quiet || node.button_look != 0 {
		return resolved
	}
	result := resolved
	if !style_node_is_inside_context_menu(rt, node) { return result }
	// Preserve the theme's disabled recipe. The menu-specific treatment only
	// adds feedback for enabled rows; it must not erase a disabled appearance.
	if state.disabled || node.disabled { return result }

	// Keep menu feedback local to rows inside the shared popup surface. Quiet
	// toolbar and icon buttons continue to use their own theme recipe.
	base := result.surface
	base.a = 1
	if state.pressed {
		result.surface = color_mix(base, style_environment_color(rt, node.style_environment, .Accent_Pressed), 0.68)
	} else if state.focused {
		result.surface = color_mix(base, style_environment_color(rt, node.style_environment, .Accent_Hover), 0.44)
	} else if state.hovered {
		result.surface = color_mix(base, style_environment_color(rt, node.style_environment, .Accent_Hover), 0.26)
	}
	return result
}

style_text_field_provenance :: proc(environment: Style_Environment, state: Text_Field_Visual_State) -> Style_Provenance {
	return Style_Provenance{
		theme=environment.theme,
		accent=environment.accent,
		state_bits=style_text_field_state_bits(state),
		accessibility_bits=style_accessibility_state_bits(environment),
	}
}

style_checkbox_provenance :: proc(environment: Style_Environment, state: Checkbox_Visual_State) -> Style_Provenance {
	return Style_Provenance{
		theme=environment.theme,
		accent=environment.accent,
		state_bits=style_checkbox_state_bits(state),
		accessibility_bits=style_accessibility_state_bits(environment),
	}
}

style_slider_provenance :: proc(environment: Style_Environment, state: Slider_Visual_State) -> Style_Provenance {
	return Style_Provenance{
		theme=environment.theme,
		accent=environment.accent,
		state_bits=style_slider_state_bits(state),
		accessibility_bits=style_accessibility_state_bits(environment),
	}
}

style_scrollbar_provenance :: proc(
	environment: Style_Environment,
	state: Scrollbar_Visual_State,
	thumb_role: Style_Extension_Color_Role_ID = 0,
) -> Style_Provenance {
	return Style_Provenance{
		theme=environment.theme,
		accent=environment.accent,
		state_bits=style_scrollbar_state_bits(state),
		accessibility_bits=style_accessibility_state_bits(environment),
		control_signature=u64(thumb_role),
	}
}

style_semantic_surface_provenance :: proc(environment: Style_Environment, style: Semantic_Surface_Style) -> Style_Provenance {
	return Style_Provenance{
		theme=environment.theme,
		accent=environment.accent,
		accessibility_bits=style_accessibility_state_bits(environment),
		surface_signature=semantic_surface_style_hash(style),
	}
}

// A cache hit is allowed only for the same recipe family, semantic inputs and
// declared dependency generations. Focused tests and the inspector use this
// same predicate to assert exact cache boundaries.
style_computed_cache_matches :: proc(
	rt: ^Runtime,
	node: ^Node,
	family: Computed_Style_Family,
	provenance: Style_Provenance,
	dependencies: Style_Domains,
) -> bool {
	if rt == nil || node == nil { return false }
	computed, found := rt.computed_styles[node.id]
	return found && computed.valid && computed.family == family &&
	       computed.provenance == provenance && computed.dependencies == dependencies &&
	       style_generations_match(node.style_generations, computed.generations, dependencies)
}

style_computed_cache_invalidate :: proc(rt: ^Runtime, node: Node_ID) {
	if rt == nil { return }
	computed, found := rt.computed_styles[node]
	if !found { return }
	computed.valid = false
	rt.computed_styles[node] = computed
}

style_computed_cache_store :: proc(rt: ^Runtime, node: ^Node, computed: Computed_Style) {
	if rt == nil || node == nil { return }
	entry := computed
	entry.generations = style_generations_snapshot(node.style_generations, entry.dependencies)
	entry.valid = true
	rt.computed_styles[node.id] = entry
}

style_computed_cache_record_hit :: proc(rt: ^Runtime) {
	if rt != nil && !rt.style_stats_suppressed { rt.stats.style_cache_hits += 1 }
}

style_computed_cache_record_resolution :: proc(rt: ^Runtime) {
	if rt != nil && !rt.style_stats_suppressed { rt.stats.style_resolutions += 1 }
}

// Each retained node owns at most one current recipe-family result in
// Runtime side storage. Stateful controls and semantic surfaces share the
// same domain/provenance checks without growing Node.
style_button_resolve_retained :: proc(
	rt: ^Runtime,
	node: ^Node,
	state: Button_Visual_State,
	drop_target_on := false,
) -> Button_Resolved_Style {
	if rt == nil || node == nil {
		return style_button_resolve(rt, DEFAULT_STYLE_ENVIRONMENT, .Default, state, drop_target_on)
	}
	provenance := style_button_provenance(node.style_environment, node.button_variant, state, drop_target_on, node.button_look)
	dependencies := BUTTON_STYLE_DEPENDENCIES
	recipe := style_button_recipe(rt, node.style_environment, node.button_variant, node.button_look)
	if recipe.rest_surface.defined || recipe.pressed_surface.defined { dependencies += {.Material} }
	if style_computed_cache_matches(rt, node, .Button, provenance, dependencies) {
		style_computed_cache_record_hit(rt)
		computed := rt.computed_styles[node.id]
		return style_context_menu_button_feedback(rt, node, state, computed.payload.(Button_Resolved_Style))
	}
	style_computed_cache_record_resolution(rt)
	resolved := style_button_resolve(rt, node.style_environment, node.button_variant, state, drop_target_on, node.button_look)
	style_computed_cache_store(rt, node, Computed_Style{
		family=.Button,
		payload=resolved,
		dependencies=dependencies,
		provenance=provenance,
	})
	return style_context_menu_button_feedback(rt, node, state, resolved)
}

style_checkbox_resolve_retained :: proc(
	rt: ^Runtime,
	node: ^Node,
	state: Checkbox_Visual_State,
) -> Checkbox_Resolved_Style {
	if rt == nil || node == nil {
		return style_checkbox_resolve(rt, DEFAULT_STYLE_ENVIRONMENT, DEFAULT_CHECKBOX_RECIPE, state)
	}
	provenance := style_checkbox_provenance(node.style_environment, state)
	if style_computed_cache_matches(rt, node, .Checkbox, provenance, CHECKBOX_STYLE_DEPENDENCIES) {
		style_computed_cache_record_hit(rt)
		computed := rt.computed_styles[node.id]
		return computed.payload.(Checkbox_Resolved_Style)
	}
	style_computed_cache_record_resolution(rt)
	recipe := style_checkbox_recipe(rt, node.style_environment)
	resolved := style_checkbox_resolve(rt, node.style_environment, recipe, state)
	style_computed_cache_store(rt, node, Computed_Style{
		family=.Checkbox,
		payload=resolved,
		dependencies=CHECKBOX_STYLE_DEPENDENCIES,
		provenance=provenance,
	})
	return resolved
}

style_slider_resolve_retained :: proc(
	rt: ^Runtime,
	node: ^Node,
	state: Slider_Visual_State,
) -> Slider_Resolved_Style {
	if rt == nil || node == nil {
		return style_slider_resolve(rt, DEFAULT_STYLE_ENVIRONMENT, DEFAULT_SLIDER_RECIPE, state)
	}
	provenance := style_slider_provenance(node.style_environment, state)
	if style_computed_cache_matches(rt, node, .Slider, provenance, SLIDER_STYLE_DEPENDENCIES) {
		style_computed_cache_record_hit(rt)
		computed := rt.computed_styles[node.id]
		return computed.payload.(Slider_Resolved_Style)
	}
	style_computed_cache_record_resolution(rt)
	recipe := style_slider_recipe(rt, node.style_environment)
	resolved := style_slider_resolve(rt, node.style_environment, recipe, state)
	style_computed_cache_store(rt, node, Computed_Style{
		family=.Slider,
		payload=resolved,
		dependencies=SLIDER_STYLE_DEPENDENCIES,
		provenance=provenance,
	})
	return resolved
}

style_text_field_resolve_retained :: proc(
	rt: ^Runtime,
	node: ^Node,
	state: Text_Field_Visual_State,
) -> Text_Field_Resolved_Style {
	if rt == nil || node == nil {
		return style_text_field_resolve(rt, DEFAULT_STYLE_ENVIRONMENT, DEFAULT_TEXT_FIELD_RECIPE, state)
	}
	provenance := style_text_field_provenance(node.style_environment, state)
	if style_computed_cache_matches(rt, node, .Text_Field, provenance, TEXT_FIELD_STYLE_DEPENDENCIES) {
		style_computed_cache_record_hit(rt)
		computed := rt.computed_styles[node.id]
		return computed.payload.(Text_Field_Resolved_Style)
	}
	style_computed_cache_record_resolution(rt)
	recipe := style_text_field_recipe(rt, node.style_environment)
	resolved := style_text_field_resolve(rt, node.style_environment, recipe, state)
	style_computed_cache_store(rt, node, Computed_Style{
		family=.Text_Field,
		payload=resolved,
		dependencies=TEXT_FIELD_STYLE_DEPENDENCIES,
		provenance=provenance,
	})
	return resolved
}

style_scrollbar_resolve_retained :: proc(
	rt: ^Runtime,
	node: ^Node,
	state: Scrollbar_Visual_State,
) -> Scrollbar_Resolved_Style {
	if rt == nil || node == nil {
		return style_scrollbar_resolve(rt, DEFAULT_STYLE_ENVIRONMENT, DEFAULT_SCROLLBAR_RECIPE, state)
	}
	provenance := style_scrollbar_provenance(node.style_environment, state, node.scrollbar_thumb_role)
	if style_computed_cache_matches(rt, node, .Scrollbar, provenance, SCROLLBAR_STYLE_DEPENDENCIES) {
		style_computed_cache_record_hit(rt)
		computed := rt.computed_styles[node.id]
		return computed.payload.(Scrollbar_Resolved_Style)
	}
	style_computed_cache_record_resolution(rt)
	recipe := style_scrollbar_recipe(rt, node.style_environment)
	resolved := style_scrollbar_resolve(rt, node.style_environment, recipe, state, node.scrollbar_thumb_role)
	style_computed_cache_store(rt, node, Computed_Style{
		family=.Scrollbar,
		payload=resolved,
		dependencies=SCROLLBAR_STYLE_DEPENDENCIES,
		provenance=provenance,
	})
	return resolved
}

style_semantic_surface_resolve_retained :: proc(
	rt: ^Runtime,
	node: ^Node,
	style: Semantic_Surface_Style,
) -> Semantic_Surface_Resolved_Style {
	if rt == nil || node == nil || !style.defined { return {} }
	provenance := style_semantic_surface_provenance(node.style_environment, style)
	if style_computed_cache_matches(rt, node, .Semantic_Surface, provenance, SEMANTIC_SURFACE_STYLE_DEPENDENCIES) {
		style_computed_cache_record_hit(rt)
		computed := rt.computed_styles[node.id]
		return computed.payload.(Semantic_Surface_Resolved_Style)
	}
	style_computed_cache_record_resolution(rt)
	resolved, ok := style_semantic_surface_resolve(rt, node.style_environment, style)
	if !ok { return {} }
	style_computed_cache_store(rt, node, Computed_Style{
		family=.Semantic_Surface,
		payload=resolved,
		dependencies=SEMANTIC_SURFACE_STYLE_DEPENDENCIES,
		provenance=provenance,
	})
	return resolved
}

// style_semantic_surface_resolve computes the paint target without touching
// Runtime caches or counters. It is used by both retained painting and the
// read-only inspector.
style_semantic_surface_resolve :: proc(
	rt: ^Runtime,
	environment: Style_Environment,
	style: Semantic_Surface_Style,
) -> (resolved: Semantic_Surface_Resolved_Style, ok: bool) {
	if rt == nil || !style.defined { return }
	fill := style.fill_override
	if !style.fill_override_set {
		fill, ok = semantic_surface_role_resolve(rt, environment, style.role)
		if !ok { return }
	} else {
		fill = style_accessibility_color(environment, fill)
	}
	gradient := SURFACE_GRADIENT_NONE
	if style.gradient.axis != .None && !environment.accessibility.increased_contrast {
		end, end_ok := semantic_surface_role_resolve(rt, environment, style.gradient.end_role)
		if !end_ok { return {}, false }
		candidate := Surface_Gradient{axis=style.gradient.axis, end=end}
		if Surface_Gradient_Is_Valid(fill, candidate) { gradient = candidate }
	}
	return Semantic_Surface_Resolved_Style{
		fill=fill,
		gradient=gradient,
		stroke=style.stroke,
		stroke_placement=style.stroke_placement,
	}, true
}
