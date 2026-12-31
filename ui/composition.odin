package ui

import "core:mem"
import alicorn "alicorn:runtime"
import odin_runtime "base:runtime"

// Composition beyond rows, columns and panels: exact-style containers and
// surfaces, scrolling, virtual collections, split panes, transient surfaces,
// custom button anatomy, Grid, adaptive regions and style scopes.
//
// Everything here opens the same retained nodes as the runtime call it names.
// A *_begin returns a value handle and whether anything opened; close it with
// the matching *_end, normally through defer. The ends follow the rules of
// ui.row_end (scope.odin): a zero handle is a no-op, and any end that is not
// closing its own innermost scope is a hard authoring error that closes
// nothing. A procedure without the _begin suffix is a lexical scope and must be
// called directly as an if condition, like ui.row.

Surface_Role :: alicorn.Semantic_Surface_Color_Role
Material_ID :: alicorn.Material_ID
Backdrop_Effect :: alicorn.Backdrop_Effect
Backdrop_Effect_Fallback :: alicorn.Backdrop_Effect_Fallback
Style_Environment :: alicorn.Style_Environment
Scroll_Axes :: alicorn.Scroll_Axes
Scroll_Axis_Behavior :: alicorn.Scroll_Axis_Behavior
Scrollbar_Policy :: alicorn.Scrollbar_Policy
Scroll_Focus_Visual :: alicorn.Scroll_Focus_Visual
Scroll_Restore_Request :: alicorn.Scroll_Restore_Request
Scroll_Region_Handle :: alicorn.Scroll_Region_Handle
Virtual_List_Height_Index :: alicorn.Virtual_List_Height_Index
Split_Axis :: alicorn.Split_Axis
Split_Restore_Request :: alicorn.Split_Restore_Request
Action_ID :: alicorn.Action_ID
Button_Presentation :: alicorn.Button_Presentation
Button_Content_Alignment :: alicorn.Button_Content_Alignment
Pointer_Hit_Shape :: alicorn.Pointer_Hit_Shape
Select_Option :: alicorn.Select_Option
Select_Result :: alicorn.Select_Result
Tab_Bar_Item :: alicorn.Tab_Bar_Item
Tab_Bar_Options :: alicorn.Tab_Bar_Options
Tab_Bar_Result :: alicorn.Tab_Bar_Result
Grid_Track :: alicorn.Grid_Track
Grid_Item_Alignment :: alicorn.Grid_Item_Alignment
Drag_Type :: alicorn.Drag_Type
Drag_Preview_Mode :: alicorn.Drag_Preview_Mode
Drag_Tracking_Options :: alicorn.Drag_Tracking_Options
Drop_Target_Mode :: alicorn.Drop_Target_Mode
Semantic_ID :: alicorn.Semantic_ID
Image_Handle :: alicorn.Image_Handle
Surface_Shadow :: alicorn.Surface_Shadow
Text_Paint_Span :: alicorn.Text_Paint_Span
Text_Style_Span :: alicorn.Text_Style_Span

surface_role :: proc{alicorn.surface_core_color_role, alicorn.surface_extension_color_role}
button_content_style :: alicorn.button_content_style
grid_fixed :: alicorn.grid_fixed
backdrop_blur :: alicorn.backdrop_blur

// ---- exact-style containers and surfaces ------------------------------------

// layout_begin is the procedure-owned form of ui.layout: one plain container
// with exactly the supplied Layout_Style and, if given, a flat color.
layout_begin :: proc(
	ctx: ^UI,
	style: Layout_Style,
	key: UI_Key = alicorn.UI_Unkeyed{},
	label: string = "layout",
	loc := #caller_location,
	color: Color = alicorn.NO_BACKGROUND_COLOR,
) -> (scope: Scope, ok: bool) {
	if ctx == nil || ctx.runtime == nil { return }
	return scope_make(ctx, alicorn.container_begin(ctx, .Container, label=label, key=key, style=style, color=color, loc=loc), .Layout)
}

layout_end :: proc(ctx: ^UI, scope: Scope) {
	scope_close(ctx, scope, .Layout, "ui.layout_end")
}

@(private)
surface_open :: proc(
	ctx: ^UI,
	style: Layout_Style,
	key: UI_Key,
	role: Surface_Role,
	shape: Surface_Shape,
	material: Material_ID,
	physical_height: f32,
	fill: Color,
	stroke: Border,
	backdrop_effect: Backdrop_Effect,
	label: string,
	open_top_edge: Node_ID,
	loc := #caller_location,
) -> Node_ID {
	return alicorn.surface_begin(
		ctx, role, key=key, style=style, shape=shape, material=material, physical_height=physical_height,
		label=label, loc=loc, fill=fill, stroke=paint_stroke(stroke), stroke_placement=stroke.placement,
		open_top_edge=open_top_edge, backdrop_effect=backdrop_effect,
	)
}

@(private)
surface_lexical_end :: proc(
	ctx: ^UI,
	_style: Layout_Style,
	_key: UI_Key,
	_role: Surface_Role,
	_shape: Surface_Shape,
	_material: Material_ID,
	_physical_height: f32,
	_fill: Color,
	_stroke: Border,
	_backdrop_effect: Backdrop_Effect,
	_label: string,
	_open_top_edge: Node_ID,
	_loc: odin_runtime.Source_Code_Location,
	opened: bool,
) {
	if opened { alicorn.surface_end(ctx) }
}

// surface is the painted counterpart of ui.layout: one container with exactly
// the supplied Layout_Style, painted by a theme role (the Surface role by
// default, or an application role from ui.surface_role) and an optional
// material. ui.panel is the convenient column form with sizing defaults.
@(deferred_in_out=surface_lexical_end)
surface :: proc(
	ctx: ^UI,
	style: Layout_Style,
	key: UI_Key = alicorn.UI_Unkeyed{},
	role: Surface_Role = Style_Color_Role.Surface,
	shape: Surface_Shape = {kind=.Rectangle},
	material: Material_ID = alicorn.MATERIAL_FLAT,
	physical_height: f32 = 0,
	fill: Color = PANEL_THEME_FILL,
	stroke: Border = {},
	backdrop_effect: Backdrop_Effect = alicorn.BACKDROP_NONE,
	label: string = "surface",
	open_top_edge: Node_ID = 0,
	loc := #caller_location,
) -> bool {
	return surface_open(ctx, style, key, role, shape, material, physical_height, fill, stroke,
		backdrop_effect, label, open_top_edge, loc) != 0
}

surface_begin :: proc(
	ctx: ^UI,
	style: Layout_Style,
	key: UI_Key = alicorn.UI_Unkeyed{},
	role: Surface_Role = Style_Color_Role.Surface,
	shape: Surface_Shape = {kind=.Rectangle},
	material: Material_ID = alicorn.MATERIAL_FLAT,
	physical_height: f32 = 0,
	fill: Color = PANEL_THEME_FILL,
	stroke: Border = {},
	backdrop_effect: Backdrop_Effect = alicorn.BACKDROP_NONE,
	label: string = "surface",
	open_top_edge: Node_ID = 0,
	loc := #caller_location,
) -> (scope: Scope, ok: bool) {
	if ctx == nil || ctx.runtime == nil { return }
	return scope_make(ctx, surface_open(ctx, style, key, role, shape, material, physical_height, fill, stroke,
		backdrop_effect, label, open_top_edge, loc), .Surface)
}

@(private)
surface_end_scope :: proc(ctx: ^UI, scope: Scope) {
	scope_close(ctx, scope, .Surface, "ui.surface_end")
}

// ---- scrolling ---------------------------------------------------------------

Scroll_Region :: struct {
	using handle: Scroll_Region_Handle,
	scope: Scope,
}

// scroll_region_begin opens a retained scrolling viewport; describe its content
// inside. handle carries the offsets and extents the runtime knows now.
scroll_region_begin :: proc(
	ctx: ^UI,
	style: Layout_Style,
	key: UI_Key = alicorn.UI_Unkeyed{},
	viewport_height: f32 = 0,
	content_height: f32 = 0,
	line_height: f32 = 24,
	viewport_width: f32 = 0,
	content_width: f32 = 0,
	line_width: f32 = 24,
	color: Color = alicorn.NO_BACKGROUND_COLOR,
	label: string = "scroll-region",
	axes: Scroll_Axes = .Both,
	axis_behavior: Scroll_Axis_Behavior = .Auto_Lock,
	scrollbars: Scrollbar_Policy = .Auto,
	focusable: bool = false,
	restore: Scroll_Restore_Request = {},
	focus_visual: Scroll_Focus_Visual = .Outline,
	content_height_auto: bool = false,
	scrollbar_thumb_role: Style_Extension_Color_Role_ID = 0,
	loc := #caller_location,
) -> (region: Scroll_Region, ok: bool) {
	if ctx == nil || ctx.runtime == nil { return }
	handle := alicorn.scroll_region_begin(
		ctx, key=key, viewport_height=viewport_height, content_height=content_height, line_height=line_height,
		viewport_width=viewport_width, content_width=content_width, line_width=line_width, style=style,
		color=color, label=label, loc=loc, axes=axes, axis_behavior=axis_behavior, scrollbars=scrollbars,
		focusable=focusable, restore=restore, focus_visual=focus_visual, content_height_auto=content_height_auto,
		scrollbar_thumb_role=scrollbar_thumb_role,
	)
	scope, opened := scope_make(ctx, handle.id, .Scroll_Region)
	if !opened { return }
	return Scroll_Region{handle=handle, scope=scope}, true
}

scroll_region_end :: proc(ctx: ^UI, region: Scroll_Region) {
	if !scope_check(ctx, region.scope, .Scroll_Region, "ui.scroll_region_end") { return }
	alicorn.scroll_region_end(ctx)
}

// scroll_content opens content that follows a scroll offset the application
// reads from its region: a zoomable canvas, rows the application virtualizes
// itself, or a lane that counters a horizontal scroll so fixed chrome stays put.
// offset is where the content is presented. layout_offset is the offset its
// children are laid out at; negative means the same as offset, and a
// self-virtualizing list passes the leading offset of its first described row.
@(deferred_in_out=scroll_content_lexical_end)
scroll_content :: proc(
	ctx: ^UI,
	style: Layout_Style,
	key: UI_Key = alicorn.UI_Unkeyed{},
	offset_x: f32 = 0,
	offset_y: f32 = 0,
	layout_offset_x: f32 = -1,
	layout_offset_y: f32 = -1,
	color: Color = alicorn.NO_BACKGROUND_COLOR,
	label: string = "scroll_content",
	loc := #caller_location,
) -> bool {
	return scroll_content_open(ctx, style, key, offset_x, offset_y, layout_offset_x, layout_offset_y, color, label, loc) != 0
}

scroll_content_begin :: proc(
	ctx: ^UI,
	style: Layout_Style,
	key: UI_Key = alicorn.UI_Unkeyed{},
	offset_x: f32 = 0,
	offset_y: f32 = 0,
	layout_offset_x: f32 = -1,
	layout_offset_y: f32 = -1,
	color: Color = alicorn.NO_BACKGROUND_COLOR,
	label: string = "scroll_content",
	loc := #caller_location,
) -> (scope: Scope, ok: bool) {
	if ctx == nil || ctx.runtime == nil { return }
	id := scroll_content_open(ctx, style, key, offset_x, offset_y, layout_offset_x, layout_offset_y, color, label, loc)
	return scope_make(ctx, id, .Scroll_Content)
}

scroll_content_end :: proc(ctx: ^UI, scope: Scope) {
	scope_close(ctx, scope, .Scroll_Content, "ui.scroll_content_end")
}

@(private)
scroll_content_open :: proc(
	ctx: ^UI,
	style: Layout_Style,
	key: UI_Key,
	offset_x, offset_y, layout_offset_x, layout_offset_y: f32,
	color: Color,
	label: string,
	loc := #caller_location,
) -> Node_ID {
	return alicorn.container_begin(
		ctx, .Virtual_List, label=label, key=key, style=style, color=color, loc=loc,
		scroll_offset_x=offset_x, scroll_offset_y=offset_y,
		layout_scroll_offset_x=layout_offset_x, layout_scroll_offset_y=layout_offset_y,
	)
}

@(private)
scroll_content_lexical_end :: proc(
	ctx: ^UI,
	_: Layout_Style,
	_: UI_Key,
	_, _, _, _: f32,
	_: Color,
	_: string,
	_: odin_runtime.Source_Code_Location,
	opened: bool,
) {
	if opened { alicorn.container_end(ctx) }
}

// ---- virtual collections ----------------------------------------------------

Virtual_List_Scope :: struct {
	using list: Virtual_List,
	scope: Scope,
}

@(private)
virtual_list_scope :: proc(ctx: ^UI, list: Virtual_List) -> (Virtual_List_Scope, bool) {
	if list.scroll.id == 0 { return {}, false }
	scope, ok := scope_make(ctx, list.content, .Virtual_List)
	if !ok { return {}, false }
	return Virtual_List_Scope{list=list, scope=scope}, true
}

// virtual_list_begin is the procedure-owned form of ui.virtual_list, taking the
// exact Layout_Style of the scrolling viewport.
virtual_list_begin :: proc(
	ctx: ^UI,
	item_count: int,
	row_height: f32,
	style: Layout_Style,
	key: UI_Key = alicorn.UI_Unkeyed{},
	content_width: f32 = 0,
	line_width: f32 = 24,
	color: Color = alicorn.NO_BACKGROUND_COLOR,
	label: string = "virtual-list",
	axes: Scroll_Axes = .Vertical,
	axis_behavior: Scroll_Axis_Behavior = .Auto_Lock,
	scrollbars: Scrollbar_Policy = .Auto,
	focusable: bool = false,
	restore: Scroll_Restore_Request = {},
	scrollbar_thumb_role: Style_Extension_Color_Role_ID = 0,
	loc := #caller_location,
	// The row the person is on, from ui.current_row. The list keeps it in view.
	current: Virtual_List_Current = {},
) -> (list: Virtual_List_Scope, ok: bool) {
	if ctx == nil || ctx.runtime == nil { return }
	return virtual_list_scope(ctx, alicorn.virtual_list_begin(
		ctx, item_count, row_height, key=key, style=style, content_width=content_width, line_width=line_width,
		color=color, label=label, loc=loc, axes=axes, axis_behavior=axis_behavior, scrollbars=scrollbars,
		focusable=focusable, restore=restore, scrollbar_thumb_role=scrollbar_thumb_role,
		current=current,
	))
}

// virtual_list_variable_begin is the variable-height form. The application owns
// the height index; see alicorn.virtual_list_begin_variable.
virtual_list_variable_begin :: proc(
	ctx: ^UI,
	index: ^Virtual_List_Height_Index,
	style: Layout_Style,
	key: UI_Key = alicorn.UI_Unkeyed{},
	content_width: f32 = 0,
	line_width: f32 = 24,
	color: Color = alicorn.NO_BACKGROUND_COLOR,
	label: string = "virtual-list",
	axes: Scroll_Axes = .Vertical,
	axis_behavior: Scroll_Axis_Behavior = .Auto_Lock,
	scrollbars: Scrollbar_Policy = .Auto,
	focusable: bool = false,
	restore: Scroll_Restore_Request = {},
	loc := #caller_location,
) -> (list: Virtual_List_Scope, ok: bool) {
	if ctx == nil || ctx.runtime == nil { return }
	return virtual_list_scope(ctx, alicorn.virtual_list_begin_variable(
		ctx, index, key=key, style=style, content_width=content_width, line_width=line_width, color=color,
		label=label, loc=loc, axes=axes, axis_behavior=axis_behavior, scrollbars=scrollbars,
		focusable=focusable, restore=restore,
	))
}

virtual_list_end :: proc(ctx: ^UI, list: Virtual_List_Scope) {
	if !scope_check(ctx, list.scope, .Virtual_List, "ui.virtual_list_end") { return }
	alicorn.virtual_list_end(ctx, list.list)
}

// ---- split panes ------------------------------------------------------------

// Split is one open two-pane split. position is the divider position the runtime
// holds for this description.
Split :: struct {
	using handle: alicorn.Split_Handle,
	scope: Scope,
}

// split_begin opens a split. Describe its panes with ui.split_first and
// ui.split_second, with ui.split_divider between them, then ui.split_end.
split_begin :: proc(
	ctx: ^UI,
	key: UI_Key,
	axis: Split_Axis,
	initial: f32,
	min_first: f32 = 0,
	min_second: f32 = 0,
	style: Layout_Style = alicorn.DEFAULT_SPLIT_STYLE,
	label: string = "split",
	restore: Split_Restore_Request = {},
	loc := #caller_location,
) -> (split: Split, ok: bool) {
	if ctx == nil || ctx.runtime == nil { return }
	handle := alicorn.split_begin(ctx, key, axis, initial, min_first=min_first, min_second=min_second,
		style=style, label=label, loc=loc, restore=restore)
	scope, opened := scope_make(ctx, handle.id, .Split)
	if !opened { return }
	return Split{handle=handle, scope=scope}, true
}

split_end :: proc(ctx: ^UI, split: Split) {
	if !scope_check(ctx, split.scope, .Split, "ui.split_end") { return }
	alicorn.split_end(ctx, split.handle)
}

@(private)
split_first_lexical_end :: proc(ctx: ^UI, split: Split, _style: Layout_Style, opened: bool) {
	if opened { alicorn.split_first_end(ctx, split.handle) }
}

@(deferred_in_out=split_first_lexical_end)
split_first :: proc(ctx: ^UI, split: Split, style: Layout_Style = alicorn.DEFAULT_SPLIT_PANE_STYLE) -> bool {
	if ctx == nil || ctx.runtime == nil || split.id == 0 { return false }
	return alicorn.split_first_begin(ctx, split.handle, style) != 0
}

@(private)
split_second_lexical_end :: proc(ctx: ^UI, split: Split, _style: Layout_Style, opened: bool) {
	if opened { alicorn.split_second_end(ctx, split.handle) }
}

@(deferred_in_out=split_second_lexical_end)
split_second :: proc(ctx: ^UI, split: Split, style: Layout_Style = alicorn.DEFAULT_SPLIT_PANE_STYLE) -> bool {
	if ctx == nil || ctx.runtime == nil || split.id == 0 { return false }
	return alicorn.split_second_begin(ctx, split.handle, style) != 0
}

// split_first_begin and split_second_begin open a pane for a procedure that
// owns it, or for a description that wraps content in a split only sometimes.
split_first_begin :: proc(ctx: ^UI, split: Split, style: Layout_Style = alicorn.DEFAULT_SPLIT_PANE_STYLE) -> (scope: Scope, ok: bool) {
	if ctx == nil || ctx.runtime == nil || split.id == 0 { return }
	return scope_make(ctx, alicorn.split_first_begin(ctx, split.handle, style), .Split_Pane)
}

split_first_end :: proc(ctx: ^UI, split: Split, scope: Scope) {
	if !scope_check(ctx, scope, .Split_Pane, "ui.split_first_end") { return }
	alicorn.split_first_end(ctx, split.handle)
}

split_second_begin :: proc(ctx: ^UI, split: Split, style: Layout_Style = alicorn.DEFAULT_SPLIT_PANE_STYLE) -> (scope: Scope, ok: bool) {
	if ctx == nil || ctx.runtime == nil || split.id == 0 { return }
	return scope_make(ctx, alicorn.split_second_begin(ctx, split.handle, style), .Split_Pane)
}

split_second_end :: proc(ctx: ^UI, split: Split, scope: Scope) {
	if !scope_check(ctx, scope, .Split_Pane, "ui.split_second_end") { return }
	alicorn.split_second_end(ctx, split.handle)
}

split_divider :: proc(
	ctx: ^UI,
	split: Split,
	thickness: f32 = 2,
	hit_size: f32 = 10,
	color: Color = alicorn.NO_BACKGROUND_COLOR,
	role: Surface_Role = Style_Color_Role.Border,
	loc := #caller_location,
) -> Node_ID {
	if ctx == nil || ctx.runtime == nil || split.id == 0 { return 0 }
	return alicorn.split_divider(ctx, split.handle, thickness=thickness, hit_size=hit_size, loc=loc, color=color, role=role)
}

// ---- transient surfaces -----------------------------------------------------

// modal_begin opens a modal overlay. Describe it from
// ui.run(render_overlays=...), after the ordinary root closes, and put the
// dialog's surface inside it.
modal_begin :: proc(
	ctx: ^UI,
	key: UI_Key,
	style: Layout_Style,
	backdrop_color: Color = {0.02, 0.025, 0.04, 0.68},
	loc := #caller_location,
) -> (scope: Scope, ok: bool) {
	if ctx == nil || ctx.runtime == nil { return }
	return scope_make(ctx, alicorn.modal_overlay_begin(ctx, key, style=style, backdrop_color=backdrop_color, loc=loc), .Modal)
}

modal_end :: proc(ctx: ^UI, scope: Scope) {
	if !scope_check(ctx, scope, .Modal, "ui.modal_end") { return }
	alicorn.modal_overlay_end(ctx)
}

// initial_focus gives the control just described keyboard focus when the modal
// around it opens. Without it, the modal's first focusable control gets focus.
// Closing the modal returns focus to where it was, with no call needed. Pass
// node for a control that is not the last one described.
//
//	_ = ui.text_field(ctx, "Find a file", &app.query)
//	_ = ui.initial_focus(ctx)
//
// Call it on every description: it acts only while the modal opens, and has no
// effect outside one.
initial_focus :: proc(ctx: ^UI, node: Node_ID = 0) -> bool {
	if ctx == nil || ctx.runtime == nil { return false }
	return alicorn.modal_initial_focus(ctx, node if node != 0 else last_node(ctx))
}

// context_menu_begin describes the context menu that is open, if key owns it.
// Add rows with context_menu_item and context_menu_separator;
// context_menu_end returns the chosen action, or zero.
context_menu_begin :: proc(
	ctx: ^UI,
	key: UI_Key,
	width: f32 = alicorn.CONTEXT_MENU_DEFAULT_WIDTH,
	item_height: f32 = alicorn.CONTEXT_MENU_DEFAULT_ITEM_HEIGHT,
	loc := #caller_location,
) -> (scope: Scope, ok: bool) {
	if ctx == nil || ctx.runtime == nil { return }
	if !alicorn.context_menu_begin(ctx, key, width=width, item_height=item_height, loc=loc) { return }
	return scope_make(ctx, alicorn.current_node_parent(ctx), .Context_Menu)
}

context_menu_item :: proc(ctx: ^UI, action: Action_ID, label: string, enabled := true, loc := #caller_location) {
	alicorn.context_menu_item(ctx, action, label, enabled=enabled, loc=loc)
}

context_menu_separator :: proc(ctx: ^UI, loc := #caller_location) {
	alicorn.context_menu_separator(ctx, loc=loc)
}

context_menu_end :: proc(ctx: ^UI, scope: Scope) -> Action_ID {
	if !scope_check(ctx, scope, .Context_Menu, "ui.context_menu_end") { return 0 }
	return alicorn.context_menu_end(ctx)
}

// tooltip attaches delayed help text to the node described last.
tooltip :: proc(ctx: ^UI, value: string, delay_ms := alicorn.TOOLTIP_DEFAULT_DELAY_MS) -> bool {
	return alicorn.tooltip(ctx, value, delay_ms=delay_ms)
}

// ---- controls with their own anatomy ----------------------------------------

Button_Scope :: struct {
	scope: Scope,
	// activated is the one-shot activation, as ui.button returns it.
	activated: bool,
}

// button_begin keeps Button's focus and activation while the application
// describes the button's contents. With presentation=.Surface the button paints
// its look under those contents, with .Custom nothing. In both, label is only the
// accessible name.
button_begin :: proc(
	ctx: ^UI,
	label: string,
	key: UI_Key = alicorn.UI_Unkeyed{},
	style: Layout_Style = alicorn.DEFAULT_STYLE,
	state: Button_State = {},
	text_style: Text_Style = alicorn.DEFAULT_BUTTON_TEXT_STYLE,
	content_style: Button_Content_Style = alicorn.DEFAULT_BUTTON_CONTENT_STYLE,
	variant: Button_Variant = .Default,
	focusable := true,
	presentation: Button_Presentation = .Default,
	pointer_hit_shape: Pointer_Hit_Shape = .Bounds,
	loc := #caller_location,
	look: Button_Look = {},
) -> (button: Button_Scope, ok: bool) {
	if ctx == nil || ctx.runtime == nil { return }
	id, activated := alicorn.button_begin(ctx, label, key=key, style=style, state=state, loc=loc,
		text_style=text_style, content_style=content_style, variant=variant, focusable=focusable,
		presentation=presentation, pointer_hit_shape=pointer_hit_shape, look=look)
	scope, opened := scope_make(ctx, id, .Button)
	if !opened { return }
	return Button_Scope{scope=scope, activated=activated}, true
}

button_end :: proc(ctx: ^UI, button: Button_Scope) {
	if !scope_check(ctx, button.scope, .Button, "ui.button_end") { return }
	alicorn.button_end(ctx)
}

// select is a controlled single choice. The application stores selected_key.
select :: proc(
	ctx: ^UI,
	label: string,
	options: []Select_Option,
	selected_key: u64,
	key: UI_Key,
	style: Layout_Style = alicorn.DEFAULT_SELECT_STYLE,
	loc := #caller_location,
) -> Select_Result {
	return alicorn.select_control(ctx, key, label, options, selected_key, style=style, loc=loc)
}

// tab_bar is the composite tab control; apply the returned action to the
// application's own items. See alicorn.tab_bar.
tab_bar :: proc(
	ctx: ^UI,
	key: UI_Key,
	items: []Tab_Bar_Item,
	options: Tab_Bar_Options = alicorn.DEFAULT_TAB_BAR_OPTIONS,
	style: Layout_Style = alicorn.DEFAULT_TAB_BAR_STYLE,
	loc := #caller_location,
) -> Tab_Bar_Result {
	return alicorn.tab_bar(ctx, key, items, options=options, style=style, loc=loc)
}

image :: proc(
	ctx: ^UI,
	handle: Image_Handle,
	alt_text := "",
	key: UI_Key = alicorn.UI_Unkeyed{},
	style: Layout_Style = alicorn.DEFAULT_STYLE,
	loc := #caller_location,
) -> Node_ID {
	return alicorn.image(ctx, handle, alt_text=alt_text, key=key, style=style, loc=loc)
}

// ---- Grid and adaptive regions ----------------------------------------------

grid_begin :: proc(
	ctx: ^UI,
	key: UI_Key,
	columns, rows: []Grid_Track,
	style: Layout_Style = alicorn.DEFAULT_STYLE,
	gap_x: f32 = 0,
	gap_y: f32 = 0,
	label: string = "grid",
	loc := #caller_location,
) -> (scope: Scope, ok: bool) {
	if ctx == nil || ctx.runtime == nil { return }
	return scope_make(ctx, alicorn.grid_begin(ctx, key, columns, rows, style=style, gap_x=gap_x, gap_y=gap_y, label=label, loc=loc), .Grid)
}

// grid_cell places an already described direct child of the current Grid.
grid_cell :: proc(
	ctx: ^UI,
	child: Node_ID,
	row, column: int,
	row_span: int = 1,
	column_span: int = 1,
	align_x: Grid_Item_Alignment = .Stretch,
	align_y: Grid_Item_Alignment = .Stretch,
) -> bool {
	return alicorn.grid_cell(ctx, child, row, column, row_span=row_span, column_span=column_span, align_x=align_x, align_y=align_y)
}

grid_end :: proc(ctx: ^UI, scope: Scope) {
	if !scope_check(ctx, scope, .Grid, "ui.grid_end") { return }
	alicorn.grid_end(ctx)
}

// adaptive_begin opens a region that shows the widest alternative that fits.
// Describe each alternative between adaptive_alternative_begin and _end.
adaptive_begin :: proc(
	ctx: ^UI,
	key: UI_Key,
	style: Layout_Style = alicorn.DEFAULT_STYLE,
	label: string = "adaptive",
	loc := #caller_location,
) -> (scope: Scope, ok: bool) {
	if ctx == nil || ctx.runtime == nil { return }
	return scope_make(ctx, alicorn.adaptive_begin(ctx, key, style=style, label=label, loc=loc), .Adaptive)
}

adaptive_end :: proc(ctx: ^UI, scope: Scope) {
	if !scope_check(ctx, scope, .Adaptive, "ui.adaptive_end") { return }
	alicorn.adaptive_end(ctx)
}

adaptive_alternative_begin :: proc(
	ctx: ^UI,
	key: UI_Key,
	name: string,
	minimum_width: f32 = 0,
	style: Layout_Style = alicorn.DEFAULT_STYLE,
	loc := #caller_location,
) -> (scope: Scope, ok: bool) {
	if ctx == nil || ctx.runtime == nil { return }
	return scope_make(ctx, alicorn.adaptive_alternative_begin(ctx, key, name, minimum_width=minimum_width, style=style, loc=loc), .Adaptive_Alternative)
}

adaptive_alternative_end :: proc(ctx: ^UI, scope: Scope) {
	if !scope_check(ctx, scope, .Adaptive_Alternative, "ui.adaptive_alternative_end") { return }
	alicorn.adaptive_alternative_end(ctx)
}

// ---- style scopes -----------------------------------------------------------

Style_Scope :: struct {
	inner: alicorn.Style_Environment_Scope,
}

// style_begin pushes a theme, density or recipe environment over what is
// described next; close it with style_end.
style_begin :: proc(ctx: ^UI, environment: Style_Environment, loc := #caller_location) -> Style_Scope {
	return {inner=alicorn.style_environment_push(ctx, environment, loc=loc)}
}

style_end :: proc(ctx: ^UI, scope: Style_Scope) {
	alicorn.style_environment_pop(ctx, scope.inner)
}

// ---- decoration and semantics of the node described last --------------------

text_paint_spans :: proc(ctx: ^UI, node: Node_ID, spans: []Text_Paint_Span) -> bool {
	return alicorn.text_paint_spans(ctx, node, spans)
}

text_style_spans :: proc(ctx: ^UI, node: Node_ID, spans: []Text_Style_Span) -> bool {
	return alicorn.text_style_spans(ctx, node, spans)
}

visual_row_background :: proc(ctx: ^UI, row, value: Node_ID, position: alicorn.Text_Position, color: Color) -> bool {
	return alicorn.visual_row_background(ctx, row, value, position, color)
}

drag_source :: proc(
	ctx: ^UI,
	drag_type: Drag_Type,
	identity: Semantic_ID,
	preview_mode: Drag_Preview_Mode = .Auto,
	tracking: Drag_Tracking_Options = alicorn.DEFAULT_DRAG_TRACKING_OPTIONS,
) -> bool {
	return alicorn.drag_source(ctx, drag_type, identity, preview_mode=preview_mode, tracking=tracking)
}

drop_target :: proc(ctx: ^UI, drag_type: Drag_Type, identity: Semantic_ID, mode: Drop_Target_Mode) -> bool {
	return alicorn.drop_target(ctx, drag_type, identity, mode)
}

// ---- the control just described ----------------------------------------------

// last_node is the most recently described direct child of the open container.
// Use it where a helper such as icon_button returns activation, and you also
// need the node: to measure it, anchor to it or register it as a chrome region.
last_node :: proc(ctx: ^UI) -> Node_ID {
	return alicorn.current_node_last_child(ctx)
}

// ---- application-authored semantics ------------------------------------------

Semantic_Role :: alicorn.Semantic_Role
Semantic_States :: alicorn.Semantic_States
Semantic_Actions :: alicorn.Semantic_Actions

// semantic_describe gives the node just described an application-authored role,
// name and state. Pass id to keep a logical item's identity stable while its
// visual node is recycled.
semantic_describe :: proc(
	ctx: ^UI,
	role: Semantic_Role,
	label: string,
	description := "",
	value := "",
	states := Semantic_States{},
	actions := Semantic_Actions{},
	id := Semantic_ID{},
	loc := #caller_location,
) -> bool {
	if id != (Semantic_ID{}) {
		return alicorn.semantic_describe_as(ctx, id, role, label, description, value, states, actions)
	}
	return alicorn.semantic_description(ctx, role, label, description, value, states, actions, loc=loc)
}

// semantic_bind gives the node just described a durable semantic identity.
semantic_bind :: proc(ctx: ^UI, id: Semantic_ID) -> bool {
	return alicorn.semantic_bind(ctx, id)
}

// ---- custom drawing and frame-scoped memory ----------------------------------

// gpu_surface declares a retained surface the application fills with geometry
// after the frame; see the runtime's gpu_surface_update_geometry.
gpu_surface :: proc(
	ctx: ^UI,
	key: string,
	style: Layout_Style,
	dpi_scale: f32 = 1,
	interaction := alicorn.GPU_Surface_Interaction.Inert,
	loc := #caller_location,
) -> Node_ID {
	return alicorn.gpu_geometry_surface(ctx, key, style, dpi_scale, interaction, loc)
}

// scratch_allocator is memory that lives until the next description. Use it for
// strings and lists a description builds and the runtime copies.
scratch_allocator :: proc(ctx: ^UI) -> mem.Allocator {
	if ctx == nil { return {} }
	return alicorn.runtime_scratch_allocator(ctx.runtime)
}
