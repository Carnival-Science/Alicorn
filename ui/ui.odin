package ui

import "core:fmt"
import "core:mem"
import "core:math"
import "core:time"
import alicorn "alicorn:runtime"
import odin_runtime "base:runtime"

// UI is the ordinary authoring context. It is the same context used by the
// lower-level runtime API; these helpers do not create another UI tree.
UI :: alicorn.UI
Runtime :: alicorn.Runtime
Application_Key :: alicorn.Application_Key
Node_ID :: alicorn.Node_ID
Rect :: alicorn.Rect
Color :: alicorn.Color
Paint_Stroke :: alicorn.Paint_Stroke
Surface_Corner_Radii :: alicorn.Surface_Corner_Radii
Surface_Shape :: alicorn.Surface_Shape
Stroke_Placement :: alicorn.Paint_Stroke_Placement
Align :: alicorn.Align
Main_Axis_Distribution :: alicorn.Main_Axis_Distribution
// Overflow is independent of container sizing. See docs/decisions/overflow-properties.md.
Overflow :: enum u8 { Default, Visible, Clip, Scroll_X, Scroll_Y, Scroll_Both }
UI_Key :: alicorn.UI_Key
UI_Key_Pair :: alicorn.UI_Key_Pair
Layout_Direction :: alicorn.Layout_Direction
Layout_Style :: alicorn.Layout_Style
Text_Style :: alicorn.Text_Style
Text_Slant :: alicorn.Text_Slant
Font_Role :: alicorn.Font_Role
Font_File_ID :: alicorn.Font_File_ID
Font_Face_ID :: alicorn.Font_Face_ID
Font_Family_ID :: alicorn.Font_Family_ID
Font_Family :: alicorn.Font_Family
Style_Theme :: alicorn.Style_Theme
Style_Theme_ID :: alicorn.Style_Theme_ID
Button_State :: alicorn.Button_State
Button_Content_Style :: alicorn.Button_Content_Style
Button_Variant :: alicorn.Button_Variant
Button_Recipe :: alicorn.Button_Recipe
Button_Look :: alicorn.Button_Look
Button_Look_Override :: alicorn.Button_Look_Override
button_look :: alicorn.button_look
button_override :: alicorn.button_override
default_button_recipe :: alicorn.default_button_recipe
Style_Color_Role :: alicorn.Style_Color_Role
Style_Extension_Color_Role_ID :: alicorn.Style_Extension_Color_Role_ID
Icon_ID :: alicorn.Icon_ID
Text_Buffer :: alicorn.Text_Field_Buffer
Text_Field_Response :: alicorn.Text_Field_Response
Text_Field_Focus_Visual :: alicorn.Text_Field_Focus_Visual
Virtual_List :: alicorn.Virtual_List_Handle
Virtual_List_Current :: alicorn.Virtual_List_Current
current_row :: alicorn.current_row
Motion_Time :: alicorn.Motion_Time
Motion_Config :: alicorn.Motion_Config
Motion_Mode :: alicorn.Motion_Mode
Motion_Intent :: alicorn.Motion_Intent
Motion_Target :: alicorn.Motion_Target
Motion_Clip_Policy :: alicorn.Motion_Clip_Policy
Motion_Interaction_Policy :: alicorn.Motion_Interaction_Policy
Motion_Theme_Policy :: alicorn.Motion_Theme_Policy
Motion_Reduced_Motion_Policy :: alicorn.Motion_Reduced_Motion_Policy
Motion_Owner_Handle :: alicorn.Motion_Owner_Handle
Motion_Runtime_Status :: alicorn.Motion_Runtime_Status
Motion_Presentation :: alicorn.Motion_Presentation
Motion_Tick_Result :: alicorn.Motion_Tick_Result
Motion_Vector2 :: alicorn.Motion_Vector2
Style_Transition :: alicorn.Style_Transition
Style_Transition_Easing :: alicorn.Style_Transition_Easing
Style_Transition_Response :: alicorn.Style_Transition_Response
Style_Transition_Property :: alicorn.Style_Transition_Property
Button_State_Visual :: alicorn.Button_State_Visual
Button_State_Visuals :: alicorn.Button_State_Visuals
Button_Property_Transitions :: alicorn.Button_Property_Transitions
Button_State_Transitions :: alicorn.Button_State_Transitions
Positioned_Horizontal :: alicorn.Positioned_Horizontal
Positioned_Vertical :: alicorn.Positioned_Vertical
Positioned_Width_Mode :: alicorn.Positioned_Width_Mode
Positioned_Placement :: alicorn.Positioned_Placement

@(private)
DEFAULT_CHECKBOX_STYLE :: Layout_Style{
	direction=.Row,
	width=-1,
	height=-1,
	min_width=0,
	max_width=-1,
	min_height=0,
	max_height=-1,
	align=.Stretch,
	options=alicorn.Layout_Options(0),
}

key_string :: proc(value: string) -> UI_Key { return alicorn.key_string(value) }
key_u64 :: proc(value: u64) -> UI_Key { return alicorn.key_u64(value) }
key_pair :: proc(first, second: u64) -> UI_Key { return alicorn.key_pair(first, second) }

// Font files and faces are Runtime-owned. Registering a family is immutable;
// a theme opts into it by assigning the resulting ID to a semantic role.
font_file_load_bytes :: proc(window: Application_Context, data: []u8) -> Font_File_ID {
	return alicorn.font_file_load_bytes((^Runtime)(window), data)
}

font_face_load :: proc(window: Application_Context, file: Font_File_ID, face_index: int) -> Font_Face_ID {
	return alicorn.font_face_load((^Runtime)(window), file, face_index)
}

font_family_register :: proc(window: Application_Context, family: Font_Family) -> Font_Family_ID {
	return alicorn.font_family_register((^Runtime)(window), family)
}

style_theme_register :: proc(window: Application_Context, theme: Style_Theme) -> Style_Theme_ID {
	return alicorn.style_theme_register((^Runtime)(window), theme)
}

style_theme_replace :: proc(window: Application_Context, id: Style_Theme_ID, theme: Style_Theme) -> alicorn.Style_Theme_Replace_Result {
	return alicorn.style_theme_replace((^Runtime)(window), id, theme)
}

// focus moves keyboard focus from a callback or from after_frame.
focus :: proc(window: Application_Context, node: Node_ID) -> bool {
	return alicorn.focus((^Runtime)(window), node)
}

@(private)
key_scope_end :: proc(ui: ^UI, _key: UI_Key, _loc: odin_runtime.Source_Code_Location, opened: bool) {
	if opened { alicorn.key_scope_end(ui) }
}

// key_scope identifies one reusable component instance without adding a layout
// node. Use directly as an if condition; its identity scope closes on block
// exit, including return, break and continue. The key must follow the data,
// rather than its current position in a collection.
@(deferred_in_out=key_scope_end)
key_scope :: proc(ui: ^UI, key: UI_Key, loc := #caller_location) -> bool {
	return alicorn.key_scope_begin(ui, key, loc=loc)
}

// motion_owner_begin opts one live retained node into presentation motion.
// The returned generation rejects stale handles after node retirement and
// identity reuse. Motion values do not change target layout or hit geometry.
motion_owner_begin :: proc(ctx: ^UI, owner: Node_ID) -> (Motion_Owner_Handle, Motion_Runtime_Status) {
	if ctx == nil || ctx.runtime == nil { return {}, .Invalid_Runtime }
	return alicorn.motion_owner_begin(ctx.runtime, owner)
}

// motion declares a retained node's presentation target and response intent.
// Call during the node's description. Alicorn applies it after reconciliation,
// when current theme, accessibility state, and the complete subtree are known.
// Ordinary applications don't keep a handle, query presentation, or obtain a
// clock; native hosts inject monotonic time before each description. Reveal is
// paint-only and accepts decorative subtrees only. Layout, input, and
// accessibility state are authoritative immediately.
motion :: proc(
	ctx: ^UI,
	owner: Node_ID,
	target: Motion_Target,
	intent: Motion_Intent = .Settle,
	reveal_offset: Motion_Vector2 = {},
	loc := #caller_location,
) -> Motion_Runtime_Status {
	if ctx == nil || ctx.runtime == nil { return .Invalid_Runtime }
	return alicorn.motion_intent_queue(ctx.runtime, owner, target, intent, reveal_offset, loc=loc)
}

// motion_continuity opts a container's direct keyed children into layout
// continuity: when a new description moves a child without resizing it, paint
// slides from the previous position to the new one. Layout, input and
// accessibility use the new position immediately. Declare it each time the
// container is described. Resizes, new children, retained-only layout, viewport
// changes, active splitter, slider or scrollbar drags and reduced motion snap.
motion_continuity :: proc(
	ctx: ^UI, container: Node_ID, resized := alicorn.Motion_Continuity_Resized.Snap, loc := #caller_location,
) -> Motion_Runtime_Status {
	if ctx == nil || ctx.runtime == nil { return .Invalid_Runtime }
	return alicorn.motion_continuity_declare(ctx.runtime, container, resized, loc=loc)
}

// motion_presence lets a node enter and leave visibly. When a description adds
// it under a parent that was already there, it fades in from `offset`; when one
// leaves it out, it fades out towards `offset`. The node itself is gone at once:
// layout, input, focus and accessibility never see an exit, and the application
// keeps nothing for it. Described again before the exit ends, it turns back from
// where it is. Declare it each time the node is described. Reduced motion, a
// new viewport size and scrolling a virtual list do without. delay keeps an
// entering node unseen for that long, so that siblings can clear its place.
motion_presence :: proc(ctx: ^UI, node: Node_ID, offset: [2]f32 = {}, loc := #caller_location, delay: time.Duration = 0) -> Motion_Runtime_Status {
	if ctx == nil || ctx.runtime == nil { return .Invalid_Runtime }
	return alicorn.motion_presence_declare(ctx.runtime, node, offset, loc=loc, delay_ns=u64(max(0, i64(delay))))
}

// motion_cut makes this description a cut for the children of a container, or
// for the whole window: another document, tab or list in the same place, not a
// change of the one shown. None of them enters, leaves or slides because of it.
motion_cut :: proc(ctx: ^UI, container: Node_ID = 0, loc := #caller_location) -> Motion_Runtime_Status {
	if ctx == nil || ctx.runtime == nil { return .Invalid_Runtime }
	return alicorn.motion_cut_declare(ctx.runtime, container, loc=loc)
}

Motion_Source :: alicorn.Motion_Source

// motion_follow places a node by a value that goes on by itself, such as where a
// sound is that plays. Say where it was, how long ago and how fast it goes, and
// Alicorn shows it in each frame with no further description. The node moves to the
// right by its own width, less inset on each side, as the source goes from `from` to
// `to`. Declare it each time the node is described. See Motion_Source.
motion_follow :: proc(ctx: ^UI, node: Node_ID, source: Motion_Source, from, to: f64, inset: f32 = 0, loc := #caller_location) -> Motion_Runtime_Status {
	if ctx == nil || ctx.runtime == nil { return .Invalid_Runtime }
	return alicorn.motion_follow_declare(ctx.runtime, node, source, from, to, inset, loc=loc)
}

// motion_travel shows that what a canvas shows was somewhere else a moment ago: it
// starts at the place and size it had there, and goes to its own.
// identity is the application's number for what is shown. Declare it for both, each
// time they are described. Input, focus and accessibility are at the new place from
// the start. Nothing travels with reduced motion, while the other one stays, or when
// it could not be seen.
motion_travel :: proc(ctx: ^UI, canvas: Node_ID, identity: u64, loc := #caller_location) -> Motion_Runtime_Status {
	if ctx == nil || ctx.runtime == nil { return .Invalid_Runtime }
	return alicorn.motion_travel_declare(ctx.runtime, canvas, identity, loc=loc)
}

// motion_owner_release cancels an owner's motion and releases its sparse
// sidecar record. The retained node remains; its motion presentation resets to
// the neutral transform and opacity on the next composition.
motion_owner_release :: proc(ctx: ^UI, handle: Motion_Owner_Handle, loc := #caller_location) -> Motion_Runtime_Status {
	if ctx == nil || ctx.runtime == nil { return .Invalid_Runtime }
	return alicorn.motion_owner_release(ctx.runtime, handle, loc=loc)
}

// motion_opacity retargets the owner's compositor opacity using the analytic
// response policy. Opacity is clamped to [0,1] when presented.
motion_opacity :: proc(
	ctx: ^UI,
	handle: Motion_Owner_Handle,
	target: f64,
	config: Motion_Config,
	mode: Motion_Mode,
	at: Motion_Time,
) -> Motion_Runtime_Status {
	if ctx == nil || ctx.runtime == nil { return .Invalid_Runtime }
	return alicorn.motion_target_opacity(ctx.runtime, handle, target, config, mode, at)
}

// motion_translation retargets a node in parent-local logical coordinates.
// Painted descendants inherit the translation; target layout, hit testing and
// accessibility bounds remain stationary in this initial policy.
motion_translation :: proc(
	ctx: ^UI,
	handle: Motion_Owner_Handle,
	target: Motion_Vector2,
	config: Motion_Config,
	mode: Motion_Mode,
	at: Motion_Time,
) -> Motion_Runtime_Status {
	if ctx == nil || ctx.runtime == nil { return .Invalid_Runtime }
	return alicorn.motion_target_translation(ctx.runtime, handle, target, config, mode, at)
}

// motion_surface_color retargets a solid semantic-surface fill.
// The target must preserve the current straight-alpha value. Motion remains a
// paint property and does not change layout, hit testing, or semantic bounds.
motion_surface_color :: proc(
	ctx: ^UI,
	handle: Motion_Owner_Handle,
	target: Color,
	config: Motion_Config,
	mode: Motion_Mode,
	at: Motion_Time,
) -> Motion_Runtime_Status {
	if ctx == nil || ctx.runtime == nil { return .Invalid_Runtime }
	return alicorn.motion_target_surface_color(ctx.runtime, handle, target, config, mode, at)
}

// motion_tick samples opted-in properties at an injected monotonic timestamp.
// It requests retained presentation work only when a painted value changes;
// the caller can use active/deadline counts to bound a future scheduler.
motion_tick :: proc(ctx: ^UI, at: Motion_Time) -> Motion_Tick_Result {
	if ctx == nil || ctx.runtime == nil { return Motion_Tick_Result{status=.Invalid_Runtime} }
	return alicorn.motion_tick(ctx.runtime, at)
}

motion_presentation :: proc(ctx: ^UI, handle: Motion_Owner_Handle) -> Motion_Presentation {
	if ctx == nil || ctx.runtime == nil { return Motion_Presentation{status=.Invalid_Runtime} }
	return alicorn.motion_presentation(ctx.runtime, handle)
}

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
	writing_direction: alicorn.Writing_Direction = .Inherit,
) -> Layout_Style {
	return alicorn.layout_style(direction, width, height, min_width, max_width, min_height, max_height,
		grow, padding, gap, align, clip, compress_weight, justify, writing_direction)
}

// Border combines the retained stroke paint with its geometry-only placement.
// Placement lives in Alicorn's semantic-surface sidecar, keeping it out of
// the bounded Paint_Command payload.
Border :: struct {
	color: Color,
	width: f32,
	placement: Stroke_Placement,
}

DEFAULT_COLOR :: alicorn.DEFAULT_COLOR

@(private)
PANEL_THEME_FILL :: alicorn.NO_BACKGROUND_COLOR

// style_color resolves one core theme role through the current application UI
// context, keeping ordinary themed UI authoring on the high-level package.
style_color :: proc(ctx: ^UI, role: Style_Color_Role) -> Color {
	return alicorn.style_color(ctx, role)
}

// surface_end closes a surface owner opened by a composable component part.
// High-level callers can finish that authored subtree without importing the
// runtime package just for the matching stack operation.
surface_end :: proc{surface_end_current, surface_end_scope}

@(private)
surface_end_current :: proc(ctx: ^UI) {
	alicorn.surface_end(ctx)
}

red :: Color{1, 0, 0, 1}
green :: Color{0, 1, 0, 1}
blue :: Color{0, 0, 1, 1}
yellow :: Color{1, 1, 0, 1}
black :: Color{0, 0, 0, 1}
white :: Color{1, 1, 1, 1}

// Colors are sRGB-encoded: ui.rgb(0xC3935B), ui.rgba8(195, 147, 91) and the
// same color in a theme file all show #C3935B. alicorn.Color has the details.
rgb :: alicorn.color_rgb
rgba8 :: alicorn.color_rgba8

color_mix :: alicorn.color_mix
color_over :: alicorn.color_over
color_contrast_ratio :: alicorn.color_contrast_ratio

border :: proc(width: f32, color: Color, placement: Stroke_Placement = .Inside) -> Border {
	return Border{color=color, width=width, placement=placement}
}

@(private)
paint_stroke :: proc(value: Border) -> Paint_Stroke {
	return Paint_Stroke{color=value.color, width=value.width}
}

@(private)
lexical_flow_end :: proc(
	ui: ^UI,
	_key: UI_Key,
	_width, _height, _grow, _padding, _gap: f32,
	_align: Align,
	_justify: Main_Axis_Distribution,
	_clip: bool,
	_loc: odin_runtime.Source_Code_Location,
	_label: string,
	_overflow: Overflow,
	_sizing: Sizing,
	opened: bool,
) {
	if opened { alicorn.container_end(ui) }
}

// Both directions and both scope forms resolve overflow at the same site.
@(private)
flow_open :: proc(
	ui: ^UI,
	direction: Layout_Direction,
	key: UI_Key,
	width, height, grow, padding, gap: f32,
	align: Align,
	justify: Main_Axis_Distribution,
	clip: bool,
	overflow: Overflow,
	loc: odin_runtime.Source_Code_Location,
	label: string,
	sizing: Sizing,
) -> Node_ID {
	if ui == nil || ui.runtime == nil { return 0 }
	style := alicorn.layout_style(direction, width=width, height=height, grow=grow, padding=padding, gap=gap, align=align, justify=justify, clip=clip)
	resolved_style := style
	typed_sizing := sizing.width.kind != .Unspecified || sizing.height.kind != .Unspecified ||
		sizing.min_width.kind != .Unspecified || sizing.max_width.kind != .Unspecified ||
		sizing.min_height.kind != .Unspecified || sizing.max_height.kind != .Unspecified || sizing.grow.defined
	if typed_sizing {
		defaults := alicorn.layout_style(direction, width=-1, height=alicorn.LAYOUT_SIZE_FIT_CONTENT)
		valid: bool
		resolved_style, valid = resolve_sizing_for_ui(ui, style, sizing, defaults, loc)
		if !valid { return 0 }
	}
	resolved_clip := clip
	switch overflow {
	case .Default:
		resolved_clip = clip
	case .Visible:
		if clip {
			flow_overflow_error(ui, loc, "clip=true cannot be combined with overflow=.Visible")
			return 0
		}
		resolved_clip = false
	case .Clip:
		resolved_clip = true
	case .Scroll_X, .Scroll_Y, .Scroll_Both:
		axes := alicorn.Scroll_Axes.Both
		if overflow == .Scroll_X { axes = .Horizontal }
		if overflow == .Scroll_Y { axes = .Vertical }
		resolved_style.clip = true
		region := alicorn.scroll_region_begin(
			ui,
			key=key,
			style=resolved_style,
			label=label,
			loc=loc,
			axes=axes,
			content_width_auto=axes != .Vertical,
			content_height_auto=axes != .Horizontal,
			focusable=true,
			source=alicorn.caller_site("container", loc),
		)
		if region.id != 0 {
			_ = alicorn.semantic_description(ui, .Scroll_View, label,
				actions=alicorn.semantic_actions_add({}, .Focus))
			if sizing.width.kind == .Percentage {
				alicorn.layout_percent_width_register(ui, region.id, sizing.width.value)
			}
		}
		return region.id
	case:
		flow_overflow_error(ui, loc, "unknown overflow value")
		return 0
	}
	resolved_style.clip = resolved_clip
	id := alicorn.container_begin(ui, .Container, label=label, key=key, style=resolved_style, loc=loc)
	if id != 0 && sizing.width.kind == .Percentage {
		alicorn.layout_percent_width_register(ui, id, sizing.width.value)
	}
	return id
}

@(private)
flow_overflow_error :: proc(ui: ^UI, loc: odin_runtime.Source_Code_Location, message: string) {
	alicorn.append_diagnostic(ui.runtime,
		fmt.aprintf("Invalid container overflow at %s:%d:%d: %s", loc.file_path, loc.line, loc.column, message,
			allocator=alicorn.runtime_scratch_allocator(ui.runtime)))
}

// row and column fill their allocated width and measure their height from
// their children. Parent main-axis allocation follows Alicorn's usual rules;
// pass grow=1 when this scope should take a share of its parent's leftover.
//
// These are lexical scopes: call them directly as an if condition and describe
// the children in that block. A procedure that wraps one closes it before the
// caller can describe children. Use row_begin/row_end (scope.odin) when a
// procedure should own the container.
@(deferred_in_out=lexical_flow_end)
row :: proc(
	ui: ^UI,
	key: UI_Key = alicorn.UI_Unkeyed{},
	width: f32 = -1,
	height: f32 = alicorn.LAYOUT_SIZE_FIT_CONTENT,
	grow: f32 = 0,
	padding: f32 = 0,
	gap: f32 = 0,
	align: Align = .Stretch,
	justify: Main_Axis_Distribution = .Start,
	clip: bool = false,
	loc := #caller_location,
	label: string = "row",
	overflow: Overflow = .Default,
	sizing: Sizing = {},
) -> bool {
	return flow_open(ui, .Row, key, width, height, grow, padding, gap, align, justify, clip, overflow, loc, label, sizing) != 0
}

@(deferred_in_out=lexical_flow_end)
column :: proc(
	ui: ^UI,
	key: UI_Key = alicorn.UI_Unkeyed{},
	width: f32 = -1,
	height: f32 = alicorn.LAYOUT_SIZE_FIT_CONTENT,
	grow: f32 = 0,
	padding: f32 = 0,
	gap: f32 = 0,
	align: Align = .Stretch,
	justify: Main_Axis_Distribution = .Start,
	clip: bool = false,
	loc := #caller_location,
	label: string = "column",
	overflow: Overflow = .Default,
	sizing: Sizing = {},
) -> bool {
	return flow_open(ui, .Column, key, width, height, grow, padding, gap, align, justify, clip, overflow, loc, label, sizing) != 0
}

@(private)
layout_lexical_end :: proc(
	ui: ^UI,
	_style: alicorn.Layout_Style,
	_key: UI_Key,
	_label: string,
	_loc: odin_runtime.Source_Code_Location,
	_color: Color,
	opened: bool,
) {
	if opened { alicorn.container_end(ui) }
}

// layout scopes an exact runtime style on one plain container. Unlike
// row/column, it supplies no convenience sizing defaults. It paints nothing
// unless color is given, and then exactly that flat color, so a conditional
// highlight can pass alicorn.NO_BACKGROUND_COLOR when it is off. ui.surface is
// the themed form: there an empty fill means the role's own color.
@(deferred_in_out=layout_lexical_end)
layout :: proc(
	ui: ^UI,
	style: alicorn.Layout_Style,
	key: UI_Key = alicorn.UI_Unkeyed{},
	label: string = "layout",
	loc := #caller_location,
	color: Color = alicorn.NO_BACKGROUND_COLOR,
) -> bool {
	return alicorn.container_begin(ui, .Container, label=label, key=key, style=style, color=color, loc=loc) != 0
}

@(private)
layout_sized_end :: proc(
	ui: ^UI,
	_base: alicorn.Layout_Style,
	_declaration: Sizing,
	_key: UI_Key,
	_label: string,
	_loc: odin_runtime.Source_Code_Location,
	opened: bool,
) {
	if opened { alicorn.container_end(ui) }
}

// resolve_sizing_for_ui lowers typed values and resolves the one supported
// parent-relative declaration before a node is emitted. It keeps layout_sized
// and paint-bearing surfaces on the same validation and diagnostic path.
@(private)
resolve_sizing_for_ui :: proc(
	ui: ^UI,
	base: alicorn.Layout_Style,
	declaration: Sizing,
	defaults: alicorn.Layout_Style,
	loc: odin_runtime.Source_Code_Location,
) -> (alicorn.Layout_Style, bool) {
	lowered_declaration := declaration
	percent_width := declaration.width.kind == .Percentage
	if percent_width {
		if base.width != alicorn.DEFAULT_STYLE.width {
			alicorn.layout_sizing_report_invalid(ui.runtime,
				"percentage width cannot be combined with a width already set in the base Layout_Style", loc)
			return base, false
		}
		lowered_declaration.width = {}
	}
	style, valid := resolve_sizing_with_defaults(base, defaults, lowered_declaration)
	if !valid {
		alicorn.layout_sizing_report_invalid(ui.runtime,
			"unsupported, conflicting, nonfinite, or out-of-range typed sizing input", loc)
		return base, false
	}
	if percent_width {
		style.width, valid = alicorn.layout_percent_width_resolve(ui, declaration.width.value, loc)
		if !valid { return base, false }
	}
	return style, true
}

// layout_sized is the low-level percentage-width scope. Fixed, fit-height,
// and grow inputs lower to ordinary Layout_Style values. A percentage width is
// resolved against the current parent's definite inner width before emission;
// its relationship is retained in an optional sparse Runtime sidecar so cached
// regions and retained-only resizes can update it. Invalid declarations produce
// source-located diagnostics and do not open a scope.
@(deferred_in_out=layout_sized_end)
layout_sized :: proc(
	ui: ^UI,
	base: alicorn.Layout_Style,
	declaration: Sizing,
	key: UI_Key = alicorn.UI_Unkeyed{},
	label: string = "layout",
	loc := #caller_location,
) -> bool {
	defaults := alicorn.layout_style(base.direction)
	style, valid := resolve_sizing_for_ui(ui, base, declaration, defaults, loc)
	if !valid { return false }
	id := alicorn.container_begin(ui, .Container, label=label, key=key, style=style, loc=loc)
	if id != 0 && declaration.width.kind == .Percentage {
		alicorn.layout_percent_width_register(ui, id, declaration.width.value)
	}
	return id != 0
}

@(private)
lexical_panel_end :: proc(
	ui: ^UI,
	_key: UI_Key,
	_width, _height, _grow, _padding, _gap: f32,
	_align: Align,
	_justify: Main_Axis_Distribution,
	_clip: bool,
	_fill: Color,
	_radius: f32,
	_stroke: Border,
	_loc: odin_runtime.Source_Code_Location,
	_label: string,
	_sizing: Sizing,
	_shape: alicorn.Surface_Shape,
	_material: alicorn.Material_ID,
	_physical_height: f32,
	_backdrop_effect: alicorn.Backdrop_Effect,
	_corner_radii: Surface_Corner_Radii,
	_overflow: Overflow,
	_shadow: Surface_Shadow,
	opened: bool,
) {
	if opened { alicorn.surface_end(ui) }
}

// panel_open is the one implementation behind panel (lexical) and panel_begin
// (explicit). It validates typed sizing, opens the surface owner and registers
// any percentage-width sidecar; it returns zero, with a source-located
// diagnostic where applicable, when no scope was opened.
@(private)
panel_open :: #force_inline proc(
	ui: ^UI,
	key: UI_Key,
	width, height, grow, padding, gap: f32,
	align: Align,
	justify: Main_Axis_Distribution,
	clip: bool,
	fill: Color,
	radius: f32,
	stroke: Border,
	loc: odin_runtime.Source_Code_Location,
	label: string,
	sizing: Sizing,
	shape: alicorn.Surface_Shape,
	material: alicorn.Material_ID,
	physical_height: f32,
	backdrop_effect: alicorn.Backdrop_Effect,
	corner_radii: Surface_Corner_Radii,
	overflow: Overflow,
	shadow: Surface_Shadow,
) -> Node_ID {
	if clip && overflow == .Visible {
		flow_overflow_error(ui, loc, "clip=true cannot be combined with overflow=.Visible")
		return 0
	}
	resolved_shape := shape
	if !alicorn.surface_corner_radii_is_zero(corner_radii) {
		resolved_shape = alicorn.surface_shape_rounded_corners(corner_radii)
	} else if radius != 0 {
		resolved_shape = alicorn.Surface_Shape{kind=.Rounded_Rectangle, corner_radius=radius}
	}
	style := alicorn.layout_style(.Column, width=width, height=height, grow=grow, padding=padding, gap=gap, align=align, justify=justify, clip=clip || overflow == .Clip || overflow == .Scroll_X || overflow == .Scroll_Y || overflow == .Scroll_Both)
	defaults := alicorn.layout_style(.Column, width=-1, height=alicorn.LAYOUT_SIZE_FIT_CONTENT)
	resolved_style, valid := resolve_sizing_for_ui(ui, style, sizing, defaults, loc)
	if !valid { return 0 }
	id := alicorn.surface_begin(
		ui,
		alicorn.surface_core_color_role(.Surface),
		key=key,
		style=resolved_style,
		shape=resolved_shape,
		material=material,
		physical_height=physical_height,
		fill=fill,
		stroke=paint_stroke(stroke),
		stroke_placement=stroke.placement,
		backdrop_effect=backdrop_effect,
		shadow=shadow,
		label=label,
		loc=loc,
	)
	if id != 0 && (overflow == .Scroll_X || overflow == .Scroll_Y || overflow == .Scroll_Both) {
		axes := alicorn.Scroll_Axes.Both
		if overflow == .Scroll_X { axes = .Horizontal }
		if overflow == .Scroll_Y { axes = .Vertical }
		alicorn.surface_scroll_enable(ui, id, axes)
		_ = alicorn.semantic_description(ui, .Scroll_View, label, actions=alicorn.semantic_actions_add({}, .Focus))
	}
	if id != 0 && sizing.width.kind == .Percentage {
		alicorn.layout_percent_width_register(ui, id, sizing.width.value)
	}
	return id
}

// panel is a layout column with one ordinary retained surface paint command.
// Its optional typed sizing lowers onto the same surface node; percentage
// width remains subject to the current parent's definiteness rules. Omitted
// fill uses the active theme's Surface role. backdrop_effect requests an
// optional bounded effect behind this panel.
// radius retains the uniform legacy API. A nonzero corner_radii value takes
// precedence and uses independent top-left, top-right, bottom-right, and
// bottom-left logical radii.
//
// panel is a lexical scope: call it directly as an if condition. Use
// panel_begin/panel_end (scope.odin) when a procedure should own the panel.
@(deferred_in_out=lexical_panel_end)
panel :: proc(
	ui: ^UI,
	key: UI_Key = alicorn.UI_Unkeyed{},
	width: f32 = -1,
	height: f32 = alicorn.LAYOUT_SIZE_FIT_CONTENT,
	grow: f32 = 0,
	padding: f32 = 0,
	gap: f32 = 0,
	align: Align = .Stretch,
	justify: Main_Axis_Distribution = .Start,
	clip: bool = false,
	fill: Color = PANEL_THEME_FILL,
	radius: f32 = 0,
	stroke: Border = {},
	loc := #caller_location,
	label: string = "panel",
	sizing: Sizing = {},
	shape: alicorn.Surface_Shape = {kind=.Rectangle},
	material: alicorn.Material_ID = alicorn.MATERIAL_FLAT,
	physical_height: f32 = 0,
	backdrop_effect: alicorn.Backdrop_Effect = alicorn.BACKDROP_NONE,
	corner_radii: Surface_Corner_Radii = {},
	overflow: Overflow = .Default,
	shadow: Surface_Shadow = {},
) -> bool {
	return panel_open(ui, key, width, height, grow, padding, gap, align, justify, clip, fill, radius, stroke,
		loc, label, sizing, shape, material, physical_height, backdrop_effect, corner_radii, overflow, shadow) != 0
}

// box is a leaf surface. size sets both axes; an explicitly supplied width or
// height overrides that square default.
box :: proc(
	ui: ^UI,
	key: UI_Key = alicorn.UI_Unkeyed{},
	size: f32 = 24,
	width: f32 = -1,
	height: f32 = -1,
	fill: Color = DEFAULT_COLOR,
	radius: f32 = 0,
	stroke: Border = {},
	loc := #caller_location,
	corner_radii: Surface_Corner_Radii = {},
) -> alicorn.Node_ID {
	resolved_width := size if width < 0 else width
	resolved_height := size if height < 0 else height
	shape := alicorn.Surface_Shape{kind=.Rectangle}
	if !alicorn.surface_corner_radii_is_zero(corner_radii) {
		shape = alicorn.surface_shape_rounded_corners(corner_radii)
	} else if radius != 0 {
		shape = alicorn.Surface_Shape{kind=.Rounded_Rectangle, corner_radius=radius}
	}
	id := alicorn.surface_begin(
		ui,
		alicorn.surface_core_color_role(.Surface),
		key=key,
		style=alicorn.layout_style(.Column, width=resolved_width, height=resolved_height),
		shape=shape,
		fill=fill,
		stroke=paint_stroke(stroke),
		stroke_placement=stroke.placement,
		label="box",
		loc=loc,
	)
	if id != 0 { alicorn.surface_end(ui) }
	return id
}

text :: proc(
	ui: ^UI,
	value: string,
	key: UI_Key = alicorn.UI_Unkeyed{},
	size: f32 = 0,
	color: Color = DEFAULT_COLOR,
	loc := #caller_location,
	style: alicorn.Layout_Style = alicorn.DEFAULT_STYLE,
	font: alicorn.Font_Role = .UI,
	text_style: alicorn.Text_Style = alicorn.DEFAULT_TEXT_STYLE,
	decorative: bool = false,
	width: f32 = -1,
	height: f32 = -1,
	grow: f32 = -1,
) -> alicorn.Node_ID {
	effective_text_style := text_style
	if size > 0 { effective_text_style.font_size = size }
	id := alicorn.text(ui, value, key, style=control_style(style, width, height, grow), loc=loc, font=font, text_style=effective_text_style, color=color)
	if id != 0 && !decorative { _ = alicorn.semantic_static_text(ui) }
	return id
}

// positioned_text describes one ordinary Text node at explicit owner-local
// logical coordinates. It is decorative by default because ruler and scale
// labels repeat adjacent tick geometry; pass decorative=false to export a
// meaningful Static_Text entity instead. Coordinates are relative to the
// owner's content box, so a zero-padded visualization owner shares its origin
// with full-bleed custom-surface geometry. Positioned labels do not consume
// flow space or size a fit-content owner.
positioned_text :: proc(
	ui: ^UI,
	value: string,
	x, y: f32,
	key: UI_Key = alicorn.UI_Unkeyed{},
	size: f32 = 0,
	color: Color = DEFAULT_COLOR,
	loc := #caller_location,
	style: alicorn.Layout_Style = alicorn.DEFAULT_STYLE,
	font: alicorn.Font_Role = .UI,
	text_style: alicorn.Text_Style = alicorn.DEFAULT_TEXT_STYLE,
	decorative: bool = true,
	width: f32 = -1,
	height: f32 = -1,
	max_width: f32 = -1,
	horizontal: alicorn.Positioned_Horizontal = .Start,
	vertical: alicorn.Positioned_Vertical = .Top,
	clip: bool = false,
	opacity: f32 = 1,
	width_mode: alicorn.Positioned_Width_Mode = .Authored,
) -> alicorn.Node_ID {
	effective_text_style := text_style
	if size > 0 { effective_text_style.font_size = size }
	// Hard boxes and wrap limits stay ordinary layout inputs on the Text node.
	resolved_style := style
	if width >= 0 { resolved_style.width = width }
	if height >= 0 { resolved_style.height = height }
	if max_width >= 0 { resolved_style.max_width = max_width }
	id := alicorn.text(ui, value, key, style=resolved_style, loc=loc, font=font, text_style=effective_text_style, color=color)
	if id == 0 { return 0 }
	placement := alicorn.positioned(
		x,
		y,
		horizontal=horizontal,
		vertical=vertical,
		width_mode=width_mode,
		clip=clip,
		opacity=opacity,
	)
	if !alicorn.position_child(ui, id, placement, loc) { return 0 }
	if !decorative { _ = alicorn.semantic_static_text(ui) }
	return id
}

// Text_Buffer owns committed editable text through an explicit allocator.
// The allocator must outlive the buffer; destroy each initialized buffer once.
text_buffer :: proc(initial: string, allocator: mem.Allocator = context.allocator) -> (Text_Buffer, bool) {
	return alicorn.text_field_buffer_init(initial, allocator)
}

text_buffer_set :: proc(buffer: ^Text_Buffer, value: string) -> bool {
	return alicorn.text_field_buffer_set(buffer, value)
}

text_buffer_destroy :: proc(buffer: ^Text_Buffer) {
	alicorn.text_field_buffer_destroy(buffer)
}

@(private)
control_style :: proc(style: alicorn.Layout_Style, width, height, grow: f32) -> alicorn.Layout_Style {
	result := style
	if width >= 0 { result.width = width }
	if height >= 0 { result.height = height }
	if grow >= 0 { result.grow = grow }
	return result
}

// text_field draws a visible, decorative label followed by the controlled
// field. The field carries that label in semantics while retaining its value,
// selection, and editing actions. Buffer storage remains application-owned.
text_field :: proc(
	ui: ^UI,
	label: string,
	buffer: ^Text_Buffer,
	key: UI_Key = alicorn.UI_Unkeyed{},
	loc := #caller_location,
	style: alicorn.Layout_Style = alicorn.DEFAULT_STYLE,
	width: f32 = -1,
	height: f32 = -1,
	grow: f32 = -1,
	font: alicorn.Font_Role = .UI,
	text_style: alicorn.Text_Style = alicorn.DEFAULT_TEXT_STYLE,
	// context_menu=false turns off the default editing menu for this field.
	context_menu := true,
	// focus_visual=.Content leaves focus indication to the caret and the
	// surrounding surface, as a command palette's search field wants.
	focus_visual := alicorn.Text_Field_Focus_Visual.Outline,
	// label_visible=false keeps label as the field's accessible name only, for a
	// search field whose surroundings already say what it is.
	label_visible := true,
) -> Text_Field_Response {
	if label_visible { _ = text(ui, label, decorative=true, loc=loc) }
	response := alicorn.text_field_controlled(
		ui,
		buffer,
		key=key,
		style=control_style(style, width, height, grow),
		loc=loc,
		font=font,
		text_style=text_style,
	)
	if response.node != 0 {
		_ = alicorn.semantic_text_field_label(ui, label)
		if !context_menu { _ = alicorn.text_field_context_menu_suppress(ui, response.node) }
		if focus_visual != .Outline { _ = alicorn.text_field_focus_visual(ui, response.node, focus_visual) }
	}
	return response
}

// checkbox adopts a one-shot activation into application-owned state. A
// normal description never writes through the pointer.
checkbox :: proc(
	ui: ^UI,
	label: string,
	value: ^bool,
	key: UI_Key = alicorn.UI_Unkeyed{},
	loc := #caller_location,
	style: alicorn.Layout_Style = DEFAULT_CHECKBOX_STYLE,
	width: f32 = -1,
	height: f32 = -1,
	grow: f32 = -1,
	disabled: bool = false,
) -> bool {
	if value == nil { return false }
	effective_style := control_style(style, width, height, grow)
	result := alicorn.checkbox(
		ui,
		label,
		value^,
		key=key,
		style=effective_style,
		disabled=disabled,
		loc=loc,
	)
	if result.changed { value^ = result.value }
	return result.changed
}

// slider_f32 adopts only values produced by a user interaction. Runtime
// normalization of an out-of-range model value during description does not
// mutate application state through this convenience API.
slider_f32 :: proc(
	ui: ^UI,
	label: string,
	value: ^f32,
	minimum, maximum: f32,
	step: f32 = 0,
	key: UI_Key = alicorn.UI_Unkeyed{},
	loc := #caller_location,
	style: alicorn.Layout_Style = alicorn.DEFAULT_STYLE,
	width: f32 = -1,
	height: f32 = -1,
	grow: f32 = -1,
	disabled: bool = false,
) -> bool {
	if value == nil { return false }
	result := alicorn.slider_f32(
		ui,
		label,
		value^,
		minimum,
		maximum,
		step,
		key=key,
		style=control_style(style, width, height, grow),
		disabled=disabled,
		loc=loc,
	)
	if result.activated { value^ = result.value }
	return result.activated
}

icon :: proc(
	ui: ^UI,
	id: Icon_ID,
	key: UI_Key = alicorn.UI_Unkeyed{},
	size: f32 = 16,
	color_role := alicorn.Style_Color_Role.Muted_Text,
	loc := #caller_location,
) -> Node_ID {
	return alicorn.icon(ui, id, key=key, size=size, color_role=color_role, loc=loc)
}

icon_button :: proc(
	ui: ^UI,
	accessible_label: string,
	id: Icon_ID,
	key: UI_Key = alicorn.UI_Unkeyed{},
	style: alicorn.Layout_Style = alicorn.DEFAULT_STYLE,
	variant: alicorn.Button_Variant = .Quiet,
	disabled: bool = false,
	selected: bool = false,
	loc := #caller_location,
	look: alicorn.Button_Look = {},
) -> bool {
	_, clicked := alicorn.icon_button(ui, accessible_label, id, key=key, style=style, variant=variant, disabled=disabled, selected=selected, loc=loc, look=look)
	return clicked
}

button :: proc(
	ui: ^UI,
	label: string,
	key: UI_Key = alicorn.UI_Unkeyed{},
	loc := #caller_location,
	style: alicorn.Layout_Style = alicorn.DEFAULT_STYLE,
	state: alicorn.Button_State = {},
	text_style: alicorn.Text_Style = alicorn.DEFAULT_BUTTON_TEXT_STYLE,
	content_style: alicorn.Button_Content_Style = alicorn.DEFAULT_BUTTON_CONTENT_STYLE,
	variant: alicorn.Button_Variant = .Default,
	width: f32 = -1,
	height: f32 = -1,
	grow: f32 = -1,
	look: alicorn.Button_Look = {},
) -> bool {
	effective_style := control_style(style, width, height, grow)
	return alicorn.button(ui, label, key=key, style=effective_style, state=state, loc=loc,
		text_style=text_style, content_style=content_style, variant=variant, look=look)
}

@(private)
scroll_column_end :: proc(
	ui: ^UI, _label: string, _key: UI_Key, _height, _gap, _line_height: f32,
	_loc: odin_runtime.Source_Code_Location, opened: bool,
) {
	if opened { alicorn.scroll_region_end(ui) }
}

// The region itself lays out the children. Measure them at the viewport
// width and let the retained scroll region own clipping, focus and offsets.
// label is also the accessible name of the Scroll View.
@(deferred_in_out=scroll_column_end)
scroll_column :: proc(
	ui: ^UI,
	label: string,
	key: UI_Key = alicorn.UI_Unkeyed{},
	height: f32 = -1,
	gap: f32 = 0,
	line_height: f32 = 24,
	loc := #caller_location,
) -> bool {
	style := alicorn.layout_style(.Column, height=height, grow=1 if height < 0 else 0, gap=gap, clip=true)
	region := alicorn.scroll_region_begin(ui, key=key, label=label, loc=loc, style=style,
		axes=.Vertical, content_height_auto=true, line_height=line_height, focusable=true)
	if region.id != 0 {
		_ = alicorn.semantic_description(ui, .Scroll_View, label,
			actions=alicorn.semantic_actions_add({}, .Focus))
	}
	return region.id != 0
}

@(private)
virtual_list_lexical_end :: proc(
	ui: ^UI, _item_count: int, _row_height: f32, _key: UI_Key,
	_width, _height, _grow: f32, _label: string, _loc: odin_runtime.Source_Code_Location,
	_focusable: bool, _scrollbar_thumb_role: Style_Extension_Color_Role_ID,
	_style: Layout_Style, _content_width: f32, _restore: alicorn.Scroll_Restore_Request, _current: Virtual_List_Current,
	list: Virtual_List, opened: bool,
) {
	if opened { alicorn.virtual_list_end(ui, list) }
}

// Use `if list, ok := virtual_list(...); ok { ... }` to close the retained
// scroll/content scopes automatically. Emit only [first, last), with one
// row occupying exactly row_height and stable data keys for its component.
@(deferred_in_out=virtual_list_lexical_end)
virtual_list :: proc(
	ui: ^UI,
	item_count: int,
	row_height: f32,
	key: UI_Key = alicorn.UI_Unkeyed{},
	width: f32 = -1,
	height: f32 = -1,
	grow: f32 = 1,
	label: string = "virtual-list",
	loc := #caller_location,
	focusable: bool = false,
	scrollbar_thumb_role: Style_Extension_Color_Role_ID = 0,
	// style replaces the default filling column; width, height and grow are
	// then ignored.
	style: Layout_Style = alicorn.DEFAULT_STYLE,
	content_width: f32 = 0,
	restore: alicorn.Scroll_Restore_Request = {},
	// The row the person is on, from ui.current_row. The list keeps it in view.
	current: Virtual_List_Current = {},
) -> (list: Virtual_List, opened: bool) {
	if item_count < 0 || row_height <= 0 || math.is_nan(row_height) || math.is_inf(row_height) ||
		math.is_inf(f32(item_count)*row_height) { return }
	list = alicorn.virtual_list_begin(
		ui,
		item_count,
		row_height,
		key=key,
		style=alicorn.layout_style(.Column, width=width, height=height, grow=grow, clip=true) if style == alicorn.DEFAULT_STYLE else style,
		content_width=content_width,
		restore=restore,
		label=label,
		loc=loc,
		focusable=focusable,
		scrollbar_thumb_role=scrollbar_thumb_role,
		current=current,
	)
	opened = list.scroll.id != 0
	return
}

// Application_Context is the running window a callback belongs to, and
// Application_Waker is the only part of it a worker may keep.
Application_Context :: alicorn.Application_Context
Application_Wake_Callback :: alicorn.Application_Wake_Callback
Application_Waker :: alicorn.Application_Waker
Program :: alicorn.Program
Text_Change :: alicorn.Text_Change
Pointer_Event :: alicorn.Pointer_Event
Pointer_Kind :: alicorn.Pointer_Kind
Drag_Event :: alicorn.Drag_Event
Scroll_Event :: alicorn.Scroll_Event
Command_Binding :: alicorn.Command_Binding
Binding_Table :: alicorn.Binding_Table
Binding_Key :: alicorn.Binding_Key
Key_Spec :: alicorn.Key_Spec
Menu :: alicorn.Menu
Line_Segment :: alicorn.GPU_Surface_Line_Segment
Filled_Circle :: alicorn.GPU_Surface_Filled_Circle
Interaction_Scope_Options :: alicorn.Interaction_Scope_Options
Interaction_Event :: alicorn.Interaction_Event
Interaction_Semantic_Action :: alicorn.Interaction_Semantic_Action
Interaction_After_Frame_Proc :: alicorn.Interaction_After_Frame_Proc
Semantic_Live_Announcement :: alicorn.Semantic_Live_Announcement
Notice_Presentation_View :: alicorn.Notice_Presentation_View
Notice_Presentation_Event :: alicorn.Notice_Presentation_Event
Notice_Presentation_Proc :: alicorn.Notice_Presentation_Proc
Notice_Action :: alicorn.Notice_Action
Notice_Severity :: alicorn.Notice_Severity
Notice_Lifetime :: alicorn.Notice_Lifetime
Notice_Placement :: alicorn.Notice_Placement

// interaction_scope associates input with a retained owner while it is being
// described. Matching events are consumed by interaction_event_next during a
// later description, where application-owned data remains current.
interaction_scope :: proc(
	ctx: ^UI,
	owner: Node_ID,
	state: rawptr,
	options: Interaction_Scope_Options,
) -> bool {
	return ctx != nil && ctx.runtime != nil &&
		alicorn.interaction_scope_register(ctx.runtime, owner, state, options)
}

// interaction_scope_current registers a scope on the currently open layout
// owner and returns that identity for components that consume its queued
// events. This keeps ordinary scoped composition from reaching into Runtime's
// container stack to discover the owner ID.
interaction_scope_current :: proc(
	ctx: ^UI,
	state: rawptr,
	options: Interaction_Scope_Options,
) -> (owner: Node_ID, registered: bool) {
	if ctx == nil || ctx.runtime == nil || len(ctx.runtime.stack) == 0 { return }
	owner = ctx.runtime.stack[len(ctx.runtime.stack)-1]
	if owner == 0 { return }
	registered = alicorn.interaction_scope_register(ctx.runtime, owner, state, options)
	return
}

interaction_event_next :: proc(ctx: ^UI, owner: Node_ID) -> (event: Interaction_Event, found: bool) {
	if ctx == nil || ctx.runtime == nil { return }
	return alicorn.interaction_event_next(ctx.runtime, owner)
}

// interaction_semantic_action_next consumes one assistive-technology value
// request (Increment, Decrement, or a numeric Set_Value) for a scope that lists
// it in Interaction_Scope_Options.semantic_actions. Read it beside
// interaction_event_next and apply it with the component's own step.
interaction_semantic_action_next :: proc(ctx: ^UI, owner: Node_ID) -> (request: Interaction_Semantic_Action, found: bool) {
	if ctx == nil || ctx.runtime == nil { return }
	return alicorn.interaction_semantic_action_next(ctx.runtime, owner)
}

// Runtime display scale is a host-owned text/UI scale, not drawable pixel
// density. Query it during description when custom geometry is scale-aware.
display_scale :: proc(ctx: ^UI) -> f32 {
	if ctx == nil || ctx.runtime == nil { return 1 }
	return alicorn.display_scale(ctx.runtime)
}

viewport_bounds :: proc(ctx: ^UI) -> Rect {
	if ctx == nil || ctx.runtime == nil { return {} }
	return alicorn.viewport_bounds(ctx.runtime)
}

// accessibility_preferences returns the accessibility appearance preferences
// resolved for the current description scope (the host's, plus any
// style_environment_push override). It is a value copy.
accessibility_preferences :: proc(ctx: ^UI) -> alicorn.Accessibility_Appearance_Preferences {
	if ctx == nil || ctx.runtime == nil { return {} }
	return alicorn.accessibility_preferences(ctx.runtime)
}

// system_color_scheme returns the light or dark appearance the host last
// reported, or Unknown when it cannot report one. Use it to choose a theme; see
// alicorn.system_color_scheme.
system_color_scheme :: proc(ctx: ^UI) -> alicorn.Color_Scheme {
	if ctx == nil || ctx.runtime == nil { return .Unknown }
	return alicorn.system_color_scheme(ctx.runtime)
}

monotonic_now_ns :: proc(ctx: ^UI) -> u64 {
	if ctx == nil || ctx.runtime == nil { return 0 }
	return alicorn.runtime_monotonic_now_ns(ctx.runtime)
}

focusable_descendants :: proc(
	runtime: ^Runtime,
	root: Node_ID,
	destination: []Node_ID,
) -> (written, total: int) {
	if runtime == nil { return }
	return alicorn.focusable_descendants(runtime, root, destination)
}

semantic_live_region :: proc(
	ctx: ^UI,
	announcement: Semantic_Live_Announcement,
	atomic := true,
) -> bool {
	return ctx != nil && ctx.runtime != nil &&
		alicorn.semantic_live_region(ctx, announcement, atomic)
}

notice_set_presentation :: proc(
	runtime: ^Runtime,
	state: rawptr,
	callback: Notice_Presentation_Proc,
) -> bool {
	return runtime != nil && alicorn.notice_set_presentation(runtime, state, callback)
}

// pointer_capture_begin claims the pointer sequence from the Pointer.Down
// event most recently consumed by interaction_event_next for owner. Call it
// during the same description that consumes the Down.
pointer_capture_begin :: proc(ctx: ^UI, owner: Node_ID) -> bool {
	return ctx != nil && ctx.runtime != nil && alicorn.interaction_pointer_capture_begin(ctx.runtime, owner)
}

// pointer_capture_release relinquishes a component-owned capture without
// synthesizing Pointer.Up. Host cancellation is delivered as Pointer.Cancel.
pointer_capture_release :: proc(ctx: ^UI, owner: Node_ID) -> bool {
	return ctx != nil && ctx.runtime != nil && alicorn.interaction_pointer_capture_release(ctx.runtime, owner)
}

// after_frame schedules a one-shot callback after the next description has
// reconciled and laid out. Use it for interaction state that depends on the
// finalized tree, such as restoring focus after dismissing a modal.
after_frame :: proc(ctx: ^UI, state: rawptr, callback: Interaction_After_Frame_Proc, loc := #caller_location) -> bool {
	return ctx != nil && ctx.runtime != nil &&
		alicorn.interaction_after_frame_register(ctx.runtime, state, callback, loc)
}

// wake is the host's thread-safe event request. It does not publish or
// synchronize application data. Stop and join every producer in on_stop before
// returning; no borrowed waker may be used afterward.
wake :: proc(waker: Application_Waker) {
	if waker.wake != nil { waker.wake(waker.data) }
}

invalidate :: proc {invalidate_ui, invalidate_application}

@(private)
invalidate_ui :: proc(ui: ^UI, reason := "simple UI explicitly invalidated") {
	if ui != nil && ui.runtime != nil { alicorn.invalidate_root(ui.runtime, reason) }
}

@(private)
invalidate_application :: proc(ctx: Application_Context, reason := "application explicitly invalidated") {
	rt := cast(^alicorn.Runtime)ctx
	if rt != nil { alicorn.invalidate_root(rt, reason) }
}
