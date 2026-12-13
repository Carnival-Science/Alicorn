#+build !js
package main

import "core:os"

native_options :: proc() -> (compact, large_text: bool) {
	for argument in os.args[1:] {
		switch argument {
		case "--compact": compact = true
		case "--large-text": large_text = true
		}
	}
	return
}
