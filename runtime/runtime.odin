package alicorn

import "core:mem"
import text_selection "../text_interaction"

Node_ID :: distinct u64

UI_Unkeyed :: struct {}

UI_Key_Pair :: struct {
	first:  u64,
	second: u64,
}

// UI_Key is the public identity value for repeated runtime data. The explicit
// unkeyed variant keeps the zero value safe and makes empty strings and zero
// numeric keys valid, distinct explicit identities.
UI_Key :: union #no_nil {
	UI_Unkeyed,
	string,
	u64,
	UI_Key_Pair,
}

key_string :: proc(value: string) -> UI_Key { return value }
key_u64    :: proc(value: u64) -> UI_Key { return value }
key_pair   :: proc(first, second: u64) -> UI_Key { return UI_Key_Pair{first, second} }

ui_key_is_explicit :: proc(key: UI_Key) -> bool {
	switch value in key {
	case UI_Unkeyed:
		return false
	case string, u64, UI_Key_Pair:
		return true
	}
	return false
}

Node_Kind :: enum u8 {
	Root,
	Modal_Overlay,
	Context_Menu_Overlay,
	Context_Menu_Panel,
	Container,
	Grid,
	Button,
	// Deprecated compatibility kinds. TabBar now composes ordinary Buttons
	// and visual-part children; these values remain for existing API callers.
	Tab,
	Tab_Close,
	Checkbox,
	Slider,
	Text,
	Text_Field,
	Text_Composition,
	Virtual_List,
	Virtual_Row,
	Scroll_Region,
	Split,
	Split_Handle,
	Custom_Surface,
	Image,
}

// Visual parts describe the meaning of retained presentation nodes without
// changing their interaction semantics. Applications may use a namespaced ID
// when the core roles do not describe a product-specific part.
Visual_Part_Core_ID :: enum {
	Surface,
	Content,
	Label,
	Icon,
	Indicator,
	Selected_Indicator,
	Overlay,
	Focus_Indicator,
	Count,
}

Visual_Part_Extension_ID :: distinct u64
Visual_Part_ID :: union #no_nil { Visual_Part_Core_ID, Visual_Part_Extension_ID }

Visual_Part_Visibility :: enum {
	Always,
	Owner_Hovered,
	Owner_Selected_Or_Hovered,
	Owner_Not_Hovered,
	Owner_Focus_Visible,
	// Owner_Pressed shows the part only while the owner is pressed. Appended so
	// the earlier values keep their numbers.
	Owner_Pressed,
	Owner_Selected,
}

// Visual_Part_Style lives in Runtime side storage rather than Node or
// Description. Visibility is deliberately limited to reusable owner-state
// conditions; layout and positioning remain ordinary retained layout.
Visual_Part_Style :: struct {
	defined: bool,
	owner: Node_ID,
	identity: Visual_Part_ID,
	visibility: Visual_Part_Visibility,
	reveal_on_direct_hover: bool,
}

visual_part_core :: proc(role: Visual_Part_Core_ID) -> Visual_Part_ID { return role }

visual_part_extension_id :: proc(namespace, name: string) -> Visual_Part_ID {
	return Visual_Part_Extension_ID(style_extension_role_hash(namespace, name, 3))
}

visual_part_identity_is_valid :: proc(identity: Visual_Part_ID) -> bool {
	switch value in identity {
	case Visual_Part_Core_ID:
		return value >= .Surface && value < .Count
	case Visual_Part_Extension_ID:
		return value != 0
	}
	return false
}

visual_part_identity_hash :: proc(identity: Visual_Part_ID) -> u64 {
	switch value in identity {
	case Visual_Part_Core_ID:
		return hash_mix(1, u64(value))
	case Visual_Part_Extension_ID:
		return hash_mix(2, u64(value))
	}
	return 0
}

visual_part_style_hash :: proc(style: Visual_Part_Style) -> u64 {
	if !style.defined { return 0 }
	h := hash_mix(1469598103934665603, u64(style.owner))
	h = hash_mix(h, visual_part_identity_hash(style.identity))
	h = hash_mix(h, u64(style.visibility))
	h = hash_mix(h, 1 if style.reveal_on_direct_hover else 0)
	return h
}

Split_Axis :: enum u8 { Horizontal, Vertical }

GPU_Surface_Kind :: enum u8 {
	Waveform,
	Geometry,
	// Drawing content comes only from the description. See gpu_surface_drawing.
	Drawing,
}

// A GPU surface is presentation-only unless pointer interaction is explicitly
// requested by its declaration.
GPU_Surface_Interaction :: enum u8 {
	Inert,
	Pointer,
}

// Versioned payload updates use a distinct type so they cannot be confused
// with a surface declaration or another application's unrelated counter.
GPU_Surface_Update_Revision :: distinct u64

// Geometry surfaces share the native SDL_GPU triangle budget. Transparent
// geometry emits no background vertices; a rectangle, segment, or compact
// point marker uses six vertices and a filled circle uses 16 fan triangles
// (48 vertices).
GPU_SURFACE_MAX_VERTICES :: 8192
// A described drawing has a larger budget, because the runtime builds it, smooth
// edges included, and reports what does not fit.
GPU_SURFACE_DRAWING_MAX_VERTICES :: 262144
GPU_SURFACE_CIRCLE_SEGMENTS :: 16
GPU_SURFACE_RECTANGLE_VERTICES :: 6
GPU_SURFACE_POINT_MARKER_VERTICES :: 6
// A retained stroke path emits a joined core ribbon and two one-pixel coverage
// fringes per segment, plus antialiased butt caps at its two endpoints.
GPU_SURFACE_STROKE_PATH_SEGMENT_VERTICES :: 18
GPU_SURFACE_STROKE_PATH_CAP_VERTICES :: 12

// Waveform surfaces reserve one six-vertex background quad and emit one
// six-vertex segment for each adjacent sample pair. This is the largest
// sample count whose complete mesh fits GPU_SURFACE_MAX_VERTICES.
GPU_SURFACE_MAX_WAVEFORM_SAMPLES :: GPU_SURFACE_MAX_VERTICES / 6

// GPU_Surface_Context is the backend-neutral placement contract. The runtime
// owns these values; a backend must not infer them from the window or retain an
// application pointer to obtain them later.
GPU_Surface_Context :: struct {
	logical_bounds: Rect,
	pixel_width:    int,
	pixel_height:   int,
	dpi_scale:      f32,
	clip:           Rect,
	payload_revision: GPU_Surface_Update_Revision,
}

// GPU_Surface_Payload_View is borrowed for the duration of one host render
// step. It contains resource data only; placement and clipping travel with the
// generic Paint_Command that refers to it.
GPU_Surface_Payload_View :: struct {
	revision: GPU_Surface_Update_Revision,
	samples:  []f32,
	segments: []GPU_Surface_Line_Segment,
	stroke_path: GPU_Surface_Stroke_Path,
	circles:  []GPU_Surface_Filled_Circle,
	point_markers: []GPU_Surface_Point_Marker,
	rectangles: []GPU_Surface_Filled_Rectangle,
	// A described drawing is triangles in paint order, and nothing of the above.
	drawing: []GPU_Surface_Drawing_Vertex,
	// Of each of those, how far it is from there: shift.xy*shifted.x+shift.zw*shifted.y.
	// Empty where nothing moves. It changes with the revision; shifted does not.
	shifts: [][4]f32,
	shifted: [2]f32,
}

Layout_Direction :: enum u8 { Row, Column }
Align :: enum u8 { Start, Center, End, Stretch, Baseline }
Main_Axis_Distribution :: enum u8 { Start, Center, End, Space_Between, Space_Around }
Writing_Direction :: enum u8 { Inherit, Left_To_Right, Right_To_Left }
Layout_Options :: distinct u8

layout_options_make :: proc(distribution: Main_Axis_Distribution, direction: Writing_Direction) -> Layout_Options {
	return Layout_Options(u8(distribution)&0x07 | ((u8(direction)&0x03)<<3))
}

layout_options_distribution :: proc(options: Layout_Options) -> Main_Axis_Distribution {
	return Main_Axis_Distribution(u8(options)&0x07)
}

layout_options_writing_direction :: proc(options: Layout_Options) -> Writing_Direction {
	return Writing_Direction((u8(options)>>3)&0x03)
}

Button_Content_Alignment :: enum { Start, Center, End }

// Tab_Close_Policy controls the embedded close affordance without changing
// the tab's geometry. Auto keeps it visible at comfortable widths and reveals
// it on hover for compact tabs.
Tab_Close_Policy :: enum { Always, Hover, Selected_Or_Hover, Auto }

// Button_Content_Style controls only where a button places its label inside
// its outer bounds. It is independent from Layout_Style.padding, which pads
// children inside a layout container.
Button_Content_Style :: struct {
	horizontal: Button_Content_Alignment,
	vertical:   Button_Content_Alignment,
	padding_x:  f32,
	padding_y:  f32,
}

DEFAULT_BUTTON_CONTENT_STYLE :: Button_Content_Style{
	horizontal = .Center,
	vertical = .Center,
	padding_x = 8,
	padding_y = 4,
}

button_content_style :: proc(
	horizontal := Button_Content_Alignment.Center,
	vertical := Button_Content_Alignment.Center,
	padding_x: f32 = 8,
	padding_y: f32 = 4,
) -> Button_Content_Style {
	return Button_Content_Style{
		horizontal = horizontal,
		vertical = vertical,
		padding_x = maxf(padding_x, 0),
		padding_y = maxf(padding_y, 0),
	}
}

Layout_Style :: struct {
	direction: Layout_Direction,
	width:     f32,
	height:    f32,
	min_width: f32,
	max_width: f32,
	min_height: f32,
	max_height: f32,
	grow:      f32,
	padding:   f32,
	gap:       f32,
	align:     Align,
	clip:      bool,
	compress_weight: u8,
	options:   Layout_Options,
}

Grid_Track_Kind :: enum u8 { Fixed, Auto, Fraction, Min_Max }

Grid_Track :: struct {
	kind: Grid_Track_Kind,
	value: f32,
	minimum: f32,
	maximum: f32,
}

Grid_Item_Alignment :: enum u8 { Stretch, Start, Center, End, Baseline }

// LAYOUT_SIZE_FIT_CONTENT is an opt-in Layout_Style width/height value.
// Retained content-height measurement supports Row and Column Containers and
// Scroll_Region viewports; content-width measurement supports Row and Column
// Containers. Auto-size Row/Column descendants derive their natural size on the
// same axis inside such a boundary; outside it, ordinary -1 dimensions retain
// their existing allocation behavior.
LAYOUT_SIZE_FIT_CONTENT :: f32(-2)

Rect :: struct {
	x, y, w, h: f32,
}

// Layout_Unit is an experimental fixed-point scalar for retained measurement
// products. Public layout styles and Rect remain f32 during this contract
// slice; conversion is centralized at the measurement/geometry boundary.
Layout_Unit :: distinct i64

Layout_Size :: struct {
	width:  Layout_Unit,
	height: Layout_Unit,
}

Layout_Axis_Constraint :: struct {
	min: Layout_Unit,
	max: Layout_Unit,
	unbounded_max: bool,
}

Layout_Constraints :: struct {
	width:  Layout_Axis_Constraint,
	height: Layout_Axis_Constraint,
}

Layout_Axis :: enum { Width, Height }
Layout_Axes :: distinct bit_set[Layout_Axis; u8]

Axis_Dependency :: enum {
	Width_To_Width,
	Width_To_Height,
	Height_To_Width,
	Height_To_Height,
}
Measure_Constraint_Dependencies :: distinct bit_set[Axis_Dependency; u8]

// These are separate types on purpose. The first describes how a measurer's
// input constraints affect its own output; the second maps child size changes
// to a container's externally measured size.
Parent_Size_Dependencies :: distinct bit_set[Axis_Dependency; u8]

// Keep this key limited to Runtime state that the retained measurement and
// shaping paths consume. Text scale and density flow through the style
// generations below. Device presentation scale only snaps finalized geometry;
// writing direction currently changes placement, and text shaping has no
// locale input, so those values are deliberately not measurement dependencies.
Measure_Dependencies :: struct {
	metrics_generation:    u32,
	typography_generation: u32,
	font_generation:       u64,
}

Measure_Result :: struct {
	size:                    Layout_Size,
	baseline:                Layout_Unit,
	baseline_valid:          bool,
	input_axis_dependencies: Measure_Constraint_Dependencies,
}

Measure_Cache_Key :: struct {
	constraints:    Layout_Constraints,
	input_revision: u64,
	content_signature: u64,
	dependencies:   Measure_Dependencies,
	valid:          bool,
}

Measure_State :: struct {
	input_hash: u64,
	input_revision: u64,
	cache_key: Measure_Cache_Key,
	result: Measure_Result,
	parent_size_dependencies: Parent_Size_Dependencies,
	parent_layout_dependencies: Layout_Axes,
	// height_max_floor records the smallest bounded height maximum for which
	// the retained result is unchanged: neither this node nor any flow
	// descendant measured under it was clamped by that maximum. A request that
	// differs only in a larger bounded height maximum reuses the result. When
	// height_max_floor_valid is false the result is clamp-sensitive and keeps
	// exact constraint matching. See layout_measure_key_matches.
	height_max_floor: Layout_Unit,
	height_max_floor_valid: bool,
}

Measure_Queue_Entry :: struct {
	node: Node_ID,
	generation: u64,
	// queued_size is the retained result when the node was queued. An
	// ancestor's content measurement can re-measure the node earlier in the
	// same drain; the drain then compares against this size to decide whether
	// the node's parent placement is stale.
	queued_size: Layout_Size,
}

// Target_Layout_Rect is the canonical unsnapped solver result. Finalization
// derives a presentation Rect from these absolute edges and never feeds the
// snapped result back into the next layout solve.
Target_Layout_Rect :: struct {
	left, top, right, bottom: Layout_Unit,
}

Finalized_Geometry :: struct {
	bounds:     Rect,
	hit_bounds: Rect,
	clip:       Rect,
	valid:      bool,
}

// Text_Paint_Span decorates a half-open UTF-8 byte range in a retained Text
// run. Foreground/background attributes are independent; later spans win for
// those attributes when set. Underline and strike are additive. These paint
// attributes never participate in shaping or layout.
Text_Paint_Span :: struct {
	start, end: int,
	color: Color,
	color_set: bool,
	underline: bool,
	strikethrough: bool,
	background: Color,
	background_set: bool,
}

// Text_Style_Span changes typography over a half-open UTF-8 byte range. These
// effects participate in shaping and can change glyph metrics; use paint spans
// for color and decorations that must preserve editor geometry. The last span
// that sets an attribute wins independently for weight and italic face.
Text_Style_Span :: struct {
	start, end: int,
	font_weight: f32,
	font_weight_set: bool,
	italic: bool,
	italic_set: bool,
	slant: Text_Slant,
	slant_set: bool,
}

text_style_span_has_effect :: proc(span: Text_Style_Span) -> bool {
	return span.font_weight_set || span.italic_set || span.slant_set
}

text_style_span_requested_slant :: proc(span: Text_Style_Span) -> Text_Slant {
	if span.slant_set { return span.slant }
	if span.italic_set && span.italic { return .Italic }
	return .Upright
}

text_paint_span_has_effect :: proc(span: Text_Paint_Span) -> bool {
	return span.color_set || span.background_set || span.underline || span.strikethrough
}

text_paint_color_for_cluster :: proc(spans: []Text_Paint_Span, cluster_start, cluster_end: int, fallback: Color) -> Color {
	result := fallback
	for span in spans {
		if span.color_set && span.start < cluster_end && span.end > cluster_start { result = span.color }
	}
	return result
}

// GPU_Surface_Point is expressed in logical coordinates local to the resolved
// bounds of its geometry surface.
GPU_Surface_Point :: struct {
	x, y: f32,
}

GPU_Surface_Line_Segment :: struct {
	start:     GPU_Surface_Point,
	end:       GPU_Surface_Point,
	thickness: f32,
	color:     Color,
}

// GPU_Surface_Stroke_Path is a retained, connected open stroke. Its points
// are surface-local logical coordinates. Geometry updates copy the points
// into runtime-owned storage before returning. Joins use a bounded miter and
// the open endpoints use antialiased butt caps.
GPU_Surface_Stroke_Path :: struct {
	points:    []GPU_Surface_Point,
	thickness: f32,
	color:     Color,
}

// GPU_Surface_Retained_Stroke_Path owns the copied path in sparse Runtime
// storage. Stroke paths are optional payload state and should not increase the
// size of every retained Node.
GPU_Surface_Retained_Stroke_Path :: struct {
	points:    [dynamic]GPU_Surface_Point,
	thickness: f32,
	color:     Color,
}

GPU_Surface_Filled_Circle :: struct {
	center: GPU_Surface_Point,
	radius: f32,
	color:  Color,
}

// GPU_Surface_Point_Marker is a compact, circle-shaped marker for dense plots.
// Native renderers draw a masked quad instead of tessellating a full circle,
// while ordinary filled circles keep their existing geometry and quality.
GPU_Surface_Point_Marker :: struct {
	center: GPU_Surface_Point,
	diameter: f32,
	color:  Color,
}

// GPU_Surface_Filled_Rectangle is expressed in logical coordinates local to
// the resolved bounds of its geometry surface. Rectangles are emitted in
// submission order before line segments and circles.
GPU_Surface_Filled_Rectangle :: struct {
	bounds: Rect,
	color:  Color,
}

Source_Site :: struct {
	file:      string,
	line:      int,
	column:    int,
	component: string,
}

Identity_Declaration_Kind :: enum { Node, Key_Scope, Numeric_Key_Scope }

// These records borrow call-site strings only until the current description
// finishes. Formatting/allocation is deferred until an actual collision.
// Identity_First_Node records the first node declared with an identity in
// one description pass: its identity parent and its index in rt.pending,
// whose description keeps the site, label, kind and key. A repeated identity
// rebuilds the first declaration from these and verifies that both hashed the
// same inputs before reporting a duplicate rather than a hash collision.
Identity_First_Node :: struct {
	identity_parent: Node_ID,
	pending_index: u32,
}

Identity_Declaration :: struct {
	source:          Source_Site,
	parent:          Node_ID,
	kind:            Identity_Declaration_Kind,
	node_kind:       Node_Kind,
	label:           string,
	key:             UI_Key,
	scope_depth:     int,
	scope_key_kind:  u8,
	scope_key_text:  string,
	scope_key_u64:   u64,
	scope_key_pair:  UI_Key_Pair,
}

Pointer_Kind :: enum { Move, Down, Up, Cancel }

// Drag_Type is an application-defined local drag category. Alicorn only uses
// it to match a source to compatible targets; it does not interpret payloads.
Drag_Type :: distinct u64

Drop_Target_Mode :: enum u8 {
	On,
	Between_Horizontal,
	Between_Vertical,
}

Drop_Position :: enum u8 { None, On, Before, After }
Drag_Phase :: enum { Idle, Candidate, Dragging }
Drag_Event_Kind :: enum { Started, Target_Changed, Dropped, Cancelled }

Drag_Event :: struct {
	kind: Drag_Event_Kind,
	drag_type: Drag_Type,
	source: Semantic_ID,
	previous_target: Semantic_ID,
	target: Semantic_ID,
	position: Drop_Position,
	// Pointer position is local to the Runtime viewport. It remains raw even
	// when magnetic tracking constrains preview movement and drop hit testing.
	pointer_x, pointer_y: f32,
	has_pointer_position: bool,
	presentation_state: Drag_Presentation_State,
}

Drag_Session :: struct {
	phase: Drag_Phase,
	drag_type: Drag_Type,
	source: Semantic_ID,
	source_node: Node_ID, // presentation hint only; never the source identity
	start_x, start_y: f32,
	x, y: f32,
	track_bounds: Rect,
	track_bounds_is_viewport: bool,
	tracking: Drag_Tracking_Options,
	presentation_state: Drag_Presentation_State,
	detached_anchor_x, detached_anchor_y: f32,
	detached_preview_translation: [2]f32,
	detached_anchor_valid: bool,
	target: Semantic_ID,
	target_node: Node_ID, // presentation hint only; never the target identity
	position: Drop_Position,
	target_mode: Drop_Target_Mode,
}

// Drag_Preview_Mode selects what a local drag paints under the pointer.
// Auto is the widget default: a tab bar lifts the dragged tab's painted subtree
// so the preview is the real tab; every other source draws the compact label
// card. Label and Source_Subtree force one presentation regardless of the
// declaring widget.
Drag_Preview_Mode :: enum {
	Auto = 0,
	Label,
	Source_Subtree,
}

// Drag_Tracking_Mode controls preview movement and drop-target coordinates.
// The session and drag events always retain the real pointer coordinates.
Drag_Tracking_Mode :: enum {
	Free = 0,
	Horizontal_Magnetic,
}

Drag_Presentation_State :: enum {
	Free = 0,
	Horizontal_Track,
	Detached,
}

Drag_Tracking_Options :: struct {
	mode: Drag_Tracking_Mode,
	// Distance outside the horizontal track rectangle needed to detach.
	detach_distance: f32,
	// Distance back inside the track rectangle at which the preview reattaches.
	reattach_distance: f32,
}

DEFAULT_DRAG_TRACKING_OPTIONS :: Drag_Tracking_Options{}
DRAG_TRACKING_HORIZONTAL_MAGNETIC :: Drag_Tracking_Options{
	mode=.Horizontal_Magnetic,
	detach_distance=24,
	reattach_distance=8,
}

// Drag_Preview is a small runtime-owned presentation snapshot. The shaped run
// or copied source display remains available while a virtualized source row is
// temporarily unrealized.
Drag_Preview :: struct {
	run: Text_Run,
	run_generation: u64,
	mode: Drag_Preview_Mode,
	commands: [dynamic]Paint_Command,
	spans: [dynamic]Text_Paint_Span,
	display_start: int,
	width, height: f32,
	ready: bool,
}

DRAG_START_THRESHOLD :: 5.0

Input_Modifiers :: struct {
	shift:   bool,
	control: bool,
	alt:     bool,
	super:   bool,
}

Pointer_Event :: struct {
	kind:        Pointer_Kind,
	x, y:        f32,
	button:      int,
	modifiers:   Input_Modifiers, // keyboard modifiers held when the host dispatches this event
	click_count: u8,               // platform click sequence count for button events; zero when unavailable
	timestamp_ns: u64,             // monotonic host time used by delayed interactions; zero for synthetic events
	// target_key is filled by the native host after hit testing and is available
	// to application pointer callbacks. Direct process_pointer callers should
	// use the returned Node_ID with node_identity_key when they need the key.
	target_key:  UI_Key,
}

POINTER_BUTTON_PRIMARY :: 1
POINTER_BUTTON_MIDDLE :: 2
POINTER_BUTTON_SECONDARY :: 3
// Auxiliary navigation buttons. SDL's X1/X2 and the browser's mouse-button
// indices 3/4 both describe back/forward, so hosts expose them through the
// ordinary pointer path instead of synthesizing keyboard navigation.
POINTER_BUTTON_BACK :: 4
POINTER_BUTTON_FORWARD :: 5

// Scroll_Event is one input delta, not a gesture: it preserves both precise
// device deltas and whole wheel ticks but carries no source or phase fields.
// Positive deltas describe content motion right/down, decreasing the viewport
// offset on that axis. Hosts translate platform axes while respecting the
// user's scroll direction setting; ticks use the same signs as precise deltas.
// The precise deltas are authoritative for scrolling. Whole ticks remain
// available to diagnostics and applications that explicitly need coarse
// wheel semantics. Gesture ownership and native momentum remain host concerns;
// the runtime does not synthesize inertia or latch owners across events.
Scroll_Event :: struct {
	delta_x: f32,
	delta_y: f32,
	ticks_x: int,
	ticks_y: int,
	x, y:    f32,
	modifiers: Input_Modifiers,
}

// Scroll_Axes describes which directions a retained region accepts. A region
// that accepts both directions can choose whether small perpendicular motion
// is suppressed for code/list-style scrolling or preserved for a free-form
// canvas.
Scroll_Axes :: enum u8 {
	Vertical,
	Horizontal,
	Both,
}

// A one-frame layout intent used by retained controls whose scrollable content
// must reveal a range after their actual viewport has been allocated.
Scroll_Visibility_Request :: struct {
	node: Node_ID,
	start_x, end_x: f32,
}

Scroll_Axis_Behavior :: enum u8 {
	Auto_Lock,
	Free,
}

// Scrollbar_Policy controls the solid, layout-reserving bars retained by a
// scroll region. Auto is the default and shows only bars needed by its content.
Scrollbar_Policy :: enum u8 { Hidden, Auto, Always }
// Scroll_Focus_Visual controls only the generic scroll-region focus outline.
// Content delegates visible focus indication (for example a caret or active
// line) to the caller; keyboard, semantic, and accessibility focus are unchanged.
Scroll_Focus_Visual :: enum { Outline, Content }
Scroll_Axis :: enum { Horizontal, Vertical }
SCROLLBAR_THICKNESS :: f32(12)
SCROLLBAR_MIN_THUMB :: f32(24)

Text_Edit_Kind :: enum { Insert, Backspace, Delete }

Text_Edit :: struct {
	kind: Text_Edit_Kind,
	text: string,
}

// Font_Role selects one of the runtime's small built-in text roles. Applications
// may load a role-specific font; an unloaded role falls back to the UI font.
Font_Role :: enum u8 {
	UI,
	Monospace,
	Display,
}

// Font_Family_ID is a Runtime-local immutable family registration. Themes may
// bind semantic roles to these families without owning font files or faces.
Font_Family_ID :: distinct u32

// Font_Family describes already-registered faces. The regular face is
// required; italic and oblique are authentic optional faces. Fallback faces
// are tried in order and remain cluster-atomic during shaping.
Font_Family :: struct {
	regular: Font_Face_ID,
	italic: Font_Face_ID,
	oblique: Font_Face_ID,
	fallbacks: []Font_Face_ID,
}

// Image_Load_Error is intentionally small and format-independent. Alicorn's
// built-in byte decoder currently accepts PNG and QOI images with bounded
// dimensions. Decoding may run on a worker; adoption remains UI-thread owned.
Image_Load_Error :: enum {
	None,
	Empty_Input,
	Input_Too_Large,
	Unsupported_Format,
	Invalid_Header,
	Dimensions_Too_Large,
	Decode_Failed,
	Unsupported_Pixel_Format,
	Resource_Limit,
}

Image_Resource :: struct {
	width, height: int,
	rgba8:         []u8,
	allocator:     mem.Allocator,
}

// Image_Decoded owns straight-alpha RGBA8 pixels independently of a Runtime.
// Treat it as move-only: destroy it or transfer it once with image_adopt_decoded.
// Its allocator must remain valid until the resource is released by its owner.
Image_Decoded :: struct {
	width, height: int,
	rgba8: []u8,
	allocator: mem.Allocator,
}

Text_Overflow :: enum u8 {
	Wrap,
	Clip,
	Ellipsis,
}

Style_Theme_ID :: distinct u32
Style_Accent :: distinct u32

// Accessibility_Appearance_Preferences contains normalized host/user
// preferences that influence visual treatment only. Roles, names, values,
// actions, and semantic state remain owned by the semantic model.
Accessibility_Appearance_Preferences :: struct {
	increased_contrast:         bool,
	reduce_motion:              bool,
	reduce_transparency:        bool,
	differentiate_without_color: bool,
}

Accessibility_Appearance_Field :: enum {
	Increased_Contrast,
	Reduce_Motion,
	Reduce_Transparency,
	Differentiate_Without_Color,
}

Accessibility_Appearance_Known_Fields :: distinct bit_set[Accessibility_Appearance_Field; u8]

// Color_Scheme is the light or dark appearance the user chose for their system
// or browser. Unknown means the host could not report one.
Color_Scheme :: enum u8 {
	Unknown,
	Light,
	Dark,
}

// Accessibility_Appearance_Observation is the normalized host preference
// snapshot plus the fields the platform could actually report. An unset
// known bit means unsupported or unavailable, not a known false preference.
// text_scale_known independently reports whether the host has a coherent
// system text scale. Unknown scale and color scheme observations preserve the
// previous value.
Accessibility_Appearance_Observation :: struct {
	preferences:     Accessibility_Appearance_Preferences,
	known:           Accessibility_Appearance_Known_Fields,
	text_scale:      f32,
	text_scale_known: bool,
	color_scheme:    Color_Scheme,
}

Style_Color_Role :: enum {
	Window_Background,
	Surface,
	Subtle_Surface,
	Editor_Background,
	Text,
	Muted_Text,
	Accent,
	Accent_Hover,
	Accent_Pressed,
	Accent_Text,
	Selection,
	Focus,
	Semantic_Focus,
	Border,
	Danger,
	Success,
	Scrollbar_Track,
	Scrollbar_Thumb,
	Count,
}

STYLE_COLOR_ROLE_COUNT :: int(Style_Color_Role.Count)

// Button variants express component intent. They all resolve through one
// recipe family so themes do not need a separate state table per product
// control. A component or application appearance is a Button_Look instead.
Button_Variant :: enum u8 {
	Default,
	Primary,
	Toolbar,
	Quiet,
	Tab,
	Danger,
	Count,
}

// Button_Presentation selects how much of a Button its recipe paints. In every
// one of them the Button keeps its interaction, semantics and accessible name.
Button_Presentation :: enum u8 {
	// The recipe's surface, and the label.
	Default,
	// Nothing. The children are the whole visual, and the variant or look is unused.
	Custom,
	// The recipe's surface, outline, indicator and focus ring in every state. The
	// children are the content and the label is only the accessible name.
	Surface,
}

BUTTON_VARIANT_COUNT :: int(Button_Variant.Count)

// Style_Transform blends semantic surface/text roles into the current recipe
// result. A zero mix leaves that channel unchanged; one replaces it. State
// transforms compose in the documented focused → selected → hovered →
// pressed → disabled order.
Style_Transform :: struct {
	surface_role: Style_Color_Role,
	surface_mix:  f32,
	text_role:    Style_Color_Role,
	text_mix:     f32,
}

// Omitted treatments inherit the ordinary flat surface (or the rest treatment
// for pressed). defined=true with MATERIAL_FLAT explicitly selects flat paint.
// Material handles belong to the Runtime registering the containing theme.
Button_Surface_Treatment :: struct {
	defined: bool,
	material: Material_ID,
	physical_height: f32,
}

// Button_Outline is a line inside the edge of a button, under its focus indicator.
// A width of zero draws none. Selected and disabled buttons keep the ordinary role
// where theirs is not set.
Button_Outline :: struct {
	width:    f32,
	role:     Style_Color_Role,
	selected: Maybe(Style_Color_Role),
	disabled: Maybe(Style_Color_Role),
}

Button_Recipe :: struct {
	defined:                bool,
	shape:                  Surface_Shape,
	surface_role:           Style_Color_Role,
	text_role:              Style_Color_Role,
	surface_visible:        bool,
	selected:               Style_Transform,
	hovered:                Style_Transform,
	pressed:                Style_Transform,
	disabled:               Style_Transform,
	selected_indicator:     Button_Indicator,
	selected_indicator_role: Style_Color_Role,
	focus_indicator_mode:   Focus_Indicator_Mode,
	focus_role:             Style_Color_Role,
	semantic_active_role:   Style_Color_Role,
	rest_surface:           Button_Surface_Treatment,
	pressed_surface:        Button_Surface_Treatment,
	// Source-compatible hover-only policy. New code should configure the
	// per-state, per-property state_transitions table instead.
	hover_fill_transition:  Style_Transition,
	focused:                Style_Transform,
	state_visuals:          Button_State_Visuals,
	state_transitions:      Button_State_Transitions,
	outline:                Button_Outline,
}

Button_Recipe_Set :: struct {
	recipes: [BUTTON_VARIANT_COUNT]Button_Recipe,
}

Button_Indicator :: enum { None, Underline }
Focus_Indicator_Mode :: enum { Always, Keyboard_Only }
Button_Focus_Indicator_Mode :: Focus_Indicator_Mode

// Preserve the pre-existing ordinal values; focus is appended to the public
// state set rather than shifting the established control-state discriminants.
Style_Control_State :: enum { Selected, Hovered, Pressed, Disabled, Focused }
Style_Control_States :: distinct bit_set[Style_Control_State; u8]

// Button aliases preserve the original public names while keeping the shared
// transform vocabulary independent of any one built-in control.
Style_Button_State :: Style_Control_State
Style_Button_States :: Style_Control_States

Button_Visual_State :: struct {
	selected: bool,
	hovered:  bool,
	pressed:  bool,
	disabled: bool,
	focused:  bool,
}

// Button_State_Visual supplies optional decorative targets for one interaction
// state. Translation affects paint presentation only; layout, hit testing, and
// accessibility geometry remain tied to the logical Button bounds.
Button_State_Visual :: struct {
	opacity: f64,
	translation: Motion_Vector2,
	has_opacity: bool,
	has_translation: bool,
}

Button_State_Visuals :: struct {
	focused: Button_State_Visual,
	selected: Button_State_Visual,
	hovered: Button_State_Visual,
	pressed: Button_State_Visual,
	disabled: Button_State_Visual,
}

// Responses are configured independently for fill, opacity, and translation.
Button_Property_Transitions :: struct {
	surface: Style_Transition,
	opacity: Style_Transition,
	translation: Style_Transition,
}

// Each entry applies when that state changes. Disabled state can opt into
// motion; omitted/default zero-duration policies are unspecified, while an
// explicit `.Immediate` policy snaps and masks lower-precedence state policies.
Button_State_Transitions :: struct {
	focused: Button_Property_Transitions,
	selected: Button_Property_Transitions,
	hovered: Button_Property_Transitions,
	pressed: Button_Property_Transitions,
	disabled: Button_Property_Transitions,
}

// Resolved outputs are small renderer-facing values, not widget state.
Button_Resolved_Style :: struct {
	shape:                  Surface_Shape,
	material:                Material_ID,
	physical_height:         f32,
	surface:                 Color,
	text:                    Color,
	focus:                   Color,
	semantic_active:         Color,
	selected_indicator:      Button_Indicator,
	selected_indicator_color: Color,
	focus_indicator_mode:    Focus_Indicator_Mode,
	applied_transforms:      Style_Control_States,
	outline: Paint_Stroke,
}

// Style_Provenance retains semantic inputs, not duplicated theme data. Token
// IDs and role-to-value mapping are derived from the immutable theme while an
// inspector query is formatted. Optional authored names/alias edges are kept
// as lightweight theme metadata; source spans remain compiler-only.
Style_Provenance :: struct {
	theme:          Style_Theme_ID,
	accent:         Style_Accent,
	variant:        u8,
	look:           Button_Look_Index,
	state_bits:     u8,
	accessibility_bits: u8,
	drop_target_on: bool,
	surface_signature: u64,
	control_signature: u64,
}

Computed_Style_Family :: enum { Button, Checkbox, Slider, Text_Field, Scrollbar, Semantic_Surface }

Computed_Style_Payload :: union #no_nil {
	Button_Resolved_Style,
	Checkbox_Resolved_Style,
	Slider_Resolved_Style,
	Text_Field_Resolved_Style,
	Scrollbar_Resolved_Style,
	Semantic_Surface_Resolved_Style,
}

// Computed_Style entries live in Runtime side storage keyed by Node_ID so
// resolved values do not consume the retained Node byte budget.
Computed_Style :: struct {
	family:       Computed_Style_Family,
	payload:      Computed_Style_Payload,
	dependencies: Style_Domains,
	generations:  Style_Generations,
	provenance:   Style_Provenance,
	valid:        bool,
}

DEFAULT_BUTTON_RECIPES :: Button_Recipe_Set{recipes={
	int(Button_Variant.Default) = {
		defined=true, surface_role=.Subtle_Surface, text_role=.Text, surface_visible=true,
		selected=Style_Transform{surface_role=.Accent, surface_mix=0.24},
		// The neutral Surface and Subtle_Surface roles can be nearly identical
		// in a theme, making the hover state appear to disappear. A restrained
		// accent tint stays visible without turning an ordinary button primary.
		hovered=Style_Transform{surface_role=.Accent_Hover, surface_mix=0.18},
		pressed=Style_Transform{surface_role=.Border, surface_mix=0.45},
		disabled=Style_Transform{surface_role=.Surface, surface_mix=1, text_role=.Muted_Text, text_mix=1},
		selected_indicator_role=.Text,
		focus_role=.Focus, semantic_active_role=.Semantic_Focus,
	},
	int(Button_Variant.Primary) = {
		defined=true, surface_role=.Accent, text_role=.Accent_Text, surface_visible=true,
		selected=Style_Transform{surface_role=.Accent_Hover, surface_mix=0.35},
		hovered=Style_Transform{surface_role=.Accent_Hover, surface_mix=1},
		pressed=Style_Transform{surface_role=.Accent_Pressed, surface_mix=1},
		disabled=Style_Transform{surface_role=.Subtle_Surface, surface_mix=1, text_role=.Muted_Text, text_mix=1},
		selected_indicator_role=.Text,
		focus_role=.Focus, semantic_active_role=.Semantic_Focus,
	},
	int(Button_Variant.Toolbar) = {
		defined=true, surface_role=.Surface, text_role=.Text, surface_visible=true,
		selected=Style_Transform{surface_role=.Accent, surface_mix=0.22},
		hovered=Style_Transform{surface_role=.Subtle_Surface, surface_mix=0.70},
		pressed=Style_Transform{surface_role=.Border, surface_mix=0.55},
		disabled=Style_Transform{surface_role=.Window_Background, surface_mix=1, text_role=.Muted_Text, text_mix=1},
		selected_indicator_role=.Text,
		focus_role=.Focus, semantic_active_role=.Semantic_Focus,
	},
	int(Button_Variant.Quiet) = {
		defined=true, surface_role=.Subtle_Surface, text_role=.Muted_Text, surface_visible=false,
		selected=Style_Transform{surface_role=.Accent, surface_mix=0.18},
		hovered=Style_Transform{surface_role=.Subtle_Surface, surface_mix=1, text_role=.Text, text_mix=0.45},
		pressed=Style_Transform{surface_role=.Border, surface_mix=1},
		disabled=Style_Transform{text_role=.Muted_Text, text_mix=1},
		selected_indicator_role=.Text,
		focus_role=.Focus, semantic_active_role=.Semantic_Focus,
	},
	int(Button_Variant.Tab) = {
		defined=true, surface_role=.Subtle_Surface, text_role=.Muted_Text, surface_visible=false,
		selected=Style_Transform{surface_role=.Subtle_Surface, surface_mix=1, text_role=.Text, text_mix=1},
		hovered=Style_Transform{surface_role=.Subtle_Surface, surface_mix=0.55, text_role=.Text, text_mix=0.45},
		pressed=Style_Transform{surface_role=.Border, surface_mix=0.4},
		disabled=Style_Transform{text_role=.Muted_Text, text_mix=1},
		selected_indicator=.Underline,
		selected_indicator_role=.Text,
		focus_indicator_mode=.Keyboard_Only,
		focus_role=.Focus, semantic_active_role=.Semantic_Focus,
	},
	int(Button_Variant.Danger) = {
		defined=true, surface_role=.Danger, text_role=.Danger, surface_visible=false,
		hovered=Style_Transform{surface_role=.Danger, surface_mix=0.3, text_role=.Accent_Text, text_mix=1},
		pressed=Style_Transform{surface_role=.Danger, surface_mix=1, text_role=.Accent_Text, text_mix=1},
		disabled=Style_Transform{surface_role=.Subtle_Surface, surface_mix=1, text_role=.Muted_Text, text_mix=1},
		focus_role=.Focus, semantic_active_role=.Semantic_Focus,
	},
}}

// A registered theme is immutable and retained once per Runtime. Nodes carry
// only the compact ID through Style_Environment, not a copy of this palette.
// Control_Metric provides a preferred intrinsic height, a minimum target
// height, and vertical content padding. These are separate inputs: the
// preferred height is a theme default, the minimum target protects ordinary
// controls, and measured text plus padding may require more room. Explicit
// Layout_Style dimensions remain an application override.
Control_Metric :: struct {
	preferred_height: f32,
	minimum_hit_height: f32,
	content_padding_y: f32,
}

Control_Metrics :: struct {
	defined: bool,
	button: Control_Metric,
	checkbox: Control_Metric,
	slider: Control_Metric,
	text_field: Control_Metric,
}

Control_Metric_Kind :: enum { Button, Checkbox, Slider, Text_Field }

DEFAULT_CONTROL_METRICS :: Control_Metrics{
	defined=true,
	button=Control_Metric{preferred_height=32, minimum_hit_height=32, content_padding_y=4},
	checkbox=Control_Metric{preferred_height=28, minimum_hit_height=32, content_padding_y=4},
	slider=Control_Metric{preferred_height=44, minimum_hit_height=32, content_padding_y=12},
	text_field=Control_Metric{preferred_height=28, minimum_hit_height=32, content_padding_y=4},
}

Style_Theme :: struct {
	colors:                 [STYLE_COLOR_ROLE_COUNT]Color,
	font_families:          [Font_Role]Font_Family_ID,
	button_recipes:         Button_Recipe_Set,
	// Recipes for looks that components and the application own. A look without
	// an entry keeps the recipe it was declared with.
	button_looks:           []Button_Look_Override,
	checkbox_recipe:        Checkbox_Recipe,
	slider_recipe:          Slider_Recipe,
	text_field_recipe:      Text_Field_Recipe,
	scrollbar_recipe:       Scrollbar_Recipe,
	control_metrics:        Control_Metrics,
	motion_policy:          Motion_Theme_Policy,
	color_tokens:           []Color,
	length_tokens:          []Style_Length,
	core_color_tokens:      [STYLE_COLOR_ROLE_COUNT]Style_Color_Token_ID,
	extension_color_roles:  []Style_Extension_Color_Role_Binding,
	extension_length_roles: []Style_Extension_Length_Role_Binding,
	color_token_provenance:  []Style_Token_Provenance,
	length_token_provenance: []Style_Token_Provenance,
	extension_color_role_provenance: []Style_Extension_Color_Role_Provenance,
	extension_length_role_provenance: []Style_Extension_Length_Role_Provenance,
}

DEFAULT_STYLE_THEME :: Style_Theme{colors={
	Color{0.055, 0.065, 0.09, 1},
	Color{0.08, 0.095, 0.13, 1},
	Color{0.08, 0.10, 0.14, 1},
	Color{0.04, 0.05, 0.07, 1},
	Color{0.88, 0.91, 0.96, 1},
	Color{0.57, 0.63, 0.74, 1},
	Color{0.27, 0.48, 0.70, 1},
	Color{0.33, 0.57, 0.80, 1},
	Color{0.36, 0.62, 0.86, 1},
	Color{0.94, 0.97, 1, 1},
	Color{0.20, 0.42, 0.78, 0.45},
	Color{0.76, 0.86, 1, 1},
	Color{0.12, 0.78, 0.82, 1},
	Color{0.20, 0.24, 0.31, 1},
	Color{0.55, 0.18, 0.20, 1},
	Color{0.17, 0.39, 0.34, 1},
	Color{0.08, 0.10, 0.14, 1},
	Color{0.38, 0.48, 0.62, 1},
}, button_recipes=DEFAULT_BUTTON_RECIPES, checkbox_recipe=DEFAULT_CHECKBOX_RECIPE, slider_recipe=DEFAULT_SLIDER_RECIPE, text_field_recipe=DEFAULT_TEXT_FIELD_RECIPE, scrollbar_recipe=DEFAULT_SCROLLBAR_RECIPE, control_metrics=DEFAULT_CONTROL_METRICS, motion_policy=DEFAULT_MOTION_THEME_POLICY}

DEFAULT_STYLE_THEME_ID :: Style_Theme_ID(1)

// Style_Environment contains intentionally subtree-wide presentation inputs.
// Zero values in a pushed environment mean "inherit"; accessibility_set
// distinguishes an explicit all-disabled preference value from inheritance.
// text_scale is the normalized user/host text scaling input.
Style_Environment :: struct {
	theme: Style_Theme_ID,
	density: f32,
	text_scale: f32,
	accent: Style_Accent,
	accessibility: Accessibility_Appearance_Preferences,
	accessibility_set: bool,
}

// Style_Appearance_Revision is an exact snapshot of the resolved style inputs
// that can change visual output. It is stable while those inputs and the
// selected theme contents are unchanged. Applications can compare it for
// equality in their own appearance-dependent caches; it is not an ordered
// counter, is local to one Runtime, and must not replace a keyed region's
// logical content revision.
Style_Appearance_Revision :: struct {
	theme: Style_Theme_ID,
	theme_generation: u64,
	density: f32,
	text_scale: f32,
	accent: Style_Accent,
	accessibility: Accessibility_Appearance_Preferences,
	color_scheme: Color_Scheme,
}

// Description keeps only the compact, frequently hashed style values here;
// accessibility preferences travel beside it in Pending_Item and are retained
// on Node so the per-description size budget remains stable.
Style_Environment_Core :: struct {
	theme: Style_Theme_ID,
	density: f32,
	text_scale: f32,
	accent: Style_Accent,
}

DEFAULT_STYLE_ENVIRONMENT :: Style_Environment{
	theme=DEFAULT_STYLE_THEME_ID,
	density=1,
	text_scale=1,
	accessibility_set=true,
}

Style_Environment_Scope :: struct {
	runtime: ^Runtime,
	previous: Style_Environment,
	depth: int,
	active: bool,
}

Style_Domain :: enum {
	Metrics,
	Typography,
	Paint,
	Material,
}

Style_Domains :: distinct bit_set[Style_Domain; u8]

// Generations are local to a retained node. A scope change advances only the
// nodes whose inherited environment changed, leaving sibling caches intact.
// u32 keeps retained-node growth bounded; reconciliation invalidates a style
// cache if a counter wraps before its generation can be reused.
Style_Generations :: struct {
	metrics:    u32,
	typography: u32,
	paint:      u32,
	material:   u32,
}

// Text_Style controls typography and single-line overflow independently from
// Layout_Style. Font weight is an OpenType `wght` user coordinate; 400 is the
// default regular face. Wrap remains the backwards-compatible default.
Text_Style :: struct {
	font_weight: f32,
	// font_size is a logical-unit override. Zero preserves the default text
	// size; Style_Environment.text_scale is applied to either value.
	font_size:   f32,
	overflow:    Text_Overflow,
	slant:       Text_Slant,
}

// Text_Slant requests an authentic face from the selected family. Missing
// style faces fall back to the family's upright stack; Alicorn does not fake
// italic or oblique glyphs.
Text_Slant :: enum u8 {
	Upright,
	Italic,
	Oblique,
}

// Text_Selection_Background controls the vertical extent of retained text
// selection paint. Fill_Node_When_Single_Line is for editors whose individual
// source rows occupy taller nodes than the shaped glyph line; it preserves the
// shaped horizontal selection while filling that row's node bounds.
Text_Selection_Background :: enum u8 {
	Shaped_Line,
	Fill_Node_When_Single_Line,
}

FONT_WEIGHT_REGULAR :: f32(400)
FONT_WEIGHT_MEDIUM :: f32(500)
FONT_WEIGHT_SEMIBOLD :: f32(600)
FONT_WEIGHT_BOLD :: f32(700)

DEFAULT_TEXT_STYLE :: Text_Style{font_weight=FONT_WEIGHT_REGULAR}
// Button labels are single-line controls by default. Callers that intentionally
// need a multiline button can opt into Text_Overflow.Wrap explicitly.
DEFAULT_BUTTON_TEXT_STYLE :: Text_Style{font_weight=FONT_WEIGHT_REGULAR, overflow=.Ellipsis}

Button_State :: struct {
	selected: bool,
	disabled: bool,
	// Deprecated compatibility flag. New code should use Button_Variant.Quiet.
	quiet:    bool,
}

// Control_Change is the result of a controlled widget. The application owns
// the value and should store `value` when `changed` is true.
Control_Change_Bool :: struct {
	value:   bool,
	changed: bool,
}

Control_Change_F32 :: struct {
	value:   f32,
	changed: bool,
	// activated distinguishes a user-produced value from initial range
	// normalization, which can make changed true during an ordinary description.
	activated: bool,
}

// Text_Composition is transient interaction state owned by one retained text
// field. Its text is an owned copy of the platform preedit string and is never
// silently written into the application's committed value. The replacement
// positions are captured when composition begins so repeated platform updates
// continue to edit the same committed selection until a commit arrives.
Text_Composition :: struct {
	active:          bool,
	text:            string,
	selection_start: int,
	selection_end:   int,
	replace_anchor:  Text_Position,
	replace_focus:   Text_Position,
}

Text_Change :: struct {
	node: Node_ID,
	text: string,
	changed: bool,
}

// Text_Input_Area is the native platform's candidate-window anchor in logical
// client coordinates. cursor_x is relative to rect.x, matching SDL's input
// area contract while remaining independent of any particular widget kind.
Text_Input_Area :: struct {
	rect: Rect,
	cursor_x: f32,
}

Dirty_Stage :: enum {
	Description,
	Measure,
	Layout,
	Paint,
	Composite,
}

Dirty_Stages :: distinct bit_set[Dirty_Stage; u8]

dirty_has :: proc(dirty: Dirty_Stages, stage: Dirty_Stage) -> bool {
	return stage in dirty
}

dirty_set :: proc(dirty: ^Dirty_Stages, stage: Dirty_Stage, value: bool) {
	if value { dirty^ += {stage} } else { dirty^ -= {stage} }
}

Runtime_Stage :: enum {
	Description,
	Reconcile,
	Measure,
	Layout,
	Paint,
	Composite,
}

Runtime_Allocation_Stats :: struct {
	persistent_alloc_calls:          u64,
	persistent_free_calls:           u64,
	persistent_requested_bytes_live: i64,
	persistent_requested_bytes_peak: i64,
	scratch_alloc_calls:             u64,
	scratch_requested_bytes_epoch:   u64,
	scratch_requested_bytes_peak:    u64,
	scratch_resets:                  u64,
}

Runtime_Config :: struct {
	persistent_allocator:      mem.Allocator,
	scratch_backing_allocator: mem.Allocator,
	trace_capacity:            int,
	allocation_stats:          ^Runtime_Allocation_Stats,
}

// Application_Mutation_Diagnostics is compile-time empty unless an Odin debug
// build enables ALICORN_APP_MUTATION_DIAGNOSTICS. The app reports its own
// mutation domains; Alicorn only checks whether the matching UI work was
// explicitly requested.
APP_MUTATION_DIAGNOSTICS_ENABLED :: ODIN_DEBUG && #config(ALICORN_APP_MUTATION_DIAGNOSTICS, false)

// Region index validation is an opt-in test/dev cross-check. It is never
// compiled into normal builds and is never run on the invalidation hot path.
REGION_INDEX_VALIDATION_ENABLED :: ODIN_DEBUG && #config(ALICORN_REGION_INDEX_VALIDATION, false)

// DESCRIPTION_REUSE_ENABLED gates the issue #229 phase 2 exact description
// reuse fast path (and its exact structure-sequence gate) in reconcile.
// It is enabled by default. Building with
// `-define:ALICORN_DESCRIPTION_REUSE=0` reproduces the pre-phase-2
// copy-everything path from the same source, which is how the validation
// record takes paired before/after measurements and how a suspected
// stale-reuse defect can be bisected without reverting code. The define takes
// 1 (enabled) or 0 (disabled).
DESCRIPTION_REUSE_ENABLED :: #config(ALICORN_DESCRIPTION_REUSE, 1) == 1

Application_Mutation_Impact :: enum {
	Background,
	Description,
	Presentation,
}

when APP_MUTATION_DIAGNOSTICS_ENABLED {
	Application_Mutation_Entry :: struct {
		id: u64,
		domain: string,
		impact: Application_Mutation_Impact,
		before_revision: u64,
		reason: string,
		description_requested: bool,
		presentation_requested: bool,
		cause: Cause_Context,
	}

	Application_Mutation_Tracking :: struct {
		entries: [dynamic]Application_Mutation_Entry,
		sequence: u64,
	}

	Application_Mutation_Scope :: struct {
		runtime: ^Runtime,
		id: u64,
		cause_scope: Cause_Scope,
		active: bool,
	}
} else {
	Application_Mutation_Tracking :: struct {}
	Application_Mutation_Scope :: struct {}
}

Description :: struct {
	id:          Node_ID,
	parent:      Node_ID,
	site:        Source_Site,
	key:         string,
	explicit_key: bool,
	identity_key_kind: u8,
	identity_key_pair: UI_Key_Pair,
	kind:        Node_Kind,
	label:       string,
	text:        string,
	tooltip_text: string,
	tooltip_delay_ms: u32,
	icon_id: Icon_ID,
	text_paint_spans: []Text_Paint_Span,
	text_style_spans: []Text_Style_Span,
	font:        Font_Role,
	text_style:  Text_Style,
	style_environment: Style_Environment_Core,
	style_scope_boundary: bool,
	layout_boundary_axes: Layout_Axes,
	adaptive_owner: bool,
	adaptive_alternative: bool,
	adaptive_min_width: f32,
	button_content_style: Button_Content_Style,
	button_variant: Button_Variant,
	button_presentation: Button_Presentation,
	button_look: Button_Look_Index,
	style:       Layout_Style,
	grid_row: u16,
	grid_column: u16,
	grid_row_span: u16,
	grid_column_span: u16,
	grid_item: bool,
	grid_align_x, grid_align_y: Grid_Item_Alignment,
	context_menu_bounds: Rect,
	placement: Positioned_Placement,
	color:       Color,
	paint_background: bool,
	// True when color came from a semantic theme role rather than an explicit
	// caller color. Text uses Text; an implicit Root background uses
	// Window_Background. Paint-only theme replacement recomputes it in place.
	color_theme_resolved: bool,
	paint_value: u64,
	control_value: f32,
	control_minimum: f32,
	control_maximum: f32,
	control_step: f32,
	region_revision: u64,
	region:      bool,
	focusable:   bool,
	text_input_target: bool,
	text_menu_suppressed: bool,
	text_field_focus_content: bool,
	text_interaction: bool,
	text_interaction_anchor: Text_Position,
	text_interaction_focus: Text_Position,
	text_interaction_show_caret: bool,
	text_selection_background: Text_Selection_Background,
	visual_row_text_node: Node_ID,
	visual_row_position: Text_Position,
	visual_row_color: Color,
	visual_row_enabled: bool,
	selected:    bool,
	semantic_id: Semantic_ID,
	drag_source_type: Drag_Type,
	drag_source_id: Semantic_ID,
	drop_target_type: Drag_Type,
	drop_target_id: Semantic_ID,
	drop_target_mode: Drop_Target_Mode,
	file_drag_paths: string, // joined by zero bytes; see drag_file
	file_drag_target: Canvas_Target_ID,
	disabled:    bool,
	identity_key: string,
	identity_key_u64: u64,
	identity_key_numeric: bool,
	surface_kind: GPU_Surface_Kind,
	surface_interaction: GPU_Surface_Interaction,
	surface_pixel_width: int,
	surface_pixel_height: int,
	surface_dpi_scale: f32,
	scroll_offset_y: f32,
	scroll_offset_x: f32,
	scroll_content_height: f32,
	scroll_content_height_auto: bool,
	scroll_content_width_auto: bool,
	scroll_viewport_height: f32,
	scroll_line_height: f32,
	scroll_content_width: f32,
	scroll_viewport_width: f32,
	scroll_line_width: f32,
	scroll_axes: Scroll_Axes,
	scroll_axis_behavior: Scroll_Axis_Behavior,
	scrollbar_policy: Scrollbar_Policy,
	// Optional namespaced thumb color role for this Scroll_Region. Zero uses
	// the active theme's Scrollbar_Recipe.
	scrollbar_thumb_role: Style_Extension_Color_Role_ID,
	split_axis: Split_Axis,
	split_position: f32,
	split_min_first: f32,
	split_min_second: f32,
	split_owner: Node_ID,
	split_handle_size: f32,
	split_hit_size: f32,
	// The logical scroll position remains authoritative for application state
	// and scrollbar calculations. Virtualized lists use this residual offset
	// to place only the realized rows after preceding rows were omitted.
	layout_scroll_offset_y: f32,
	layout_scroll_offset_x: f32,
}

Pending_Kind :: enum {
	Description,
	Reuse_Subtree,
}

Pending_Item :: struct {
	kind:        Pending_Kind,
	description: Description,
	subtree:     Node_ID,
	region_appearance_revision: Style_Appearance_Revision,
	semantic_surface_style: Semantic_Surface_Style,
	pointer_hit_shape: Pointer_Hit_Shape,
	visual_part: Visual_Part_Style,
	semantic:    Semantic_Descriptor,
	accessibility: Accessibility_Appearance_Preferences,
	grid_columns: []Grid_Track,
	grid_rows: []Grid_Track,
	grid_gap_x, grid_gap_y: f32,
}

// Applied_Structure_Entry is the order-sensitive (kind, id, parent) sequence of
// the last reconciled description pass. Issue #229 phase 2 compares it against
// the current pass with exact equality; a match proves the desired child lists
// and top-level roots are byte-for-byte what reconciliation already committed,
// so the structure diff can be skipped without hashing.
Applied_Structure_Entry :: struct {
	kind:   Pending_Kind,
	id:     Node_ID,
	parent: Node_ID,
}

// Percentage width relationships live in an optional sparse Runtime sidecar.
// Ordinary retained Nodes and Pending_Items pay no per-node field cost.
Percent_Width_Declaration :: struct {
	parent: Node_ID,
	fraction: f32,
}

Percent_Width_Dependency :: struct {
	parent: Node_ID,
	fraction: f32,
	layout_hash_base: u64,
	measure_input_hash_base: u64,
	measure_input_has_width: bool,
	parent_invalid_reported: bool,
}

// This record is retained per UI node; keep low-cardinality state enums compact.
Node :: struct {
	id:          Node_ID,
	parent:      Node_ID,
	children:    [dynamic]Node_ID,
	site:        Source_Site,
	key:         string,
	explicit_key: bool,
	kind:        Node_Kind,
	label:       string,
	text:        string,
	tooltip_text: string,
	tooltip_delay_ms: u32,
	icon_id: Icon_ID,
	text_paint_spans: [dynamic]Text_Paint_Span,
	text_style_spans: [dynamic]Text_Style_Span,
	font:        Font_Role,
	text_style:  Text_Style,
	style_environment: Style_Environment,
	style_scope_boundary: bool,
	layout_boundary_axes: Layout_Axes,
	adaptive_owner: bool,
	adaptive_alternative: bool,
	adaptive_min_width: f32,
	adaptive_available_width: f32,
	adaptive_selected_alternative: Node_ID,
	adaptive_selection_reason: Adaptive_Selection_Reason,
	style_generations: Style_Generations,
	button_content_style: Button_Content_Style,
	button_variant: Button_Variant,
	button_presentation: Button_Presentation,
	button_look: Button_Look_Index,
	style:       Layout_Style,
	grid_configuration_hash: u64,
	grid_columns: [dynamic]Grid_Track,
	grid_rows: [dynamic]Grid_Track,
	grid_gap_x, grid_gap_y: f32,
	grid_work_units: u64,
	grid_row: u16,
	grid_column: u16,
	grid_row_span: u16,
	grid_column_span: u16,
	grid_item: bool,
	grid_align_x, grid_align_y: Grid_Item_Alignment,
	context_menu_bounds: Rect,
	placement: Positioned_Placement,
	color:       Color,
	paint_background: bool,
	// Provenance for description-resolved semantic color: Text uses Text and an
	// implicit Root background uses Window_Background. Paint-only theme
	// replacement recomputes color from the retained environment when set.
	color_theme_resolved: bool,
	paint_value: u64,
	control_value: f32,
	control_minimum: f32,
	control_maximum: f32,
	control_step: f32,
	region_revision: u64,
	region:      bool,
	region_cached: bool,
	focusable:   bool,
	text_input_target: bool,
	text_menu_suppressed: bool,
	text_field_focus_content: bool,
	text_input_target_suspended: bool,
	text_interaction: bool,
	text_interaction_anchor: Text_Position,
	text_interaction_focus: Text_Position,
	text_interaction_show_caret: bool,
	text_selection_background: Text_Selection_Background,
	visual_row_text_node: Node_ID,
	visual_row_position: Text_Position,
	visual_row_color: Color,
	visual_row_enabled: bool,
	text_input_area: Text_Input_Area,
	text_input_area_set: bool,
	disabled:    bool,
	active:      bool,
	present:     bool,
	hovered:     bool,
	pressed:     bool,
	selected:    bool,
	semantic_id: Semantic_ID,
	drag_source_type: Drag_Type,
	drag_source_id: Semantic_ID,
	drop_target_type: Drag_Type,
	drop_target_id: Semantic_ID,
	drop_target_mode: Drop_Target_Mode,
	drop_position: Drop_Position,
	semantic_active: bool,
	last_consumed_activation: u64,
	control_pending: bool,
	control_pending_value: f32,
	caret:       Text_Position,
	selection_anchor: Text_Position,
	selection_focus:  Text_Position,
	local_counter: int,
	identity_key: string,
	identity_key_u64: u64,
	identity_key_numeric: bool,
	identity_key_kind: u8,
	identity_key_pair: UI_Key_Pair,
	surface_kind: GPU_Surface_Kind,
	surface_interaction: GPU_Surface_Interaction,
	surface_pixel_width: int,
	surface_pixel_height: int,
	surface_dpi_scale: f32,
	scroll_offset_y: f32,
	scroll_offset_x: f32,
	layout_scroll_offset_y: f32,
	layout_scroll_offset_x: f32,
	scroll_content_height: f32,
	scroll_content_height_auto: bool,
	scroll_content_width_auto: bool,
	scroll_viewport_height: f32,
	scroll_line_height: f32,
	scroll_content_width: f32,
	scroll_viewport_width: f32,
	scroll_line_width: f32,
	scroll_axes: Scroll_Axes,
	scroll_axis_behavior: Scroll_Axis_Behavior,
	scrollbar_policy: Scrollbar_Policy,
	scrollbar_thumb_role: Style_Extension_Color_Role_ID,
	scrollbar_vertical_visible: bool,
	scrollbar_horizontal_visible: bool,
	scroll_viewport_bounds: Rect,
	scroll_geometry_resolved: bool,
	scrollbar_vertical_track: Rect,
	scrollbar_vertical_thumb: Rect,
	scrollbar_horizontal_track: Rect,
	scrollbar_horizontal_thumb: Rect,
	split_axis: Split_Axis,
	split_position: f32,
	// Preserve the requested extent when current constraints temporarily clamp it.
	split_preferred_position: f32,
	split_min_first: f32,
	split_min_second: f32,
	split_owner: Node_ID,
	split_handle_size: f32,
	split_hit_size: f32,
	split_drag_start_position: f32,
	split_drag_start_coordinate: f32,
	split_dragging: bool,
	surface_payload_revision: GPU_Surface_Update_Revision,
	surface_samples: [dynamic]f32,
	surface_geometry_active: bool,
	surface_segments: [dynamic]GPU_Surface_Line_Segment,
	surface_circles: [dynamic]GPU_Surface_Filled_Circle,
	surface_rectangles: [dynamic]GPU_Surface_Filled_Rectangle,
	bounds:      Rect,
	hit_bounds:  Rect,
	clip:        Rect,
	dirty:       Dirty_Stages,
	last_reason: string,
	description_hash: u64,
	layout_hash: u64,
	paint_hash: u64,
	// semantic_published records that the last applied description published a
	// semantic entity for this node. It guards the issue #229 description-reuse
	// fast path: a node that may own an entity can never skip the semantic
	// removal/repair tail, because the semantic descriptor is not part of the
	// retained visual description.
	semantic_published: bool,
	// semantic_parent_implicit records that the last full semantic sync
	// resolved this node's semantic parent from its visual ancestors rather
	// than from an explicit parent or collection (#284).
	semantic_parent_implicit: bool,
	// has_semantic_surface / has_visual_part mirror the optional style sidecar
	// maps so the reuse gate can skip their lookups for the ordinary node.
	has_semantic_surface: bool,
	has_visual_part: bool,
	text_run:  Text_Run,
	text_run_valid: bool,
	text_run_generation: u64,
	text_run_handle_generation: u64,
	composition: Text_Composition,
	composition_run: Text_Run,
	composition_run_valid: bool,
	composition_run_generation: u64,
	composition_run_handle_generation: u64,
	paint:       [dynamic]Paint_Command,
	surface_resource_generation: u64,
	display_index: int,
	// The commands in paint that form a button's focus outline. Composition
	// repeats them after the button's children, which would otherwise cover them.
	focus_paint_first, focus_paint_count: int,
	measure_queued: bool,
	measure_queue_generation: u64,
	paint_queued: bool,
	layout_root_queued: bool,
}

Cause_Kind :: enum {
	None,
	Pointer,
	Keyboard,
	Text_Input,
	Text_Composition,
	Scroll,
	Native_Command,
	Async_Wake,
	Scheduled_Wake,
	Application,
	Host_Event,
}

// Action_ID identifies an application-owned operation independently of the
// input path that invoked it. Zero is reserved for events without an action.
Action_ID :: distinct u32

// Semantic_ID names an application entity independently from any retained
// node that happens to present it. Namespace separates domains whose numeric
// values may overlap; namespace zero is reserved for "no semantic entity".
Semantic_ID :: struct {
	namespace: u64,
	value:     u64,
}

Semantic_Focus_State :: struct {
	id:            Semantic_ID,
	owner:         Node_ID,
	realized_node: Node_ID,
}

// Restore_Token identifies one application-owned intent during this Runtime's
// lifetime. It is not durable state and must never be saved across Runtime
// destruction.
Restore_Token :: distinct u64
RESTORE_TOKEN_NONE :: Restore_Token(0)

Restore_Control :: enum {
	Split,
	Scroll,
	Semantic_Focus,
}

// Requested and Deferred are in-progress states. Every request ends in exactly
// one of Applied, Clamped, Cancelled, or Superseded.
Restore_Outcome :: enum {
	None,
	Requested,
	Deferred,
	Applied,
	Clamped,
	Cancelled,
	Superseded,
}

Restore_Reason :: enum {
	None,
	Awaiting_Layout,
	Awaiting_Corrective_Description,
	Resolved,
	Constrained,
	Invalid_Value,
	User_Interaction,
	Newer_Request,
	Target_Retired,
	Owner_Unavailable,
	Owner_Mismatch,
	Application_Cancelled,
}

Restore_Value :: struct {
	x, y: f32,
}

Split_Restore_Request :: struct {
	token: Restore_Token,
	preferred_position: f32,
}

Scroll_Restore_Request :: struct {
	token: Restore_Token,
	offset_x, offset_y: f32,
}

Restore_Control_State :: struct {
	token: Restore_Token,
	control: Restore_Control,
	outcome: Restore_Outcome,
	reason: Restore_Reason,
	requested: Restore_Value,
	preferred: Restore_Value,
	resolved: Restore_Value,
	described: Restore_Value,
	described_viewport: Restore_Value,
	semantic_id: Semantic_ID,
	realized_node: Node_ID,
	layout_generation: u64,
	awaiting_description: bool,
}

Restore_Target :: struct {
	control: Restore_Control,
	node: Node_ID,
}

Restore_Report :: struct {
	target: Node_ID,
	state: Restore_Control_State,
}

RESTORE_REPORT_CAPACITY :: 64

Action_Descriptor :: struct {
	id:    Action_ID,
	name:  string,
	label: string,
}

// Action state is explicit application data. Updating it has no observable
// side effects; applications publish it when their state changes.
Action_State :: struct {
	enabled: bool,
	checked: bool,
}

Context_Menu_State :: struct {
	open: bool,
	dismissed: bool,
	described: bool,
	pointer_consumed: bool,
	focus_initial_pending: bool,
	anchor: Rect,
	panel_bounds: Rect,
	restore_focus: Node_ID,
	overlay: Node_ID,
	panel: Node_ID,
	preferred_width: f32,
	item_height: f32,
	separator_height: f32,
	padding: f32,
	content_height: f32,
	item_index: int,
	activation_action: Action_ID,
	pending_start: int,
	// environment_owner is the control whose theme the menu wears. environment is
	// the last one found for it.
	environment_owner: Node_ID,
	environment: Style_Environment,
	environment_known: bool,
	// outer_environment is restored when the application closes the menu's scope.
	outer_environment: Style_Environment,
	outer_environment_set: bool,
}

Context_Menu_Key :: enum {
	Other,
	Up,
	Down,
	Home,
	End,
	Activate,
	Cancel,
}

NOTICE_QUEUE_CAPACITY :: 4
NOTICE_ACTION_CAPACITY :: 3
NOTICE_ACTION_EVENT_CAPACITY :: NOTICE_QUEUE_CAPACITY * NOTICE_ACTION_CAPACITY
NOTICE_ID_MAX_BYTES :: 96
NOTICE_TITLE_MAX_BYTES :: 128
NOTICE_MESSAGE_MAX_BYTES :: 512
NOTICE_DETAILS_MAX_BYTES :: 1024
NOTICE_ACTION_LABEL_MAX_BYTES :: 64

Notice_Handle :: distinct u64

Notice_Severity :: enum { Info, Success, Warning, Error }
Notice_Lifetime :: enum { Transient, Persistent }
Notice_Placement :: enum { Toast, Contextual }

Notice_Action :: struct {
	id: Action_ID,
	label: string,
}

Notice_Presentation_Event_Kind :: enum { None, Dismiss, Action }

Notice_Presentation_Event :: struct {
	kind: Notice_Presentation_Event_Kind,
	action: Action_ID,
}

// Notice_Presentation_View is borrowed for one synchronous presentation
// callback. Its strings and action labels remain valid only until that callback
// returns. The callback describes notice contents inside Alicorn's positioned
// and semantic root; expiry, actions, and live-region announcements remain
// owned by the notice runtime.
Notice_Presentation_View :: struct {
	handle: Notice_Handle,
	id: string,
	title: string,
	message: string,
	details: string,
	severity: Notice_Severity,
	lifetime: Notice_Lifetime,
	placement: Notice_Placement,
	anchor: Node_ID,
	action_count: int,
	actions: [NOTICE_ACTION_CAPACITY]Notice_Action,
}

Notice_Presentation_Proc :: proc(
	state: rawptr,
	ui: ^UI,
	notice: Notice_Presentation_View,
) -> Notice_Presentation_Event

// Notice is a bounded, application-authored notification request. The
// runtime copies all strings into inline storage when notice_post accepts it.
Notice :: struct {
	id: string,
	title: string,
	message: string,
	details: string,
	severity: Notice_Severity,
	lifetime: Notice_Lifetime,
	placement: Notice_Placement,
	anchor: Node_ID,
	actions: []Notice_Action,
	duration_ms: u32,
	// A zeroed environment keeps the runtime's standard notice appearance.
	// Nonzero fields are captured with the notice and applied to its card.
	style_environment: Style_Environment,
}

Notice_Action_Record :: struct {
	id: Action_ID,
	label: [NOTICE_ACTION_LABEL_MAX_BYTES]u8,
	label_length: int,
}

Notice_Record :: struct {
	handle: Notice_Handle,
	id: [NOTICE_ID_MAX_BYTES]u8,
	id_length: int,
	id_hash: u64,
	title: [NOTICE_TITLE_MAX_BYTES]u8,
	title_length: int,
	message: [NOTICE_MESSAGE_MAX_BYTES]u8,
	message_length: int,
	details: [NOTICE_DETAILS_MAX_BYTES]u8,
	details_length: int,
	severity: Notice_Severity,
	lifetime: Notice_Lifetime,
	placement: Notice_Placement,
	anchor: Node_ID,
	style_environment: Style_Environment,
	style_environment_set: bool,
	actions: [NOTICE_ACTION_CAPACITY]Notice_Action_Record,
	action_count: int,
	deadline_ns: u64,
	sequence: u64,
}

Notice_Action_Event :: struct {
	notice: Notice_Handle,
	notice_id_hash: u64,
	action: Action_ID,
}

Tooltip_State :: struct {
	target: Node_ID,
	deadline_ns: u64,
	visible: bool,
	run: Text_Run,
	run_ready: bool,
	run_generation: u64,
	part: Canvas_Target_ID, // of a canvas
}

Transient_Overlay_Kind :: enum {
	None,
	Drag_Preview,
	Tooltip,
}

Action_Entry :: struct {
	descriptor: Action_Descriptor,
	state:      Action_State,
	name_owned: bool,
	label_owned: bool,
}

Cause_Context :: struct {
	id: u64,
	kind: Cause_Kind,
	action_id: Action_ID,
}

Cause_Scope :: struct {
	previous: Cause_Context,
	cause: Cause_Context,
	clear_pointer_gesture: bool,
}

Trace_Kind :: enum {
	Cause,
	Action,
	Mutation,
	Pointer,
	Focus,
	Invalidation,
	Reconcile,
	Measure,
	Layout,
	Paint,
	Composite,
	Submit,
	Retire,
	Restore,
	Mutation_Diagnostic,
	Font_Diagnostic,
}

Trace_Layout_Reason_Kind :: enum u8 {
	None,
	Start,
	Propagate,
	Boundary_Stop,
	Boundary_Contains,
	Boundary_Fit_Content,
}

Trace_Layout_Reason :: struct {
	kind: Trace_Layout_Reason_Kind,
	origin: Node_ID,
	axes: Layout_Axes,
	remaining_axes: Layout_Axes,
	rejected_axis: Layout_Axis,
}

Trace_Event :: struct {
	sequence: u64,
	kind:     Trace_Kind,
	cause_id: u64,
	cause_kind: Cause_Kind,
	action_id: Action_ID,
	node:     Node_ID,
	reason:   string,
	reason_owned: bool,
	layout_reason: Trace_Layout_Reason,
}

Trace_Ring :: struct {
	events: [dynamic]Trace_Event,
	next:   int,
	count:  int,
	sequence: u64,
}

Frame_Stats :: struct {
	frame:             u64,
	frames_built:      u64,
	idle_frames:       u64,
	descriptions_emitted: u64,
	descriptions_reused:  u64,
	// Issue #229 phase 2: exact retained-description matches skip hashing,
	// copying, dirty marking, and measurement/layout/paint queueing. The
	// structure_sequence_matches counter counts description passes whose
	// emitted (id, parent) sequence matched the previous pass, so the
	// structure diff, retirement scan, and child-list reconciliation were
	// skipped with exact (non-hashed) evidence.
	descriptions_retained_match: u64,
	structure_sequence_matches: u64,
	// Application strings copied because a description delivered input, whose
	// handler may free them (#323). Zero for descriptions without input.
	described_strings_copied: u64,
	described_string_bytes_copied: u64,
	regions_skipped:   u64,
	retained_subtrees_reused: u64,
	nodes_created:     u64,
	nodes_retired:     u64,
	reconcile_nodes_visited: u64,
	layout_nodes_visited: u64,
	paint_nodes_visited: u64,
	composition_nodes_visited: u64,
	// Cumulative adaptive_presentation_nodes_visited counts descendants
	// inspected when a selected branch changes presentation state. It excludes
	// fast paths whose branch root already has the requested state.
	adaptive_presentation_nodes_visited: u64,
	// style_resolutions counts computed-style cache misses; style_cache_hits
	// counts retained values reused while rebuilding paint. Both are cumulative.
	style_resolutions: u64,
	style_cache_hits: u64,
	stage_visits:      [Runtime_Stage]u64,
	layout_updates:    u64,
	// Sparse column placement (issue #230, milestone 1) attributes work
	// avoided by dependency-bounded layout. passes counts placement passes
	// with a matching retained snapshot; suffix_skips counts leading siblings
	// skipped entirely after a main-axis size change; unchanged_skips counts
	// clean children whose placement was left untouched inside the suffix.
	layout_sparse_passes:          u64,
	layout_sparse_suffix_skips:    u64,
	layout_sparse_unchanged_skips: u64,
	measure_requests:  u64,
	measure_cache_hits: u64,
	measure_cache_misses: u64,
	// Attribute the recursive content-signature key walk independently from
	// actual measurement execution. Children examined includes inactive and
	// positioned entries that the signature walk filters out.
	measure_signature_nodes_visited: u64,
	measure_signature_children_examined: u64,
	measure_content_scope_checks: u64,
	// These counters include scheduling work which is otherwise hidden by the
	// stage-level visit counts. measure_nodes_examined includes queued entries
	// and the deliberately broad font-generation invalidation pass; executed
	// counts cache misses which perform a fresh measurement.
	measure_nodes_examined: u64,
	measure_nodes_executed: u64,
	display_commands_finalized: u64,
	display_finalization_full_passes: u64,
	// Count-changing display splices resize both retained display lists, move
	// the following tail, shift every following node's display_index, and
	// finalize only the changed range. These counters attribute that bounded
	// tail work: bytes_moved is the memmove distance across display_target and
	// display, tail_commands is the number of commands scanned for index
	// fixup, tail_nodes is the number of node runs whose display_index shifted,
	// and elapsed_ns is the wall time inside the splice (validation excluded).
	// tail_rejections counts count-changing repaints that exceeded the tail
	// policy and therefore took the bulk full pass.
	display_splice_count: u64,
	display_splice_bytes_moved: u64,
	display_splice_tail_commands: u64,
	display_splice_tail_nodes: u64,
	display_splice_elapsed_ns: u64,
	display_splice_tail_rejections: u64,
	semantic_order_nodes_examined: u64,
	global_fallbacks: u64,
	global_work_by_reason: [Retained_Global_Work_Reason]u64,
	text_shape_requests: u64,
	paint_updates:     u64,
	composite_updates:  u64,
	adjacency_rebuilds: u64,
	// pointer_events counts delivered runtime pointer events. Hover transitions
	// count target identity changes, not every motion within an unchanged target.
	pointer_events:    u64,
	hover_target_transitions: u64,
	// Hit testing in Alicorn has no maintained spatial index: `hit_test` walks
	// the retained order newest-first until it finds an interactive hit. These
	// counters keep that traversal cost separate from maintenance work so a
	// motion-only frame cannot be charged for either. `hit_test_queries` counts
	// public hit-test calls; `hit_test_nodes_examined` counts retained nodes
	// scanned by those calls. `hit_geometry_updates` counts device-space hit
	// rectangle finalization (layout and DPI changes), and `hit_index_updates`
	// counts actual writes to the sparse `pointer_hit_shapes` map. Motion
	// presentation changes neither: logical target hit geometry is static by
	// contract, so both maintenance counters remain unchanged during motion.
	hit_test_queries: u64,
	hit_test_nodes_examined: u64,
	hit_geometry_updates: u64,
	hit_index_updates: u64,
	semantic_descriptions_emitted: u64,
	semantic_entities_resolved: u64,
	// Pending-buffer capacity trims (#260 memory pilot).
	pending_buffer_trims: u64,
	// Issue #284: reuse-path semantic sync attempts, the attempts proven
	// unchanged and skipped, and visual-ancestor steps taken while resolving
	// implicit semantic parents.
	semantic_reuse_sync_attempts: u64,
	semantic_reuse_sync_skipped: u64,
	semantic_parent_walk_steps: u64,
	semantic_structure_changes: u64,
	semantic_property_changes: u64,
	semantic_projection_nodes_added: u64,
	semantic_projection_nodes_updated: u64,
	semantic_projection_nodes_removed: u64,
	// Issue #304: application on_wake callbacks the host delivered, and the root
	// invalidations the Wake_Update_Policy requested after them. The difference
	// is wakes that coalesced into an earlier invalidation or ran under the
	// Explicit policy.
	application_wake_callbacks: u64,
	wake_root_invalidations: u64,
	// described_focus_corrections counts descriptions requested because the
	// Runtime moved focus after the application read it. limit_hits counts
	// times it gave up because each description moved focus again.
	// descriptions_discarded counts descriptions dropped because they delivered
	// input; description_turn_limit_hits counts turns that did not settle.
	descriptions_discarded: u64,
	description_turn_limit_hits: u64,
	described_focus_corrections: u64,
	described_focus_limit_hits: u64,
	accessibility_activation_wakes: u64,
	accessibility_action_wakes: u64,
	accessibility_reveal_wakes: u64,
	accessibility_updates_submitted: u64,
	accessibility_requests_received: u64,
	accessibility_requests_dropped: u64,
	semantic_focus_search_visits: u64,
	semantic_active_update_visits: u64,
	gpu_submits:       u64,
	// Every completed description, retained update, or surface publication asks
	// for a frame once: requests = published + skipped. A skipped frame would
	// have redrawn the same picture. A forced one was published although the
	// display list was not written. presentation_reasons counts each published
	// frame once per reason that applied. gpu_submits counts actual submissions;
	// several published frames can share one.
	presentation_requests: u64,
	presentations_skipped: u64,
	presentations_forced:  u64,
	presentation_reasons:  [Presentation_Reason]u64,
	// surface_acquire_wait_ns is host time spent waiting for a drawable.
	surface_acquire_wait_ns: u64,
	surface_updates:  u64,
	surface_frames_consumed: u64,
	surface_geometry_updates: u64,
	surface_geometry_overflow_rejections: u64,
	surface_clear_count: u64,
	surface_stale_update_rejections: u64,
	// stage_timings_ns accumulates the per-stage CPU attribution documented in
	// perf_timing.odin. Description contains the other stages. Timers are
	// always on and allocation-free.
	stage_timings_ns: [RUNTIME_TIMING_STAGE_COUNT]u64,
}

// Retained_Global_Work_Reason identifies the intentional operations whose
// cost may scale with the retained tree or display list. Keeping reasons
// separate makes broad invalidation distinguishable from locality fallbacks.
Retained_Global_Work_Reason :: enum {
	Measure_Font_Generation,
	Display_Structure_Rebuild,
	Display_Scale_Change,
	Display_Transient_Update,
	Display_Incremental_Fallback,
	Semantic_Order_Rebuild,
}

// Runtime's fields remain exported because Odin does not support private
Controlled_Text_Field_State :: struct {
	model_text: string,
	edit_revision: u64,
	seen_edit_revision: u64,
	submit_pending: bool,
}

// struct fields. Applications should treat them as implementation details and
// use the query and mutation procedures in this package instead. The fields
// can change between releases without preserving application compatibility.
@(private)
Retained_Interaction_Scope :: struct {
	owner: Node_ID,
	state: rawptr,
	options: Interaction_Scope_Options,
}

@(private)
Interaction_Event_Record :: struct {
	owner: Node_ID,
	event: Interaction_Event,
	// pointer_capture_sequence marks a scoped Down eligible to claim a capture.
	// Later events remain hidden until that owner explicitly claims the gesture.
	pointer_capture_sequence: u64,
	deferred_for_pointer_capture: bool,
}

@(private)
Interaction_Semantic_Action_Record :: struct {
	owner: Node_ID,
	request: Interaction_Semantic_Action,
}

@(private)
Retained_After_Frame_Callback :: struct {
	state: rawptr,
	callback: Interaction_After_Frame_Proc,
	repeated: bool, // registered again after its description was discarded
	source: Source_Site,
}

Runtime :: struct {
	// application_services is what the host of this window can do; see program.odin.
	application_services: ^Application_Host_Services,
	text_clipboard: Text_Field_Clipboard,
	text_history: Text_History,
	text_menu: Text_Menu,
	persistent_backing_allocator: mem.Allocator,
	persistent_allocator:      mem.Allocator,
	scratch_backing_allocator: mem.Allocator,
	scratch_arena:             ^mem.Dynamic_Arena,
	scratch_allocator:         mem.Allocator,
	allocation_stats:          ^Runtime_Allocation_Stats,
	allocation_stats_owned:    bool,
	persistent_allocator_state: ^Runtime_Allocator_State,
	scratch_allocator_state:    ^Runtime_Allocator_State,
	nodes:       map[Node_ID]^Node,
	// Live region nodes keyed by their public region key. Reconciliation and
	// retirement maintain this index so invalidate_region resolves a key in
	// O(changed keys) instead of scanning every retained node.
	region_nodes: map[string]Region_Index_Entry,
	// Region appearance snapshots are sparse side storage: cached regions need
	// to re-describe when the resolved style environment or selected theme
	// contents change, without adding fields to every retained Node.
	region_appearance_revisions: map[Node_ID]Style_Appearance_Revision,
	// Retained motion is an opt-in sparse sidecar. Its generation counter is
	// runtime-local, while handles also carry a process-unique runtime lifetime
	// identity to prevent cross-runtime aliasing. Records leave with their owner.
	motion_owners: map[Node_ID]Motion_Retained_Owner,
	// Motion diagnostics are allocated only for motion-enabled runtimes. Their
	// fixed-capacity event ring records transitions, never sampled frames.
	motion_diagnostics: ^Motion_Diagnostics,
	// Declarative ui.motion requests are sparse and allocated only when an
	// application opts in; they are applied after each description reconciles.
	motion_intent_requests: [dynamic]Motion_Intent_Request,
	motion_intent_request_indices: map[Node_ID]int,
	motion_continuity: ^Motion_Continuity_State,
	motion_follow: ^Motion_Follow_State,
	motion_travel: ^Motion_Travel_State,
	motion_presence: ^Motion_Presence_State,
	// Containers whose children this description cuts; zero is the whole window.
	motion_cuts: map[Node_ID]bool,
	motion_runtime_identity: u64,
	motion_generation_sequence: u64,
	motion_time: Motion_Time,
	motion_clock_initialized: bool,
	// The newest timestamp at which every retained response was sampled.
	motion_sampled: bool,
	motion_sampled_at: Motion_Time,
	motion_clock_source: Motion_Clock_Source,
	controlled_text_fields: map[Node_ID]Controlled_Text_Field_State,
	// Interaction scopes are replaced atomically at description boundaries.
	// Queued input is consumed during the next description with current app data.
	interaction_scopes: [dynamic]Retained_Interaction_Scope,
	pending_interaction_scopes: [dynamic]Retained_Interaction_Scope,
	// content_width_declared becomes true the first time a description
	// declares a LAYOUT_SIZE_FIT_CONTENT width. Until then no content-width
	// boundary can exist, so the content-width rules cost nothing.
	content_width_declared: bool,
	interaction_semantic_actions: [dynamic]Interaction_Semantic_Action_Record,
	interaction_events: [dynamic]Interaction_Event_Record,
	interaction_current_event_owner: Node_ID,
	interaction_current_event: Interaction_Event,
	interaction_current_event_valid: bool,
	interaction_current_pointer_capture_sequence: u64,
	scoped_pointer_capture_candidate_owner: Node_ID,
	scoped_pointer_capture_candidate_button: int,
	scoped_pointer_capture_candidate_sequence: u64,
	scoped_pointer_capture_next_sequence: u64,
	scoped_pointer_capture_candidate_ended: bool,
	scoped_pointer_capture_owner: Node_ID,
	scoped_pointer_capture_button: int,
	interaction_scope_cancel_handled_by_scope: bool,
	// The held Escape press already ended an interaction; its repeats go nowhere.
	escape_press_resolved: bool,
	description_turn: Description_Turn, // see description_turn.odin
	interaction_after_frame: [dynamic]Retained_After_Frame_Callback,
	dispatching_after_frame: [dynamic]Retained_After_Frame_Callback,
	measure_states: map[Node_ID]Measure_State,
	measure_request_trace: Measure_Request_Trace_State,
	// Sparse column placement retains per-child resolved main sizes, offsets,
	// bounds, and clips outside Node. It is created on the first eligible flow
	// pass and released on retirement or runtime destruction.
	layout_sparse_placements: map[Node_ID]Layout_Sparse_Placement,
	layout_sparse_sidecar_initialized: bool,
	// Test/dev switch: force the full reference placement path. The sparse
	// oracle runs both paths and compares them geometrically.
	force_full_layout: bool,
	percent_width_dependencies: map[Node_ID]Percent_Width_Dependency,
	pending_percent_widths: map[Node_ID]Percent_Width_Declaration,
	percent_width_sidecar_initialized: bool,
	measure_queue: [dynamic]Measure_Queue_Entry,
	measure_queue_sequence: u64,
	finalized_geometry: map[Node_ID]Finalized_Geometry,
	computed_styles: map[Node_ID]Computed_Style,
	style_stats_suppressed: bool,
	semantic_surfaces: map[Node_ID]Semantic_Surface_Style,
	pointer_hit_shapes: map[Node_ID]Pointer_Hit_Shape,
	surface_top_edge_links: map[Node_ID]Node_ID,
	visual_parts: map[Node_ID]Visual_Part_Style,
	semantic_entities: map[Semantic_ID]Semantic_Entity,
	// Pending-buffer retention window (#260 memory pilot): the largest
	// description and the number of described frames in the current window.
	pending_retention_peak: int,
	pending_retention_frames: int,
	// Issue #284 reuse-path semantic fast path. The publication generation
	// advances whenever an entity is added, removed or bound to a different
	// visual node, the only changes that can alter another node's implicit
	// semantic parent. clean_generation is the generation of the last
	// reconcile pass that changed no publication (0: none). A pass whose
	// structure matches and that starts at the clean generation may skip
	// re-synchronizing ordinary controls whose entity already matches.
	semantic_publication_generation: u64,
	semantic_reuse_clean_generation: u64,
	semantic_reuse_pass_ready: bool,
	// Forces every reused node through the reference semantic sync path.
	semantic_reuse_fast_path_disabled: bool,
	// Set only while stale_description_check is describing; nil otherwise.
	stale_probe: ^Stale_Description_Probe,
	// See described_focus.odin.
	described_focus: Described_Focus,
	wake_loop: Wake_Loop_State,
	semantic_tree_orders: map[Node_ID]u64,
	// Adaptive alternatives retain their authored semantic descriptors outside
	// the per-frame pending buffer so retained-only constraint selection can
	// rebind semantics without invoking application code.
	adaptive_semantic_descriptors: map[Node_ID]Semantic_Descriptor,
	adaptive_semantic_previous_ids: map[Node_ID]Semantic_ID,
	semantic_pending_changed: map[Semantic_ID]bool,
	semantic_pending_added: map[Semantic_ID]bool,
	semantic_pending_structure: map[Semantic_ID]bool,
	semantic_pending_removed: map[Semantic_ID]bool,
	semantic_last_changed: [dynamic]Semantic_ID,
	semantic_last_removed: [dynamic]Semantic_ID,
	semantic_revision: u64,
	semantic_last_from_revision: u64,
	semantic_last_to_revision: u64,
	semantic_collection_generation: u64,
	semantic_collection_touched: map[Semantic_ID]u64,
	semantic_collection_prune_pending: bool,
	semantic_keyboard_focus: Semantic_ID,
	semantic_keyboard_focus_pending: bool,
	semantic_requests: [dynamic]Semantic_Request_Event,
	// semantic_request_sequence counts requests queued for the application;
	// semantic_request_delivered_sequence is its value at the last on_wake
	// delivery. They differ only while on_wake has not been told of a request.
	semantic_request_sequence: u64,
	semantic_request_delivered_sequence: u64,
	semantic_request_read_index: int,
	// ui.run consumes realized built-in slider value actions through the normal
	// staged-control path. Raw Runtime users retain the semantic request queue
	// contract and may apply those domain operations themselves.
	ui_run_handles_slider_value_actions: bool,
	order:       [dynamic]Node_ID,
	top_level:   [dynamic]Node_ID,
	pending:     [dynamic]Pending_Item,
	// applied_structure is the last reconciled (kind, id, parent) sequence.
	// It is exact state, not a fingerprint, and is rebuilt whenever a pass
	// takes the structure path.
	applied_structure: [dynamic]Applied_Structure_Entry,
	// Only Content declarations allocate these sparse scroll presentation maps.
	// Omitted declarations mean Outline; cached subtree reuse keeps retained state.
	scroll_focus_visuals: map[Node_ID]Scroll_Focus_Visual,
	pending_scroll_focus_visuals: map[Node_ID]Scroll_Focus_Visual,
	scroll_focus_visuals_initialized: bool,
	// The row each virtual list with a current row last showed. Allocated by the
	// first such list; pending belongs to the description being built.
	list_currents: map[Node_ID]Virtual_List_Current_State,
	pending_list_currents: map[Node_ID]Virtual_List_Current_State,
	// The row each field was last published as pointing at.
	field_rows: map[Semantic_ID]Semantic_ID,
	list_currents_initialized: bool,
	scroll_visibility_requests: [dynamic]Scroll_Visibility_Request,
	// seen records each node identity declared in this description pass.
	seen:        map[Node_ID]Identity_First_Node,
	identity_scopes: map[Node_ID]Identity_Declaration,
	// source_hash_memo caches source-site string hashes for identity (#283).
	source_hash_memo: ^Source_Hash_Memo,
	grid_pending_scopes: map[Node_ID]bool,
	stack:       [dynamic]Node_ID,
	identity_stack: [dynamic]Node_ID,
	identity_labels: [dynamic]string,
	identity_key_u64: [dynamic]u64,
	identity_key_numeric: [dynamic]bool,
	identity_key_kind: [dynamic]u8,
	identity_key_pair: [dynamic]UI_Key_Pair,
	viewport:    Rect,
	presentation_scale_x: f32,
	presentation_scale_y: f32,
	// Host display/text scale is distinct from presentation_scale_x/y, which
	// maps logical coordinates to drawable pixels.
	display_scale: f32,
	// Most recently supplied host monotonic time in nanoseconds, in the same
	// clock domain used by host scheduler deadlines and notice expiration.
	monotonic_now_ns: u64,
	style_environment: Style_Environment,
	root_accessibility_appearance: Accessibility_Appearance_Preferences,
	root_accessibility_appearance_known: Accessibility_Appearance_Known_Fields,
	root_text_scale: f32,
	root_text_scale_known: bool,
	root_color_scheme: Color_Scheme,
	style_themes: [dynamic]Style_Theme,
	button_looks: [dynamic]Runtime_Button_Look,
	button_look_index: map[Button_Look_ID]Button_Look_Index,
	style_theme_appearance_generations: [dynamic]u64,
	style_materials: [dynamic]Style_Material,
	style_scope_stack: [dynamic]Style_Environment_Scope,
	// pending_root is the ordinary root of the open description, 0 until described.
	pending_root: Node_ID,
	application_style_scope: Application_Style_Scope,
	// overlay_outer_environment is restored when a modal overlay closes.
	overlay_outer_environment: Style_Environment,
	adaptive_description_scopes: [dynamic]Adaptive_Description_Scope,
	layout_roots: [dynamic]Node_ID,
	layout_visit_probe: map[Node_ID]u64,
	focused:     Node_ID,
	// focus_visible tracks keyboard modality for controls whose persistent
	// selected state is already conveyed separately (notably tabs).
	focus_visible: bool,
	context_menu: Context_Menu_State,
	// Open modal overlays and where each returns focus. See modal_focus.odin.
	modal_focus: [dynamic]Modal_Focus_Entry,
	modal_initial_focus_requests: [dynamic]Node_ID,
	select: Select_State,
	notices: [NOTICE_QUEUE_CAPACITY]Notice_Record,
	notice_count: int,
	// Set when a description held notices back for a modal or menu.
	notice_overlay_withheld: bool,
	notice_sequence: u64,
	notice_handle_sequence: u64,
	notice_event_sequence: u64,
	notice_actions: [NOTICE_ACTION_EVENT_CAPACITY]Notice_Action_Event,
	notice_action_read: int,
	notice_action_write: int,
	notice_action_count: int,
	notice_presentation_state: rawptr,
	notice_presentation: Notice_Presentation_Proc,
	tooltip: Tooltip_State,
	caret_blink: Caret_Blink_State,
	transient_overlay_kind: Transient_Overlay_Kind,
	selected:    Node_ID,
	semantic_focus: Semantic_Focus_State,
	semantic_focus_restore: Restore_Control_State,
	restore_token_sequence: u64,
	restore_controls: map[Restore_Target]^Restore_Control_State,
	restore_reports: [RESTORE_REPORT_CAPACITY]Restore_Report,
	restore_report_next: int,
	restore_report_count: int,
	last_hovered: Node_ID,
	captured_node: Node_ID,
	text_field_selection_owner: Node_ID,
	text_field_selection_drag: text_selection.Text_Selection_Drag_State,
	drag: Drag_Session,
	drag_preview: Drag_Preview,
	drag_preview_modes: map[Node_ID]Drag_Preview_Mode,
	drag_tracking_options: map[Node_ID]Drag_Tracking_Options,
	drag_event: Drag_Event,
	drag_event_pending: bool,
	file_drag: File_Drag_State,
	file_drag_sources: map[Node_ID]File_Drag_Source,
	scrollbar_drag_node: Node_ID,
	scrollbar_drag_axis: Scroll_Axis,
	scrollbar_drag_pointer_origin: f32,
	scrollbar_drag_offset_origin: f32,
	activation_node: Node_ID,
	activation_sequence: u64,
	// Sliders with a value the application has not read, and the regions this
	// description must not reuse because of waiting input (region_input.odin).
	staged_controls: [dynamic]Node_ID,
	regions_awaiting_input: map[Node_ID]bool,
	interaction_consumption_sequence: u64,
	// Times application code may have changed state through this window, and how
	// many of those the application's other windows have been told about.
	application_changes: u64,
	application_changes_shared: u64,
	// The open description has delivered input and owns its strings (#323).
	description_owns_text: bool,
	paint_queue: [dynamic]Node_ID,
	composition_rebuild: bool,
	// The button whose outline was composed after its children. That second run
	// is not contiguous with the button's own, so it cannot be spliced in place.
	focus_overlay_owner: Node_ID,
	motion_composition_roots: [dynamic]Node_ID,
	invalidated: bool,
	layout_pending: bool,
	// presentation_pending means retained interaction/presentation work is
	// ready to submit, but the application description is still valid. It is
	// deliberately separate from invalidated so hover can repaint without
	// re-running application code.
	presentation_pending: bool,
	// motion_frame_pending marks a successful app submission that includes a
	// retained motion presentation request; acknowledgement clears it.
	motion_frame_pending: bool,
	// presentation_revision identifies the newest retained display state. A
	// native host acknowledges it only after a successful GPU submission;
	// keeping the two generations separate preserves pending work when a
	// swapchain has no drawable texture for a loop iteration.
	presentation_revision: u64,
	submitted_revision:    u64,
	// presentation_need decides whether a completed frame publishes a revision
	// at all. See presentation_need.odin.
	presentation_need:     Presentation_Need_State,
	// A multi-surface host may register independent presentation outputs over
	// disjoint retained roots. These sparse records keep per-output scheduling
	// out of Node and preserve the legacy whole-display acknowledgement path
	// when no output roots are bound.
	presentation_output_runtime_identity: u64,
	presentation_output_sequence: u64,
	presentation_outputs: [dynamic]Presentation_Output_State,
	frame_open:  bool,
	// hard_error latches a programming mistake recorded by append_diagnostic and
	// clears when a later description completes without a new one. See
	// hard_error.odin for the shared outcome and host reporting contract.
	hard_error:  bool,
	diagnostic:  string,
	hard_errors: Hard_Error_State,
	last_invalidation_reason: string,
	stats:       Frame_Stats,
	// description_mark is the monotonic tick captured by begin_frame or
	// begin_presentation_frame. It is closed by perf_finish_description so the
	// Description bucket includes application build plus every runtime stage.
	description_mark: Perf_Mark,
	description_timing: bool,
	trace:       Trace_Ring,
	// Issue #193 debug-only frontier capture. Frontier_Store is an empty
	// struct in release builds or when ALICORN_INVALIDATION_FRONTIER=false.
	frontier: Frontier_Store,
	// Issue #348 settled-layout overflow diagnostics. Empty in release builds
	// or when ALICORN_LAYOUT_OVERFLOW_DIAGNOSTICS=false; release builds compile
	// out the audit traversal entirely.
	layout_overflow: Layout_Overflow_State,
	application_mutation_tracking: Application_Mutation_Tracking,
	actions:     [dynamic]Action_Entry,
	cause_sequence: u64,
	active_cause: Cause_Context,
	frame_cause: Cause_Context,
	pending_work_cause: Cause_Context,
	pending_work_seen: bool,
	pending_work_mixed: bool,
	pointer_gesture_cause: Cause_Context,
	submission_cause: Cause_Context,
	submission_cause_seen: bool,
	submission_cause_mixed: bool,
	display:     [dynamic]Paint_Command,
	display_target: [dynamic]Paint_Command,
	// Issue #248 retained effects are an opt-in research sidecar. Flat surfaces
	// pay only this nil pointer; authored layer data and synthetic paint-owner
	// metadata are allocated on first use and never stored on Node.
	issue248_surface_effects: ^Issue248_Surface_Effect_State,
	// Multi-stop gradient definitions are interned and allocated only for
	// opted-in research surfaces; ordinary flat surfaces keep this nil.
	issue248_gradients: ^Issue248_Gradient_State,
	// Number of retained nodes with adaptive_alternative set. Maintained by
	// copy_node_description and retire_subtree. While it is zero no node can
	// have an alternative ancestor, so the per-node ancestor walks in adaptive
	// semantics and presentation checks are skipped (issue #265).
	retained_adaptive_alternative_nodes: int,
	// Experimental per-frame lighting declaration (issue #105). The
	// declaration lives for one application description; the published marker
	// is the only retained product, and it is removed/re-emitted by
	// lighting_publish at the end of each paint stage.
	lighting_declared: bool,
	lighting_declaration: Lighting_Group,
	lighting_marker_present: bool,
	lighting_marker_index: int,
	lighting_publishes: u64,
	lighting_emits: u64,
	host_text_runs: [dynamic]Host_Text_Run,
	paint_resource_generation: u64,
	images: map[u64]Image_Resource,
	image_resource_sequence: u64,
	gpu_surface_images: map[Node_ID][dynamic]GPU_Surface_Image,
	gpu_surface_point_markers: map[Node_ID][dynamic]GPU_Surface_Point_Marker,
	gpu_surface_stroke_paths: map[Node_ID]GPU_Surface_Retained_Stroke_Path,
	gpu_surface_drawings: map[Node_ID]^GPU_Surface_Drawing,
	canvas_targets: map[Node_ID]^Canvas_Targets,
	canvas_followers: map[Node_ID]Canvas_Follower,
	canvas_area: Canvas_Area,
	canvas_hover: Canvas_Hover,
	canvas_requests: [dynamic]Canvas_Request,
	drawing_recorder: GPU_Surface_Drawing_Recorder,
	text_engine: Text_Engine,
	text_font_generation_seen: u64,
	surface_frame_pending: bool,
	scroll_geometry_changed: bool,
	// A retained-only pane resize can change how many fixed-height rows a
	// virtual list must describe. Geometry surfaces separately invalidate on
	// extent changes because their payload coordinates are app-authored.
	virtual_viewport_changed: bool,
	// Geometry payloads are projected in application-authored logical bounds.
	// A retained-only resize must request one description rebuild so the app
	// can reproject; translating a surface does not change that projection.
	geometry_surface_bounds_changed: bool,
}

UI :: struct {
	runtime: ^Runtime,
}
