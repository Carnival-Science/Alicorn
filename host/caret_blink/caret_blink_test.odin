package caret_blink_host

import alicorn "alicorn:runtime"
import "core:testing"

@(test)
test_windows_infinite_caret_period_keeps_hosted_caret_solid :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 1, 1})
	defer alicorn.destroy_runtime(&rt)

	apply_cycle_ms(&rt, WIN32_CARET_BLINK_INFINITE)
	testing.expect(t, rt.caret_blink.solid && rt.caret_blink.half_period_ns == 0,
		"the system's disabled blink preference must keep the caret solid")

	apply_cycle_ms(&rt, 500)
	testing.expect(t, !rt.caret_blink.solid && rt.caret_blink.half_period_ns == 500_000_000,
		"a finite Windows period must become the Runtime half period")
}
