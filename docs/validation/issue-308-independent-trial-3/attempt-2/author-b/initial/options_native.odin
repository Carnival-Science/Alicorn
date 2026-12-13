#+build !js
package main

import "core:os"

large_text_requested :: proc() -> bool {
	for argument in os.args[1:] {
		if argument == "--large-text" { return true }
	}
	return false
}
