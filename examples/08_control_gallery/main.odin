package main

// The Control Gallery uses the default SDL_GPU host. Application state, view
// composition, and the signal workbench all use Alicorn's public APIs.
//
// Sections live beside this file:
//   showcase.odin         interactive signal chart and playhead motion
//   foundations.odin      text, fonts, buttons, icon inventory, groups
//   controls.odin         text field, validation, checkbox, slider, select
//   collections.odin      virtual list, document tabs, drag reorder, scroll
//   layout_surfaces.odin  split panes, Grid, positioned text, surfaces
//   overlays_themes.odin  modal, tooltip, notice, context menu, motion, themes
//
// Run `tools/run_example.ps1 -Example 08_control_gallery` (or the .sh runner).
// Pass `--smoke` to describe every section plus the modal once, print
// `gallery_smoke`, and exit. The live theme reload resolves theme.json from
// the current directory or the executable's source-tree ancestors.

import "core:fmt"
import "core:math"
import "core:mem"
import "core:os"
import "core:path/filepath"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import alicorn "alicorn:runtime"
import theme "alicorn:theme"
import ui "alicorn:ui"
import kit_dialog "alikit:dialog"
import kit_notices "alikit:notices"
import kit_progress "alikit:progress"
import kit_radio "alikit:radio_group"
import kit_segmented "alikit:segmented"

GALLERY_THEME_PATH :: "examples/08_control_gallery/theme.json"
GALLERY_SECTION_COUNT :: 7
GALLERY_RECORD_COUNT :: 500
GALLERY_ROW_HEIGHT :: 28
GALLERY_TWO_COLUMN_WIDTH :: f32(1000)
GALLERY_COMPACT_NAV_WIDTH :: f32(520)
GALLERY_COMPACT_HEIGHT :: f32(680)
GALLERY_DRAG_TYPE :: alicorn.Drag_Type(0x181001)
GALLERY_DRAG_NAMESPACE :: u64(0x47414C4C45525901)
GALLERY_SURFACE_NAMESPACE :: u64(0x47414C4C45525902)

// Native menu and context-menu commands share one Action_ID registry.
GALLERY_ACTION_OVERVIEW :: alicorn.Action_ID(0x181101)
GALLERY_ACTION_CONTROLS :: alicorn.Action_ID(0x181102)
GALLERY_ACTION_COLLECTIONS :: alicorn.Action_ID(0x181103)
GALLERY_ACTION_LAYOUT :: alicorn.Action_ID(0x181104)
GALLERY_ACTION_OVERLAYS :: alicorn.Action_ID(0x181105)
GALLERY_ACTION_MOTION :: alicorn.Action_ID(0x181106)
GALLERY_ACTION_RELOAD_THEME :: alicorn.Action_ID(0x181107)
GALLERY_ACTION_ALIKIT :: alicorn.Action_ID(0x181108)
GALLERY_ACTION_ABOUT :: alicorn.Action_ID(0x181201)
GALLERY_ACTION_RENAME :: alicorn.Action_ID(0x181301)
GALLERY_ACTION_DUPLICATE :: alicorn.Action_ID(0x181302)
GALLERY_ACTION_DELETE :: alicorn.Action_ID(0x181303)

Section :: enum u8 {
	Overview,
	Controls,
	Collections,
	Layout,
	Overlays,
	Motion,
	AliKit,
	Count,
}

Theme_Choice :: enum u8 { Ember, Light, Default, Custom }

// This fixture deliberately keeps Runtime-owned theme values separate from
// application-authored description values. It is not a general style model.
Gallery_Typed_Style :: struct {
	fill: alicorn.Color,
	radius: f32,
	button_height: f32,
	font_size: f32,
	padding: f32,
	hover_duration_ms: f32,
}

Gallery_Style_Source :: enum u8 {
	Runtime_Theme_Token,
	Button_Recipe,
	Control_Metric,
	Application_Text_Style,
	Application_Layout_Style,
}

Gallery_Style_Provenance :: struct {
	fill: Gallery_Style_Source,
	radius: Gallery_Style_Source,
	button_height: Gallery_Style_Source,
	font_size: Gallery_Style_Source,
	padding: Gallery_Style_Source,
	hover_duration: Gallery_Style_Source,
}

Gallery_Typed_Style_Candidate :: struct {
	request_generation: u64,
	values: Gallery_Typed_Style,
	provenance: Gallery_Style_Provenance,
	requested_at: time.Time,
	valid: bool,
}

Gallery_Stage_Counters :: struct {
	descriptions: u64,
	reconcile_nodes: u64,
	measure_requests: u64,
	text_shapes: u64,
	layout_nodes: u64,
	paint_nodes: u64,
	composition_nodes: u64,
}

Doc_Tab :: struct {
	title: string,
	open:  bool,
	dirty: bool,
}

Order_Item :: struct {
	id:    u64,
	label: string,
}

Color_Role_Caption :: struct {
	role:  alicorn.Style_Color_Role,
	label: string,
}

Icon_Caption :: struct {
	id:    alicorn.Icon_ID,
	label: string,
}

GALLERY_SECTION_TITLES := [GALLERY_SECTION_COUNT]string{
	"Workbench",
	"Controls",
	"Collections",
	"Layout & surfaces",
	"Overlays",
	"Styles & motion",
	"AliKit components",
}
GALLERY_SECTION_TAB_LABELS := [GALLERY_SECTION_COUNT]string{
	"Workbench", "Controls", "Lists", "Layout", "Dialogs", "Styles", "AliKit",
}

GALLERY_ICONS := [15]Icon_Caption{
	{.Check, "Check"},
	{.Chevron_Down, "Chevron down"},
	{.Chevron_Right, "Chevron right"},
	{.Close, "Close"},
	{.Minus, "Minus"},
	{.Radio_Selected, "Radio"},
	{.Warning, "Warning"},
	{.Info, "Info"},
	{.Folder_Closed, "Folder"},
	{.Folder_Open, "Folder open"},
	{.File, "File"},
	{.Search, "Search"},
	{.Settings, "Settings"},
	{.Terminal, "Terminal"},
	{.More_Horizontal, "More"},
}

GALLERY_COLOR_ROLES := [18]Color_Role_Caption{
	{.Window_Background, "window"},
	{.Surface, "surface"},
	{.Subtle_Surface, "subtle"},
	{.Editor_Background, "editor"},
	{.Text, "text"},
	{.Muted_Text, "muted"},
	{.Accent, "accent"},
	{.Accent_Hover, "accent hover"},
	{.Accent_Pressed, "accent pressed"},
	{.Accent_Text, "accent text"},
	{.Selection, "selection"},
	{.Focus, "focus"},
	{.Semantic_Focus, "semantic focus"},
	{.Border, "border"},
	{.Danger, "danger"},
	{.Success, "success"},
	{.Scrollbar_Track, "scroll track"},
	{.Scrollbar_Thumb, "scroll thumb"},
}

App :: struct {
	// Application state is ordinary Odin data. Alicorn never owns it.
	allocator: mem.Allocator,
	section:   Section,

	name:          ui.Text_Buffer,
	name_invalid:  bool,
	notifications: bool,
	gain:          f32,
	density_key:   u64,
	button_clicks: int,
	icon_clicks:   int,
	search_selected: bool,

	// Live AliKit component state: the application owns accepted values while
	// each component owns its transient focus and presentation state.
	kit_progress_bar:  kit_progress.State,
	kit_progress_ring: kit_progress.State,
	kit_progress_value: f32,
	kit_segmented_state: kit_segmented.State,
	kit_segmented_value: u64,
	kit_radio_state: kit_radio.State,
	kit_radio_value: u64,
	kit_component_radius: f32,
	kit_dialog_state: kit_dialog.State,
	kit_notice_state: kit_notices.State,
	kit_notice_visible: bool,
	kit_gallery_material: alicorn.Material_ID,

	selected_record: int,
	record_count:    int,
	record_ids:      [GALLERY_RECORD_COUNT]int,
	record_ids_initialized: bool,
	renamed_record:  bool,
	order:           [5]Order_Item,
	selected_order:  int,
	drag_status:     [160]u8,
	drag_status_len: int,

	docs:       [3]Doc_Tab,
	active_doc: int,

	dialog_open:   bool,
	dialog_opener: alicorn.Node_ID,
	dialog_focus_restore_attempts: int,
	command_status: [160]u8,
	command_status_len: int,
	pending_notice: bool,
	pending_notice_dismiss: bool,

	motion_choice: int,
	signal_preset:     Signal_Preset,
	signal_position:   int,
	signal_show_grid:  bool,
	signal_surface:    alicorn.Node_ID,
	signal_accent:     ui.Color,
	signal_grid_color: ui.Color,
	signal_plot:      Signal_Plot,

	theme_choice:          Theme_Choice,
	theme_choice_explicit: bool,
	ember_theme:           alicorn.Style_Theme_ID,
	light_theme:           alicorn.Style_Theme_ID,
	surface_theme:   alicorn.Style_Theme_ID,
	registered_theme: alicorn.Style_Theme_ID,
	theme_generation: u64,
	theme_status:    [256]u8,
	theme_status_len: int,

	// Manual typed-style candidate prototype. Candidate values and provenance
	// are copied into app-owned storage before the UI-thread adoption boundary.
	typed_style_active: Gallery_Typed_Style,
	typed_style_draft: Gallery_Typed_Style,
	typed_style_generation: u64,
	typed_style_candidate: Gallery_Typed_Style_Candidate,
	typed_style_candidate_pending: bool,
	typed_style_provenance: Gallery_Style_Provenance,
	typed_style_inspection: alicorn.Style_Node_Inspection,
	typed_style_last_adoption_ms: f64,
	typed_style_stage_counters: Gallery_Stage_Counters,
	typed_style_measurement_before: alicorn.Frame_Stats,
	typed_style_measurement_pending: bool,

	// Retained geometry surface is updated after layout, never during input.
	geometry_surface: alicorn.Node_ID,
	geometry_ready:   bool,
	geometry_width:   f32,
	geometry_height:  f32,

	// Worker-owned theme compilation. The result bytes are published under a
	// mutex; the borrowed waker only requests an application-thread callback.
	theme_path:       string,
	waker:            ui.Application_Waker,
	worker:           ^thread.Thread,
	completion_mutex: sync.Mutex,
	compiling:        bool,
	worker_complete:  bool,
	read_failed:      bool,
	latest_request_generation: u64,
	worker_request_generation: u64,
	candidate_request_generation: u64,
	candidate:        theme.Theme_JSON_Compile_Output,
	active_output:    theme.Theme_JSON_Compile_Output,
	pending_theme_output: theme.Theme_JSON_Compile_Output,
	pending_theme_generation: u64,
	pending_theme_ready: bool,

	// Native menu storage is borrowed for the host session.
	menu_view_items: [9]alicorn.Menu_Item,
	menu_help_items: [1]alicorn.Menu_Item,
	menus:           [2]alicorn.Menu,

	smoke:              bool,
	smoke_stage:        int,
	smoke_dialog_shown: bool,
}

gallery_theme_status_set :: proc(app: ^App, message: string) {
	if app == nil { return }
	app.theme_status_len = min(len(message), len(app.theme_status))
	copy(app.theme_status[:app.theme_status_len], message[:app.theme_status_len])
}

gallery_theme_status_text :: proc(app: ^App) -> string {
	if app == nil { return "" }
	return string(app.theme_status[:app.theme_status_len])
}

gallery_theme_path_from_directory :: proc(start_directory: string, allocator: mem.Allocator) -> string {
	if start_directory == "" { return "" }
	directory, clone_error := strings.clone(start_directory, allocator)
	if clone_error != nil { return "" }
	for _ in 0..<16 {
		candidate, join_error := filepath.join({directory, GALLERY_THEME_PATH}, allocator)
		if join_error == nil {
			if os.is_file(candidate) {
				delete(directory, allocator)
				return candidate
			}
			delete(candidate, allocator)
		}
		parent, parent_error := filepath.join({directory, ".."}, allocator)
		if parent_error != nil || parent == directory {
			if parent_error == nil { delete(parent, allocator) }
			break
		}
		delete(directory, allocator)
		directory = parent
	}
	delete(directory, allocator)
	return ""
}

gallery_theme_path_resolve_from_dirs :: proc(
	working_directory, executable_directory: string,
	allocator: mem.Allocator,
) -> string {
	if path := gallery_theme_path_from_directory(working_directory, allocator); path != "" {
		return path
	}
	return gallery_theme_path_from_directory(executable_directory, allocator)
}

gallery_theme_path_resolve :: proc(allocator: mem.Allocator) -> string {
	working_directory, working_error := os.get_working_directory(allocator)
	executable_directory, executable_error := os.get_executable_directory(allocator)
	path := gallery_theme_path_resolve_from_dirs(
		working_directory if working_error == nil else "",
		executable_directory if executable_error == nil else "",
		allocator,
	)
	if working_error == nil { delete(working_directory, allocator) }
	if executable_error == nil { delete(executable_directory, allocator) }
	return path
}

gallery_command_status_set :: proc(app: ^App, message: string) {
	if app == nil { return }
	app.command_status_len = min(len(message), len(app.command_status))
	copy(app.command_status[:app.command_status_len], message[:app.command_status_len])
}

gallery_command_status_text :: proc(app: ^App) -> string {
	if app == nil { return "" }
	return string(app.command_status[:app.command_status_len])
}

gallery_drag_status_set :: proc(app: ^App, message: string) {
	if app == nil { return }
	app.drag_status_len = min(len(message), len(app.drag_status))
	copy(app.drag_status[:app.drag_status_len], message[:app.drag_status_len])
}

gallery_drag_status_text :: proc(app: ^App) -> string {
	if app == nil { return "" }
	return string(app.drag_status[:app.drag_status_len])
}

gallery_active_theme :: proc(app: ^App) -> alicorn.Style_Theme_ID {
	switch app.theme_choice {
	case .Ember:
		return app.ember_theme
	case .Default:
		return 0
	case .Light:
		return app.light_theme
	case .Custom:
		return app.registered_theme
	}
	return 0
}

gallery_choose_theme :: proc(app: ^App, ctx: ^ui.UI, choice: Theme_Choice) {
	app.theme_choice_explicit = true
	if app.theme_choice == choice { return }
	app.theme_choice = choice
	alicorn.invalidate_root(ctx.runtime, "Gallery theme changed")
}

gallery_set_section :: proc(app: ^App, rt: ^alicorn.Runtime, section: Section) {
	if app == nil || rt == nil { return }
	app.section = section
	alicorn.invalidate_root(rt, "gallery section changed")
}

gallery_next_request_generation :: proc(app: ^App) -> u64 {
	if app == nil || app.latest_request_generation == 0xFFFFFFFFFFFFFFFF { return 0 }
	app.latest_request_generation += 1
	return app.latest_request_generation
}

gallery_typed_style_default_provenance :: proc() -> Gallery_Style_Provenance {
	return Gallery_Style_Provenance{
		fill=.Runtime_Theme_Token,
		radius=.Button_Recipe,
		button_height=.Control_Metric,
		font_size=.Application_Text_Style,
		padding=.Application_Layout_Style,
		hover_duration=.Button_Recipe,
	}
}

gallery_typed_style_values_valid :: proc(values: Gallery_Typed_Style) -> bool {
	return alicorn.style_color_is_valid(values.fill) &&
		!math.is_nan(values.radius) && !math.is_inf(values.radius) && values.radius >= 0 && values.radius <= 16 &&
		!math.is_nan(values.button_height) && !math.is_inf(values.button_height) && values.button_height >= 32 && values.button_height <= 48 &&
		!math.is_nan(values.font_size) && !math.is_inf(values.font_size) && values.font_size >= 10 && values.font_size <= 24 &&
		!math.is_nan(values.padding) && !math.is_inf(values.padding) && values.padding >= 4 && values.padding <= 24 &&
		!math.is_nan(values.hover_duration_ms) && !math.is_inf(values.hover_duration_ms) && values.hover_duration_ms >= 0 && values.hover_duration_ms <= 500
}

gallery_typed_style_values_equal :: proc(left, right: Gallery_Typed_Style) -> bool {
	return left == right
}

gallery_theme_core_color :: proc(style_theme: alicorn.Style_Theme, role: alicorn.Style_Color_Role) -> alicorn.Color {
	role_index := int(role)
	if role_index < 0 || role_index >= alicorn.STYLE_COLOR_ROLE_COUNT { return {} }
	token := style_theme.core_color_tokens[role_index]
	if token != 0 {
		token_index := int(u32(token))-1
		if token_index >= 0 && token_index < len(style_theme.color_tokens) {
			return style_theme.color_tokens[token_index]
		}
	}
	return style_theme.colors[role_index]
}

gallery_theme_core_color_set :: proc(
	style_theme: ^alicorn.Style_Theme,
	role: alicorn.Style_Color_Role,
	color: alicorn.Color,
) -> bool {
	if style_theme == nil || !alicorn.style_color_is_valid(color) { return false }
	role_index := int(role)
	if role_index < 0 || role_index >= alicorn.STYLE_COLOR_ROLE_COUNT { return false }
	if token := style_theme.core_color_tokens[role_index]; token != 0 {
		token_index := int(u32(token))-1
		if token_index < 0 || token_index >= len(style_theme.color_tokens) { return false }
		style_theme.color_tokens[token_index] = color
	}
	style_theme.colors[role_index] = color
	return true
}

gallery_typed_style_apply_theme :: proc(
	style_theme: ^alicorn.Style_Theme,
	values: Gallery_Typed_Style,
	apply_fill: bool,
) -> bool {
	if style_theme == nil || !gallery_typed_style_values_valid(values) { return false }
	if apply_fill && !gallery_theme_core_color_set(style_theme, .Accent, values.fill) { return false }
	recipe := &style_theme.button_recipes.recipes[int(alicorn.Button_Variant.Primary)]
	if !recipe.defined { return false }
	recipe.shape = alicorn.Surface_Shape{kind=.Rounded_Rectangle, corner_radius=values.radius}
	recipe.state_transitions.hovered.surface = alicorn.Style_Transition{
		duration=time.Duration(values.hover_duration_ms)*time.Millisecond,
		easing=.Ease,
	}
	style_theme.control_metrics.defined = true
	style_theme.control_metrics.button.preferred_height = values.button_height
	return true
}

gallery_runtime_theme_build :: proc(
	output: ^theme.Theme_JSON_Compile_Output,
	values: Gallery_Typed_Style,
	apply_fill: bool,
	allocator: mem.Allocator,
) -> (runtime_theme: alicorn.Style_Theme, ok: bool) {
	if output == nil || !output.ok || !gallery_typed_style_values_valid(values) { return }
	runtime_theme, ok = theme.theme_runtime_style_theme(output.compiled, allocator)
	if !ok { return }
	// Preserve the Gallery's existing comparison policies for the other two
	// recipes; the prototype edits only the Primary Button's hover response.
	variants := [3]alicorn.Button_Variant{.Default, .Primary, .Toolbar}
	durations := [3]time.Duration{
		time.Duration(120)*time.Millisecond,
		time.Duration(values.hover_duration_ms)*time.Millisecond,
		time.Duration(300)*time.Millisecond,
	}
	for index in 0..<len(variants) {
		recipe := &runtime_theme.button_recipes.recipes[int(variants[index])]
		recipe.state_transitions.hovered.surface = alicorn.Style_Transition{
			duration=durations[index],
			easing=.Ease,
		}
	}
	if !gallery_typed_style_apply_theme(&runtime_theme, values, apply_fill) {
		theme.theme_runtime_style_theme_destroy(&runtime_theme, allocator)
		return {}, false
	}
	return runtime_theme, true
}

gallery_typed_style_stage :: proc(app: ^App) -> bool {
	if app == nil || !app.active_output.ok || app.registered_theme == 0 {
		gallery_theme_status_set(app, "Load the custom theme before staging a typed style candidate.")
		return false
	}
	// A stage action is a request even when it is a no-op or is rejected. Give
	// it a newer generation first so an earlier valid candidate cannot apply
	// after the user has changed their mind or entered invalid values.
	generation := gallery_next_request_generation(app)
	if generation == 0 {
		app.typed_style_candidate = {}
		app.typed_style_candidate_pending = false
		gallery_theme_status_set(app, "Rejected: candidate generation counter is exhausted.")
		return false
	}
	app.typed_style_candidate = {}
	app.typed_style_candidate_pending = false
	if gallery_typed_style_values_equal(app.typed_style_draft, app.typed_style_active) {
		gallery_theme_status_set(app,
			"Typed style is unchanged; earlier staged candidates were canceled without changing the active appearance.")
		return false
	}
	if !gallery_typed_style_values_valid(app.typed_style_draft) {
		gallery_theme_status_set(app,
			"Rejected: typed style values are outside the documented ranges; earlier staged candidates were canceled.")
		return false
	}
	app.typed_style_candidate = Gallery_Typed_Style_Candidate{
		request_generation=generation,
		values=app.typed_style_draft,
		provenance=gallery_typed_style_default_provenance(),
		requested_at=time.now(),
		valid=true,
	}
	app.typed_style_candidate_pending = true
	gallery_theme_status_set(app, fmt.tprintf("Staged typed candidate %d; applying after this frame.", generation))
	return true
}

gallery_typed_style_capture_inspection :: proc(app: ^App, rt: ^alicorn.Runtime) {
	if app == nil { return }
	if rt == nil || app.section != .Motion || app.registered_theme == 0 {
		app.typed_style_inspection = {}
		return
	}
	node, found := alicorn.node_by_key(
		rt,
		alicorn.key_string("typed-style-preview-button"),
		.Button,
	)
	if !found {
		app.typed_style_inspection = {}
		return
	}
	app.typed_style_inspection = alicorn.Style_Node_Inspect(rt, node)
}

gallery_compile_theme_worker :: proc(data: rawptr) {
	app := cast(^App)data
	allocator := app.allocator
	output := theme.Theme_JSON_Compile_Output{}
	read_failed := false
	bytes, err := os.read_entire_file(app.theme_path, allocator)
	if err != nil {
		read_failed = true
	} else {
		output = theme.theme_compile_json(string(bytes), app.theme_path, allocator)
		delete(bytes, allocator)
	}
	sync.mutex_lock(&app.completion_mutex)
	app.candidate = output
	app.candidate_request_generation = app.worker_request_generation
	app.read_failed = read_failed
	app.worker_complete = true
	sync.mutex_unlock(&app.completion_mutex)
	ui.wake(app.waker)
}

gallery_start_compile :: proc(app: ^App) {
	if app == nil || app.worker != nil { return }
	if app.theme_path == "" {
		gallery_theme_status_set(app,
			"theme.json not found. Launch from the repository or keep the executable in its build tree.")
		return
	}
	generation := gallery_next_request_generation(app)
	if generation == 0 {
		gallery_theme_status_set(app, "Could not start reload: candidate generation counter is exhausted.")
		return
	}
	app.worker_request_generation = generation
	app.compiling = true
	gallery_theme_status_set(app, fmt.tprintf("Compiling theme.json candidate %d; the last good palette stays active.", generation))
	app.worker = thread.create_and_start_with_data(
		rawptr(app), gallery_compile_theme_worker, name="alicorn-gallery-theme-compiler",
	)
	if app.worker == nil {
		app.compiling = false
		gallery_theme_status_set(app, "Could not start the theme compiler worker.")
	}
}

gallery_compile_error_text :: proc(output: ^theme.Theme_JSON_Compile_Output) -> string {
	if output == nil { return "Theme compilation failed; the last good palette remains active." }
	if output.unsupported_extends { return "Only extends: alicorn.base is supported by the preview." }
	if len(output.parsed.diagnostics) > 0 {
		diagnostic := output.parsed.diagnostics[0]
		return fmt.tprintf("%s:%d:%d: %s", diagnostic.span.path, diagnostic.span.line, diagnostic.span.column, diagnostic.message)
	}
	if len(output.compiled.diagnostics) > 0 {
		diagnostic := output.compiled.diagnostics[0]
		return fmt.tprintf("%s:%d:%d: theme rejected (%v)", diagnostic.path, diagnostic.span.line, diagnostic.span.column, diagnostic.code)
	}
	return "Theme compilation failed; the last good palette remains active."
}

gallery_theme_output_adopt :: proc(
	app: ^App,
	rt: ^alicorn.Runtime,
	candidate: ^theme.Theme_JSON_Compile_Output,
) -> (adopted: bool) {
	if app == nil || rt == nil || candidate == nil || !candidate.ok { return }
	if len(candidate.compiled.theme.colors) == 0 {
		gallery_theme_status_set(app, "The theme must contain at least one color token.")
		return
	}
	if app.active_output.ok && !theme.theme_preview_structure_compatible(app.active_output, candidate^) {
		gallery_theme_status_set(app, "Rejected: token names, bindings, lengths, recipes, and materials must stay fixed.")
		return
	}
	runtime_theme, adapted := gallery_runtime_theme_build(candidate, app.typed_style_active, false, app.allocator)
	if !adapted {
		gallery_theme_status_set(app, "Theme compiled but could not adapt to Alicorn's runtime style contract.")
		return
	}
	defer theme.theme_runtime_style_theme_destroy(&runtime_theme, app.allocator)
	previous_fill := app.typed_style_active.fill
	new_fill := gallery_theme_core_color(runtime_theme, .Accent)
	replacement_result := alicorn.Style_Theme_Replace_Result.Replaced
	if app.active_output.ok {
		prepared, prepare_result := alicorn.style_theme_replace_prepare(rt, app.registered_theme, runtime_theme)
		switch prepare_result {
		case .Rejected:
			gallery_theme_status_set(app, "Alicorn rejected the candidate; the last good theme remains active.")
			return
		case .Unchanged:
			replacement_result = .Unchanged
		case .Prepared:
			replacement_result = alicorn.style_theme_replace_commit(rt, &prepared)
			if replacement_result == .Rejected {
				gallery_theme_status_set(app, "Alicorn rejected the staged candidate at commit; the last good theme remains active.")
				return
			}
		}
		if replacement_result == .Replaced {
			app.theme_generation += 1
			if app.theme_generation == 0 { app.theme_generation = 1 }
			gallery_theme_status_set(app, fmt.tprintf("Applied theme generation %d from theme.json.", app.theme_generation))
		} else {
			gallery_theme_status_set(app, "Theme values unchanged; developer metadata was refreshed without advancing the appearance generation.")
		}
	} else {
		registered := alicorn.style_theme_register(rt, runtime_theme)
		if registered == 0 {
			gallery_theme_status_set(app, "Alicorn rejected the initial runtime theme.")
			return
		}
		app.registered_theme = registered
		app.theme_generation = 1
		gallery_theme_status_set(app, "Custom theme loaded. Edit theme.json or stage typed values in the Gallery.")
	}
	if previous_fill != new_fill {
		app.typed_style_active.fill = new_fill
		if app.typed_style_draft.fill == previous_fill { app.typed_style_draft.fill = new_fill }
		app.typed_style_generation += 1
		if app.typed_style_generation == 0 { app.typed_style_generation = 1 }
	}
	if !app.theme_choice_explicit { app.theme_choice = .Custom }
	alicorn.invalidate_root(rt, "Gallery theme candidate and provenance adopted")
	theme.theme_json_compile_output_destroy(&app.active_output, app.allocator)
	app.active_output = candidate^
	candidate^ = theme.Theme_JSON_Compile_Output{}
	return true
}

gallery_typed_style_candidate_adopt :: proc(app: ^App, rt: ^alicorn.Runtime, candidate: ^Gallery_Typed_Style_Candidate) -> bool {
	if app == nil || rt == nil || candidate == nil || !candidate.valid { return false }
	if candidate.request_generation != app.latest_request_generation {
		gallery_theme_status_set(app, fmt.tprintf("Discarded stale typed candidate %d.", candidate.request_generation))
		candidate^ = {}
		return false
	}
	if !gallery_typed_style_values_valid(candidate.values) {
		gallery_theme_status_set(app, "Rejected invalid typed candidate; the last good appearance remains active.")
		candidate^ = {}
		return false
	}
	if gallery_typed_style_values_equal(candidate.values, app.typed_style_active) {
		gallery_theme_status_set(app, fmt.tprintf("Candidate %d is unchanged; no Runtime generation or retained work was requested.", candidate.request_generation))
		candidate^ = {}
		return false
	}
	if !app.active_output.ok || app.registered_theme == 0 {
		gallery_theme_status_set(app, "Rejected: custom Runtime theme is not ready; the last good appearance remains active.")
		candidate^ = {}
		return false
	}
	runtime_theme, built := gallery_runtime_theme_build(&app.active_output, candidate.values, true, app.allocator)
	if !built {
		gallery_theme_status_set(app, "Rejected: typed Runtime theme could not be prepared; the last good appearance remains active.")
		candidate^ = {}
		return false
	}
	defer theme.theme_runtime_style_theme_destroy(&runtime_theme, app.allocator)

	prepared, prepare_result := alicorn.style_theme_replace_prepare(rt, app.registered_theme, runtime_theme)
	if prepare_result == .Rejected {
		gallery_theme_status_set(app, "Rejected: Runtime theme preparation failed; the last good appearance remains active.")
		candidate^ = {}
		return false
	}
	runtime_replaced := false
	if prepare_result == .Prepared {
		result := alicorn.style_theme_replace_commit(rt, &prepared)
		if result == .Rejected {
			gallery_theme_status_set(app, "Rejected: Runtime commit preconditions changed; the last good appearance remains active.")
			candidate^ = {}
			return false
		}
		runtime_replaced = result == .Replaced
	}

	app.typed_style_active = candidate.values
	app.typed_style_provenance = candidate.provenance
	app.typed_style_generation += 1
	if app.typed_style_generation == 0 { app.typed_style_generation = 1 }
	if runtime_replaced { app.theme_generation += 1 }
	if app.theme_generation == 0 { app.theme_generation = 1 }
	app.typed_style_last_adoption_ms = f64(time.diff(candidate.requested_at, time.now()))/f64(time.Millisecond)
	app.typed_style_measurement_before = rt.stats
	app.typed_style_measurement_pending = true
	alicorn.invalidate_root(rt, "Gallery typed style candidate adopted")
	gallery_theme_status_set(app, fmt.tprintf(
		"Applied typed candidate %d in %.2f ms; Runtime theme generation %d.",
		candidate.request_generation, app.typed_style_last_adoption_ms, app.theme_generation,
	))
	candidate^ = {}
	return true
}

gallery_generate_geometry :: proc(app: ^App, rt: ^alicorn.Runtime) {
	if app == nil || rt == nil || app.geometry_surface == 0 || app.geometry_ready { return }
	surface, ok := alicorn.gpu_surface_context(rt, app.geometry_surface)
	if !ok || surface.logical_bounds.w <= 0 || surface.logical_bounds.h <= 0 { return }
	width := min(surface.logical_bounds.w, 520)
	height := max(surface.logical_bounds.h, 40)
	app.geometry_width = surface.logical_bounds.w
	app.geometry_height = surface.logical_bounds.h
	rectangles: [24]alicorn.GPU_Surface_Filled_Rectangle
	bars := len(rectangles)
	gap := f32(3)
	bar_width := max((width-f32(bars-1)*gap)/f32(bars), 1)
	accent := alicorn.Color{0.32, 0.62, 0.95, 1}
	muted := alicorn.Color{0.24, 0.30, 0.40, 1}
	for index in 0..<bars {
		height_fraction := 0.18 + 0.68*f32((index*37+13)%100)/100
		bar_height := height*height_fraction
		rectangles[index] = alicorn.GPU_Surface_Filled_Rectangle{
			bounds=alicorn.Rect{f32(index)*(bar_width+gap), height-bar_height, bar_width, bar_height},
			color=accent if index%4 == 0 else muted,
		}
	}
	segments := [1]alicorn.GPU_Surface_Line_Segment{{
		start={0, height-1},
		end={width, height-1},
		thickness=1,
		color=muted,
	}}
	if alicorn.gpu_surface_update_geometry_with_rectangles(rt, app.geometry_surface, rectangles[:], segments[:], nil) {
		app.geometry_ready = true
	}
}

gallery_after_frame :: proc(app: ^App, rt: ^alicorn.Runtime) {
	gallery_generate_geometry(app, rt)
	gallery_update_signal(app, rt)

	if app.typed_style_measurement_pending {
		before := app.typed_style_measurement_before
		after := rt.stats
		app.typed_style_stage_counters = Gallery_Stage_Counters{
			descriptions=after.descriptions_emitted-before.descriptions_emitted,
			reconcile_nodes=after.reconcile_nodes_visited-before.reconcile_nodes_visited,
			measure_requests=after.measure_requests-before.measure_requests,
			text_shapes=after.text_shape_requests-before.text_shape_requests,
			layout_nodes=after.layout_nodes_visited-before.layout_nodes_visited,
			paint_nodes=after.paint_nodes_visited-before.paint_nodes_visited,
			composition_nodes=after.composition_nodes_visited-before.composition_nodes_visited,
		}
		app.typed_style_measurement_pending = false
		// Publish the captured counters once. This feedback-only description is
		// intentionally bounded and is not part of the paint-only Runtime path.
		alicorn.invalidate_root(rt, "Gallery typed candidate counters published")
	}

	if app.pending_theme_ready {
		candidate := app.pending_theme_output
		generation := app.pending_theme_generation
		app.pending_theme_output = theme.Theme_JSON_Compile_Output{}
		app.pending_theme_generation = 0
		app.pending_theme_ready = false
		if generation != app.latest_request_generation {
			gallery_theme_status_set(app, fmt.tprintf("Discarded stale theme candidate %d; a newer request exists.", generation))
			alicorn.invalidate_root(rt, "Gallery stale theme candidate status")
		} else {
			if !gallery_theme_output_adopt(app, rt, &candidate) {
				alicorn.invalidate_root(rt, "Gallery theme candidate rejection status")
			}
		}
		theme.theme_json_compile_output_destroy(&candidate, app.allocator)
	}
	if app.typed_style_candidate_pending {
		candidate := app.typed_style_candidate
		app.typed_style_candidate = {}
		app.typed_style_candidate_pending = false
		if !gallery_typed_style_candidate_adopt(app, rt, &candidate) {
			alicorn.invalidate_root(rt, "Gallery typed candidate result status")
		}
	}

	if app.pending_notice {
		app.pending_notice = false
		_ = alicorn.notice_post(rt, alicorn.Notice{
			id="gallery-status",
			title="Control Gallery",
			message="Notices are persistent until dismissed or resolved by the application.",
			severity=.Success,
			lifetime=.Persistent,
			placement=.Toast,
		}, 0)
	}
	if app.pending_notice_dismiss {
		app.pending_notice_dismiss = false
		_ = alicorn.notice_dismiss(rt, "gallery-status")
	}
	gallery_typed_style_capture_inspection(app, rt)

	if !app.smoke { return }
	if app.smoke_stage < GALLERY_SECTION_COUNT {
		app.section = Section(app.smoke_stage)
		app.smoke_stage += 1
		alicorn.invalidate_root(rt, "gallery smoke section")
	} else if !app.smoke_dialog_shown {
		app.smoke_dialog_shown = true
		app.dialog_open = true
		alicorn.invalidate_root(rt, "gallery smoke modal")
	} else {
		fmt.println("gallery_smoke", "sections", GALLERY_SECTION_COUNT, "modal", true, "ok", true)
		os.exit(0)
	}
}

gallery_drag :: proc(app: ^App, rt: ^alicorn.Runtime, event: alicorn.Drag_Event) {
	if app == nil || rt == nil || event.kind != .Dropped { return }
	source_index := -1
	target_index := -1
	for item, index in app.order {
		if u64(item.id) == event.source.value { source_index = index }
		if u64(item.id) == event.target.value { target_index = index }
	}
	if source_index < 0 || target_index < 0 {
		gallery_drag_status_set(app, "Drop ignored: the source or target is no longer in application state.")
		return
	}
	insert := target_index
	if event.position == .After { insert += 1 }
	if insert > source_index { insert -= 1 }
	if insert == source_index {
		gallery_drag_status_set(app, fmt.tprintf("Dropped %s at its existing position.", app.order[source_index].label))
		return
	}
	moved := app.order[source_index]
	if insert < source_index {
		for index := source_index; index > insert; index -= 1 {
			app.order[index] = app.order[index-1]
		}
	} else {
		for index := source_index; index < insert; index += 1 {
			app.order[index] = app.order[index+1]
		}
	}
	app.order[insert] = moved
	app.selected_order = insert
	gallery_drag_status_set(app, fmt.tprintf("Moved %s to position %d.", moved.label, insert+1))
	alicorn.invalidate_root(rt, "gallery drag reorder adopted")
}

gallery_menu_command :: proc(app: ^App, rt: ^alicorn.Runtime, command: alicorn.Action_ID) {
	switch command {
	case GALLERY_ACTION_OVERVIEW: gallery_set_section(app, rt, .Overview)
	case GALLERY_ACTION_CONTROLS: gallery_set_section(app, rt, .Controls)
	case GALLERY_ACTION_COLLECTIONS: gallery_set_section(app, rt, .Collections)
	case GALLERY_ACTION_LAYOUT: gallery_set_section(app, rt, .Layout)
	case GALLERY_ACTION_OVERLAYS: gallery_set_section(app, rt, .Overlays)
	case GALLERY_ACTION_MOTION: gallery_set_section(app, rt, .Motion)
	case GALLERY_ACTION_ALIKIT: gallery_set_section(app, rt, .AliKit)
	case GALLERY_ACTION_RELOAD_THEME:
		app.theme_choice_explicit = false
		gallery_start_compile(app)
		alicorn.invalidate_root(rt, "gallery theme reload requested")
	case GALLERY_ACTION_ABOUT:
		app.pending_notice = true
		alicorn.invalidate_root(rt, "gallery about requested")
	case:
	}
}

gallery_apply_command :: proc(app: ^App, command: alicorn.Action_ID) {
	switch command {
	case GALLERY_ACTION_RENAME:
		app.renamed_record = true
		gallery_command_status_set(app, fmt.tprintf("Renamed record %03d from the context menu.", app.selected_record+1))
	case GALLERY_ACTION_DUPLICATE:
		gallery_command_status_set(app, fmt.tprintf("Duplicate requested for record %03d.", app.selected_record+1))
	case GALLERY_ACTION_DELETE:
		gallery_command_status_set(app, fmt.tprintf("Delete requested for record %03d.", app.selected_record+1))
	case:
		gallery_command_status_set(app, "Command dispatched.")
	}
}

gallery_record_label :: proc(app: ^App, record_id: int) -> string {
	label := fmt.tprintf("Record %03d · %s", record_id+1, "stable")
	if app != nil && app.renamed_record && record_id == app.selected_record {
		return fmt.tprintf("Record %03d · renamed", record_id+1)
	}
	return label
}

gallery_section_content :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.key_scope(ctx, u64(int(app.section)+1)) {
		switch app.section {
		case .Overview: gallery_showcase(app, ctx)
		case .Controls: gallery_controls(app, ctx)
		case .Collections: gallery_collections(app, ctx)
		case .Layout: gallery_layout(app, ctx)
		case .Overlays: gallery_overlays_section(app, ctx)
		case .Motion: gallery_motion_themes(app, ctx)
		case .AliKit: gallery_alikit_components(app, ctx)
		case .Count:
		}
	}
}

gallery_navigation :: proc(app: ^App, ctx: ^ui.UI) {
	if ctx.runtime.viewport.w < GALLERY_COMPACT_NAV_WIDTH {
		options: [GALLERY_SECTION_COUNT]alicorn.Select_Option
		for title, index in GALLERY_SECTION_TITLES {
			options[index] = alicorn.Select_Option{key=u64(index+1), label=title}
		}
		choice := alicorn.select_control(
			ctx,
			"gallery-section-select",
			"Section",
			options[:],
			u64(int(app.section)+1),
			style=ui.layout_style(width=-1, height=34),
		)
		if choice.changed && choice.selected_key > 0 && choice.selected_key <= GALLERY_SECTION_COUNT {
			app.section = Section(choice.selected_key-1)
		}
		return
	}

	items: [GALLERY_SECTION_COUNT]alicorn.Tab_Bar_Item
	for title, index in GALLERY_SECTION_TAB_LABELS {
		items[index] = alicorn.Tab_Bar_Item{
			key=ui.key_u64(u64(index+1)),
			label=title,
			selected=app.section == Section(index),
			tooltip=GALLERY_SECTION_TITLES[index],
		}
	}
	compact_height := ctx.runtime.viewport.h < GALLERY_COMPACT_HEIGHT
	bar_height := f32(40) if !compact_height else 34
	min_tab_width := f32(82) if ctx.runtime.viewport.w >= 820 else 64
	max_tab_width := f32(134) if ctx.runtime.viewport.w >= 820 else 100
	result := alicorn.tab_bar(
		ctx,
		"gallery-sections",
		items[:],
		options=alicorn.Tab_Bar_Options{
			min_tab_width=min_tab_width, max_tab_width=max_tab_width, height=bar_height, gap=2,
			presentation=.Compact, appearance=.Connected,
			selected_fill=alicorn.style_color(ctx, .Surface),
			selected_text=alicorn.style_color(ctx, .Text), selected_fill_set=true,
		},
		style=ui.layout_style(.Row, height=bar_height, clip=true),
	)
	if result.action == .Select && result.item_index >= 0 && result.item_index < GALLERY_SECTION_COUNT {
		app.section = Section(result.item_index)
	}
}

gallery_header :: proc(app: ^App, ctx: ^ui.UI) {
	compact_height := ctx.runtime.viewport.h < GALLERY_COMPACT_HEIGHT
	header_height := f32(70) if !compact_height else 48
	icon_extent := f32(42) if !compact_height else 34
	title_size := f32(27) if !compact_height else 22
	if ui.row(ctx, key="gallery-header", height=header_height, gap=13, align=.Center) {
		if ctx.runtime.viewport.w >= 460 {
			if ui.panel(ctx, width=icon_extent, height=icon_extent, radius=13, align=.Center, justify=.Center,
				fill=alicorn.style_color(ctx, .Subtle_Surface), material=app.kit_gallery_material,
				physical_height=1, label="Alicorn") {
				_ = ui.icon(ctx, .Radio_Selected, size=icon_extent*0.55, color_role=.Accent)
			}
		}
		if ui.column(ctx, grow=1, gap=1) {
			ui.text(ctx, "ALICORN  /  NATIVE UI", size=10, color=alicorn.style_color(ctx, .Accent),
				text_style=alicorn.Text_Style{font_weight=alicorn.FONT_WEIGHT_SEMIBOLD, overflow=.Ellipsis})
			ui.text(ctx, "Control Gallery", size=title_size,
				text_style=alicorn.Text_Style{font_weight=alicorn.FONT_WEIGHT_BOLD, overflow=.Ellipsis})
		}
		if ui.row(ctx, width=174, height=36, gap=6, align=.Center, label="Gallery palette") {
			if ui.button(ctx, "Ember", key="header-ember", width=84, height=34, variant=.Toolbar,
				state=ui.Button_State{selected=app.theme_choice == .Ember}) {
				gallery_choose_theme(app, ctx, .Ember)
			}
			if ui.button(ctx, "Paper", key="header-paper", width=84, height=34, variant=.Toolbar,
				state=ui.Button_State{selected=app.theme_choice == .Light}) {
				gallery_choose_theme(app, ctx, .Light)
			}
		}
	}
}

gallery_footer :: proc(ctx: ^ui.UI, compact: bool) {
	height := f32(20) if !compact else 18
	text_size := f32(11) if !compact else 10
	if ui.row(ctx, height=height, gap=12, align=.Center) {
		muted := alicorn.style_color(ctx, .Muted_Text)
		shortcut :: "⌘1–7" when ODIN_OS == .Darwin else "Ctrl+1–7"
		ui.text(ctx, shortcut + "  Switch sections", size=text_size, color=muted,
			style=ui.layout_style(.Row, grow=1), text_style=alicorn.Text_Style{overflow=.Ellipsis})
		ui.text(ctx, "ODIN  ·  SDL_GPU", size=text_size, font=.Monospace, color=muted)
	}
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	theme_id := gallery_active_theme(app)
	scope := alicorn.Style_Environment_Scope{}
	if theme_id != 0 {
		scope = alicorn.style_environment_push(ctx, alicorn.Style_Environment{theme=theme_id})
	}

	compact := ctx.runtime.viewport.w < 820 || ctx.runtime.viewport.h < GALLERY_COMPACT_HEIGHT
	outer_gap := f32(9) if !compact else 6
	if ui.panel(ctx, grow=1, padding=12 if compact else 22, gap=outer_gap, clip=true,
		fill=alicorn.style_color(ctx, .Window_Background), label="Control Gallery") {
		gallery_header(app, ctx)
		if ui.column(ctx, grow=1, clip=true) {
			gallery_navigation(app, ctx)
			if ui.panel(ctx, key="gallery-workspace", grow=1, clip=true,
				corner_radii={top_right=14, bottom_right=14, bottom_left=14}, label="Gallery workspace") {
				region := alicorn.scroll_region_begin(ctx, key=ui.key_u64(u64(int(app.section)+1)),
					content_height_auto=true, line_height=28,
					style=ui.layout_style(.Column, grow=1, clip=true),
					label="Gallery section content", axes=.Vertical, focusable=true)
				if region.id != 0 {
					if ui.column(ctx, gap=12 if compact else 16, padding=12 if compact else 18, label="gallery-section") {
						gallery_section_content(app, ctx)
					}
					alicorn.scroll_region_end(ctx)
				}
			}
		}
		gallery_footer(ctx, compact)
	}

	if scope.active { alicorn.style_environment_pop(ctx, scope) }
}

gallery_window_appearance :: proc(state: rawptr, rt: ^alicorn.Runtime) -> alicorn.Window_Chrome_Appearance {
	app := cast(^App)state
	environment := rt.style_environment
	if theme_id := gallery_active_theme(app); theme_id != 0 { environment.theme = theme_id }
	return alicorn.Window_Chrome_Appearance{
		defined=true,
		background=alicorn.style_environment_color(rt, environment, .Window_Background),
		foreground=alicorn.style_environment_color(rt, environment, .Text),
	}
}

gallery_palette :: proc(hex_colors: [alicorn.STYLE_COLOR_ROLE_COUNT]u32) -> alicorn.Style_Theme {
	palette := alicorn.DEFAULT_STYLE_THEME
	for hex, role in hex_colors { palette.colors[role] = ui.rgb(hex) }
	variants := [4]alicorn.Button_Variant{.Default, .Primary, .Toolbar, .Danger}
	for variant in variants {
		recipe := &palette.button_recipes.recipes[int(variant)]
		recipe.shape = alicorn.surface_shape_uniform_corner_radius(6)
		recipe.state_transitions.hovered.surface = alicorn.Style_Transition{duration=120*time.Millisecond, easing=.Ease}
	}
	return palette
}

gallery_initialize :: proc(app: ^App, rt: ^alicorn.Runtime) {
	if app == nil || rt == nil { return }
	app.allocator = context.allocator
	app.theme_path = gallery_theme_path_resolve(app.allocator)
	if !app.record_ids_initialized {
		for record_id in 0..<GALLERY_RECORD_COUNT { app.record_ids[record_id] = record_id }
		app.record_ids_initialized = true
	}

	// Register two palettes over the built-in component recipes.
	ember_colors := [alicorn.STYLE_COLOR_ROLE_COUNT]u32{
		0x191615, 0x272220, 0x352B26, 0x1D1918, // window, surface, subtle, editor
		0xFAEEE1, 0xC2B1A4, 0xF0B681, 0xF8C69A, 0xDDA26E, 0x261711, // text and accent
		0x785034, 0xFAD69F, 0xFAD69F, 0x58473D, 0x994542, 0x87B397,
		0x272220, 0x746257,
	}
	app.ember_theme = alicorn.style_theme_register(rt, gallery_palette(ember_colors))

	light_colors := [alicorn.STYLE_COLOR_ROLE_COUNT]u32{
		0xEBE2D6, 0xFAF5EC, 0xF1E3D2, 0xFFF9F1,
		0x2B201B, 0x6B554B, 0x9A481E, 0x813713, 0x682B12, 0xFFFFFF,
		0xDFC3A8, 0x883F20, 0x704026, 0xC8AE9A, 0x9C3434, 0x366B52,
		0xEFE4D8, 0xA99282,
	}
	app.light_theme = alicorn.style_theme_register(rt, gallery_palette(light_colors))

	// One scoped theme carries namespaced extension colors for gradient and
	// shape demos. The runtime copies tokens and bindings on registration.
	surface_theme := alicorn.DEFAULT_STYLE_THEME
	surface_theme.color_tokens = {
		alicorn.Color{0.12, 0.38, 0.62, 1},
		alicorn.Color{0.08, 0.70, 0.68, 1},
		alicorn.Color{0.96, 0.60, 0.24, 1},
		alicorn.Color{0.62, 0.42, 0.92, 1},
	}
	start_role := alicorn.style_extension_color_role_id("app.gallery.surface", "gradient.start")
	end_role := alicorn.style_extension_color_role_id("app.gallery.surface", "gradient.end")
	arc_role := alicorn.style_extension_color_role_id("app.gallery.surface", "arc")
	ring_role := alicorn.style_extension_color_role_id("app.gallery.surface", "ring")
	surface_theme.extension_color_roles = {
		alicorn.Style_Extension_Color_Role_Binding{start_role, alicorn.Style_Color_Token_ID(1)},
		alicorn.Style_Extension_Color_Role_Binding{end_role, alicorn.Style_Color_Token_ID(2)},
		alicorn.Style_Extension_Color_Role_Binding{arc_role, alicorn.Style_Color_Token_ID(3)},
		alicorn.Style_Extension_Color_Role_Binding{ring_role, alicorn.Style_Color_Token_ID(4)},
	}
	app.surface_theme = alicorn.style_theme_register(rt, surface_theme)

	// One subtle analytic material is reused by the hero and showcase cards.
	// Flat controls keep their default zero-cost recipes.
	app.kit_gallery_material = alicorn.style_material_register(rt, alicorn.Style_Material{
		kind=.Analytic_Relief,
		bevel_width=1.2,
		bevel_strength=0.24,
		inner_shadow_strength=0.08,
		outer_shadow_strength=0.18,
		outer_shadow_radius=5,
	})

	if app.theme_path != "" {
		gallery_theme_status_set(app, "Preparing the custom theme from theme.json…")
	} else {
		gallery_theme_status_set(app,
			"theme.json not found. Launch from the repository or keep the executable in its build tree.")
	}
}

gallery_start :: proc(app: ^App, waker: ui.Application_Waker) {
	app.waker = waker
	gallery_start_compile(app)
}

gallery_wake :: proc(app: ^App, ctx: ui.Application_Context) {
	sync.mutex_lock(&app.completion_mutex)
	complete := app.worker_complete
	read_failed := app.read_failed
	candidate_generation := app.candidate_request_generation
	candidate := app.candidate
	app.candidate = theme.Theme_JSON_Compile_Output{}
	app.candidate_request_generation = 0
	app.worker_complete = false
	app.read_failed = false
	sync.mutex_unlock(&app.completion_mutex)
	if !complete { return }
	if app.worker != nil {
		thread.join(app.worker)
		thread.destroy(app.worker)
		app.worker = nil
	}
	app.compiling = false
	if read_failed {
		gallery_theme_status_set(app, "Could not read the resolved theme.json file; check that it exists and is readable.")
	} else if !candidate.ok {
		gallery_theme_status_set(app, gallery_compile_error_text(&candidate))
	} else if candidate_generation != app.latest_request_generation {
		gallery_theme_status_set(app, fmt.tprintf("Discarded stale theme candidate %d; the last good theme remains active.", candidate_generation))
	} else {
		// Transfer the owned compiler output to the UI-thread candidate slot.
		// Adoption happens only in on_after_frame, where Runtime is between
		// descriptions and no callback can interleave with prepare/commit.
		if app.pending_theme_ready {
			theme.theme_json_compile_output_destroy(&app.pending_theme_output, app.allocator)
		}
		app.pending_theme_output = candidate
		candidate = theme.Theme_JSON_Compile_Output{}
		app.pending_theme_generation = candidate_generation
		app.pending_theme_ready = true
	}
	theme.theme_json_compile_output_destroy(&candidate, app.allocator)
	ui.invalidate(ctx, "Control Gallery theme compilation completed")
}

gallery_stop :: proc(app: ^App) {
	if app.worker != nil {
		thread.join(app.worker)
		thread.destroy(app.worker)
		app.worker = nil
	}
	theme.theme_json_compile_output_destroy(&app.candidate, app.allocator)
	theme.theme_json_compile_output_destroy(&app.active_output, app.allocator)
	theme.theme_json_compile_output_destroy(&app.pending_theme_output, app.allocator)
	if app.theme_path != "" { delete(app.theme_path, app.allocator) }
	app.typed_style_candidate = {}
	app.typed_style_candidate_pending = false
}

gallery_install_menus :: proc(app: ^App) {
	app.menu_view_items = [9]alicorn.Menu_Item{
		{kind=.Command, command=GALLERY_ACTION_OVERVIEW, label="Workbench", state=alicorn.Action_State{enabled=true}, shortcut=alicorn.Menu_Shortcut{'1', {.Primary}}},
		{kind=.Command, command=GALLERY_ACTION_CONTROLS, label="Controls", state=alicorn.Action_State{enabled=true}, shortcut=alicorn.Menu_Shortcut{'2', {.Primary}}},
		{kind=.Command, command=GALLERY_ACTION_COLLECTIONS, label="Collections", state=alicorn.Action_State{enabled=true}, shortcut=alicorn.Menu_Shortcut{'3', {.Primary}}},
		{kind=.Command, command=GALLERY_ACTION_LAYOUT, label="Layout & surfaces", state=alicorn.Action_State{enabled=true}, shortcut=alicorn.Menu_Shortcut{'4', {.Primary}}},
		{kind=.Command, command=GALLERY_ACTION_OVERLAYS, label="Overlays & commands", state=alicorn.Action_State{enabled=true}, shortcut=alicorn.Menu_Shortcut{'5', {.Primary}}},
		{kind=.Command, command=GALLERY_ACTION_MOTION, label="Motion & themes", state=alicorn.Action_State{enabled=true}, shortcut=alicorn.Menu_Shortcut{'6', {.Primary}}},
		{kind=.Command, command=GALLERY_ACTION_ALIKIT, label="AliKit components", state=alicorn.Action_State{enabled=true}, shortcut=alicorn.Menu_Shortcut{'7', {.Primary}}},
		{kind=.Separator},
		{kind=.Command, command=GALLERY_ACTION_RELOAD_THEME, label="Reload theme.json", state=alicorn.Action_State{enabled=true}, shortcut=alicorn.Menu_Shortcut{'R', {.Primary}}},
	}
	app.menu_help_items = [1]alicorn.Menu_Item{
		{kind=.Command, command=GALLERY_ACTION_ABOUT, label="About the Control Gallery", state=alicorn.Action_State{enabled=true}},
	}
	app.menus[0] = alicorn.Menu{label="View", items=app.menu_view_items[:]}
	app.menus[1] = alicorn.Menu{label="Help", items=app.menu_help_items[:]}
}

main :: proc() {
	name, ok := ui.text_buffer("Alicorn")
	if !ok { return }
	app := App{
		name=name,
		gain=0.65,
		density_key=2,
		selected_record=41,
		record_count=GALLERY_RECORD_COUNT,
		selected_order=0,
		active_doc=0,
		motion_choice=0,
		kit_progress_value=64,
		kit_segmented_value=1,
		kit_radio_value=2,
		kit_component_radius=10,
		kit_notice_visible=true,
		theme_choice=.Ember,
		theme_choice_explicit=true,
		typed_style_active=Gallery_Typed_Style{
			fill=alicorn.Color{0.30, 0.56, 0.82, 1},
			radius=6,
			button_height=36,
			font_size=14,
			padding=12,
			hover_duration_ms=180,
		},
		typed_style_draft=Gallery_Typed_Style{
			fill=alicorn.Color{0.30, 0.56, 0.82, 1},
			radius=6,
			button_height=36,
			font_size=14,
			padding=12,
			hover_duration_ms=180,
		},
		typed_style_generation=1,
		typed_style_provenance=gallery_typed_style_default_provenance(),
		signal_preset=.Harmonic,
		signal_position=1,
		signal_show_grid=true,
		docs={
			{title="main.odin", open=true, dirty=true},
			{title="theme.json", open=true, dirty=false},
			{title="README.md", open=true, dirty=false},
		},
		order={
			{id=1, label="Foundations"},
			{id=2, label="Controls"},
			{id=3, label="Collections"},
			{id=4, label="Layout"},
			{id=5, label="Overlays"},
		},
	}
	for argument in os.args {
		if argument == "--smoke" {
			app.smoke = true
		} else if argument == "--dialog" {
			app.dialog_open = true
		} else if strings.has_prefix(argument, "--section=") {
			// Developer affordance for repeatable screenshots and focused review.
			index, ok := strconv.parse_int(strings.trim_prefix(argument, "--section="))
			if ok && index >= 0 && index < GALLERY_SECTION_COUNT {
				app.section = Section(index)
			}
		} else if strings.has_prefix(argument, "--theme=") {
			switch strings.trim_prefix(argument, "--theme=") {
			case "light":
				app.theme_choice = .Light
				app.theme_choice_explicit = true
			case "custom":
				app.theme_choice = .Custom
				app.theme_choice_explicit = false
			case "default":
				app.theme_choice = .Default
				app.theme_choice_explicit = true
			case:
				app.theme_choice = .Ember
				app.theme_choice_explicit = true
			}
		}
	}
	defer ui.text_buffer_destroy(&app.name)
	gallery_install_menus(&app)

	ui.run(
		&app,
		render,
		title="Alicorn · Control Gallery",
		width=1180,
		height=756,
		render_overlays=gallery_render_overlays,
		on_initialize=gallery_initialize,
		on_start=gallery_start,
		on_wake=gallery_wake,
		on_stop=gallery_stop,
		on_after_frame=gallery_after_frame,
		on_drag=gallery_drag,
		on_menu_command=gallery_menu_command,
		menus=app.menus[:],
		window_decorations=.Integrated_Title_Bar,
		window_chrome_appearance=gallery_window_appearance,
	)
}
