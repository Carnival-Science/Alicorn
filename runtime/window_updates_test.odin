#+build !js

package alicorn

import "core:testing"

@(test)
test_application_windows_update_reaches_only_the_windows_it_is_given :: proc(t: ^testing.T) {
	first, second, third, stranger := new_runtime({0, 0, 100, 100}), new_runtime({0, 0, 100, 100}), new_runtime({0, 0, 100, 100}), new_runtime({0, 0, 100, 100})
	all := [?]^Runtime{&first, &second, &third, &stranger}
	defer for rt in all { destroy_runtime(rt) }
	settle :: proc(windows: []^Runtime) { for rt in windows { rt.invalidated = false } }
	windows := []^Runtime{&first, nil, &second, &third}
	_ = application_windows_update(all[:])
	settle(all[:])

	// Nothing to pass on.
	testing.expect(t, !application_windows_update(windows))
	invalidate_window(&first, "resized")
	testing.expect(t, !application_windows_update(windows) && !second.invalidated)

	invalidate_root(&first, "changed")
	testing.expect(t, application_windows_update(windows))
	testing.expect(t, second.invalidated && third.invalidated && !stranger.invalidated)
	// Being told is not a change, and one change is passed on once.
	settle(all[:])
	testing.expect(t, !application_windows_update(windows))

	// Two windows changed together: each shows the other's change.
	application_change_note(&first)
	application_change_note(&second)
	testing.expect(t, application_windows_update(windows))
	testing.expect(t, first.invalidated && second.invalidated && third.invalidated)
	settle(all[:])

	// A window alone has no one to tell, and is not described again for itself.
	application_change_note(&first)
	testing.expect(t, !application_windows_update({&first, nil}) && !first.invalidated)
}
