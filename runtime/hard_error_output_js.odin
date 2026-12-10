#+build js
package alicorn

import "core:strings"
import "core:sys/wasm/js"

// hard_error_write_default is the development-build destination for hard error
// reports in the browser: the developer console, as one console.error call. The
// text is escaped into a JavaScript string literal.
@(private)
hard_error_write_default :: proc(text: string) {
	builder := strings.builder_make(0, len(text)+32, context.temp_allocator)
	strings.write_string(&builder, "console.error(\"")
	hex := "0123456789abcdef"
	for index in 0..<len(text) {
		b := text[index]
		switch b {
		case '\\': strings.write_string(&builder, "\\\\")
		case '"': strings.write_string(&builder, "\\\"")
		case '\n': strings.write_string(&builder, "\\n")
		case '\r': strings.write_string(&builder, "\\r")
		case '\t': strings.write_string(&builder, "\\t")
		case:
			if b < 0x20 {
				strings.write_string(&builder, "\\u00")
				strings.write_byte(&builder, hex[b>>4])
				strings.write_byte(&builder, hex[b&15])
			} else {
				strings.write_byte(&builder, b)
			}
		}
	}
	strings.write_string(&builder, "\");")
	js.evaluate(strings.to_string(builder))
}
