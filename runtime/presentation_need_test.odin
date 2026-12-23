#+build !js

package alicorn

import "core:fmt"
import "core:testing"

// Presentation_Test_App has one of everything that can put a frame on screen.
Presentation_Test_App :: struct {
	value:       int,
	name:        string,
	opacity:     f64,
	image:       Image_Handle,
	button, field, marker, scroll, surface: Node_ID,
	descriptions: int,
}

@(private="file")
presentation_test_render :: proc(data: rawptr, ui: ^UI, _, _: int, _: f32) {
	app := cast(^Presentation_Test_App)data
	app.descriptions += 1
	if container_begin(ui, .Root, key="root", style=layout_style(.Column, grow=1, padding=8, gap=4)) == 0 { return }
	_ = semantic_description(ui, .Group, app.name)
	_ = button(ui, "Press", key="button", style=layout_style(width=80, height=24))
	_ = tooltip(ui, "A tooltip", 100)
	app.field = text_field(ui, "text", key="field", style=layout_style(width=160, height=24))
	text(ui, fmt.tprintf("value %d", app.value), key="value")
	app.marker = container_begin(ui, .Container, key="marker", style=layout_style(.Row, width=120, height=20))
	if app.marker != 0 {
		text(ui, "marker", key="marker-text")
		_ = motion_intent_queue(ui.runtime, app.marker, Motion_Target{has_opacity=true, opacity=app.opacity})
		container_end(ui)
	}
	app.scroll = scroll_region_begin(ui, key="scroll", viewport_height=30, content_height=160, style=layout_style(.Column, width=120)).id
	if app.scroll != 0 {
		for i in 0..<8 { text(ui, fmt.tprintf("row %d", i), key=key_u64(u64(i))) }
		scroll_region_end(ui)
	}
	app.surface = custom_surface(ui, "surface", Rect{0, 0, 40, 20}, 40, 20, 1)
	if app.image != 0 { image(ui, app.image, alt_text="pixel", key="image", style=layout_style(width=4, height=4)) }
	container_end(ui)
	for id in ui.runtime.order { if node, ok := ui.runtime.nodes[id]; ok && node.kind == .Button { app.button = id } }
}

@(private="file")
Presentation_Test :: struct {
	host: Hosted_Runtime,
	app:  Presentation_Test_App,
	rt:   ^Runtime,
	now:  u64,
	// screen stands for the pixels: what a renderer read at the last submission.
	screen: u64,
	submits: int,
	last: Hosted_Step_Result,
}

@(private="file")
presentation_test_open :: proc(t: ^testing.T, p: ^Presentation_Test) -> bool {
	p.app.opacity = 1
	p.app.name = "Example"
	p.now = 1_000_000_000
	status := hosted_runtime_init(&p.host, Hosted_Runtime_Config{
		state=rawptr(&p.app), logical_width=240, logical_height=240, pixel_width=240, pixel_height=240, dpi_scale=1,
		post_wake=proc(_: rawptr) -> bool { return true },
		render=presentation_test_render,
		on_initialize=proc(_: rawptr, rt: ^Runtime) { _ = text_engine_load_default_fonts(rt) },
		on_wake=proc(_: rawptr, _: ^Runtime) {},
		wake_update_policy=.Invalidate_Root,
	})
	if !testing.expect_value(t, status, Hosted_Runtime_Status.Ok) { return false }
	p.rt, _ = hosted_runtime_borrow(&p.host)
	return true
}

// presentation_test_step runs one host turn and draws when asked to.
@(private="file")
presentation_test_step :: proc(p: ^Presentation_Test, advance_ns: u64 = 1_000_000) -> bool {
	p.now += advance_ns
	p.last = hosted_runtime_step(&p.host, p.now)
	if !p.last.render_required { return false }
	p.screen = presentation_content_hash(p.rt)
	p.submits += 1
	gpu_surface_frame_consumed(p.rt)
	_ = hosted_runtime_frame_submission_succeeded(&p.host)
	return true
}

@(private="file")
presentation_test_settle :: proc(p: ^Presentation_Test) {
	for _ in 0..<200 {
		drew := presentation_test_step(p, 17_000_000)
		if !drew && !p.last.has_more_work && motion_activity(p.rt).active_owners == 0 { return }
	}
}

@(private="file")
presentation_test_pointer :: proc(p: ^Presentation_Test, kind: Pointer_Kind, id: Node_ID) {
	bounds := p.rt.nodes[id].bounds
	_, _ = hosted_runtime_pointer(&p.host, Pointer_Event{kind=kind, x=bounds.x+4, y=bounds.y+bounds.h/2,
		button=1 if kind != .Move else 0, timestamp_ns=p.now})
}

@(private="file")
presentation_test_pixel :: proc(rt: ^Runtime) -> Image_Handle {
	pixels := Image_Decoded{width=1, height=1, allocator=context.allocator}
	pixels.rgba8 = make([]u8, 4, context.allocator)
	handle, _ := image_adopt_decoded(rt, &pixels)
	return handle
}

@(private="file")
presentation_test_expect :: proc(t: ^testing.T, p: ^Presentation_Test, what: string, reason: Presentation_Reason, loc := #caller_location) {
	drew := presentation_test_step(p)
	reasons := presentation_last_reasons(p.rt)
	testing.expectf(t, drew && reason in reasons, "%s must be drawn for %v, got drawn=%v for %v", what, reason, drew, reasons, loc=loc)
}

@(test)
test_presentation_is_skipped_only_when_the_picture_cannot_have_changed :: proc(t: ^testing.T) {
	p: Presentation_Test
	if !presentation_test_open(t, &p) { return }
	defer hosted_runtime_destroy(&p.host)
	presentation_test_expect(t, &p, "the first frame", .First_Frame)
	presentation_test_settle(&p)

	// Unchanged worker wake and identical description: described, not drawn.
	descriptions, skipped := p.app.descriptions, p.rt.stats.presentations_skipped
	hosted_call_on_wake(p.host.state)
	testing.expect(t, !presentation_test_step(&p) && p.app.descriptions == descriptions+1, "an unchanged worker wake is described but not drawn")
	invalidate_root(p.rt, "test: identical description")
	testing.expect(t, !presentation_test_step(&p) && p.app.descriptions == descriptions+2, "an identical description is not drawn")
	testing.expect_value(t, p.rt.stats.presentations_skipped, skipped+2)

	// Accessibility only: hosts synchronize on the semantic revision.
	revision := semantic_revision(p.rt)
	p.app.name = "Renamed"
	invalidate_root(p.rt, "test: accessible name")
	testing.expect(t, !presentation_test_step(&p) && semantic_revision(p.rt) != revision,
		"an accessible name change publishes semantics without a frame")

	p.app.value += 1
	invalidate_root(p.rt, "test: visible value")
	presentation_test_expect(t, &p, "changed text", .Display_Changed)
	testing.expect(t, !presentation_test_step(&p), "nothing is drawn twice")

	// Interaction feedback changes retained paint without a description.
	presentation_test_pointer(&p, .Move, p.app.button)
	presentation_test_expect(t, &p, "hover", .Display_Changed)
	presentation_test_pointer(&p, .Down, p.app.button)
	presentation_test_expect(t, &p, "press", .Display_Changed)
	presentation_test_pointer(&p, .Up, p.app.button)
	presentation_test_expect(t, &p, "release", .Display_Changed)
	_ = scroll_region_set_offset(p.rt, p.app.scroll, 12)
	presentation_test_expect(t, &p, "scrolling", .Display_Changed)

	// Animation: the start, every sample, and the last one.
	presentation_test_pointer(&p, .Move, p.app.field) // away from the tooltip
	presentation_test_settle(&p)
	p.app.opacity = 0.25
	invalidate_root(p.rt, "test: start animation")
	presentation_test_expect(t, &p, "an animation start", .Motion)
	samples := 0
	for motion_activity(p.rt).active_owners > 0 && samples < 400 {
		p.now = max(p.last.next_wake_ns, p.now+1)
		drew := presentation_test_step(&p, 0)
		testing.expectf(t, drew && .Motion in presentation_last_reasons(p.rt), "every animation sample is drawn: sample %d drawn=%v for %v, %d owners left", samples, drew, presentation_last_reasons(p.rt), motion_activity(p.rt).active_owners)
		samples += 1
	}
	testing.expect(t, samples > 4, "the animation was sampled")
	testing.expect(t, abs(p.rt.display[len(p.rt.display)-1].opacity-1) < 0.001, "unrelated paint keeps its opacity")
	testing.expect_value(t, p.screen, presentation_content_hash(p.rt))

	// Caret: focus starts it, and each phase is a frame.
	presentation_test_settle(&p)
	_ = focus(p.rt, p.app.field)
	presentation_test_expect(t, &p, "focus", .Display_Changed)
	for _ in 0..<3 {
		blinked := false
		for _ in 0..<100 { if presentation_test_step(&p, 20_000_000) { blinked = true; break } }
		testing.expect(t, blinked && .Display_Changed in presentation_last_reasons(p.rt), "a caret phase is drawn")
	}
	_ = focus(p.rt, 0)
	presentation_test_settle(&p)

	// Surfaces keep their own update contract.
	testing.expect(t, gpu_surface_update(p.rt, p.app.surface, []f32{0, 1, 0}))
	presentation_test_expect(t, &p, "a surface payload", .Surface)
	testing.expect(t, !presentation_test_step(&p), "a surface without a new payload draws nothing")
	testing.expect(t, gpu_surface_clear(p.rt, p.app.surface))
	presentation_test_expect(t, &p, "a cleared surface", .Surface)

	// Host events: exposure and device recovery both ask for a retained repaint.
	_ = hosted_runtime_request_presentation(&p.host, "test: exposed")
	presentation_test_expect(t, &p, "an exposed window", .Requested)
	_ = hosted_runtime_set_renderable(&p.host, false)
	invalidate_root(p.rt, "test: hidden")
	testing.expect(t, !presentation_test_step(&p), "a hidden window draws nothing")
	_ = hosted_runtime_set_renderable(&p.host, true)
	presentation_test_expect(t, &p, "a restored window", .Requested)
	_ = hosted_runtime_resize(&p.host, 260, 240, 260, 240, 1)
	presentation_test_expect(t, &p, "a resize", .Viewport)
	_ = hosted_runtime_resize(&p.host, 260, 240, 520, 480, 2)
	presentation_test_expect(t, &p, "a scale change", .Device_Scale)
	_ = hosted_runtime_set_content_inset(&p.host, 20)
	presentation_test_expect(t, &p, "host chrome that moves the content", .Viewport)

	// Resources that commands refer to by handle.
	p.app.image = presentation_test_pixel(p.rt)
	presentation_test_expect(t, &p, "a new image", .Display_Changed)
	_ = image_release(p.rt, p.app.image)
	presentation_test_expect(t, &p, "a released image that is still described", .Resources)
	p.app.image = 0
	invalidate_root(p.rt, "test: image gone")
	presentation_test_settle(&p)
	_, _ = hosted_runtime_set_appearance(&p.host, Accessibility_Appearance_Observation{color_scheme=.Dark})
	presentation_test_expect(t, &p, "a color scheme change", .Appearance)

	stats := p.rt.stats
	testing.expect(t, stats.presentation_requests > stats.presentations_skipped && stats.presentations_forced > 0, "the counters separate skipped and forced frames")
	published := u64(0)
	for count in stats.presentation_reasons { published = max(published, count) }
	testing.expect(t, published <= stats.presentation_requests-stats.presentations_skipped, "a reason is counted once per published frame")
}

// The same script runs with skipping on and off. After every turn both screens
// must show the same content, including each intermediate animation sample, and
// the host must be told the same deadlines.
@(test)
test_presentation_skipping_never_changes_the_screen :: proc(t: ^testing.T) {
	runs := new([2]Presentation_Test)
	defer free(runs)
	for &p in runs { if !presentation_test_open(t, &p) { return } }
	defer for &p in runs { hosted_runtime_destroy(&p.host) }
	runs[1].rt.presentation_need.present_every_frame = true
	seed := u32(0x2545F491)
	for turn in 0..<1500 {
		seed ~= seed << 13; seed ~= seed >> 17; seed ~= seed << 5
		action, amount := seed % 16, seed >> 8
		for &p in runs {
			switch action {
			case 0: hosted_call_on_wake(p.host.state)
			case 1: invalidate_root(p.rt, "test: identical")
			case 2: p.app.value = int(amount%3); invalidate_root(p.rt, "test: value")
			case 3: p.app.opacity = f64(amount%5)/4; invalidate_root(p.rt, "test: retarget")
			case 4: if p.app.button != 0 { presentation_test_pointer(&p, .Move, p.app.button) }
			case 5: if p.app.field != 0 { presentation_test_pointer(&p, .Move, p.app.field) }
			case 6: if p.app.button != 0 { presentation_test_pointer(&p, .Down, p.app.button) }
			case 7: if p.app.button != 0 { presentation_test_pointer(&p, .Up, p.app.button) }
			case 8: _ = scroll_region_set_offset(p.rt, p.app.scroll, f32(amount%40))
			case 9: _ = focus(p.rt, p.app.field if amount%2 == 0 else 0)
			case 10: p.app.name = "One" if amount%2 == 0 else "Two"; invalidate_root(p.rt, "test: name")
			case 11: _ = gpu_surface_update(p.rt, p.app.surface, []f32{f32(amount%4), 1})
			case: // let time pass: caret, tooltip, animation
			}
			_ = presentation_test_step(&p, u64(amount%40+1)*3_000_000)
		}
		a, b := &runs[0], &runs[1]
		if !testing.expectf(t, a.screen == b.screen, "turn %d, action %d: the screens differ", turn, action) { return }
		if !testing.expectf(t, a.last.next_wake_ns == b.last.next_wake_ns && a.last.has_more_work == b.last.has_more_work &&
			semantic_revision(a.rt) == semantic_revision(b.rt) && a.app.descriptions == b.app.descriptions,
			"turn %d, action %d: skipping changed scheduling, semantics, or descriptions", turn, action) { return }
	}
	testing.expectf(t, runs[0].submits < runs[1].submits && runs[0].rt.stats.presentations_skipped > 50,
		"skipping saved frames: %d against %d", runs[0].submits, runs[1].submits)
	testing.expect_value(t, runs[1].rt.stats.presentations_skipped, 0)
}
