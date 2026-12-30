package alicorn

// Semantic_Surface_Color_Role keeps core roles and namespaced app roles in
// separate type domains while allowing either to drive a composed surface.
Semantic_Surface_Color_Role :: union #no_nil {
	Style_Color_Role,
	Style_Extension_Color_Role_ID,
}

surface_core_color_role :: proc(role: Style_Color_Role) -> Semantic_Surface_Color_Role {
	return role
}

surface_extension_color_role :: proc(role: Style_Extension_Color_Role_ID) -> Semantic_Surface_Color_Role {
	return role
}

// Semantic_Surface_Gradient opts a surface into a static two-stop linear fill.
// The ordinary surface role/direct fill is the start stop; end_role supplies
// the other endpoint. Equal alpha is required by the existing straight-alpha
// vertex interpolation path.
Semantic_Surface_Gradient :: struct {
	axis: Surface_Gradient_Axis,
	end_role: Semantic_Surface_Color_Role,
}

SURFACE_GRADIENT_DISABLED :: Semantic_Surface_Gradient{}

// Surface_Shadow is a soft shadow outside a surface, for something that floats
// over what it covers. softness is the blur in logical units, 0.5 to 16; it
// reaches about three times as far. A color without alpha casts none. The surface
// must be a rectangle, rounded or not, with a fill. A shadow takes no space and no
// input, and is left out with increased contrast or reduced transparency, so an
// edge that has to be seen needs an outline as well.
Surface_Shadow :: struct {
	offset: [2]f32,
	softness: f32,
	color: Color,
}

@(private)
surface_shadow_is_valid :: proc(shadow: Surface_Shadow, shape: Surface_Shape) -> bool {
	if shadow == {} { return true }
	#partial switch shape.kind {
	case .Rectangle, .Rounded_Rectangle, .Rounded_Rectangle_Per_Corner:
	case: return false
	}
	return issue248_surface_effect_stack_is_valid(surface_shadow_stack(shadow))
}

@(private)
surface_shadow_stack :: proc(shadow: Surface_Shadow) -> (stack: Issue248_Surface_Effect_Stack) {
	if shadow == {} { return }
	stack.count = 1
	stack.layers[0] = {kind=.Outer_Shadow, offset=shadow.offset, softness=shadow.softness, color=shadow.color, strength=1}
	return
}

surface_gradient_to :: proc(
	end_role: Semantic_Surface_Color_Role,
	axis := Surface_Gradient_Axis.Vertical,
) -> Semantic_Surface_Gradient {
	return Semantic_Surface_Gradient{axis=axis, end_role=end_role}
}

// Semantic_Surface_Style is description metadata for a container-owned
// surface. It lives in the pending description and Runtime sidecar map rather
// than Node, preserving the retained-node size budget.
Semantic_Surface_Style :: struct {
	defined: bool,
	role: Semantic_Surface_Color_Role,
	fill_override: Color,
	fill_override_set: bool,
	stroke: Paint_Stroke,
	stroke_placement: Paint_Stroke_Placement,
	shape: Surface_Shape,
	material: Material_ID,
	physical_height: f32,
	material_group: Material_Group_ID,
	backdrop_effect: Backdrop_Effect,
	gradient: Semantic_Surface_Gradient,
	shadow: Surface_Shadow,
	// Optional retained visual above this surface. Only an abutting, visible
	// visual can open the corresponding segment of the top material edge.
	open_top_edge: Node_ID,
}

Semantic_Surface_Resolved_Style :: struct {
	fill: Color,
	gradient: Surface_Gradient,
	stroke: Paint_Stroke,
	stroke_placement: Paint_Stroke_Placement,
}

// surface_paint_shape_resolve hydrates the compact Paint_Command shape from
// the style sidecar associated with its owner. A per-corner payload without a
// retained owner is invalid; renderers should skip it rather than guess.
surface_paint_shape_resolve :: proc(rt: ^Runtime, owner: Node_ID, shape: Surface_Paint_Shape) -> (resolved: Surface_Shape, ok: bool) {
	if !surface_shape_uses_retained_geometry(shape.kind) {
		return Surface_Shape{kind=shape.kind, corner_radius=shape.corner_radius}, true
	}
	if rt == nil || owner == 0 { return }
	if style, exists := rt.semantic_surfaces[owner]; exists && style.defined && style.shape.kind == shape.kind {
		return style.shape, true
	}
	if computed, exists := rt.computed_styles[owner]; exists && computed.valid && computed.family == .Button {
		resolved = computed.payload.(Button_Resolved_Style).shape
		if resolved.kind == shape.kind { return resolved, true }
	}
	return
}

// paint_command_surface_shape_resolve resolves full geometry for a renderer
// command. Ordinary commands inherit shape from their retained owner; issue
// #248 layer products keep that same logical owner and use a compact layer tag
// to select their sparse geometry entry.
paint_command_surface_shape_resolve :: proc(rt: ^Runtime, command: Paint_Command) -> (resolved: Surface_Shape, ok: bool) {
	surface, is_surface := command.payload.(Surface_Paint)
	if !is_surface { return }
	if command.issue248_effect_layer_index > 0 {
		return issue248_surface_effect_command_shape(rt, command.owner, command.issue248_effect_layer_index, surface.shape)
	}
	return surface_paint_shape_resolve(rt, command.owner, surface.shape)
}

// Reads the already-resolved semantic-surface paint product for a retained
// surface command. The native renderer uses this marker lookup without
// repeating style resolution or growing every Paint_Command payload.
semantic_surface_gradient_for_paint_owner :: proc(rt: ^Runtime, owner: Node_ID) -> Surface_Gradient {
	if rt == nil || owner == 0 { return SURFACE_GRADIENT_NONE }
	computed, found := rt.computed_styles[owner]
	if !found || !computed.valid || computed.family != .Semantic_Surface { return SURFACE_GRADIENT_NONE }
	resolved, valid := computed.payload.(Semantic_Surface_Resolved_Style)
	if !valid { return SURFACE_GRADIENT_NONE }
	return resolved.gradient
}

SURFACE_PHYSICAL_HEIGHT_LIMIT :: 2.0

semantic_surface_role_resolve :: proc(rt: ^Runtime, environment: Style_Environment, role: Semantic_Surface_Color_Role) -> (color: Color, ok: bool) {
	switch value in role {
	case Style_Color_Role:
		if !style_color_role_is_valid(value) { return }
		return style_environment_color(rt, environment, value), true
	case Style_Extension_Color_Role_ID:
		return style_environment_extension_color(rt, environment, value)
	}
	return
}

semantic_surface_style_is_valid :: proc(rt: ^Runtime, environment: Style_Environment, style: Semantic_Surface_Style) -> bool {
	if !style.defined { return false }
	if style.fill_override_set {
		if !semantic_surface_color_is_valid(style.fill_override) { return false }
	} else if _, role_ok := semantic_surface_role_resolve(rt, environment, style.role); !role_ok { return false }
	if style.gradient.axis != .None {
		if style.gradient.axis != .Horizontal && style.gradient.axis != .Vertical { return false }
		start := style.fill_override
		if !style.fill_override_set {
			start, _ = semantic_surface_role_resolve(rt, environment, style.role)
		} else {
			start = style_accessibility_color(environment, start)
		}
		end, end_ok := semantic_surface_role_resolve(rt, environment, style.gradient.end_role)
		if !end_ok || !semantic_surface_color_is_valid(start) || !semantic_surface_color_is_valid(end) { return false }
		// Increased contrast flattens the gradient, so only validate the alpha
		// interpolation contract when the varying fill will actually be used.
		if !environment.accessibility.increased_contrast && start.a != end.a { return false }
	}
	if style.stroke.width != style.stroke.width || style.stroke.width < 0 || style.stroke.width > 4096 { return false }
	if style.stroke_placement < .Centered || style.stroke_placement >= .Count { return false }
	if style.stroke.width > 0 && !style_color_is_valid(style.stroke.color) { return false }
	if style.physical_height != style.physical_height || abs(style.physical_height) > SURFACE_PHYSICAL_HEIGHT_LIMIT { return false }
	if !surface_shape_is_valid(style.shape) { return false }
	if !backdrop_effect_is_valid(style.backdrop_effect) { return false }
	if !surface_shadow_is_valid(style.shadow, style.shape) { return false }
	_, material_ok := style_material_resolve(rt, style.material)
	if !material_ok { return false }
	if surface_shape_requires_flat_material(style.shape.kind) {
		if style.material != MATERIAL_FLAT || style.physical_height != 0 || style.backdrop_effect.kind != .None {
			return false
		}
	}
	if (style.shape.kind == .Arc || style.shape.kind == .Cubic_Bezier) && style.gradient.axis != .None {
		return false
	}
	if (style.shape.kind == .Arc || style.shape.kind == .Cubic_Bezier) &&
	   (style.stroke.width <= 0 || style.stroke_placement != .Centered) { return false }
	return true
}

backdrop_effect_is_valid :: proc(effect: Backdrop_Effect) -> bool {
	if effect.fallback != .Direct { return false }
	switch effect.kind {
	case .None:
		return effect.sigma == 0
	case .Blur:
		return effect.sigma == effect.sigma && abs(effect.sigma) <= 8 && effect.sigma > 0
	}
	return false
}

semantic_surface_color_is_valid :: proc(color: Color) -> bool {
	return color.r == color.r && color.g == color.g && color.b == color.b && color.a == color.a &&
	       color.r >= 0 && color.r <= 1 && color.g >= 0 && color.g <= 1 &&
	       color.b >= 0 && color.b <= 1 && color.a >= 0 && color.a <= 1
}

semantic_surface_style_hash :: proc(style: Semantic_Surface_Style) -> u64 {
	if !style.defined { return 0 }
	h := u64(1469598103934665603)
	switch role in style.role {
	case Style_Color_Role:
		h = hash_mix(h, 1)
		h = hash_mix(h, u64(role))
	case Style_Extension_Color_Role_ID:
		h = hash_mix(h, 2)
		h = hash_mix(h, u64(role))
	}
	h = hash_mix(h, u64(style.fill_override_set))
	if style.fill_override_set {
		h = hash_mix(h, u64(transmute(u32)style.fill_override.r))
		h = hash_mix(h, u64(transmute(u32)style.fill_override.g))
		h = hash_mix(h, u64(transmute(u32)style.fill_override.b))
		h = hash_mix(h, u64(transmute(u32)style.fill_override.a))
	}
	h = hash_mix(h, u64(transmute(u32)style.stroke.color.r))
	h = hash_mix(h, u64(transmute(u32)style.stroke.color.g))
	h = hash_mix(h, u64(transmute(u32)style.stroke.color.b))
	h = hash_mix(h, u64(transmute(u32)style.stroke.color.a))
	h = hash_mix(h, u64(transmute(u32)style.stroke.width))
	h = hash_mix(h, u64(style.stroke_placement))
	h = hash_mix(h, u64(style.shape.kind))
	h = hash_mix(h, u64(transmute(u32)style.shape.corner_radius))
	h = hash_mix(h, u64(transmute(u32)style.shape.corner_radii.top_left))
	h = hash_mix(h, u64(transmute(u32)style.shape.corner_radii.top_right))
	h = hash_mix(h, u64(transmute(u32)style.shape.corner_radii.bottom_right))
	h = hash_mix(h, u64(transmute(u32)style.shape.corner_radii.bottom_left))
	for value in style.shape.arc.center { h = hash_mix(h, u64(transmute(u32)value)) }
	h = hash_mix(h, u64(transmute(u32)style.shape.arc.radius))
	h = hash_mix(h, u64(transmute(u32)style.shape.arc.start_angle))
	h = hash_mix(h, u64(transmute(u32)style.shape.arc.sweep_angle))
	for point in style.shape.bezier.points {
		h = hash_mix(h, u64(transmute(u32)point[0]))
		h = hash_mix(h, u64(transmute(u32)point[1]))
	}
	h = hash_mix(h, u64(u32(style.material)))
	h = hash_mix(h, u64(transmute(u32)style.physical_height))
	h = hash_mix(h, u64(u32(style.material_group)))
	h = hash_mix(h, u64(style.open_top_edge))
	h = hash_mix(h, u64(style.backdrop_effect.kind))
	h = hash_mix(h, u64(transmute(u32)style.backdrop_effect.sigma))
	h = hash_mix(h, u64(style.backdrop_effect.fallback))
	for value in transmute([7]u32)style.shadow { h = hash_mix(h, u64(value)) }
	h = hash_mix(h, u64(style.gradient.axis))
	switch gradient_role in style.gradient.end_role {
	case Style_Color_Role:
		h = hash_mix(h, 3)
		h = hash_mix(h, u64(gradient_role))
	case Style_Extension_Color_Role_ID:
		h = hash_mix(h, 4)
		h = hash_mix(h, u64(gradient_role))
	}
	return h
}

// surface_begin opens an ordinary layout container and decorates its resolved
// bounds with a theme-role surface. Children are laid out normally inside it;
// neither bounds nor renderer commands are part of this API.
surface_begin :: proc(
	ui: ^UI,
	role: Semantic_Surface_Color_Role,
	key: UI_Key = UI_Unkeyed{},
	style := DEFAULT_STYLE,
	shape := Surface_Shape{kind=.Rectangle},
	material := MATERIAL_FLAT,
	physical_height: f32 = 0,
	material_group := MATERIAL_GROUP_NONE,
	label := "surface",
	loc := #caller_location,
	fill := NO_BACKGROUND_COLOR,
	stroke := Paint_Stroke{},
	stroke_placement := Paint_Stroke_Placement.Centered,
	open_top_edge: Node_ID = 0,
	backdrop_effect := BACKDROP_NONE,
	gradient := SURFACE_GRADIENT_DISABLED,
	shadow := Surface_Shadow{},
) -> Node_ID {
	if ui == nil || ui.runtime == nil { return 0 }
	rt := ui.runtime
	semantic_style := Semantic_Surface_Style{
		defined=true,
		role=role,
		fill_override=fill,
		fill_override_set=!color_equal(fill, NO_BACKGROUND_COLOR),
		stroke=stroke,
		stroke_placement=stroke_placement,
		shape=shape,
		material=material,
		physical_height=physical_height,
		material_group=material_group,
		open_top_edge=open_top_edge,
		backdrop_effect=backdrop_effect,
		gradient=gradient,
		shadow=shadow,
	}
	if !rt.frame_open || !semantic_surface_style_is_valid(rt, rt.style_environment, semantic_style) {
		append_diagnostic(rt, "surface_begin requires an open frame, resolvable theme role, supported shape and shadow, bounded optical height, and registered material")
		return 0
	}
	semantic_style.material = style_material_accessibility_variant(rt, rt.style_environment, semantic_style.material)
	id := container_begin_simple(
		ui,
		.Container,
		label=label,
		key=key,
		style=style,
		color=NO_BACKGROUND_COLOR,
		loc=loc,
	)
	if id == 0 { return 0 }
	last := len(rt.pending)-1
	if last < 0 || rt.pending[last].kind != .Description || rt.pending[last].description.id != id {
		append_diagnostic(rt, "surface_begin could not associate its semantic paint recipe with the described container")
		container_end(ui)
		return 0
	}
	rt.pending[last].semantic_surface_style = semantic_style
	return id
}

// surface_end closes the layout scope opened by surface_begin.
surface_end :: proc(ui: ^UI) {
	container_end(ui)
}

semantic_surface_top_edge_gap :: proc(rt: ^Runtime, node: ^Node, style: Semantic_Surface_Style) -> [2]f32 {
	if rt == nil || node == nil || style.open_top_edge == 0 || style.shape.kind != .Rectangle { return {} }
	above, found := rt.nodes[style.open_top_edge]
	if !found || above == nil || !above.active || !above.present ||
	   abs(above.bounds.y+above.bounds.h-node.bounds.y) > 1.0/64.0 { return {} }
	visible := rect_intersection(above.bounds, above.clip)
	if visible.w <= 0 || visible.h <= 0 || abs(visible.y+visible.h-node.bounds.y) > 1.0/64.0 { return {} }
	left := maxf(node.bounds.x, visible.x)
	right := minf(node.bounds.x+node.bounds.w, visible.x+visible.w)
	if right <= left { return {} }
	return {left, right}
}

// Called after retained layout and before paint consumption. A linked tab can
// move during scrolling or a Split drag without re-describing the paper.
semantic_surface_refresh_top_edge_gaps :: proc(rt: ^Runtime) {
	if rt == nil || len(rt.paint_queue) == 0 || len(rt.surface_top_edge_links) == 0 { return }
	for id in rt.surface_top_edge_links {
		style := rt.semantic_surfaces[id]
		node, found := rt.nodes[id]
		if !found || node == nil || !node.active || !node.present { continue }
		gap := semantic_surface_top_edge_gap(rt, node, style)
		previous := [2]f32{}
		if len(node.paint) > 0 {
			if surface, ok := node.paint[0].payload.(Surface_Paint); ok { previous = surface.top_edge_gap }
		}
		if previous != gap {
			dirty_set(&node.dirty, .Paint, true)
			dirty_set(&node.dirty, .Composite, true)
			queue_paint(rt, id)
		}
	}
}

// Enable scrolling on an already opened surface. The surface remains the
// paint owner and the parent of its children throughout overflow changes.
surface_scroll_enable :: proc(ui: ^UI, id: Node_ID, axes: Scroll_Axes) {
	if ui == nil || ui.runtime == nil || id == 0 { return }
	rt := ui.runtime
	last := len(rt.pending)-1
	if last < 0 || rt.pending[last].kind != .Description || rt.pending[last].description.id != id { return }
	d := &rt.pending[last].description
	d.kind = .Scroll_Region
	d.focusable = true
	d.style.clip = true
	d.scroll_axes = axes
	d.scrollbar_policy = .Auto
	d.scroll_content_width_auto = axes != .Vertical
	d.scroll_content_height_auto = axes != .Horizontal
	d.scroll_line_height = 24
	d.scroll_line_width = 24
	if previous, ok := rt.nodes[id]; ok && previous.kind == .Scroll_Region {
		d.scroll_content_width = previous.scroll_content_width if d.scroll_content_width_auto else 0
		d.scroll_content_height = previous.scroll_content_height if d.scroll_content_height_auto else 0
		d.scroll_offset_x = previous.scroll_offset_x if axes != .Vertical else 0
		d.scroll_offset_y = previous.scroll_offset_y if axes != .Horizontal else 0
		d.layout_scroll_offset_x = d.scroll_offset_x
		d.layout_scroll_offset_y = d.scroll_offset_y
	}
}
