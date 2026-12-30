package main

import "core:fmt"
import "core:time"
import a "alicorn:runtime"
import ui "alicorn:ui"

Mode :: enum { Direct, Lines, Envelope }
FRAMES :: 200

// Compare forced descriptions with identical source data. Playback updates
// use the same independent direct surface in all three cases.
run :: proc(count: int, mode: Mode) {
	rt := a.new_runtime({0, 0, 512, f32(count*66+20)})
	defer a.destroy_runtime(&rt)
	peaks: [512][2]i16
	for &p, i in peaks {
		v := i16(1000+(i*7919)%31000)
		p = {-v, v}
	}
	color := ui.Color{0.25, 0.7, 1, 1}
	ids: [30]ui.Node_ID
	keys: [30]string
	for i in 0..<count { keys[i] = fmt.aprintf("wave-%d", i) }
	defer { for i in 0..<count { delete(keys[i]) } }
	head: ui.Node_ID
	record, total: time.Duration
	for frame in 0..=FRAMES {
		defer free_all(context.temp_allocator)
		start := time.tick_now()
		a.invalidate_root(&rt, "benchmark")
		ctx, build := a.begin_frame(&rt)
		assert(build)
		a.container_begin(&ctx, .Root, key="root", style=a.layout_style(.Column))
		record_start := time.tick_now()
		for i in 0..<count {
			if mode == .Direct {
				ids[i] = ui.geometry_surface(&ctx, keys[i], width=512, height=66)
			} else if c := ui.canvas(&ctx, keys[i], width=512, height=66); c.open {
				ids[i] = c.node
				if mode == .Lines {
					for p, j in peaks {
						x := (f32(j)+0.5)/512
						ui.line(&c, {x, 0.5-f32(p[1])/65536}, {x, 0.5-f32(p[0])/65536}, color)
					}
				} else {
					ui.canvas_waveform(&c, peaks[:], 0, 1, color)
				}
			}
		}
		if frame > 0 { record += time.tick_since(record_start) }
		head = ui.geometry_surface(&ctx, "head", width=512, height=20)
		a.container_end(&ctx)
		a.end_frame(&ctx)
		if frame == 0 && mode == .Direct {
			lines: [512]ui.Line_Segment
			for p, j in peaks {
				x := f32(j)+0.5
				lines[j] = {{x, 33-f32(p[1])*66/65536}, {x, 33-f32(p[0])*66/65536}, 1, color}
			}
			for id in ids[:count] { assert(a.gpu_surface_update_geometry(&rt, id, lines[:], nil)) }
		}
		if frame > 0 { total += time.tick_since(start) }
		a.gpu_surface_frame_consumed(&rt)
		a.presentation_frame_consumed(&rt)
	}
	for id in ids[:count] {
		assert(len(rt.nodes[id].surface_segments)+len(rt.nodes[id].surface_rectangles) > 0)
		assert(u64(rt.nodes[id].surface_payload_revision) == 1)
	}
	start := time.tick_now()
	for frame in 0..<FRAMES {
		x := f32(frame+1)
		cursor := [1]ui.Line_Segment{{{x, 0}, {x, 20}, 1, color}}
		assert(a.gpu_surface_update_geometry(&rt, head, cursor[:], nil))
		a.gpu_surface_frame_consumed(&rt)
		a.presentation_frame_consumed(&rt)
	}
	playback := time.tick_since(start)
	for id in ids[:count] { assert(u64(rt.nodes[id].surface_payload_revision) == 1) }
	assert(!a.gpu_surface_needs_frame(&rt) && !a.presentation_needs_frame(&rt))
	fmt.printfln("%2d %v record=%d description=%d cursor=%d ns/turn", count, mode,
		i64(record)/FRAMES, i64(total)/FRAMES, i64(playback)/FRAMES)
}

// How the cost of an unchanged waveform grows with its source peaks while the
// size on screen stays the same. A playhead moves on a separate surface.
run_peaks :: proc(canvases, peak_count: int) {
	rt := a.new_runtime({0, 0, 1200, f32(canvases*24+20)})
	defer a.destroy_runtime(&rt)
	peaks := make([][2]i16, peak_count)
	defer delete(peaks)
	for &p, i in peaks {
		v := i16(1000+(i*7919)%31000)
		p = {-v, v}
	}
	keys := make([]string, canvases)
	defer { for key in keys { delete(key) }; delete(keys) }
	for &key, i in keys { key = fmt.aprintf("wave-%d", i) }
	total, slowest: time.Duration
	node: ui.Node_ID
	for frame in 0..=FRAMES {
		defer free_all(context.temp_allocator)
		start := time.tick_now()
		a.invalidate_root(&rt, "benchmark")
		ctx, build := a.begin_frame(&rt)
		assert(build)
		a.container_begin(&ctx, .Root, key="root", style=a.layout_style(.Column))
		for key in keys {
			if c := ui.canvas(&ctx, key, width=1200, height=24); c.open {
				node = c.node
				ui.canvas_waveform(&c, peaks, 0, 1, {0.25, 0.7, 1, 1})
			}
		}
		head := ui.geometry_surface(&ctx, "head", width=1200, height=20)
		a.container_end(&ctx)
		a.end_frame(&ctx)
		x := f32(frame+1)
		cursor := [1]ui.Line_Segment{{{x, 0}, {x, 20}, 1, {1, 1, 1, 1}}}
		assert(a.gpu_surface_update_geometry(&rt, head, cursor[:], nil))
		if frame > 0 {
			took := time.tick_since(start)
			total += took
			slowest = max(slowest, took)
		}
		a.gpu_surface_frame_consumed(&rt)
		a.presentation_frame_consumed(&rt)
	}
	assert(u64(rt.nodes[node].surface_payload_revision) == 1)
	fmt.printfln("%2d canvases, %7d peaks each: %d ns/turn, slowest %d", canvases, peak_count, i64(total)/FRAMES, i64(slowest))
}

main :: proc() {
	for count in ([4]int{512, 4096, 65536, 1 << 20}) { run_peaks(1, count) }
	run_peaks(2, 65536)
	run_peaks(40, 128)
	for count in ([3]int{1, 2, 30}) {
		for mode in Mode { run(count, mode) }
	}
}
