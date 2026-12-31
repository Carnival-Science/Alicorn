#+build !js
package capture

import "core:fmt"
import "core:image"
import "core:image/png"
import "core:os"
import "core:path/filepath"
import "core:strings"
import alicorn "alicorn:runtime"
import "alicorn:testui"

// SERIES_VERSION changes when a field changes meaning or goes away.
SERIES_VERSION :: 1

@(private)
STRIP_GAP :: 8

// take_series draws the frames that were asked for from one run, and the end of the
// motion, and says what changed from each to the next. Between two of them time passes
// a frame at a time, as in a window, so a jump cannot hide between two pictures.
@(private)
take_series :: proc(handle: ^testui.Test_Handle($T), request: ^Request, before: testui.Moment) -> (problem: string) {
	strip: [dynamic]Image
	defer { for &img in strip { image_destroy(&img) }; delete(strip) }
	hidden := make(map[alicorn.Node_ID]bool, context.temp_allocator)
	changes, frames := strings.builder_make(), strings.builder_make()
	defer { strings.builder_destroy(&changes); strings.builder_destroy(&frames) }
	last := before
	owned := false
	defer if owned { testui.moment_destroy(&last) }
	last_label := "before the last step"
	started := handle.now_ns
	Jump :: struct { name: string, far: f32, at_ns: u64 }
	jump: Jump
	defer delete(jump.name)

	for index in 0..=len(request.frames) {
		at_rest := index == len(request.frames)
		label := "rest" if at_rest else fmt.tprint(request.frames[index])
		limit := SETTLE_LIMIT_NS if at_rest else request.frames[index]*1_000_000
		for {
			passed := handle.now_ns-started
			if passed >= limit || at_rest && alicorn.motion_activity(handle.runtime).active_owners == 0 { break }
			from := testui.moment(handle)
			testui.moment_remember(&from, last)
			defer testui.moment_destroy(&from)
			if status := testui.advance_time(handle, min(limit-passed, u64(testui.FRAME))); status != .Ok {
				return fmt.tprintf("--frames: %v %s", status, testui.last_turn_diagnostic(handle))
			}
			to := testui.moment(handle)
			testui.moment_remember(&to, from)
			defer testui.moment_destroy(&to)
			if name, far := testui.moment_step(from, to); far > jump.far {
				delete(jump.name)
				jump = {strings.clone(name), far, handle.now_ns-started}
			}
		}
		if redact_problem := redact_add(handle, &hidden, request.redact[:], index == 0); redact_problem != "" { return redact_problem }
		if redact_problem := redact_add(handle, &hidden, request.redact_if_present, false); redact_problem != "" { return redact_problem }
		path := fmt.tprintf("%s-%s", request.path, label)
		img, take_problem := take_image(handle, path, {redact=request.redact[:] if index == 0 else nil, redact_if_present=request.redact_if_present if index == 0 else request.redact[:]})
		if take_problem != "" { return take_problem }
		append(&strip, img)

		now := testui.moment(handle)
		testui.moment_remember(&now, last)
		if len(last.parts) > 0 {
			if changes.buf != nil && len(changes.buf) > 0 { strings.write_string(&changes, ",\n") }
			write_changes(&changes, last, now, last_label, label, request.watch[:], hidden)
		}
		if index > 0 { strings.write_string(&frames, ",\n") }
		write_moment(&frames, now, filepath.base(path), handle.now_ns-started, hidden)
		if owned { testui.moment_destroy(&last) }
		last, owned, last_label = now, true, label
	}

	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n\"version\": %d,\n\"strip\": ", SERIES_VERSION)
	write_string(&sb, fmt.tprintf("%s.png", filepath.base(request.path)))
	strings.write_string(&sb, ",\n\"largest_step\": ")
	if jump.far > 0 {
		strings.write_string(&sb, "{\"part\": ")
		write_string(&sb, jump.name)
		fmt.sbprintf(&sb, ", \"pixels\": %.1f, \"ms\": %.0f}}", jump.far, f64(jump.at_ns)/1e6)
	} else { strings.write_string(&sb, "null") }
	fmt.sbprintf(&sb, ",\n\"frames\": [\n%s\n],\n\"changes\": [\n%s\n]\n}\n", strings.to_string(frames), strings.to_string(changes))
	if error := os.write_entire_file(fmt.tprintf("%s.json", request.path), sb.buf[:]); error != nil {
		return fmt.tprintf("%s.json cannot be written: %v", request.path, error)
	}
	return strip_write(strip[:], request.path)
}

@(private="file")
part_text :: proc(part: testui.Moment_Part, hidden: map[alicorn.Node_ID]bool) -> string {
	return REDACTED if hidden[part.node] else part.name
}

@(private="file")
write_moment :: proc(sb: ^strings.Builder, m: testui.Moment, name: string, after_ns: u64, hidden: map[alicorn.Node_ID]bool) {
	strings.write_string(sb, "{\"frame\": ")
	write_string(sb, name)
	fmt.sbprintf(sb, ", \"ms\": %.0f, \"description\": %d, \"focus\": ", f64(after_ns)/1e6, m.description)
	if focus, ok := m.parts[m.focus]; ok { write_string(sb, part_text(focus, hidden)) } else { strings.write_string(sb, "null") }
	strings.write_string(sb, ", \"moving\": [")
	for id, index in m.moving {
		if index > 0 { strings.write_string(sb, ", ") }
		part := m.parts[id]
		write_string(sb, part_text(part, hidden) if part.name != "" else "something that is leaving")
	}
	strings.write_string(sb, "], \"waits_for\": [")
	first := true
	for kind in m.work.kinds { fmt.sbprintf(sb, "%s\"%v\"", "" if first else ", ", kind); first = false }
	strings.write_string(sb, "], \"unseen_but_reachable\": [")
	for ghost, index in testui.moment_ghosts(m) { if index > 0 { strings.write_string(sb, ", ") }; write_string(sb, ghost) }
	strings.write_string(sb, "]}")
}

@(private="file")
write_changes :: proc(sb: ^strings.Builder, a, b: testui.Moment, from, to: string, watch: []string, hidden: map[alicorn.Node_ID]bool) {
	changes := testui.moment_compare(a, b, context.temp_allocator)
	fmt.sbprintf(sb, "{{\"from\": \"%s\", \"to\": \"%s\", \"lines\": [", from, to)
	inside, lines := 0, 0
	for change in changes {
		watched := false
		for name in watch { watched ||= name == change.name }
		if change.inside && !watched { inside += 1; continue }
		change := change
		if hidden[change.node] { change.name = REDACTED }
		strings.write_string(sb, ",\n  " if lines > 0 else "\n  ")
		write_string(sb, testui.change_text(change))
		lines += 1
	}
	for name in watch {
		changed := false
		for change in changes { changed ||= change.name == name }
		if changed { continue }
		_, there := testui.moment_find(b, name)
		strings.write_string(sb, ",\n  " if lines > 0 else "\n  ")
		write_string(sb, fmt.tprintf("%s: %s", name, "unchanged" if there > 0 else "not there"))
		lines += 1
	}
	fmt.sbprintf(sb, "], \"with_what_they_are_in\": %d}}", inside)
}

@(private="file")
strip_write :: proc(frames: []Image, path: string) -> string {
	width, height := 0, 0
	for img in frames { width += img.width+STRIP_GAP; height = max(height, img.height) }
	width -= STRIP_GAP
	out := image.Image{width=width, height=height, channels=4, depth=8}
	defer delete(out.pixels)
	if reserve_error := resize(&out.pixels, width*height*4); reserve_error != nil { return "the strip is too large" }
	for &value, index in out.pixels { value = 255 if index%4 == 3 else 128 }
	left := 0
	for img in frames {
		for y in 0..<img.height { copy(out.pixels[(y*width+left)*4:], img.pixels[y*img.width*4:][:img.width*4]) }
		left += img.width+STRIP_GAP
	}
	if error := png.save_to_file(fmt.tprintf("%s.png", path), &out); error != nil { return fmt.tprintf("%s.png cannot be written: %v", path, error) }
	return ""
}
