package testui

import "core:fmt"
import "core:math"
import "core:testing"
import "core:time"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

// A level meter made of ui.motion_follow (#344). A peak that is held and then falls by
// so many decibels each second is a place and a rate, which is what that takes. So the
// application is only told of a block that is louder than the bar would be by then.

@(private="file")
Block :: struct { at_ns: i64, db: f64 }

@(private="file")
BLOCK_NS :: i64(10_666_667) // 512 frames at 48 kHz
@(private="file")
SIGNAL_NS :: i64(20_000_000_000)
@(private="file")
HOLD_NS :: i64(500_000_000)
@(private="file")
FALL :: 20.0
@(private="file")
FLOOR :: -60.0

@(private="file")
Meter :: struct {
	held: Block,
	bar: alicorn.Node_ID,
}

// level is the held peak as a source: it stays at its top while the hold lasts,
// because that has not begun to fall yet. At the floor it is at rest. The age is as of
// this description, whatever asked for it.
@(private="file")
level :: proc(m: ^Meter, now_ns: i64) -> ui.Motion_Source {
	return {position=m.held.db, age_ns=now_ns-m.held.at_ns-HOLD_NS, rate=-FALL, playing=m.held.db > FLOOR, first=FLOOR, last=m.held.db}
}

@(private="file")
describe :: proc(m: ^Meter, ctx: ^ui.UI) {
	if ui.panel(ctx, key="meter", width=200, height=12, clip=true, fill=ui.Color{0.1, 0.1, 0.1, 1}) {
		// It lies to the left of the meter, and comes in as far as the level goes.
		m.bar = ui.box(ctx, key="bar", width=200, height=12, fill=ui.Color{0.2, 0.9, 0.5, 1})
		_ = alicorn.position_child(ctx, m.bar, alicorn.positioned(-200, 0))
		_ = ui.motion_follow(ctx, m.bar, level(m, i64(alicorn.runtime_monotonic_now_ns(ctx.runtime))), FLOOR, 0)
	}
}

// block_heard is all that is done with a block. It says whether the bar must be told.
@(private="file")
block_heard :: proc(m: ^Meter, block: Block) -> bool {
	fallen := max(block.at_ns-m.held.at_ns-HOLD_NS, 0)
	if block.db <= max(m.held.db-FALL*f64(fallen)/1e9, FLOOR) { return false }
	m.held = block
	return true
}

@(private="file")
Signal :: enum { Transients, Drums, Swells }

@(private="file")
signal_at :: proc(signal: Signal, index: int) -> f64 {
	seconds := f64(index)*f64(BLOCK_NS)/1e9
	switch signal {
	case .Transients: // the fixture of #145
		if index%137 == 68 { return -3 }
		return -40+3*math.sin(f64(index)*0.21)
	case .Drums: // a hit each eighth at 120, each fading by 60 dB a second, no two alike
		hit := int(seconds/0.25)
		return -4-f64(hit*7%5)-60*(seconds-0.25*f64(hit))
	case .Swells: // the worst: louder with every block, twice a second
		return -50+45*math.mod(seconds, 0.5)*2
	}
	return FLOOR
}

@(test)
test_a_meter_of_followed_peaks_loses_none :: proc(t: ^testing.T) {
	Run :: struct { signal: Signal, hz: f64, stall: bool }
	runs := [?]Run{{.Transients, 30, false}, {.Transients, 60, false}, {.Transients, 144, false}, {.Transients, 60, true},
		{.Drums, 60, false}, {.Swells, 60, false}}
	for run in runs {
		meter := Meter{held={-HOLD_NS, FLOOR}}
		h, status := open(&meter, describe, width=240, height=40)
		defer close(&h)
		if !testing.expect_value(t, status, Status.Ok) { return }
		started, epoch := h.runtime.motion_time, h.description_epoch
		next, peaks, shown, louder := 0, 0, 0, 0
		worst: f64
		interval := i64(1e9/run.hz)
		last_ns := i64(0)
		spent := time.tick_now()
		for at := interval; at <= SIGNAL_NS; at += interval {
			if run.stall && at > 5_000_000_000 && at < 5_200_000_000 { continue }
			if advance_time(&h, at-last_ns) != .Ok { testing.expect(t, false, "time went on"); return }
			last_ns = at
			tell, fresh := false, false
			loudest := FLOOR
			for ; i64(next+1)*BLOCK_NS <= at; next += 1 {
				db := signal_at(run.signal, next)
				if run.signal == .Transients && db == -3 { peaks += 1; fresh = true }
				loudest = max(loudest, db)
				if block_heard(&meter, {i64(next+1)*BLOCK_NS, db}) { tell = true }
			}
			if tell { louder += 1; _ = refresh(&h) }
			value, _, _, _ := alicorn.motion_follow_state(h.runtime, meter.bar)
			if fresh && value >= -3 { shown += 1 }
			testing.expectf(t, value >= loudest-0.001, "%v at %.0f Hz: %.2f dB is shown for %.2f", run.signal, run.hz, value, loudest)
			// The same at any rate: what is shown is the function of the blocks and the time.
			fallen := max(at-meter.held.at_ns-HOLD_NS, 0)
			worst = max(worst, abs(value-max(meter.held.db-FALL*f64(fallen)/1e9, FLOOR)))
		}
		took := time.duration_microseconds(time.tick_since(spent))/(f64(SIGNAL_NS)/f64(interval))
		described := h.description_epoch-epoch
		testing.expect(t, h.runtime.motion_time > started)
		testing.expect_value(t, shown, peaks)
		testing.expectf(t, worst < 0.001, "%v at %.0f Hz is off by %f dB", run.signal, run.hz, worst)
		testing.expect_value(t, int(described), louder)
		fmt.printfln("level meter: %v at %.0f Hz, stall=%v: %d of %d peaks shown, %.1f descriptions a second, %.0f us a frame",
			run.signal, run.hz, run.stall, shown, peaks, f64(described)/20, took)

		// After the sound it falls to rest, and nothing is asked of the window.
		epoch = h.description_epoch
		for _ in 0..<250 { _ = advance_time(&h, 16*time.Millisecond) }
		value, _, active, _ := alicorn.motion_follow_state(h.runtime, meter.bar)
		testing.expect(t, value == FLOOR && !active)
		testing.expect_value(t, h.description_epoch, epoch)
		testing.expect_value(t, scheduled_work(&h).kinds, type_of(scheduled_work(&h).kinds){})
	}
}
