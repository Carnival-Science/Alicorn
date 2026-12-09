#+build !js

package sdl3_cursor

import "core:testing"
import "vendor:sdl3"

@(test)
test_sdl3_cursor_reapplies_after_another_window_changes_the_process_cursor :: proc(t: ^testing.T) {
	text_cursor := cast(^sdl3.Cursor)uintptr(1)
	arrow_cursor := cast(^sdl3.Cursor)uintptr(2)
	active := text_cursor

	// Window A selected Text. Window B then selected Default. When A receives
	// input again, its requested cursor differs from SDL's actual selection,
	// even though A's earlier request was also Text.
	testing.expect(t, !cursor_should_apply(active, text_cursor), "the active window already has its requested global cursor")
	active = arrow_cursor
	testing.expect(t, cursor_should_apply(active, text_cursor), "a second window's change must not leave the first window's cursor stale")
}
