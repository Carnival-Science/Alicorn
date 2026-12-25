#+build linux

package sdl3_accessibility

import "core:testing"
import alicorn "alicorn:runtime"

UNIX_TEST_NAMESPACE :: u64(0x554E49585F313637)
UNIX_TEST_ID :: alicorn.Semantic_ID{namespace=UNIX_TEST_NAMESPACE, value=1}

@(test)
test_unix_callback_registry_rejects_removed_ids :: proc(t: ^testing.T) {
	dummy: Native_Accessibility_Host
	id := unix_callback_register(rawptr(&dummy))
	if !testing.expect(t, id != 0, "the callback registry should reserve a slot") { return }
	host, acquired := unix_callback_acquire(id)
	testing.expect(t, acquired && host == &dummy, "an active registration should resolve its host")
	unix_callback_release(id)
	unix_callback_unregister(id)
	late_host, late_acquired := unix_callback_acquire(id)
	testing.expect(t, !late_acquired && late_host == nil,
		"a callback arriving after unregister must not reach the removed host")
}

@(test)
test_native_accessibility_unix_adapter_lifecycle :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 480})
	defer alicorn.destroy_runtime(&rt)
	changed := alicorn.semantic_node_set(&rt, alicorn.Semantic_Node_Description{
		id=UNIX_TEST_ID,
		role=.Button,
		label="AT-SPI button",
		actions=alicorn.semantic_actions_add({}, .Press),
		tree_order=1,
	})
	if !testing.expect(t, changed && alicorn.semantic_commit(&rt), "the fixture should publish a semantic button") {
		return
	}

	host: Native_Accessibility_Host
	waker := Native_Host_Event_Waker{active=false}
	if !testing.expect(t, native_accessibility_host_init(&host, &waker), "the host should initialize") {
		return
	}
	defer native_accessibility_host_destroy(&host)
	if !testing.expect(t, native_accessibility_sync(&host, &rt, 0, 1, 1),
		"the initial semantic projection should publish") {
		return
	}
	if !testing.expect(t, native_accessibility_adapter_init_unix(&host),
		"AccessKit's Linux AT-SPI adapter should initialize") {
		return
	}
	old_id := host.unix_callback_id
	testing.expect(t, host.adapter != nil && old_id != 0,
		"the Linux adapter and its callback registration should exist")

	changed = alicorn.semantic_node_set(&rt, alicorn.Semantic_Node_Description{
		id=UNIX_TEST_ID,
		role=.Button,
		label="Updated AT-SPI button",
		actions=alicorn.semantic_actions_add({}, .Press),
		tree_order=1,
	})
	testing.expect(t, changed && alicorn.semantic_commit(&rt),
		"the fixture should publish a new semantic revision")
	_ = native_accessibility_sync(&host, &rt, 0, 1, 1)
	native_accessibility_focus_changed(&host, true)
	native_accessibility_focus_changed(&host, false)

	native_accessibility_host_shutdown(&host)
	testing.expect(t, host.adapter == nil && host.unix_callback_id == 0,
		"host shutdown should retire the adapter and callback registration")
	testing.expect(t, native_accessibility_activation_callback(rawptr(uintptr(old_id))) == nil,
		"a late AccessKit callback must not reach the destroyed host")

	second: Native_Accessibility_Host
	second_waker := Native_Host_Event_Waker{active=false}
	if !testing.expect(t, native_accessibility_host_init(&second, &second_waker),
		"a second host should initialize") {
		return
	}
	defer native_accessibility_host_destroy(&second)
	if testing.expect(t, native_accessibility_adapter_init_unix(&second),
		"a second AccessKit Linux adapter should initialize") {
		testing.expect(t, second.unix_callback_id != old_id,
			"callback registrations must not reuse an id after removal")
	}
}
