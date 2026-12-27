package main

// What it costs to keep one to eight windows of one application up to date
// (#317). Every window is a production Hosted_Runtime with real text layout; no
// window opens and nothing is drawn, so GPU time is not included.
//
//	odin run tests/fixtures/window_updates_benchmark -collection:alicorn="$PWD" -o:speed
//
// Policies:
//	none      only the window that received the change is described
//	explicit  the handler names exactly the other windows it affected
//	owner     windows showing the same document are described
//	all       application_windows_update: every window of the application

import "core:fmt"
import "core:slice"
import "core:time"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

MAX :: 8
ROUNDS :: 120
// LARGE_ROUNDS keeps the whole run to about a minute.
LARGE_ROUNDS :: 30

Policy :: enum { None, Explicit, Owner, All }
Work :: enum { Shared_Document, Own_Documents, Preference, Worker, Hover, Open_Close, Idle }

App :: struct {
	documents:  [MAX]int, // an edit count for each document
	preference: int,
	windows:    [MAX]Window,
	count:      int,
	rows:       int,
	shared:     bool, // every window shows document 0
	work:       Work,
	policy:     Policy,
}

Window :: struct {
	app:          ^App,
	index:        int,
	hosted:       alicorn.Hosted_Runtime,
	runtime:      ^alicorn.Runtime,
	descriptions: int,
	submissions:  int,
	shown_edit, shown_preference: int,
}

document :: proc(window: ^Window) -> int { return 0 if window.app.shared else window.index }

changed :: proc(window: ^Window) {
	app := window.app
	if app.work == .Preference { app.preference += 1 } else { app.documents[document(window)] += 1 }
	if app.policy != .Explicit { return }
	for &other in app.windows[:app.count] {
		if other.index != window.index && (app.work == .Preference || app.shared) {
			alicorn.invalidate_window(other.runtime, "the handler named this window")
		}
	}
}

render :: proc(data: rawptr, ctx: ^ui.UI, _, _: int, _: f32) {
	window := cast(^Window)data
	app := window.app
	window.descriptions += 1
	edit := app.documents[document(window)]
	_ = alicorn.container_begin(ctx, .Root, label="root", style=alicorn.layout_style(.Column, grow=1))
	if ui.button(ctx, "Edit") { changed(window) }
	for row in 0..<app.rows {
		if ui.row(ctx, key=ui.key_u64(u64(row)), gap=8) {
			ui.text(ctx, fmt.tprintf("%d", row+1))
			ui.text(ctx, fmt.tprintf("Edited %d times", edit) if row == 3 else "A line of the document in this window", size=14+f32(app.preference%2))
		}
	}
	alicorn.container_end(ctx)
	window.shown_edit, window.shown_preference = edit, app.preference
}

open :: proc(window: ^Window, app: ^App, index: int) {
	window^ = {app=app, index=index}
	config := alicorn.Hosted_Runtime_Config{
		state=rawptr(window), render=render, logical_width=640, logical_height=480,
		pixel_width=1280, pixel_height=960, dpi_scale=2,
		post_wake=proc(_: rawptr) -> bool { return true },
		on_wake=proc(data: rawptr, _: ^alicorn.Runtime) { changed(cast(^Window)data) },
		wake_update_policy=.Invalidate_Root, interaction_update_policy=.Correct_After_Interaction,
	}
	assert(alicorn.hosted_runtime_init(&window.hosted, config) == .Ok)
	window.runtime, _ = alicorn.hosted_runtime_borrow(&window.hosted)
	assert(alicorn.text_engine_load_default_fonts(window.runtime))
}

now: u64 = 1

step :: proc(window: ^Window) {
	result := alicorn.hosted_runtime_step(&window.hosted, now)
	assert(result.status == .Ok)
	if result.render_required {
		window.submissions += 1
		_ = alicorn.hosted_runtime_frame_submission_succeeded(&window.hosted)
	}
}

// turn runs the host loop until every window would sleep. first is the time
// until the window that received the change was ready to draw.
turn :: proc(app: ^App, first: ^time.Duration, start: time.Tick) {
	for pass := 0; ; pass += 1 {
		assert(pass < 10, "windows kept each other awake")
		busy := false
		for &window in app.windows[:app.count] {
			step(&window)
			if window.index == 0 && pass == 0 { first^ = time.tick_since(start) }
			update(app)
		}
		for &window in app.windows[:app.count] { busy ||= window.runtime.invalidated }
		free_all(context.temp_allocator)
		if !busy { return }
	}
}

update :: proc(app: ^App) {
	runtimes: [MAX]^alicorn.Runtime
	for &window, index in app.windows[:app.count] { runtimes[index] = window.runtime }
	if app.policy == .All || (app.policy == .Owner && app.shared) { _ = alicorn.application_windows_update(runtimes[:]) }
}

median :: proc(samples: []time.Duration) -> f64 {
	slice.sort(samples)
	return time.duration_microseconds(samples[len(samples)/2])
}

run :: proc(work: Work, policy: Policy, count, rows: int) {
	rounds := ROUNDS if rows <= 100 else LARGE_ROUNDS
	app := new(App)
	defer free(app)
	app^ = {count=count, rows=rows, shared=work != .Own_Documents, work=work, policy=policy}
	for index in 0..<count { open(&app.windows[index], app, index) }
	unused: time.Duration
	turn(app, &unused, time.tick_now())
	main := &app.windows[0]
	_, _ = alicorn.hosted_runtime_focus_traverse(&main.hosted, .Next)
	turn(app, &unused, time.tick_now())
	for &window in app.windows[:count] { window.descriptions, window.submissions = 0, 0 }
	first_samples, total_samples: [ROUNDS]time.Duration
	firsts, totals := first_samples[:rounds], total_samples[:rounds]
	stale := 0
	closed_descriptions, closed_submissions := 0, 0
	for round in 0..<rounds {
		now += 20_000_000
		start := time.tick_now()
		switch work {
		case .Shared_Document, .Own_Documents, .Preference:
			_, _ = alicorn.hosted_runtime_activate(&main.hosted, .Enter)
		case .Worker:
			_ = alicorn.hosted_runtime_post_wake(&main.hosted)
			_ = alicorn.hosted_runtime_deliver_wake(&main.hosted)
		case .Hover:
			_, _ = alicorn.hosted_runtime_pointer(&main.hosted, {kind=.Move, x=20+f32(round), y=20})
		case .Open_Close:
			// The last window closes, or opens again.
			last := &app.windows[count-1]
			if count == 1 { break }
			if app.count == count {
				closed_descriptions += last.descriptions; closed_submissions += last.submissions
				_ = alicorn.hosted_runtime_destroy(&last.hosted)
				app.count -= 1
			} else {
				open(last, app, count-1)
				app.count += 1
				start = time.tick_now()
			}
			alicorn.application_windows_changed(main.runtime)
		case .Idle:
		}
		turn(app, &firsts[round], start)
		totals[round] = time.tick_since(start)
		for &window in app.windows[:app.count] {
			if window.shown_edit != app.documents[document(&window)] || window.shown_preference != app.preference { stale += 1; break }
		}
	}
	descriptions, submissions := closed_descriptions, closed_submissions
	for &window in app.windows[:app.count] {
		descriptions += window.descriptions
		submissions += window.submissions
		_ = alicorn.hosted_runtime_destroy(&window.hosted)
	}
	fmt.printfln("%-16v %5d %2d  %-9v %6.2f %6.2f %9.0f %9.0f %6d%%", work, rows, count, policy,
		f64(descriptions)/f64(rounds), f64(submissions)/f64(rounds), median(firsts), median(totals), stale*100/rounds)
}

main :: proc() {
	fmt.println("work              rows windows policy  descr. submit  first us    all us  stale")
	for rows in ([2]int{40, 1000}) {
		for work in Work {
			for count in ([4]int{1, 2, 4, 8}) {
				for policy in Policy {
					if (count == 1 || work == .Idle || work == .Hover || work == .Open_Close) && policy != .All { continue }
					run(work, policy, count, rows)
				}
			}
		}
	}
}
