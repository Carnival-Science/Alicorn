#+build !js
package alicorn

import "core:fmt"

// hard_error_write_default is the development-build destination for hard error
// reports on native targets: standard error.
@(private)
hard_error_write_default :: proc(text: string) {
	fmt.eprint(text)
}
