#+build !windows

package caret_blink_host

import alicorn "alicorn:runtime"

// Other hosts keep Alicorn's default blink period. Platform adapters may add
// their own preference source without changing the Runtime contract.
apply :: proc(rt: ^alicorn.Runtime) {
	_ = rt
}
