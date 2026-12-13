package alicorn

// Transient surfaces are described after the ordinary root closes, so the style
// scopes of the application are gone by then. These procedures find the
// environment a surface belongs to. They read it again in every description, which
// is how an open menu follows a live light or dark change.

// Application_Style_Scope is the outermost style scope the ordinary root pushed in
// the current description.
Application_Style_Scope :: struct {
	boundary:    Node_ID,
	environment: Style_Environment,
	count:       int,
}

// application_style_scope_record notes a scope pushed inside the ordinary root
// with no other scope around it.
@(private)
application_style_scope_record :: proc(rt: ^Runtime, boundary: Node_ID, environment: Style_Environment) {
	if len(rt.stack) == 0 || rt.pending_root != rt.stack[0] { return }
	rt.application_style_scope.count += 1
	if rt.application_style_scope.count == 1 {
		rt.application_style_scope.boundary = boundary
		rt.application_style_scope.environment = environment
	}
}

// application_style_environment returns the application's own environment when
// that is unambiguous: one outermost scope, on the root itself or on a container
// that is the root's only child. A themed card in an otherwise unthemed window is
// not the application's theme.
@(private)
application_style_environment :: proc(rt: ^Runtime) -> (environment: Style_Environment, found: bool) {
	scope := rt.application_style_scope
	if scope.count != 1 { return }
	if scope.boundary != rt.pending_root {
		for item in rt.pending {
			if item.kind == .Description && item.description.parent == rt.pending_root &&
			   item.description.id != scope.boundary { return }
			if item.kind == .Description && item.description.id == scope.boundary &&
			   item.description.parent != rt.pending_root { return }
		}
	}
	return scope.environment, true
}

// overlay_owner_environment returns the environment a control was described in,
// preferring this description over the retained one.
@(private)
overlay_owner_environment :: proc(rt: ^Runtime, owner: Node_ID) -> (environment: Style_Environment, found: bool) {
	if rt == nil || owner == 0 { return }
	for index := len(rt.pending)-1; index >= 0; index -= 1 {
		item := &rt.pending[index]
		if item.kind == .Description && item.description.id == owner {
			return style_environment_with_accessibility(item.description.style_environment, item.accessibility), true
		}
	}
	if node, ok := rt.nodes[owner]; ok && node.active { return node.style_environment, true }
	return
}

// context_menu_environment_owner chooses the control a menu belongs to: the one
// it was opened from when the menu is anchored to it, otherwise whatever is under
// the anchor. A pointer menu therefore matches the place that was clicked even
// when keyboard focus is somewhere else.
@(private)
context_menu_environment_owner :: proc(rt: ^Runtime, anchor: Rect, opener: Node_ID) -> Node_ID {
	x, y := anchor.x+anchor.w*0.5, anchor.y+anchor.h*0.5
	if opener != 0 && rect_contains(layout_node_finalized_geometry(rt, opener).bounds, x, y) { return opener }
	for index := len(rt.order)-1; index >= 0; index -= 1 {
		id := rt.order[index]
		if !node_is_presentation_active(rt, id) { continue }
		if rt.context_menu.overlay != 0 && node_is_in_modal_overlay(rt, id, rt.context_menu.overlay) { continue }
		geometry := layout_node_finalized_geometry(rt, id)
		if rect_contains(geometry.bounds, x, y) && rect_contains(geometry.clip, x, y) { return id }
	}
	return opener
}

@(private)
context_menu_environment :: proc(rt: ^Runtime) -> Style_Environment {
	owner := rt.context_menu.environment_owner
	// The root and the container an application pushes its theme in are described
	// just outside that theme; a menu on their background wants the inside.
	background := owner == 0 || owner == rt.pending_root || owner == rt.application_style_scope.boundary
	if !background {
		if environment, found := overlay_owner_environment(rt, owner); found {
			rt.context_menu.environment, rt.context_menu.environment_known = environment, true
			return environment
		}
		// The opener can disappear while its menu is open.
		if rt.context_menu.environment_known { return rt.context_menu.environment }
	}
	if environment, found := application_style_environment(rt); found { return environment }
	return rt.style_environment
}
