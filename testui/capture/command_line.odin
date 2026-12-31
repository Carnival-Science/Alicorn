#+build !js
package capture

import "core:fmt"
import "core:os"
import "core:reflect"
import "core:strconv"
import "core:strings"
import "core:time"
import alicorn "alicorn:runtime"
import "alicorn:testui"

// ENABLED turns command_line on. Without -define:ALICORN_CAPTURE=true it only
// refuses --capture, and the application links none of this package's renderer.
ENABLED :: #config(ALICORN_CAPTURE, false)

SETTLE_LIMIT_NS :: u64(2_000_000_000)
WAIT_LIMIT :: 10*time.Second

USAGE :: `usage: APP --capture PATH [option ...] [step ...]

Writes PATH.png and PATH.json without opening a window. Steps run in order.

options
  --size 1200x800        viewport in logical pixels
  --scale 2              physical pixels per logical pixel
  --appearance light     light or dark
  --text-scale 1.5       the user's text size
  --contrast increased   the user's request for more contrast
  --transparency reduced the user's request for less transparency
  --motion running       draw transitions where they are; settled lets them finish
  --redact TARGET        leave this element's text and pixels out
  --frames 0,50,100,200  after the steps, draw these moments in ms, and then the end:
                         PATH-0.png ... PATH-rest.png, all of them side by side in
                         PATH.png, and what changed between them in PATH.json
  --watch KEY            with --frames, say where this part went even if it stayed
steps
  --click TARGET         click an element
  --hover TARGET         move the pointer over an element
  --press shift+Tab      press a key; primary, shift and alt combine
  --type TEXT            type into the focused control
  --scroll X,Y,DELTA     scroll at a position; positive is up
  --advance MS           let time pass on the application's clock
  --wait-for TARGET      wait for an element that background work adds

TARGET is an accessible name, or key:NAME for a stable key.
`

// command_line captures and returns true when the arguments ask for it, so an
// application's main can start with
//
//	if capture.command_line(&app, program) { return }
//	ui.run(&app, program)
//
// The application runs as in testui.open: on_start and on_stop run, and it reads
// and writes whatever files it normally does. Point it at fixture data first. A
// step that fails still writes the frame it failed on, with the reason in
// "problem", and exits with status 1. Wrong arguments exit with status 2.
command_line :: proc{command_line_render, command_line_program}

command_line_render :: proc(
	state: ^$T, render: proc(^T, ^alicorn.UI), width := 720, height := 480, redact: []string = nil,
) -> bool {
	return command_line_program(state, alicorn.Program(T){render=render}, width, height, redact)
}

// redact names elements that must never be captured, whatever the arguments say.
// One that is not on screen is noted, since most screens do not have the field.
command_line_program :: proc(
	state: ^$T, program: alicorn.Program(T), width := 720, height := 480, redact: []string = nil,
) -> bool {
	at := -1
	for argument, index in os.args { if argument == "--capture" { at = index; break } }
	if at < 0 { return false }
	when ENABLED {
		request, usage := parse(os.args[at+1:], width, height, context.temp_allocator)
		if usage != "" {
			fmt.eprintf("%s\n\n%s", usage, USAGE)
			os.exit(2)
		}
		request.redact_if_present = redact
		if problem := run(state, program, &request); problem != "" {
			fmt.eprintln("capture failed:", problem)
			os.exit(1)
		}
		fmt.printfln("wrote %s.png and %s.json", request.path, request.path)
		return true
	} else {
		// Opening the window instead would be the one thing the caller did not want.
		fmt.eprintln("--capture needs a build with -define:ALICORN_CAPTURE=true")
		os.exit(2)
	}
}

@(private)
Step :: struct { action, value: string }

@(private)
Request :: struct {
	path: string,
	width, height: int,
	scale: f32,
	appearance: alicorn.Accessibility_Appearance_Observation,
	has_appearance: bool,
	motion_running: bool,
	redact: [dynamic]string,
	redact_if_present: []string,
	steps: [dynamic]Step,
	frames: [dynamic]u64,
	watch: [dynamic]string,
}

@(private)
parse :: proc(arguments: []string, width, height: int, allocator := context.allocator) -> (request: Request, usage: string) {
	request = {width=width, height=height, scale=1}
	request.redact = make([dynamic]string, allocator)
	request.steps = make([dynamic]Step, allocator)
	request.frames = make([dynamic]u64, allocator)
	request.watch = make([dynamic]string, allocator)
	if len(arguments) == 0 || strings.has_prefix(arguments[0], "--") { return request, "--capture needs a path" }
	request.path = arguments[0]
	for index := 1; index < len(arguments); index += 2 {
		name := arguments[index]
		if index+1 >= len(arguments) { return request, fmt.tprintf("%s needs a value", name) }
		value := arguments[index+1]
		ok := true
		switch name {
		case "--size":
			separator := strings.index_byte(value, 'x')
			ok = separator > 0
			if ok {
				width_ok, height_ok: bool
				request.width, width_ok = strconv.parse_int(value[:separator], 10)
				request.height, height_ok = strconv.parse_int(value[separator+1:], 10)
				ok = width_ok && height_ok && request.width > 0 && request.height > 0 && request.width <= 16384 && request.height <= 16384
			}
		case "--scale":
			request.scale, ok = strconv.parse_f32(value)
			ok = ok && request.scale >= 0.5 && request.scale <= 4
		case "--appearance":
			request.has_appearance = true
			switch value {
			case "light": request.appearance.color_scheme = .Light
			case "dark":  request.appearance.color_scheme = .Dark
			case: ok = false
			}
		case "--text-scale":
			request.has_appearance = true
			request.appearance.text_scale, ok = strconv.parse_f32(value)
			request.appearance.text_scale_known = true
			ok = ok && request.appearance.text_scale >= 0.5 && request.appearance.text_scale <= 4
		case "--contrast":
			request.has_appearance = true
			ok = value == "increased"
			request.appearance.preferences.increased_contrast = true
			request.appearance.known += {.Increased_Contrast}
		case "--transparency":
			request.has_appearance = true
			ok = value == "reduced"
			request.appearance.preferences.reduce_transparency = true
			request.appearance.known += {.Reduce_Transparency}
		case "--motion":
			request.motion_running = value == "running"
			ok = request.motion_running || value == "settled"
		case "--redact": append(&request.redact, value)
		case "--watch": append(&request.watch, value)
		case "--frames":
			for part in strings.split(value, ",", context.temp_allocator) {
				at, number := parse_u64(part)
				ok = ok && number && at <= 10_000 && len(request.frames) < 24 && (len(request.frames) == 0 || at > request.frames[len(request.frames)-1])
				append(&request.frames, at)
			}
		case "--press":
			_, _, ok = parse_key(value)
			append(&request.steps, Step{name, value})
		case "--advance":
			_, ok = parse_u64(value)
			append(&request.steps, Step{name, value})
		case "--scroll":
			_, ok = parse_scroll(value)
			append(&request.steps, Step{name, value})
		case "--click", "--hover", "--type", "--wait-for": append(&request.steps, Step{name, value})
		case: return request, fmt.tprintf("unknown argument %q", name)
		}
		if !ok { return request, fmt.tprintf("%q is not a value for %s", value, name) }
	}
	return request, ""
}

@(private)
parse_key :: proc(text: string) -> (key: testui.Key, modifiers: bit_set[enum { Primary, Shift, Alt }], ok: bool) {
	rest := text
	for {
		separator := strings.index_byte(rest, '+')
		if separator < 0 { break }
		switch strings.to_lower(rest[:separator], context.temp_allocator) {
		case "primary": modifiers += {.Primary}
		case "shift":   modifiers += {.Shift}
		case "alt":     modifiers += {.Alt}
		case: return
		}
		rest = rest[separator+1:]
	}
	for field in reflect.enum_fields_zipped(testui.Key) {
		if strings.equal_fold(field.name, rest) { return testui.Key(field.value), modifiers, true }
	}
	return
}

@(private="file")
parse_scroll :: proc(text: string) -> (values: [3]f32, ok: bool) {
	parts := strings.split(text, ",", context.temp_allocator)
	if len(parts) != 3 { return }
	for part, index in parts { values[index] = strconv.parse_f32(part) or_return }
	return values, true
}

// run opens the program, performs the steps, lets transitions finish and writes
// the capture. A failed step is captured where it stopped.
@(private)
run :: proc(state: ^$T, program: alicorn.Program(T), request: ^Request) -> (problem: string) {
	h, status := testui.open(state, program, width=request.width, height=request.height, scale=request.scale)
	defer testui.close(&h)
	// A forgotten update is worth reporting, but the screen it repaired is
	// still the one to look at.
	if status != .Ok { problem = fmt.tprintf("the application did not open: %v %s", status, testui.last_turn_diagnostic(&h)) }
	if h.runtime == nil { return problem }
	if problem == "" && request.has_appearance {
		if status = testui.set_appearance(&h, request.appearance); status != .Ok { problem = turn_problem(&h, "--appearance", status) }
	}
	before: testui.Moment
	defer testui.moment_destroy(&before)
	for step in request.steps {
		if problem != "" { break }
		if len(request.frames) > 0 {
			now := testui.moment(&h)
			testui.moment_remember(&now, before)
			testui.moment_destroy(&before)
			before = now
		}
		problem = perform(&h, step)
		if problem == "" && testui.closed(&h) { return fmt.tprintf("%s %q closed the application, so there is nothing to capture", step.action, step.value) }
	}
	if testui.closed(&h) { return problem }
	if len(request.frames) > 0 && problem == "" { return take_series(&h, request, before) }
	// The clock is the application's own, so a transition ends at once, unless
	// the request is to see it running. One that never ends, such as a spinner,
	// is reported as motion_active.
	for elapsed := u64(0); !request.motion_running && elapsed < SETTLE_LIMIT_NS && alicorn.motion_activity(h.runtime).active_owners > 0; elapsed += 16_000_000 {
		if status = testui.advance_time(&h, 16_000_000); status != .Ok {
			if problem == "" { problem = turn_problem(&h, "settling", status) }
			break
		}
	}
	written := take(&h, request.path, {redact=request.redact[:], redact_if_present=request.redact_if_present, problem=problem})
	if problem == "" { return written }
	if written != "" { return fmt.tprintf("%s; %s", problem, written) }
	return problem
}

@(private="file")
turn_problem :: proc(handle: ^testui.Test_Handle($T), what: string, status: testui.Status) -> string {
	return fmt.tprintf("%s: %v %s", what, status, testui.last_turn_diagnostic(handle))
}

@(private="file")
perform :: proc(handle: ^testui.Test_Handle($T), step: Step) -> string {
	status := testui.Status.Ok
	switch step.action {
	case "--click", "--hover":
		action := step.action[2:]
		found := find_target(handle, step.value)
		defer testui.destroy_find_result(&found)
		if found.match != .Unique { return target_problem(handle, step.value, found, action) }
		if action == "click" {
			status = testui.click(handle, &found.element)
		} else {
			if !found.element.has_bounds { return target_problem(handle, step.value, found, action) }
			bounds := found.element.bounds
			status = testui.step(handle, {kind=.Pointer, pointer={kind=.Move, x=bounds.x+bounds.w/2, y=bounds.y+bounds.h/2}})
		}
	case "--press":
		key, modifiers, _ := parse_key(step.value)
		status = testui.press_key(handle, key, primary=.Primary in modifiers, shift=.Shift in modifiers, alt=.Alt in modifiers)
	case "--type":
		if !takes_text(handle.runtime) { return "--type: the focused element does not take text; click a field first" }
		status = testui.type_text(handle, step.value)
	case "--scroll":
		at, _ := parse_scroll(step.value)
		status = testui.step(handle, {kind=.Scroll, scroll={x=at[0], y=at[1], delta_y=at[2]}})
	case "--advance":
		milliseconds, _ := parse_u64(step.value)
		status = testui.advance_time(handle, milliseconds*1_000_000)
	case "--wait-for": return wait_for(handle, step.value)
	}
	if status == .Ok { return "" }
	// Typed text may be a secret, so it is not repeated.
	if step.action == "--type" { return turn_problem(handle, step.action, status) }
	return turn_problem(handle, fmt.tprintf("%s %q", step.action, step.value), status)
}

// Text sent to a button goes nowhere without an error. A custom surface may be an
// editor, so only the controls that never take text are refused.
@(private="file")
takes_text :: proc(rt: ^alicorn.Runtime) -> bool {
	node, ok := rt.nodes[alicorn.focused_node(rt)]
	if !ok || node == nil { return false }
	#partial switch node.kind { case .Button, .Checkbox, .Slider: return false }
	return true
}

// wait_for is the one step that takes real time: a worker finishes when it does.
@(private="file")
wait_for :: proc(handle: ^testui.Test_Handle($T), target: string) -> string {
	started := time.tick_now()
	for {
		found := find_target(handle, target)
		matched := found.match
		testui.destroy_find_result(&found)
		if matched != .None { return "" }
		if time.tick_since(started) > WAIT_LIMIT { return fmt.tprintf("--wait-for %q: it did not appear within %v", target, WAIT_LIMIT) }
		time.sleep(5*time.Millisecond)
		status := testui.wake(handle) if testui.wake_pending(handle) else testui.advance_time(handle, 5_000_000)
		if status != .Ok { return turn_problem(handle, fmt.tprintf("--wait-for %q", target), status) }
	}
}
