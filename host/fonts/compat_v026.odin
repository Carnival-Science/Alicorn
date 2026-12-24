package alicorn_host_fonts

import alicorn "alicorn:runtime"

// Kept from v0.2.6 for one release; removal is planned in v0.2.8.
@(deprecated="use arm_system_fallbacks")
arm_deferred_system_fallbacks :: proc(rt: ^alicorn.Runtime) -> bool {
	return arm_system_fallbacks(rt)
}
