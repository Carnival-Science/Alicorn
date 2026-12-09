// Issues #191 and #192: one keyed-row application, six bookkeeping strategies.
//
// Every mode describes the same rows, labels, buttons and selection and must
// produce the same retained output. Only how the application keeps the
// runtime informed differs:
//
//   Root       every change calls invalidate_root; rows are plain containers.
//   Region     one keyed region per row with one application-owned revision.
//   Hand       shell + label + action regions with three revisions per row
//              (the hand-optimized "app" mode of issue #190), including the
//              manual ancestor clear a nested label change needs.
//   Receipts   the same three regions through the ledger. The application keeps
//              plain values, declares what each region consumed, and publishes
//              a receipt after a mutation.
//   Observed   the same three regions through the ledger with Observed(T)
//              wrappers; get() declares, set() filters equal writes and
//              publishes.
//   Broadcast  Observed, but row selection is one shared Observed(i64) that every
//              row reads. This is the issue #192 fan-out the primitives are
//              meant to avoid.
//
// Lines tagged `// bk:<mode>` are the bookkeeping an author maintains only for
// that strategy; tools can count them (see docs/research/issue-191-192).
package observed_regions

import "base:runtime"
import "core:fmt"
import "core:sync"
import alicorn "alicorn:runtime"

FONT_DATA :: #load("../../../assets/fonts/AtkinsonHyperlegibleNext-Variable.ttf")

MAX_ROWS :: 3100
ROW_HEIGHT :: f32(28)
ROW_INNER_HEIGHT :: f32(20)
ROW_PADDING :: f32(4)
LABEL_WIDTH :: f32(140)
BUTTON_WIDTH :: f32(72)
ROW_WIDTH_NARROW :: f32(240)
ROW_WIDTH_WIDE :: f32(320)
VIEWPORT_WIDTH :: f32(1280)
VIEWPORT_HEIGHT :: f32(900)
TEXT_COLOR :: alicorn.Color{0.90, 0.93, 0.97, 1}

LABEL_DOMAIN :: u16(2)
WIDTH_DOMAIN :: u16(3)
SELECTED_DOMAIN :: u16(4)
STRUCTURE_ID :: Value_ID((u64(5) << 48) | 1)

Mode :: enum { Root, Region, Hand, Receipts, Observed, Broadcast }

// Seeded_Bug injects one of the stale-output mistakes an author can make, so a
// test can prove which strategies the fresh-runtime oracle must catch.
Seeded_Bug :: enum {
	None,
	Raw_Label_Read,       // ledger modes: the label region reads the field, not get()/declare
	Skip_Ancestor_Clear,  // Hand: a nested label change forgets to clear the shell
	Forgot_Publish,       // every mode: the value is written, nothing is invalidated
}

mode_name :: proc(mode: Mode) -> string {
	switch mode {
	case .Root:      return "root"
	case .Region:    return "region"
	case .Hand:      return "hand"
	case .Receipts:  return "receipts"
	case .Observed:  return "observed"
	case .Broadcast: return "broadcast"
	}
	return "unknown"
}

uses_ledger :: proc(mode: Mode) -> bool {
	return mode == .Receipts || mode == .Observed || mode == .Broadcast
}

SITE_ROOT :: alicorn.Source_Site{"tests/fixtures/observed_regions/app.odin", 1, 1, "observed-regions-root"}
SITE_COLUMN :: alicorn.Source_Site{"tests/fixtures/observed_regions/app.odin", 2, 1, "observed-regions-rows"}

Row :: struct {
	id:             int,
	label:          Observed(string), // bk:observed
	selected:       Observed(bool), // bk:observed
	width_class:    Observed(int), // bk:observed
	// Application-owned revisions: one for Region, three for Hand.
	rev:            u64, // bk:region
	shell_rev:      u64, // bk:hand
	label_rev:      u64, // bk:hand
	action_rev:     u64, // bk:hand
}

App :: struct {
	mode:        Mode,
	count:       int,
	next_id:     int,
	rows:        []Row,
	selection:   Selection,
	selected_obs: Observed(i64), // bk:broadcast
	structure:   Observed(u64), // bk:observed
	theme_id:    alicorn.Style_Theme_ID,
	theme:       alicorn.Style_Theme,
	seed:        Seeded_Bug,
}

Row_Keys :: struct {
	row:           [MAX_ROWS]string,
	bg:            [MAX_ROWS]string,
	label_text:    [MAX_ROWS]string,
	button:        [MAX_ROWS]string,
	label_region:  [MAX_ROWS]string,
	action_region: [MAX_ROWS]string,
	base_label:    [MAX_ROWS]string,
	edited_label:  [MAX_ROWS]string,
}

KEYS: Row_Keys
KEYS_ONCE: sync.Once

// The keys live for the process: they stand in for an application's durable
// item keys, so they use the heap allocator rather than a test's allocator.
init_keys :: proc() {
	sync.once_do(&KEYS_ONCE, proc() {
		heap := runtime.heap_allocator()
		for id in 0..<MAX_ROWS {
			KEYS.row[id] = fmt.aprintf("row-%04d", id, allocator = heap)
			KEYS.bg[id] = fmt.aprintf("row-%04d-bg", id, allocator = heap)
			KEYS.label_text[id] = fmt.aprintf("row-%04d-label-text", id, allocator = heap)
			KEYS.button[id] = fmt.aprintf("row-%04d-button", id, allocator = heap)
			KEYS.label_region[id] = fmt.aprintf("row-%04d-label", id, allocator = heap)
			KEYS.action_region[id] = fmt.aprintf("row-%04d-action", id, allocator = heap)
			KEYS.base_label[id] = fmt.aprintf("Item %04d", id, allocator = heap)
			KEYS.edited_label[id] = fmt.aprintf("Item %04d edited", id, allocator = heap)
		}
	})
}

theme_variant :: proc() -> alicorn.Style_Theme {
	theme := alicorn.DEFAULT_STYLE_THEME
	theme.colors[int(alicorn.Style_Color_Role.Accent)] = alicorn.Color{0.28, 0.55, 0.82, 1}
	theme.colors[int(alicorn.Style_Color_Role.Surface)] = alicorn.Color{0.075, 0.09, 0.12, 1}
	theme.colors[int(alicorn.Style_Color_Role.Text)] = alicorn.Color{0.90, 0.93, 0.97, 1}
	theme.colors[int(alicorn.Style_Color_Role.Selection)] = alicorn.Color{0.22, 0.44, 0.80, 0.35}
	return theme
}

// app_init builds the model. Row 7 starts selected, as in issue #190.
app_init :: proc(app: ^App, mode: Mode, n: int) {
	init_keys()
	app^ = App{mode = mode, count = n, next_id = n, theme = theme_variant()}
	app.rows = make([]Row, MAX_ROWS)
	app.selection.selected = 7
	app.selected_obs = observed_make(i64(7))
	app.structure = observed_make(u64(1))
	for index in 0..<n {
		app.rows[index] = new_row(index, index == 7)
	}
}

new_row :: proc(id: int, selected: bool) -> Row {
	return Row{
		id = id,
		label = observed_make(KEYS.base_label[id]),
		selected = observed_make(selected),
		width_class = observed_make(0),
		rev = 1, shell_rev = 1, label_rev = 1, action_rev = 1, // bk:region bk:hand
	}
}

app_destroy :: proc(app: ^App) {
	delete(app.rows)
	app^ = {}
}

// app_clone_for_oracle copies the model so a fresh runtime can describe the
// same final state, in the live authoring mode or in the bookkeeping-free Root
// mode.
app_clone_for_oracle :: proc(app: ^App, mode: Mode) -> App {
	fresh := app^
	fresh.rows = make([]Row, MAX_ROWS)
	copy(fresh.rows, app.rows)
	fresh.mode = mode
	fresh.seed = .None
	return fresh
}

row_width :: proc(class: int) -> f32 {
	return class == 0 ? ROW_WIDTH_NARROW : ROW_WIDTH_WIDE
}

// ---------------------------------------------------------------------------
// Description.
// ---------------------------------------------------------------------------

row_root_style :: proc(width: f32) -> alicorn.Layout_Style {
	return alicorn.layout_style(.Row, width = width, height = ROW_HEIGHT, padding = 0)
}

bg_style :: proc() -> alicorn.Layout_Style {
	return alicorn.layout_style(.Row, width = -1, height = ROW_HEIGHT, padding = ROW_PADDING, grow = 1)
}

label_style :: proc() -> alicorn.Layout_Style {
	return alicorn.layout_style(.Row, width = LABEL_WIDTH, height = ROW_INNER_HEIGHT)
}

button_style :: proc() -> alicorn.Layout_Style {
	return alicorn.layout_style(.Row, width = BUTTON_WIDTH, height = ROW_INNER_HEIGHT)
}

bg_role :: proc(selected: bool) -> alicorn.Semantic_Surface_Color_Role {
	if selected { return alicorn.surface_core_color_role(.Selection) }
	return alicorn.surface_core_color_role(.Surface)
}

emit_label :: proc(ui: ^alicorn.UI, id: int, label: string) {
	_ = alicorn.text_simple(ui, label, alicorn.key_string(KEYS.label_text[id]), label_style(),
		text_style = alicorn.Text_Style{overflow = .Ellipsis}, color = TEXT_COLOR)
	_ = alicorn.semantic_static_text(ui)
}

emit_action :: proc(ui: ^alicorn.UI, id: int, selected: bool) {
	_ = alicorn.button(ui, "run", alicorn.key_string(KEYS.button[id]), button_style(),
		state = alicorn.Button_State{selected = selected})
}

// Plain nesting, used by Root and Region: label and action are containers.
describe_row_contents :: proc(ui: ^alicorn.UI, id: int, label: string, selected: bool) {
	bg := alicorn.surface_begin(ui, bg_role(selected), key = alicorn.key_string(KEYS.bg[id]), style = bg_style(), label = "row-bg")
	if bg == 0 { return }
	label_wrap := alicorn.container_begin_simple(ui, .Container, label = "row-label", style = label_style(), color = alicorn.DEFAULT_COLOR)
	if label_wrap != 0 {
		emit_label(ui, id, label)
		alicorn.container_end(ui)
	}
	action_wrap := alicorn.container_begin_simple(ui, .Container, label = "row-action", style = button_style(), color = alicorn.DEFAULT_COLOR)
	if action_wrap != 0 {
		emit_action(ui, id, selected)
		alicorn.container_end(ui)
	}
	alicorn.surface_end(ui)
}

describe_row_root :: proc(ui: ^alicorn.UI, app: ^App, row: ^Row) {
	id := row.id
	root := alicorn.container_begin_simple(ui, .Container, label = KEYS.row[id], key = alicorn.key_string(KEYS.row[id]),
		style = row_root_style(row_width(row.width_class.value)), color = alicorn.DEFAULT_COLOR)
	if root == 0 { return }
	describe_row_contents(ui, id, row.label.value, app.selection.selected == i64(id))
	alicorn.container_end(ui)
}

describe_row_region :: proc(ui: ^alicorn.UI, app: ^App, row: ^Row) {
	id := row.id
	root, reused := alicorn.region_begin(ui, KEYS.row[id], row.rev, style = row_root_style(row_width(row.width_class.value))) // bk:region
	if root == 0 { return }
	if !reused {
		describe_row_contents(ui, id, row.label.value, app.selection.selected == i64(id))
	}
	alicorn.region_end(ui, root, reused, 0)
}

describe_row_hand :: proc(ui: ^alicorn.UI, app: ^App, row: ^Row) {
	id := row.id
	selected := app.selection.selected == i64(id)
	shell, reused := alicorn.region_begin(ui, KEYS.row[id], row.shell_rev, style = row_root_style(row_width(row.width_class.value))) // bk:hand
	if shell == 0 { return }
	if !reused {
		bg := alicorn.surface_begin(ui, bg_role(selected), key = alicorn.key_string(KEYS.bg[id]), style = bg_style(), label = "row-bg")
		if bg != 0 {
			label_id, label_reused := alicorn.region_begin(ui, KEYS.label_region[id], row.label_rev, style = label_style()) // bk:hand
			if label_id != 0 && !label_reused { emit_label(ui, id, row.label.value) }
			alicorn.region_end(ui, label_id, label_reused, 0)
			action_id, action_reused := alicorn.region_begin(ui, KEYS.action_region[id], row.action_rev, style = button_style()) // bk:hand
			if action_id != 0 && !action_reused { emit_action(ui, id, selected) }
			alicorn.region_end(ui, action_id, action_reused, 0)
			alicorn.surface_end(ui)
		}
	}
	alicorn.region_end(ui, shell, reused, 0)
}

// Reads used by the three ledger modes. The `declare` / `get` lines are the
// bookkeeping the author maintains for those strategies.
read_width :: proc(app: ^App, l: ^Ledger, row: ^Row) -> int {
	if app.mode == .Receipts {
		declare(l, value_id(WIDTH_DOMAIN, u64(row.id))) // bk:receipts
		return row.width_class.value
	}
	return get(l, &row.width_class) // bk:observed
}

read_label :: proc(app: ^App, l: ^Ledger, row: ^Row) -> string {
	if app.seed == .Raw_Label_Read { return row.label.value }
	if app.mode == .Receipts {
		declare(l, value_id(LABEL_DOMAIN, u64(row.id))) // bk:receipts
		return row.label.value
	}
	return get(l, &row.label) // bk:observed
}

read_selected :: proc(app: ^App, l: ^Ledger, row: ^Row) -> bool {
	switch app.mode {
	case .Receipts:
		return selection_is(l, &app.selection, i64(row.id)) // bk:receipts
	case .Observed:
		return get(l, &row.selected) // bk:observed
	case .Broadcast:
		return get(l, &app.selected_obs) == i64(row.id) // bk:broadcast
	case .Root, .Region, .Hand:
	}
	return false
}

describe_row_ledger :: proc(ui: ^alicorn.UI, app: ^App, l: ^Ledger, row: ^Row) {
	id := row.id
	// The container style is evaluated by the enclosing scope, so this read is
	// attributed to the parent (the root here), not to the row region.
	width := row_width(read_width(app, l, row))
	shell := region_begin(l, ui, KEYS.row[id], style = row_root_style(width))
	if shell.id == 0 { return }
	if !shell.reused {
		selected := read_selected(app, l, row)
		bg := alicorn.surface_begin(ui, bg_role(selected), key = alicorn.key_string(KEYS.bg[id]), style = bg_style(), label = "row-bg")
		if bg != 0 {
			label_scope := region_begin(l, ui, KEYS.label_region[id], style = label_style())
			if label_scope.id != 0 && !label_scope.reused { emit_label(ui, id, read_label(app, l, row)) }
			region_end(l, ui, label_scope)
			action_scope := region_begin(l, ui, KEYS.action_region[id], style = button_style())
			if action_scope.id != 0 && !action_scope.reused { emit_action(ui, id, read_selected(app, l, row)) }
			region_end(l, ui, action_scope)
			alicorn.surface_end(ui)
		}
	}
	region_end(l, ui, shell)
}

describe_app :: proc(ui: ^alicorn.UI, app: ^App, l: ^Ledger) {
	root := alicorn.container_begin_ex(ui, .Root, SITE_ROOT, label = "observed-regions-root", style = alicorn.layout_style(.Column, width = -1, height = -1))
	if root == 0 { return }
	scope := alicorn.style_environment_push(ui, alicorn.Style_Environment{theme = app.theme_id})
	_ = alicorn.text_simple(ui, "observed regions fixture", alicorn.key_string("toolbar-title"), alicorn.layout_style(.Row, height = 21),
		text_style = alicorn.Text_Style{overflow = .Ellipsis}, color = TEXT_COLOR)
	// Structure is read outside every region: it subscribes the root.
	switch app.mode {
	case .Receipts: declare(l, STRUCTURE_ID) // bk:receipts
	case .Observed, .Broadcast: _ = get(l, &app.structure) // bk:observed
	case .Root, .Region, .Hand:
	}
	column := alicorn.container_begin_ex(ui, .Container, SITE_COLUMN, label = "rows", style = alicorn.layout_style(.Column, width = -1, height = -1))
	if column != 0 {
		for index in 0..<app.count {
			row := &app.rows[index]
			switch app.mode {
			case .Root:     describe_row_root(ui, app, row)
			case .Region:   describe_row_region(ui, app, row)
			case .Hand:     describe_row_hand(ui, app, row)
			case .Receipts, .Observed, .Broadcast: describe_row_ledger(ui, app, l, row)
			}
		}
		alicorn.container_end(ui)
	}
	alicorn.style_environment_pop(ui, scope)
	alicorn.container_end(ui)
}

// ---------------------------------------------------------------------------
// Harness.
// ---------------------------------------------------------------------------

Harness :: struct {
	rt:     alicorn.Runtime,
	stats:  alicorn.Runtime_Allocation_Stats,
	ledger: Ledger,
}

harness_init :: proc(h: ^Harness, app: ^App, ledger_allocator := context.allocator) -> bool {
	h.stats = {}
	h.rt = alicorn.new_runtime(alicorn.Rect{0, 0, VIEWPORT_WIDTH, VIEWPORT_HEIGHT}, alicorn.Runtime_Config{allocation_stats = &h.stats})
	if !alicorn.text_engine_load_font(&h.rt.text_engine, FONT_DATA) { return false }
	app.theme_id = alicorn.style_theme_register(&h.rt, app.theme)
	if app.theme_id == 0 { return false }
	ledger_init(&h.ledger, &h.rt, ledger_allocator) // bk:ledger
	return true
}

harness_destroy :: proc(h: ^Harness) {
	ledger_destroy(&h.ledger) // bk:ledger
	alicorn.destroy_runtime(&h.rt)
}

describe_frame :: proc(h: ^Harness, app: ^App) -> (built: bool, wants_pass: bool) {
	ui, build := alicorn.begin_frame(&h.rt)
	if !build { return false, false }
	if uses_ledger(app.mode) { ledger_begin_root(&h.ledger) } // bk:ledger
	describe_app(&ui, app, &h.ledger)
	alicorn.end_frame(&ui)
	if uses_ledger(app.mode) { wants_pass = ledger_end_root(&h.ledger) } // bk:ledger
	return true, wants_pass
}

// settle drains corrective and retained work. A correct fixture returns to idle
// within the limit.
settle :: proc(h: ^Harness, app: ^App, limit := 8) -> (passes: int, settled: bool) {
	for pass in 0..<limit {
		built, _ := describe_frame(h, app)
		if !built { return pass, true }
	}
	return limit, false
}

// ---------------------------------------------------------------------------
// Mutations. Each procedure is the code an author writes when the application
// changes a value, in that mode's bookkeeping style. The model change is the
// same for every mode.
// ---------------------------------------------------------------------------

find_row :: proc(app: ^App, id: int) -> ^Row {
	for index in 0..<app.count {
		if app.rows[index].id == id { return &app.rows[index] }
	}
	return nil
}

set_label :: proc(h: ^Harness, app: ^App, id: int, label: string) {
	row := find_row(app, id)
	if row == nil { return }
	if app.seed == .Forgot_Publish {
		row.label.value = label
		return
	}
	switch app.mode {
	case .Root:
		row.label.value = label
		alicorn.invalidate_root(&h.rt, "label changed")
	case .Region:
		if row.label.value == label { return } // bk:region
		row.label.value = label
		row.rev += 1 // bk:region
		alicorn.invalidate_region(&h.rt, KEYS.row[id], row.rev) // bk:region
	case .Hand:
		if row.label.value == label { return } // bk:hand
		row.label.value = label
		row.label_rev += 1 // bk:hand
		alicorn.invalidate_region(&h.rt, KEYS.label_region[id], row.label_rev) // bk:hand
		// The label is nested: the shell must also be cleared or it is reused.
		if app.seed != .Skip_Ancestor_Clear {
			alicorn.invalidate_region(&h.rt, KEYS.row[id], row.shell_rev) // bk:hand
		}
	case .Receipts:
		if row.label.value == label { return } // bk:receipts
		row.label.value = label
		publish(&h.ledger, value_id(LABEL_DOMAIN, u64(id))) // bk:receipts
	case .Observed, .Broadcast:
		_ = set(&row.label, label, &h.ledger) // bk:observed
	}
}

set_width :: proc(h: ^Harness, app: ^App, id: int, class: int) {
	row := find_row(app, id)
	if row == nil { return }
	switch app.mode {
	case .Root:
		row.width_class.value = class
		alicorn.invalidate_root(&h.rt, "width changed")
	case .Region:
		if row.width_class.value == class { return } // bk:region
		row.width_class.value = class
		row.rev += 1 // bk:region
		alicorn.invalidate_region(&h.rt, KEYS.row[id], row.rev) // bk:region
	case .Hand:
		if row.width_class.value == class { return } // bk:hand
		row.width_class.value = class
		row.shell_rev += 1 // bk:hand
		alicorn.invalidate_region(&h.rt, KEYS.row[id], row.shell_rev) // bk:hand
	case .Receipts:
		if row.width_class.value == class { return } // bk:receipts
		row.width_class.value = class
		publish(&h.ledger, value_id(WIDTH_DOMAIN, u64(id))) // bk:receipts
	case .Observed, .Broadcast:
		_ = set(&row.width_class, class, &h.ledger) // bk:observed
	}
}

// select_row moves the single selection to `id` (-1 clears it).
select_row :: proc(h: ^Harness, app: ^App, id: i64) {
	old := app.selection.selected
	if old == id && app.mode != .Root { return }
	switch app.mode {
	case .Root:
		app.selection.selected = id
		alicorn.invalidate_root(&h.rt, "selection changed")
	case .Region:
		app.selection.selected = id
		for key in ([2]i64{old, id}) { // bk:region
			if row := find_row(app, int(key)); key >= 0 && row != nil { // bk:region
				row.rev += 1 // bk:region
				alicorn.invalidate_region(&h.rt, KEYS.row[row.id], row.rev) // bk:region
			}
		}
	case .Hand:
		app.selection.selected = id
		for key in ([2]i64{old, id}) { // bk:hand
			if row := find_row(app, int(key)); key >= 0 && row != nil { // bk:hand
				row.shell_rev += 1 // bk:hand
				row.action_rev += 1 // bk:hand
				alicorn.invalidate_region(&h.rt, KEYS.row[row.id], row.shell_rev) // bk:hand
				alicorn.invalidate_region(&h.rt, KEYS.action_region[row.id], row.action_rev) // bk:hand
			}
		}
	case .Receipts:
		_ = selection_set(&app.selection, id, &h.ledger) // bk:receipts
	case .Observed:
		app.selection.selected = id
		if row := find_row(app, int(old)); old >= 0 && row != nil { _ = set(&row.selected, false, &h.ledger) } // bk:observed
		if row := find_row(app, int(id)); id >= 0 && row != nil { _ = set(&row.selected, true, &h.ledger) } // bk:observed
	case .Broadcast:
		app.selection.selected = id
		_ = set(&app.selected_obs, id, &h.ledger) // bk:broadcast
	}
}

// Structure: move the row at position 5 before position 3, insert a fresh row
// at position 3 and remove the last row. Structure lives outside any region,
// so every mode ends in a root invalidation; the ledger modes publish the
// structure value that the root read.
apply_structure :: proc(h: ^Harness, app: ^App) {
	moved := app.rows[5]
	for index := 5; index > 3; index -= 1 { app.rows[index] = app.rows[index-1] }
	app.rows[3] = moved
	// Insert at position 3.
	id := app.next_id
	app.next_id += 1
	for index := app.count; index > 3; index -= 1 { app.rows[index] = app.rows[index-1] }
	app.rows[3] = new_row(id, false)
	app.count += 1
	// Remove the last row.
	app.count -= 1
	switch app.mode {
	case .Root, .Region, .Hand:
		alicorn.invalidate_root(&h.rt, "structure changed")
	case .Receipts:
		publish(&h.ledger, STRUCTURE_ID) // bk:receipts
	case .Observed, .Broadcast:
		_ = set(&app.structure, app.structure.value + 1, &h.ledger) // bk:observed
	}
}
