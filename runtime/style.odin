package alicorn

import "core:math"
import "core:mem"
import "core:fmt"
import odin_runtime "base:runtime"

style_environment_changed_domains :: proc(previous, next: Style_Environment) -> Style_Domains {
	changed: Style_Domains = {}
	if previous.text_scale != next.text_scale { changed += {.Metrics, .Typography} }
	if previous.density != next.density { changed += {.Metrics} }
	if previous.theme != next.theme || previous.accent != next.accent { changed += {.Paint} }
	if previous.accessibility.increased_contrast != next.accessibility.increased_contrast {
		changed += {.Paint, .Material}
	}
	if previous.accessibility.differentiate_without_color != next.accessibility.differentiate_without_color {
		changed += {.Paint}
	}
	if previous.accessibility.reduce_transparency != next.accessibility.reduce_transparency {
		changed += {.Paint, .Material}
	}
	if previous.accessibility.reduce_motion != next.accessibility.reduce_motion {
		// The material dependency keeps appearance caches coherent. Opted-in
		// Button state transitions also use this generation change to establish
		// an immediate target when Reduced Motion changes during a track.
		changed += {.Material}
	}
	return changed
}

// style_environment_changed_domains_for_node adds theme-owned geometry
// dependencies only when this node consumes them. Palette-only changes never
// become measurement changes, and explicit control heights bypass preferred
// theme metrics.
style_environment_changed_domains_for_node :: proc(
	rt: ^Runtime,
	node: ^Node,
	next_layout_style: Layout_Style,
	previous, next: Style_Environment,
) -> Style_Domains {
	changed := style_environment_changed_domains(previous, next)
	if previous.theme == next.theme || rt == nil || node == nil { return changed }
	control_metrics_changed := false
	#partial switch node.kind {
	case .Button:
		if next_layout_style.height < 0 {
			control_metrics_changed = style_theme_control_metrics(rt, previous.theme).button != style_theme_control_metrics(rt, next.theme).button
		}
	case .Checkbox:
		if next_layout_style.height < 0 {
			control_metrics_changed = style_theme_control_metrics(rt, previous.theme).checkbox != style_theme_control_metrics(rt, next.theme).checkbox
		}
	case .Slider:
		if next_layout_style.height < 0 {
			control_metrics_changed = style_theme_control_metrics(rt, previous.theme).slider != style_theme_control_metrics(rt, next.theme).slider
		}
	case .Text_Field:
		control_metrics_changed = (next_layout_style.height < 0 &&
			style_theme_control_metrics(rt, previous.theme).text_field != style_theme_control_metrics(rt, next.theme).text_field) ||
			style_text_field_horizontal_inset(rt, previous) != style_text_field_horizontal_inset(rt, next)
	}
	if node_has_text_product(node.kind, node.button_presentation) &&
		style_theme_font_family(rt, previous.theme, node.font) != style_theme_font_family(rt, next.theme, node.font) {
		changed += {.Typography}
	}
	if control_metrics_changed {
		changed += {.Metrics}
	}
	return changed
}

// style_root_accessibility_set updates the persistent host appearance base.
// Application style_environment_push scopes inherit it and may explicitly
// override the full preference bundle. Call only between description frames.
// The return value is true only when the normalized base changed.
style_root_accessibility_set :: proc(
	rt: ^Runtime,
	preferences: Accessibility_Appearance_Preferences,
) -> bool {
	return style_root_accessibility_observation_set(rt, Accessibility_Appearance_Observation{
		preferences=preferences,
		known={.Increased_Contrast, .Reduce_Motion, .Reduce_Transparency, .Differentiate_Without_Color},
	})
}

// style_root_accessibility_observation_set updates the normalized host input
// and its support/availability mask. It invalidates the root when either
// values or availability change so diagnostic UI can report fresh state. A
// color scheme change invalidates it too, because only the application knows
// which theme belongs to which scheme.
style_root_accessibility_observation_set :: proc(
	rt: ^Runtime,
	observation: Accessibility_Appearance_Observation,
) -> bool {
	if rt == nil || rt.frame_open { return false }
	if observation.text_scale_known &&
		(observation.text_scale != observation.text_scale || observation.text_scale <= 0 || observation.text_scale >= 100) {
		return false
	}
	text_scale_changed := observation.text_scale_known &&
		(!rt.root_text_scale_known || rt.root_text_scale != observation.text_scale)
	color_scheme_changed := observation.color_scheme != .Unknown && rt.root_color_scheme != observation.color_scheme
	if rt.root_accessibility_appearance == observation.preferences &&
		rt.root_accessibility_appearance_known == observation.known &&
		!text_scale_changed && !color_scheme_changed { return false }
	rt.root_accessibility_appearance = observation.preferences
	rt.root_accessibility_appearance_known = observation.known
	if observation.text_scale_known {
		rt.root_text_scale = observation.text_scale
		rt.root_text_scale_known = true
	}
	if color_scheme_changed { rt.root_color_scheme = observation.color_scheme }
	invalidate_window(rt, "root accessibility appearance observation changed")
	return true
}

// style_root_accessibility_observation_get returns the last accepted native
// base snapshot. Application style scopes do not mutate this observation.
style_root_accessibility_observation_get :: proc(rt: ^Runtime) -> Accessibility_Appearance_Observation {
	if rt == nil { return {} }
	return Accessibility_Appearance_Observation{
		preferences=rt.root_accessibility_appearance,
		known=rt.root_accessibility_appearance_known,
		text_scale=rt.root_text_scale,
		text_scale_known=rt.root_text_scale_known,
		color_scheme=rt.root_color_scheme,
	}
}

// style_appearance_revision returns an exact equality token for the resolved
// style inputs in the current description scope. Call it while the desired
// style_environment is active. Outside a frame it describes the host root
// accessibility/text-scale inputs and the default environment. Same-ID theme
// replacement advances the selected theme generation, so application-owned
// caches can distinguish new theme contents without inspecting theme fields.
style_appearance_revision :: proc(rt: ^Runtime) -> Style_Appearance_Revision {
	if rt == nil { return {} }
	environment := rt.style_environment
	if !rt.frame_open {
		environment = DEFAULT_STYLE_ENVIRONMENT
		environment.text_scale = rt.root_text_scale
		environment.accessibility = rt.root_accessibility_appearance
		environment.accessibility_set = true
	}
	return Style_Appearance_Revision{
		theme=environment.theme,
		theme_generation=style_theme_appearance_generation(rt, environment.theme),
		density=environment.density,
		text_scale=environment.text_scale,
		accent=environment.accent,
		accessibility=environment.accessibility,
		color_scheme=rt.root_color_scheme,
	}
}

@(private)
style_theme_appearance_generation :: proc(rt: ^Runtime, id: Style_Theme_ID) -> u64 {
	if rt == nil || id == 0 { return 0 }
	index := int(u32(id))-1
	if index < 0 || index >= len(rt.style_theme_appearance_generations) { return 0 }
	return rt.style_theme_appearance_generations[index]
}

@(private)
style_theme_appearance_generation_advance :: proc(rt: ^Runtime, id: Style_Theme_ID) -> bool {
	if rt == nil || id == 0 { return false }
	index := int(u32(id))-1
	if index < 0 || index >= len(rt.style_theme_appearance_generations) { return false }
	if rt.style_theme_appearance_generations[index] == 0xFFFFFFFFFFFFFFFF {
		// A wrapped generation could alias an ancient snapshot. Clearing this
		// sparse map makes every keyed region rebuild when the caller invalidates
		// the root below.
		clear(&rt.region_appearance_revisions)
		rt.style_theme_appearance_generations[index] = 1
		return true
	} else {
		rt.style_theme_appearance_generations[index] += 1
	}
	return false
}

style_generation_value :: proc(generations: Style_Generations, domain: Style_Domain) -> u32 {
	switch domain {
	case .Metrics: return generations.metrics
	case .Typography: return generations.typography
	case .Paint: return generations.paint
	case .Material: return generations.material
	}
	return 0
}

style_generation_advance :: proc(value: ^u32) -> bool {
	if value^ == 0xFFFFFFFF {
		value^ = 1
		return true
	}
	value^ += 1
	return false
}

// style_generations_advance bumps only the dependencies changed on this node.
// It returns true only on counter wrap so callers can invalidate any cache
// whose old snapshot might otherwise collide with the wrapped value.
style_generations_advance :: proc(generations: ^Style_Generations, domains: Style_Domains) -> (wrapped: bool) {
	if generations == nil { return }
	for domain in Style_Domain {
		if domain not_in domains { continue }
		switch domain {
		case .Metrics: wrapped = style_generation_advance(&generations.metrics) || wrapped
		case .Typography: wrapped = style_generation_advance(&generations.typography) || wrapped
		case .Paint: wrapped = style_generation_advance(&generations.paint) || wrapped
		case .Material: wrapped = style_generation_advance(&generations.material) || wrapped
		}
	}
	return
}

style_generations_snapshot :: proc(generations: Style_Generations, domains: Style_Domains) -> Style_Generations {
	snapshot: Style_Generations
	for domain in Style_Domain {
		if domain not_in domains { continue }
		value := style_generation_value(generations, domain)
		switch domain {
		case .Metrics: snapshot.metrics = value
		case .Typography: snapshot.typography = value
		case .Paint: snapshot.paint = value
		case .Material: snapshot.material = value
		}
	}
	return snapshot
}

style_generations_match :: proc(current, resolved: Style_Generations, domains: Style_Domains) -> bool {
	for domain in Style_Domain {
		if domain in domains && style_generation_value(current, domain) != style_generation_value(resolved, domain) {
			return false
		}
	}
	return true
}

style_theme_color_token :: proc(rt: ^Runtime, theme: Style_Theme_ID, role: Style_Color_Role) -> Style_Color_Token_ID {
	if rt == nil || !style_color_role_is_valid(role) { return 0 }
	theme_index := u64(u32(theme))
	if theme_index == 0 || theme_index > u64(len(rt.style_themes)) { return 0 }
	return rt.style_themes[theme_index-1].core_color_tokens[int(role)]
}

style_color_is_valid :: proc(color: Color) -> bool {
	return color.r == color.r && color.g == color.g && color.b == color.b && color.a == color.a &&
	       color.r >= 0 && color.r <= 1 && color.g >= 0 && color.g <= 1 &&
	       color.b >= 0 && color.b <= 1 && color.a > 0 && color.a <= 1
}

style_color_role_is_valid :: proc(role: Style_Color_Role) -> bool {
	return int(role) >= 0 && role < .Count
}

style_transform_is_valid :: proc(transform: Style_Transform) -> bool {
	return style_color_role_is_valid(transform.surface_role) &&
	       style_color_role_is_valid(transform.text_role) &&
	       transform.surface_mix == transform.surface_mix && transform.surface_mix >= 0 && transform.surface_mix <= 1 &&
	       transform.text_mix == transform.text_mix && transform.text_mix >= 0 && transform.text_mix <= 1
}

style_button_recipe_is_valid :: proc(recipe: Button_Recipe) -> bool {
	if !recipe.defined { return true }
	if !surface_shape_is_valid(recipe.shape) { return false }
	if recipe.shape.kind == .Arc || recipe.shape.kind == .Cubic_Bezier { return false }
	if surface_shape_requires_flat_material(recipe.shape.kind) {
		for treatment in ([?]Button_Surface_Treatment{recipe.rest_surface, recipe.pressed_surface}) {
			if treatment.defined && (treatment.material != MATERIAL_FLAT || treatment.physical_height != 0) { return false }
		}
	}
	for treatment in ([?]Button_Surface_Treatment{recipe.rest_surface, recipe.pressed_surface}) {
		if treatment.defined && !(treatment.physical_height >= -SURFACE_PHYSICAL_HEIGHT_LIMIT && treatment.physical_height <= SURFACE_PHYSICAL_HEIGHT_LIMIT) { return false }
	}
	outline := recipe.outline
	if !number_is_finite(outline.width) || outline.width < 0 || outline.width > 16 ||
	   !style_color_role_is_valid(outline.role) || !style_color_role_is_valid(outline.selected.? or_else outline.role) ||
	   !style_color_role_is_valid(outline.disabled.? or_else outline.role) { return false }
	return style_color_role_is_valid(recipe.surface_role) &&
	       style_color_role_is_valid(recipe.text_role) &&
	       style_color_role_is_valid(recipe.selected_indicator_role) &&
	       style_color_role_is_valid(recipe.focus_role) &&
	       style_color_role_is_valid(recipe.semantic_active_role) &&
	       (recipe.selected_indicator == .None || recipe.selected_indicator == .Underline) &&
	       (recipe.focus_indicator_mode == .Always || recipe.focus_indicator_mode == .Keyboard_Only) &&
	       style_transform_is_valid(recipe.focused) &&
	       style_transform_is_valid(recipe.selected) &&
	       style_transform_is_valid(recipe.hovered) &&
	       style_transform_is_valid(recipe.pressed) &&
	       style_transform_is_valid(recipe.disabled) &&
	       style_transition_state_visuals_are_valid(recipe.state_visuals) &&
	       style_transition_state_policies_are_valid(recipe.state_transitions) &&
	       style_transition_is_valid(recipe.hover_fill_transition)
}

style_theme_is_valid :: proc(theme: Style_Theme) -> bool {
	for color in theme.colors {
		if !style_color_is_valid(color) { return false }
	}
	for color in theme.color_tokens {
		if !style_color_is_valid(color) { return false }
	}
	for length in theme.length_tokens {
		if length.logical_units != length.logical_units || length.logical_units < 0 || length.logical_units > 1_000_000 { return false }
	}
	for token in theme.core_color_tokens {
		if token != 0 && u64(u32(token)) > u64(len(theme.color_tokens)) { return false }
	}
	for binding, i in theme.extension_color_roles {
		if binding.role == 0 || binding.token == 0 || u64(u32(binding.token)) > u64(len(theme.color_tokens)) { return false }
		for previous in 0..<i {
			if theme.extension_color_roles[previous].role == binding.role { return false }
		}
	}
	for binding, i in theme.extension_length_roles {
		if binding.role == 0 || binding.token == 0 || u64(u32(binding.token)) > u64(len(theme.length_tokens)) { return false }
		for previous in 0..<i {
			if theme.extension_length_roles[previous].role == binding.role { return false }
		}
	}
	if len(theme.color_token_provenance) > 0 && len(theme.color_token_provenance) != len(theme.color_tokens) { return false }
	for provenance, index in theme.color_token_provenance {
		if provenance.id != u32(index+1) || provenance.name == "" { return false }
	}
	if len(theme.length_token_provenance) > 0 && len(theme.length_token_provenance) != len(theme.length_tokens) { return false }
	for provenance, index in theme.length_token_provenance {
		if provenance.id != u32(index+1) || provenance.name == "" { return false }
	}
	for provenance, i in theme.extension_color_role_provenance {
		if provenance.role == 0 || provenance.name == "" { return false }
		found := false
		for binding in theme.extension_color_roles { found = found || binding.role == provenance.role }
		if !found { return false }
		for previous in 0..<i { if theme.extension_color_role_provenance[previous].role == provenance.role { return false } }
	}
	for provenance, i in theme.extension_length_role_provenance {
		if provenance.role == 0 || provenance.name == "" { return false }
		found := false
		for binding in theme.extension_length_roles { found = found || binding.role == provenance.role }
		if !found { return false }
		for previous in 0..<i { if theme.extension_length_role_provenance[previous].role == provenance.role { return false } }
	}
	for recipe in theme.button_recipes.recipes {
		if !style_button_recipe_is_valid(recipe) { return false }
	}
	if style_theme_button_looks_problem(nil, theme) != "" { return false }
	if !style_checkbox_recipe_is_valid(theme.checkbox_recipe) { return false }
	if !style_slider_recipe_is_valid(theme.slider_recipe) { return false }
	if !style_text_field_recipe_is_valid(theme.text_field_recipe) { return false }
	if !style_scrollbar_recipe_is_valid(theme.scrollbar_recipe) { return false }
	if theme.control_metrics.defined {
		for metric in ([4]Control_Metric{theme.control_metrics.button, theme.control_metrics.checkbox, theme.control_metrics.slider, theme.control_metrics.text_field}) {
			for value in ([3]f32{metric.preferred_height, metric.minimum_hit_height, metric.content_padding_y}) {
				if math.is_nan(value) || math.is_inf(value) || value < 0 || value > 10000 { return false }
			}
		}
	}
	if !motion_theme_policy_valid(theme.motion_policy) { return false }
	return true
}

// style_accent packs an opaque accent into the compact value stored per node.
// Invalid or fully transparent values return zero, which means inherit.
style_accent :: proc(color: Color) -> Style_Accent {
	if !style_color_is_valid(color) { return 0 }
	rgba := color_to_rgba8(color)
	return Style_Accent(0xFF000000 | (u32(rgba.r) << 16) | (u32(rgba.g) << 8) | u32(rgba.b))
}

style_accent_color :: proc(accent: Style_Accent) -> Color {
	return color_rgb(u32(accent) & 0xFFFFFF)
}

style_theme_slice_copy :: proc($T: typeid, source: []T, allocator: mem.Allocator) -> (result: []T, ok: bool) {
	if len(source) == 0 { return nil, true }
	result = make([]T, len(source), allocator=allocator)
	if result == nil { return nil, false }
	copy(result, source)
	return result, true
}

style_theme_string_copy :: proc(value: string, allocator: mem.Allocator) -> (result: string, ok: bool) {
	if len(value) == 0 { return "", true }
	bytes := make([]u8, len(value), allocator=allocator)
	if bytes == nil { return "", false }
	copy(bytes, value)
	return string(bytes), true
}

// style_theme_owned_copy reports allocation failure and destroys partial
// snapshots, so a rejected replacement cannot disturb the last-good theme.
style_theme_owned_copy :: proc(theme: Style_Theme, allocator: mem.Allocator) -> (registered: Style_Theme, ok: bool) {
	registered = theme
	// Never retain even an empty borrowed slice header from the caller. Theme
	// snapshots own every dynamic field for their entire registered lifetime.
	registered.color_tokens = nil
	registered.length_tokens = nil
	registered.extension_color_roles = nil
	registered.extension_length_roles = nil
	registered.color_token_provenance = nil
	registered.length_token_provenance = nil
	registered.extension_color_role_provenance = nil
	registered.extension_length_role_provenance = nil
	registered.button_looks = nil
	registered.color_tokens, ok = style_theme_slice_copy(Color, theme.color_tokens, allocator)
	if !ok { return {}, false }
	registered.button_looks, ok = style_theme_slice_copy(Button_Look_Override, theme.button_looks, allocator)
	if !ok { style_theme_owned_destroy(&registered, allocator); return {}, false }
	registered.length_tokens, ok = style_theme_slice_copy(Style_Length, theme.length_tokens, allocator)
	if !ok { style_theme_owned_destroy(&registered, allocator); return {}, false }
	registered.extension_color_roles, ok = style_theme_slice_copy(Style_Extension_Color_Role_Binding, theme.extension_color_roles, allocator)
	if !ok { style_theme_owned_destroy(&registered, allocator); return {}, false }
	registered.extension_length_roles, ok = style_theme_slice_copy(Style_Extension_Length_Role_Binding, theme.extension_length_roles, allocator)
	if !ok { style_theme_owned_destroy(&registered, allocator); return {}, false }
	if len(theme.color_token_provenance) > 0 {
		registered.color_token_provenance = make([]Style_Token_Provenance, len(theme.color_token_provenance), allocator=allocator)
		if registered.color_token_provenance == nil { style_theme_owned_destroy(&registered, allocator); return {}, false }
		for source, index in theme.color_token_provenance {
			name, name_ok := style_theme_string_copy(source.name, allocator)
			if !name_ok { style_theme_owned_destroy(&registered, allocator); return {}, false }
			alias_target, alias_ok := style_theme_string_copy(source.alias_target, allocator)
			if !alias_ok { delete(name, allocator); style_theme_owned_destroy(&registered, allocator); return {}, false }
			registered.color_token_provenance[index] = Style_Token_Provenance{id=source.id, name=name, alias_target=alias_target}
		}
	}
	if len(theme.length_token_provenance) > 0 {
		registered.length_token_provenance = make([]Style_Token_Provenance, len(theme.length_token_provenance), allocator=allocator)
		if registered.length_token_provenance == nil { style_theme_owned_destroy(&registered, allocator); return {}, false }
		for source, index in theme.length_token_provenance {
			name, name_ok := style_theme_string_copy(source.name, allocator)
			if !name_ok { style_theme_owned_destroy(&registered, allocator); return {}, false }
			alias_target, alias_ok := style_theme_string_copy(source.alias_target, allocator)
			if !alias_ok { delete(name, allocator); style_theme_owned_destroy(&registered, allocator); return {}, false }
			registered.length_token_provenance[index] = Style_Token_Provenance{id=source.id, name=name, alias_target=alias_target}
		}
	}
	if len(theme.extension_color_role_provenance) > 0 {
		registered.extension_color_role_provenance = make([]Style_Extension_Color_Role_Provenance, len(theme.extension_color_role_provenance), allocator=allocator)
		if registered.extension_color_role_provenance == nil { style_theme_owned_destroy(&registered, allocator); return {}, false }
		for source, index in theme.extension_color_role_provenance {
			name, name_ok := style_theme_string_copy(source.name, allocator)
			if !name_ok { style_theme_owned_destroy(&registered, allocator); return {}, false }
			registered.extension_color_role_provenance[index] = Style_Extension_Color_Role_Provenance{role=source.role, name=name}
		}
	}
	if len(theme.extension_length_role_provenance) > 0 {
		registered.extension_length_role_provenance = make([]Style_Extension_Length_Role_Provenance, len(theme.extension_length_role_provenance), allocator=allocator)
		if registered.extension_length_role_provenance == nil { style_theme_owned_destroy(&registered, allocator); return {}, false }
		for source, index in theme.extension_length_role_provenance {
			name, name_ok := style_theme_string_copy(source.name, allocator)
			if !name_ok { style_theme_owned_destroy(&registered, allocator); return {}, false }
			registered.extension_length_role_provenance[index] = Style_Extension_Length_Role_Provenance{role=source.role, name=name}
		}
	}
	return registered, true
}

style_theme_owned_destroy :: proc(theme: ^Style_Theme, allocator: mem.Allocator) {
	if theme == nil { return }
	delete(theme.color_tokens, allocator)
	delete(theme.length_tokens, allocator)
	delete(theme.button_looks, allocator)
	delete(theme.extension_color_roles, allocator)
	delete(theme.extension_length_roles, allocator)
	for provenance in theme.color_token_provenance {
		delete(provenance.name, allocator)
		delete(provenance.alias_target, allocator)
	}
	delete(theme.color_token_provenance, allocator)
	for provenance in theme.length_token_provenance {
		delete(provenance.name, allocator)
		delete(provenance.alias_target, allocator)
	}
	delete(theme.length_token_provenance, allocator)
	for provenance in theme.extension_color_role_provenance { delete(provenance.name, allocator) }
	delete(theme.extension_color_role_provenance, allocator)
	for provenance in theme.extension_length_role_provenance { delete(provenance.name, allocator) }
	delete(theme.extension_length_role_provenance, allocator)
	theme^ = Style_Theme{}
}

style_theme_slice_equal :: proc($T: typeid, left, right: []T) -> bool {
	if len(left) != len(right) { return false }
	for value, index in left { if value != right[index] { return false } }
	return true
}

style_theme_token_provenance_equal :: proc(left, right: []Style_Token_Provenance) -> bool {
	if len(left) != len(right) { return false }
	for value, index in left {
		other := right[index]
		if value.id != other.id || value.name != other.name || value.alias_target != other.alias_target { return false }
	}
	return true
}

style_theme_role_provenance_equal :: proc(left, right: []Style_Extension_Color_Role_Provenance) -> bool {
	if len(left) != len(right) { return false }
	for value, index in left {
		other := right[index]
		if value.role != other.role || value.name != other.name { return false }
	}
	return true
}

style_theme_length_role_provenance_equal :: proc(left, right: []Style_Extension_Length_Role_Provenance) -> bool {
	if len(left) != len(right) { return false }
	for value, index in left {
		other := right[index]
		if value.role != other.role || value.name != other.name { return false }
	}
	return true
}

style_theme_change_domains :: proc(previous, next: Style_Theme) -> Style_Domains {
	changed: Style_Domains = {}
	paint_changed := previous.colors != next.colors ||
		previous.button_recipes != next.button_recipes ||
		!style_theme_slice_equal(Button_Look_Override, previous.button_looks, next.button_looks) ||
		previous.checkbox_recipe != next.checkbox_recipe ||
		previous.slider_recipe != next.slider_recipe ||
		previous.text_field_recipe != next.text_field_recipe ||
		previous.scrollbar_recipe != next.scrollbar_recipe ||
		previous.core_color_tokens != next.core_color_tokens ||
		!style_theme_slice_equal(Color, previous.color_tokens, next.color_tokens) ||
		!style_theme_slice_equal(Style_Extension_Color_Role_Binding, previous.extension_color_roles, next.extension_color_roles) ||
		!style_theme_token_provenance_equal(previous.color_token_provenance, next.color_token_provenance) ||
		!style_theme_role_provenance_equal(previous.extension_color_role_provenance, next.extension_color_role_provenance)
	metrics_changed := previous.control_metrics != next.control_metrics ||
		!style_theme_slice_equal(Style_Length, previous.length_tokens, next.length_tokens) ||
		!style_theme_slice_equal(Style_Extension_Length_Role_Binding, previous.extension_length_roles, next.extension_length_roles) ||
		!style_theme_token_provenance_equal(previous.length_token_provenance, next.length_token_provenance) ||
		!style_theme_length_role_provenance_equal(previous.extension_length_role_provenance, next.extension_length_role_provenance)
	if previous.motion_policy != next.motion_policy { paint_changed = true }
	if paint_changed { changed += {.Paint} }
	if metrics_changed { changed += {.Metrics} }
	if previous.font_families != next.font_families { changed += {.Typography} }
	return changed
}

style_theme_font_family :: proc(rt: ^Runtime, theme_id: Style_Theme_ID, role: Font_Role) -> Font_Family_ID {
	if rt == nil { return 0 }
	index := u64(u32(theme_id))
	if index == 0 || index > u64(len(rt.style_themes)) { return 0 }
	return rt.style_themes[index-1].font_families[role]
}

style_theme_font_families_valid :: proc(rt: ^Runtime, theme: Style_Theme) -> bool {
	if rt == nil { return false }
	for role in Font_Role {
		family := theme.font_families[role]
		if family != 0 && !text_engine_font_family_has(&rt.text_engine, family) { return false }
	}
	return true
}

style_theme_material_references_valid :: proc(rt: ^Runtime, theme: Style_Theme) -> bool {
	for recipe in theme.button_recipes.recipes {
		if recipe.defined && !style_button_recipe_materials_valid(rt, recipe) { return false }
	}
	for override in theme.button_looks {
		if !style_button_recipe_materials_valid(rt, override.recipe) { return false }
	}
	return true
}

style_button_recipe_materials_valid :: proc(rt: ^Runtime, recipe: Button_Recipe) -> bool {
	for treatment in ([?]Button_Surface_Treatment{recipe.rest_surface, recipe.pressed_surface}) {
		if !treatment.defined { continue }
		if _, ok := style_material_resolve(rt, treatment.material); !ok { return false }
	}
	return true
}

// style_theme_register appends an owned theme snapshot and returns a compact
// ID. IDs remain stable for this Runtime; only style_theme_replace can update
// a non-default snapshot in place.
style_theme_register :: proc(rt: ^Runtime, theme: Style_Theme) -> Style_Theme_ID {
	if rt == nil || !style_theme_is_valid(theme) {
		if rt != nil {
			problem := style_theme_button_looks_problem(rt, theme)
			if problem == "" { problem = "style theme contains invalid colors, token bindings, logical lengths, or control recipes" }
			append_diagnostic(rt, problem)
		}
		return 0
	}
	if !style_theme_font_families_valid(rt, theme) {
		append_diagnostic(rt, "style theme references a font family not registered in this Runtime")
		return 0
	}
	if !style_theme_material_references_valid(rt, theme) {
		append_diagnostic(rt, "button surface treatment requires a material registered in this Runtime")
		return 0
	}
	registered, copied := style_theme_owned_copy(theme, rt.persistent_allocator)
	if !copied {
		append_diagnostic(rt, "style theme snapshot allocation failed")
		return 0
	}
	append(&rt.style_themes, registered)
	append(&rt.style_theme_appearance_generations, 1)
	return Style_Theme_ID(u32(len(rt.style_themes)))
}

// style_theme_replace replaces one registered non-default theme in place.
// Stage on the owning thread and call only between description/presentation
// frames. The candidate is validated and deep-copied before the old snapshot
// is released. Paint-only replacements repaint retained nodes without a
// description rebuild or layout unless an already-cached keyed region was
// described under that theme. Such a region may contain application-owned
// values that need recomputation, so it requests one root description and
// unaffected regions can still reuse; metric replacements always invalidate
// the root so application-authored token-to-layout calculations can be
// recomputed.
Style_Theme_Replace_Result :: enum u8 { Rejected, Unchanged, Replaced }

Style_Theme_Replace_Prepare_Result :: enum u8 { Rejected, Unchanged, Prepared }

// A prepared replacement owns a fully allocated snapshot but has not changed
// Runtime state yet. Keep its Runtime alive until it is committed or aborted.
// Applications can prepare all affected Runtime snapshots first, then commit
// each without further allocation between frames.
Style_Theme_Prepared_Replacement :: struct {
	runtime: ^Runtime,
	id: Style_Theme_ID,
	replacement: Style_Theme,
	valid: bool,
}

style_theme_replace_prepare :: proc(
	rt: ^Runtime,
	id: Style_Theme_ID,
	theme: Style_Theme,
) -> (prepared: Style_Theme_Prepared_Replacement, result: Style_Theme_Replace_Prepare_Result) {
	if rt != nil {
		if problem := style_theme_button_looks_problem(rt, theme); problem != "" {
			// The last valid theme stays, so this is not an error of the frame.
			record_trace(rt, .Reconcile, 0, problem)
			return {}, .Rejected
		}
	}
	if rt == nil || rt.frame_open || id == 0 || id == DEFAULT_STYLE_THEME_ID || !style_theme_is_valid(theme) || !style_theme_font_families_valid(rt, theme) ||
		!style_theme_material_references_valid(rt, theme) { return {}, .Rejected }
	index := int(u32(id))-1
	if index < 0 || index >= len(rt.style_themes) { return {}, .Rejected }
	previous := rt.style_themes[index]
	if style_theme_change_domains(previous, theme) == {} { return {}, .Unchanged }
	replacement, copied := style_theme_owned_copy(theme, rt.persistent_allocator)
	if !copied { return {}, .Rejected }
	return Style_Theme_Prepared_Replacement{runtime=rt, id=id, replacement=replacement, valid=true}, .Prepared
}

style_theme_replace_abort :: proc(prepared: ^Style_Theme_Prepared_Replacement) {
	if prepared == nil || !prepared.valid { return }
	rt := prepared.runtime
	if rt != nil { style_theme_owned_destroy(&prepared.replacement, rt.persistent_allocator) }
	prepared^ = {}
}

// style_theme_replace_commit installs a prepared snapshot without allocating.
// The owning Runtime must be between frames and must match the Runtime passed
// to prepare. Abort all other prepared replacements if any preparation fails.
style_theme_replace_commit :: proc(
	rt: ^Runtime,
	prepared: ^Style_Theme_Prepared_Replacement,
) -> Style_Theme_Replace_Result {
	if prepared == nil || !prepared.valid { return .Rejected }
	if rt == nil || rt != prepared.runtime || rt.frame_open || prepared.id == 0 || prepared.id == DEFAULT_STYLE_THEME_ID ||
		!style_theme_is_valid(prepared.replacement) || !style_theme_font_families_valid(rt, prepared.replacement) || !style_theme_material_references_valid(rt, prepared.replacement) {
		style_theme_replace_abort(prepared)
		return .Rejected
	}
	index := int(u32(prepared.id))-1
	if index < 0 || index >= len(rt.style_themes) {
		style_theme_replace_abort(prepared)
		return .Rejected
	}
	previous := rt.style_themes[index]
	domains := style_theme_change_domains(previous, prepared.replacement)
	if domains == {} {
		style_theme_replace_abort(prepared)
		return .Unchanged
	}
	id := prepared.id
	// Invalidate application code when motion policy changes: declarative motion
	// requests are reconciled from the next complete description.
	motion_policy_changed := previous.motion_policy != prepared.replacement.motion_policy
	next_font_families := prepared.replacement.font_families
	rt.style_themes[index] = prepared.replacement
	appearance_generation_wrapped := style_theme_appearance_generation_advance(rt, id)
	prepared.replacement = {}
	prepared^ = {}
	style_theme_owned_destroy(&previous, rt.persistent_allocator)
	region_was_described_under_theme := false
	for _, appearance_revision in rt.region_appearance_revisions {
		if appearance_revision.theme == id {
			region_was_described_under_theme = true
			break
		}
	}
	typography_requires_description := false
	for node_id, node in rt.nodes {
		if node == nil || node.style_environment.theme != id { continue }
		node_domains := domains
		if Style_Domain.Typography in node_domains &&
			(!node_has_text_product(node.kind, node.button_presentation) ||
			 previous.font_families[node.font] == next_font_families[node.font]) {
			node_domains -= {.Typography}
		}
		if node_domains == {} { continue }
		if Style_Domain.Typography in node_domains && node.active && node.present &&
			node_is_presentation_active(rt, node_id) {
			typography_requires_description = true
		}
		style_generations_advance(&node.style_generations, node_domains)
		style_computed_cache_invalidate(rt, node_id)
		// Theme-role colors resolved during description are baked into node.color
		// with no computed-style cache behind them. Refresh text ink or an implicit
		// Root background before the queued repaint; explicit caller colors are
		// never marked this way.
		if node.color_theme_resolved {
			role := Style_Color_Role.Text
			if node.kind == .Root { role = .Window_Background }
			node.color = style_environment_color(rt, node.style_environment, role)
		}
		stages := style_domains_dirty_stages(node_domains)
		for stage in Dirty_Stage { if stage in stages { dirty_set(&node.dirty, stage, true) } }
		if Dirty_Stage.Measure in stages { layout_measure_mark_dirty(rt, node) }
		if Style_Domain.Metrics in node_domains { mark_layout_ancestors(rt, node_id) }
		if node.active && node.present { queue_paint(rt, node_id) }
	}
	if Style_Domain.Metrics in domains || typography_requires_description || motion_policy_changed || region_was_described_under_theme || appearance_generation_wrapped {
		reason := "live style theme replacement requires application description"
		if typography_requires_description && Style_Domain.Metrics not_in domains && !motion_policy_changed {
			reason = "live style theme replacement changes a text font family and requires measurement"
		}
		if region_was_described_under_theme && Style_Domain.Metrics not_in domains && !motion_policy_changed {
			reason = "live style theme replacement may affect a cached region described under this theme"
		}
		invalidate_window(rt, reason)
	} else {
		request_presentation(rt, "live style theme paint changed")
	}
	return .Replaced
}

style_theme_replace :: proc(rt: ^Runtime, id: Style_Theme_ID, theme: Style_Theme) -> Style_Theme_Replace_Result {
	prepared, preparation := style_theme_replace_prepare(rt, id, theme)
	switch preparation {
	case .Rejected: return .Rejected
	case .Unchanged: return .Unchanged
	case .Prepared: return style_theme_replace_commit(rt, &prepared)
	}
	return .Rejected
}

// style_theme_motion_policy resolves the optional intent defaults for one
// node's current theme. Older custom themes with no motion policy inherit the
// library defaults, but no node animates unless its application opts in.
style_theme_motion_policy :: proc(rt: ^Runtime, theme_id: Style_Theme_ID) -> Motion_Theme_Policy {
	if rt == nil { return DEFAULT_MOTION_THEME_POLICY }
	resolved_id := theme_id
	if resolved_id == 0 { resolved_id = DEFAULT_STYLE_THEME_ID }
	index := u64(u32(resolved_id))
	if index == 0 || index > u64(len(rt.style_themes)) { return DEFAULT_MOTION_THEME_POLICY }
	policy := rt.style_themes[index-1].motion_policy
	return motion_theme_policy_with_defaults(policy)
}

style_theme_color :: proc(rt: ^Runtime, theme: Style_Theme_ID, role: Style_Color_Role) -> Color {
	default_theme := DEFAULT_STYLE_THEME
	if int(role) < 0 || role >= .Count { return default_theme.colors[int(Style_Color_Role.Text)] }
	index := u64(u32(theme))
	if rt != nil && index > 0 && index <= u64(len(rt.style_themes)) {
		theme_data := rt.style_themes[index-1]
		if token := theme_data.core_color_tokens[int(role)]; token != 0 {
			if value, found := style_token_color(rt, theme, token); found { return value }
		}
		return theme_data.colors[int(role)]
	}
	return default_theme.colors[int(role)]
}

style_color :: proc(ui: ^UI, role: Style_Color_Role) -> Color {
	if ui == nil || ui.runtime == nil { return style_theme_color(nil, DEFAULT_STYLE_THEME_ID, role) }
	return style_environment_color(ui.runtime, ui.runtime.style_environment, role)
}

style_high_contrast_ink :: proc(first_background, second_background, third_background: Color) -> Color {
	black := Color{0, 0, 0, 1}
	white := Color{1, 1, 1, 1}
	black_score := f32(100)
	white_score := f32(100)
	black_score = minf(black_score, color_contrast_ratio(black, first_background))
	black_score = minf(black_score, color_contrast_ratio(black, second_background))
	black_score = minf(black_score, color_contrast_ratio(black, third_background))
	white_score = minf(white_score, color_contrast_ratio(white, first_background))
	white_score = minf(white_score, color_contrast_ratio(white, second_background))
	white_score = minf(white_score, color_contrast_ratio(white, third_background))
	if white_score >= black_score { return white }
	return black
}

// A theme may choose a custom recipe whose text/focus roles are not the usual
// semantic roles. Keep the required signal legible after recipe transforms so
// a theme cannot accidentally bypass increased-contrast fallback behavior.
style_contrast_fallback :: proc(color, background: Color, minimum_ratio: f32) -> Color {
	if color.a == 1 && color_contrast_ratio(color, background) >= minimum_ratio { return color }
	return style_high_contrast_ink(background, background, background)
}

style_accessibility_color :: proc(environment: Style_Environment, color: Color) -> Color {
	result := color
	// A color without any alpha is no color, as in the fill of an outline.
	if environment.accessibility.reduce_transparency && color.a > 0 { result.a = 1 }
	return result
}

style_environment_extension_color :: proc(
	rt: ^Runtime,
	environment: Style_Environment,
	role: Style_Extension_Color_Role_ID,
) -> (color: Color, found: bool) {
	color, found = style_extension_color(rt, environment.theme, role)
	if found { color = style_accessibility_color(environment, color) }
	return
}

style_environment_color :: proc(rt: ^Runtime, environment: Style_Environment, role: Style_Color_Role) -> Color {
	color := style_theme_color(rt, environment.theme, role)
	if role == .Accent && environment.accent != 0 { color = style_accent_color(environment.accent) }
	if environment.accessibility.increased_contrast {
		surface := style_theme_color(rt, environment.theme, .Surface)
		subtle := style_theme_color(rt, environment.theme, .Subtle_Surface)
		editor := style_theme_color(rt, environment.theme, .Editor_Background)
		accent := style_theme_color(rt, environment.theme, .Accent)
		if environment.accent != 0 { accent = style_accent_color(environment.accent) }
		#partial switch role {
		case .Text, .Muted_Text:
			color = style_high_contrast_ink(surface, subtle, accent)
		case .Accent_Text:
			hover := style_theme_color(rt, environment.theme, .Accent_Hover)
			pressed := style_theme_color(rt, environment.theme, .Accent_Pressed)
			color = style_high_contrast_ink(accent, hover, pressed)
		case .Focus, .Semantic_Focus, .Border, .Scrollbar_Thumb:
			color = style_high_contrast_ink(surface, subtle, editor)
		case .Selection:
			color.a = maxf(color.a, 0.72)
		}
	}
	return style_accessibility_color(environment, color)
}

style_environment_core :: proc(environment: Style_Environment) -> Style_Environment_Core {
	return Style_Environment_Core{
		theme=environment.theme,
		density=environment.density,
		text_scale=environment.text_scale,
		accent=environment.accent,
	}
}

style_environment_with_accessibility :: proc(
	core: Style_Environment_Core,
	accessibility: Accessibility_Appearance_Preferences,
) -> Style_Environment {
	return Style_Environment{
		theme=core.theme,
		density=core.density,
		text_scale=core.text_scale,
		accent=core.accent,
		accessibility=accessibility,
		accessibility_set=true,
	}
}

// style_button_recipe is the recipe a button has in one environment. look comes
// from a retained button, and then variant is not used.
style_button_recipe :: proc(rt: ^Runtime, environment: Style_Environment, variant: Button_Variant, look := Button_Look_Index(0)) -> Button_Recipe {
	if rt != nil && look > 0 && int(look) <= len(rt.button_looks) {
		recipe, _ := button_look_recipe(rt, environment.theme, look)
		return recipe
	}
	index := int(variant)
	if index < 0 || index >= BUTTON_VARIANT_COUNT { index = int(Button_Variant.Default) }
	recipes := &button_recipe_defaults
	if rt != nil {
		id := u64(u32(environment.theme))
		if id > 0 && id <= u64(len(rt.style_themes)) { recipes = &rt.style_themes[id-1].button_recipes }
	}
	if recipes.recipes[index].defined { return recipes.recipes[index] }
	return button_recipe_defaults.recipes[index]
}

style_button_variant_is_valid :: proc(variant: Button_Variant) -> bool {
	return int(variant) >= 0 && int(variant) < BUTTON_VARIANT_COUNT
}

focus_indicator_mode_name :: proc(mode: Focus_Indicator_Mode) -> string {
	switch mode {
	case .Always: return "always"
	case .Keyboard_Only: return "keyboard-only"
	}
	return "invalid"
}

style_button_variant_resolve :: proc(rt: ^Runtime, variant: Button_Variant) -> Button_Variant {
	if style_button_variant_is_valid(variant) { return variant }
	if rt != nil { append_diagnostic(rt, "button variant must be one of the declared Button_Variant values; using .Default") }
	return .Default
}

style_button_apply_transform :: proc(style: ^Button_Resolved_Style, transform: Style_Transform, rt: ^Runtime, environment: Style_Environment) {
	if transform.surface_mix > 0 {
		target := style_environment_color(rt, environment, transform.surface_role)
		style.surface = color_mix(style.surface, target, transform.surface_mix)
	}
	if transform.text_mix > 0 {
		target := style_environment_color(rt, environment, transform.text_role)
		style.text = color_mix(style.text, target, transform.text_mix)
	}
}

// style_button_resolve applies the recipe's independent transforms in this
// fixed order: focused, selected, hovered, pressed, disabled. Focus indicators
// and semantic-active paint remain separate from these resolved state colors.
style_button_resolve :: proc(
	rt: ^Runtime,
	environment: Style_Environment,
	variant: Button_Variant,
	state: Button_Visual_State,
	drop_target_on := false,
	look := Button_Look_Index(0),
) -> Button_Resolved_Style {
	recipe := style_button_recipe(rt, environment, variant, look)
	style := Button_Resolved_Style{
		shape=recipe.shape,
		surface=style_environment_color(rt, environment, recipe.surface_role),
		text=style_environment_color(rt, environment, recipe.text_role),
		focus=style_environment_color(rt, environment, recipe.focus_role),
		semantic_active=style_environment_color(rt, environment, recipe.semantic_active_role),
		selected_indicator=.None,
		selected_indicator_color=style_environment_color(rt, environment, recipe.selected_indicator_role),
		focus_indicator_mode=recipe.focus_indicator_mode,
	}
	if !recipe.surface_visible { style.surface.a = 0 }
	if recipe.outline.width > 0 {
		role := recipe.outline.role
		if state.disabled { role = recipe.outline.disabled.? or_else role } else if state.selected { role = recipe.outline.selected.? or_else role }
		style.outline = {color=style_environment_color(rt, environment, role), width=recipe.outline.width}
	}
	treatment := recipe.rest_surface
	if state.pressed && !state.disabled && recipe.pressed_surface.defined { treatment = recipe.pressed_surface }
	if treatment.defined {
		style.material = style_material_accessibility_variant(rt, environment, treatment.material)
		style.physical_height = treatment.physical_height
	}
	if state.focused {
		style.applied_transforms += {.Focused}
		style_button_apply_transform(&style, recipe.focused, rt, environment)
	}
	if state.selected {
		style.applied_transforms += {.Selected}
		style_button_apply_transform(&style, recipe.selected, rt, environment)
	}
	if state.hovered {
		style.applied_transforms += {.Hovered}
		style_button_apply_transform(&style, recipe.hovered, rt, environment)
	}
	if state.pressed {
		style.applied_transforms += {.Pressed}
		style_button_apply_transform(&style, recipe.pressed, rt, environment)
	}
	if state.disabled {
		style.applied_transforms += {.Disabled}
		style_button_apply_transform(&style, recipe.disabled, rt, environment)
	}
	if state.selected && !state.disabled {
		style.selected_indicator = recipe.selected_indicator
		if environment.accessibility.increased_contrast || environment.accessibility.differentiate_without_color {
			style.selected_indicator = .Underline
			style.selected_indicator_color = style_environment_color(rt, environment, .Focus)
		}
	}
	if drop_target_on && !state.disabled {
		style.surface = style_environment_color(rt, environment, .Success)
	}
	if environment.accessibility.increased_contrast {
		style.text = style_contrast_fallback(style.text, style.surface, 4.5)
		style.focus = style_contrast_fallback(style.focus, style.surface, 3)
		style.outline.color = style_contrast_fallback(style.outline.color, style.surface, 3)
		style.selected_indicator_color = style_contrast_fallback(style.selected_indicator_color, style.surface, 3)
	}
	return style
}

button_variant_name :: proc(variant: Button_Variant) -> string {
	switch variant {
	case .Default: return "default"
	case .Primary: return "primary"
	case .Toolbar: return "toolbar"
	case .Quiet: return "quiet"
	case .Tab: return "tab"
	case .Danger: return "danger"
	case .Count: return "invalid"
	}
	return "invalid"
}

// style_metric scales an application-authored logical metric by the active
// density. It leaves ownership and the meaning of each metric with the app.
style_metric :: proc(ui: ^UI, value: f32) -> f32 {
	if ui == nil || ui.runtime == nil { return value }
	return value * ui.runtime.style_environment.density
}

style_environment_resolve :: proc(previous, override: Style_Environment, rt: ^Runtime) -> (resolved: Style_Environment, valid: bool) {
	resolved = previous
	valid = false
	if override.theme != 0 {
		index := u64(u32(override.theme))
		if index == 0 || index > u64(len(rt.style_themes)) { return }
		resolved.theme = override.theme
	}
	if override.density != 0 {
		if override.density != override.density || override.density < 0.5 || override.density > 3 { return }
		resolved.density = override.density
	}
	if override.text_scale != 0 {
		if override.text_scale != override.text_scale || override.text_scale <= 0 || override.text_scale >= 100 { return }
		resolved.text_scale = override.text_scale
	}
	if override.accent != 0 { resolved.accent = override.accent }
	if override.accessibility_set { resolved.accessibility = override.accessibility }
	resolved.accessibility_set = true
	valid = true
	return
}

// Focus rings gain physical width as well as a high-contrast semantic color.
// The returned width affects paint bounds only; it is not layout geometry.
style_focus_indicator_thickness :: proc(environment: Style_Environment) -> f32 {
	if environment.accessibility.increased_contrast { return 2.5 }
	return 1.5
}

style_structural_border_thickness :: proc(environment: Style_Environment) -> f32 {
	if environment.accessibility.increased_contrast { return 2 }
	return 1
}

// style_domain_dirty_stages maps style dependencies to retained work. Typography
// also invalidates the node's shaped text product during reconciliation.
style_domain_dirty_stages :: proc(domain: Style_Domain) -> Dirty_Stages {
	dirty: Dirty_Stages = {}
	switch domain {
	case .Metrics, .Typography:
		dirty += {.Measure, .Paint, .Composite}
	case .Paint, .Material:
		dirty += {.Paint, .Composite}
	}
	return dirty
}

style_domains_dirty_stages :: proc(domains: Style_Domains) -> Dirty_Stages {
	dirty: Dirty_Stages = {}
	for domain in Style_Domain {
		if domain in domains { dirty += style_domain_dirty_stages(domain) }
	}
	return dirty
}

// style_environment_push scopes visual and typographic inputs to nodes
// described below the current container. Style scope and layout boundaries
// are independent; callers can opt a container into layout isolation through
// its layout_boundary argument.
style_environment_push :: proc(
	ui: ^UI,
	environment: Style_Environment,
	loc := #caller_location,
) -> Style_Environment_Scope {
	if ui == nil || ui.runtime == nil { return Style_Environment_Scope{} }
	rt := ui.runtime
	resolved, valid := style_environment_resolve(rt.style_environment, environment, rt)
	if !rt.frame_open || !valid {
		style_environment_diagnostic(rt, loc, "requires an open description frame and valid theme, density, text scale, accent, and accessibility appearance inputs")
		return Style_Environment_Scope{}
	}
	if len(rt.stack) == 0 {
		style_environment_diagnostic(rt, loc, "requires a described container boundary")
		return Style_Environment_Scope{}
	}
	boundary := rt.stack[len(rt.stack)-1]
	boundary_described := false
	for index := len(rt.pending)-1; index >= 0; index -= 1 {
		item := &rt.pending[index]
		if item.kind == .Description && item.description.id == boundary {
			item.description.style_scope_boundary = true
			boundary_described = true
			break
		}
	}
	if !boundary_described {
		style_environment_diagnostic(rt, loc, "boundary must be described in the current frame")
		return Style_Environment_Scope{}
	}
	if node, exists := rt.nodes[boundary]; exists { node.style_scope_boundary = true }
	scope := Style_Environment_Scope{
		runtime=rt,
		previous=rt.style_environment,
		active=true,
	}
	if len(rt.style_scope_stack) == 0 { application_style_scope_record(rt, boundary, resolved) }
	append(&rt.style_scope_stack, scope)
	scope.depth = len(rt.style_scope_stack)-1
	rt.style_scope_stack[len(rt.style_scope_stack)-1].depth = scope.depth
	rt.style_environment = resolved
	return scope
}

style_environment_diagnostic :: proc(
	rt: ^Runtime,
	loc: odin_runtime.Source_Code_Location,
	message: string,
) {
	if rt == nil { return }
	append_diagnostic(rt, trace_format(rt, "Style environment error at %s:%d:%d: %s", loc.file_path, loc.line, loc.column, message))
}

style_environment_pop :: proc(ui: ^UI, scope: Style_Environment_Scope) {
	if ui == nil || ui.runtime == nil || !scope.active { return }
	rt := ui.runtime
	if scope.runtime != rt || len(rt.style_scope_stack) == 0 ||
		scope.depth != len(rt.style_scope_stack)-1 {
		append_diagnostic(rt, "style environment scopes must be popped once in last-in, first-out order")
		return
	}
	rt.style_environment = scope.previous
	pop(&rt.style_scope_stack)
}

DEFAULT_STYLE :: Layout_Style{
	direction = .Column,
	width = -1,
	height = -1,
	min_width = 0,
	max_width = -1,
	min_height = 0,
	max_height = -1,
	grow = 0,
	padding = 0,
	gap = 0,
	align = .Stretch,
	clip = false,
}

// layout_style starts from Alicorn's ordinary layout defaults and lets an
// application name only the values that express its intent. It is a
// constructor, not a second styling language: advanced callers can still use
// Layout_Style directly when they need every field.
layout_style :: proc(
	direction: Layout_Direction = .Column,
	width: f32 = -1,
	height: f32 = -1,
	min_width: f32 = 0,
	max_width: f32 = -1,
	min_height: f32 = 0,
	max_height: f32 = -1,
	grow: f32 = 0,
	padding: f32 = 0,
	gap: f32 = 0,
	align: Align = .Stretch,
	clip: bool = false,
	compress_weight: u8 = 0,
	justify: Main_Axis_Distribution = .Start,
	writing_direction: Writing_Direction = .Inherit,
) -> Layout_Style {
	return Layout_Style{
		direction = direction,
		width = width,
		height = height,
		min_width = min_width,
		max_width = max_width,
		min_height = min_height,
		max_height = max_height,
		grow = grow,
		padding = padding,
		gap = gap,
		align = align,
		clip = clip,
		compress_weight = compress_weight,
		options = layout_options_make(justify, writing_direction),
	}
}

// Legacy concrete color used by direct-paint convenience APIs and as the
// omitted-text-color sentinel. Implicit Root backgrounds resolve semantically
// through Window_Background instead.
DEFAULT_COLOR :: Color{0.78, 0.82, 0.90, 1.0}

// Container APIs use this sentinel to distinguish an omitted background from
// an explicitly requested color. An omitted Root background resolves through
// its active theme's Window_Background role; ordinary layout containers remain
// non-painting by default.
NO_BACKGROUND_COLOR :: Color{0, 0, 0, 0}

color_equal :: proc(a, b: Color) -> bool {
	return a.r == b.r && a.g == b.g && a.b == b.b && a.a == b.a
}

resolve_container_color :: proc(rt: ^Runtime, kind: Node_Kind, color: Color) -> (
	resolved: Color,
	paints: bool,
	theme_resolved: bool,
) {
	if color_equal(color, NO_BACKGROUND_COLOR) {
		if kind == .Root {
			return style_environment_color(rt, rt.style_environment, .Window_Background), true, true
		}
		return color, false, false
	}
	return color, true, false
}

site :: proc(file: string, line, column: int, component: string) -> Source_Site {
	return Source_Site{file, line, column, component}
}

caller_site :: proc(component: string, loc := #caller_location) -> Source_Site {
	return Source_Site{loc.file_path, int(loc.line), int(loc.column), component}
}

resolve_source :: proc(source: Source_Site, component: string, loc := #caller_location) -> Source_Site {
	if source.file != "" { return source }
	return Source_Site{loc.file_path, int(loc.line), int(loc.column), component}
}

