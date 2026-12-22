package alicorn_sdl_gpu

import "core:fmt"
import alicorn "../../runtime"

// Sampled stale description checks for a running native application. Build with
// -define:ALICORN_CHECK_STALE=true to describe the application once more
// whenever its main window is about to wait for input, and print whatever that
// changed. The check has to happen there rather than after a description: a
// forgotten invalidation is exactly the case that never describes again.
//
// The define is off by default and leaves no code in the loop.
NATIVE_CHECK_STALE :: #config(ALICORN_CHECK_STALE, false)

// At most four checks a second. A description that starts background work wakes
// the host when the work completes, and without a limit the two would feed each
// other.
NATIVE_CHECK_STALE_INTERVAL_NS :: u64(250_000_000)

Native_Stale_Check :: struct {
	last_ns: u64,
	checks: u64,
	// The Runtime's cause counter after the last check. Every input, wake and
	// callback advances it, so an idle application is not checked again.
	sequence: u64,
	// Each source line is reported once for each kind of change, so a fault that
	// repeats on every keystroke stays readable.
	reported: map[Native_Stale_Site]bool,
}

Native_Stale_Site :: struct {
	file: string,
	line: int,
	change: alicorn.Stale_Description_Change,
	unstable: bool,
}

Native_Stale_Describe :: struct {
	application: ^Application,
	metrics: ^Window_Metrics,
}

// native_stale_check_before_wait returns how long the host may wait before the
// next check is due, or 0 when one ran.
native_stale_check_before_wait :: proc(
	check: ^Native_Stale_Check,
	application: ^Application,
	rt: ^alicorn.Runtime,
	metrics: ^Window_Metrics,
	now_ns: u64,
) -> (remaining_ns: u64) {
	if check == nil || application == nil || application.build == nil || rt == nil || metrics == nil { return 0 }
	if check.checks > 0 && check.sequence == rt.cause_sequence { return 0 }
	if check.checks > 0 && now_ns < check.last_ns+NATIVE_CHECK_STALE_INTERVAL_NS {
		return check.last_ns+NATIVE_CHECK_STALE_INTERVAL_NS-now_ns
	}
	event := native_stale_last_event(rt)
	describe := Native_Stale_Describe{application, metrics}
	report := alicorn.stale_description_check(rt, proc(data: rawptr, rt: ^alicorn.Runtime) {
		describe := cast(^Native_Stale_Describe)data
		_ = native_motion_clock_set_current_time(rt)
		_ = describe.application.build(describe.application.state, rt,
			describe.metrics.logical_width, describe.metrics.logical_height, describe.metrics.display_scale)
	}, rawptr(&describe))
	defer alicorn.stale_description_report_destroy(&report)
	if report.status == .Not_Settled { return 0 }
	check.sequence = rt.cause_sequence
	check.last_ns = now_ns
	check.checks += 1
	fresh := false
	for finding in report.findings {
		site := Native_Stale_Site{finding.file, finding.line, finding.change, finding.unstable}
		if site in check.reported { continue }
		site.file = fmt.aprintf("%s", finding.file, allocator=check.reported.allocator)
		check.reported[site] = true
		fresh = true
	}
	if fresh {
		text := alicorn.stale_description_format(&report, event, context.temp_allocator)
		fmt.eprintln(text)
	}
	return 0
}

// native_stale_last_event names what the host last delivered, copied because the
// check's own trace events can reuse the entry.
@(private="file")
native_stale_last_event :: proc(rt: ^alicorn.Runtime) -> string {
	count := min(rt.trace.count, len(rt.trace.events))
	for offset in 0..<count {
		event := rt.trace.events[(rt.trace.next-1-offset+len(rt.trace.events)) % len(rt.trace.events)]
		if event.kind == .Cause { return fmt.tprintf("%s", event.reason) }
	}
	return ""
}

native_stale_check_destroy :: proc(check: ^Native_Stale_Check) {
	if check == nil { return }
	fmt.eprintfln("Alicorn: %d stale description checks, %d places reported", check.checks, len(check.reported))
	allocator := check.reported.allocator
	for site in check.reported { delete(site.file, allocator) }
	delete(check.reported)
	check^ = {}
}
