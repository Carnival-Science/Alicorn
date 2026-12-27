#+build linux

package sdl3_accessibility

import "core:testing"
import "core:sync"
import "core:thread"
import "core:time"
import alicorn "alicorn:runtime"

UNIX_TEST_NAMESPACE :: u64(0x554E49585F313637)
UNIX_TEST_ID :: alicorn.Semantic_ID{namespace=UNIX_TEST_NAMESPACE, value=1}
unix_callback_registry_test_mutex: sync.Mutex

@(test)
test_unix_callback_registry_rejects_removed_ids :: proc(t: ^testing.T) {
	sync.mutex_lock(&unix_callback_registry_test_mutex)
	defer sync.mutex_unlock(&unix_callback_registry_test_mutex)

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

Unix_Callback_Unregister_Test_State :: struct {
	host:      ^Native_Accessibility_Host,
	mutex:     sync.Mutex,
	condition: sync.Cond,
	completed: bool,
}

unix_callback_unregister_test_thread :: proc(t: ^thread.Thread) {
	state := cast(^Unix_Callback_Unregister_Test_State)t.data
	native_accessibility_unix_adapter_destroy(state.host)

	sync.mutex_lock(&state.mutex)
	state.completed = true
	sync.cond_broadcast(&state.condition)
	sync.mutex_unlock(&state.mutex)
}

unix_callback_test_unregister_ids :: proc(ids: ^[UNIX_CALLBACK_SLOTS]u64) {
	for index in 0..<UNIX_CALLBACK_SLOTS {
		id := ids[index]
		if id != 0 {
			unix_callback_unregister(id)
			ids[index] = 0
		}
	}
}

@(test)
test_unix_callback_unregister_waits_for_in_flight_callback :: proc(t: ^testing.T) {
	sync.mutex_lock(&unix_callback_registry_test_mutex)
	defer sync.mutex_unlock(&unix_callback_registry_test_mutex)

	ids: [UNIX_CALLBACK_SLOTS]u64
	host: Native_Accessibility_Host
	id := unix_callback_register(rawptr(&host))
	if !testing.expect(t, id != 0, "the callback registry should reserve a host slot") { return }
	ids[0] = id
	host.unix_callback_id = id
	defer unix_callback_test_unregister_ids(&ids)

	// Fill the bounded registry so the freed slot is the only slot available
	// when teardown completes.
	extra_hosts: [UNIX_CALLBACK_SLOTS-1]Native_Accessibility_Host
	for index in 0..<len(extra_hosts) {
		extra_id := unix_callback_register(rawptr(&extra_hosts[index]))
		if !testing.expect(t, extra_id != 0, "the test should fill every remaining callback slot") { return }
		ids[index+1] = extra_id
	}

	original_slot := -1
	sync.mutex_lock(&unix_callback_mutex)
	for index in 0..<UNIX_CALLBACK_SLOTS {
		if unix_callback_entries[index].id == id {
			original_slot = index
			break
		}
	}
	sync.mutex_unlock(&unix_callback_mutex)
	if !testing.expect(t, original_slot >= 0, "the registered host should occupy a callback slot") { return }

	callback_host, acquired := unix_callback_acquire(id)
	if !testing.expect(t, acquired && callback_host == &host,
		"the in-flight callback should hold the registered host") {
		return
	}
	defer unix_callback_release(id)

	state := Unix_Callback_Unregister_Test_State{host=&host}
	worker := thread.create(unix_callback_unregister_test_thread)
	if !testing.expect(t, worker != nil, "the host teardown thread should start") { return }
	worker.data = rawptr(&state)
	thread.start(worker)

	removing := false
	in_flight := 0
	sync.mutex_lock(&unix_callback_mutex)
	for _ in 0..<50 {
		for &entry in unix_callback_entries {
			if entry.id == id {
				removing = entry.removing
				in_flight = entry.in_flight
				break
			}
		}
		if removing { break }
		_ = sync.cond_wait_with_timeout(&unix_callback_condition, &unix_callback_mutex, 20*time.Millisecond)
	}
	sync.mutex_unlock(&unix_callback_mutex)
	testing.expect(t, removing && in_flight == 1,
		"teardown should close callback admission while the acquired callback remains in flight")

	late_host, late_acquired := unix_callback_acquire(id)
	if late_acquired { unix_callback_release(id) }
	testing.expect(t, !late_acquired && late_host == nil,
		"new callbacks should be rejected after teardown begins")

	sync.mutex_lock(&state.mutex)
	if !state.completed {
		_ = sync.cond_wait_with_timeout(&state.condition, &state.mutex, 20*time.Millisecond)
	}
	completed_before_release := state.completed
	sync.mutex_unlock(&state.mutex)
	testing.expect(t, !completed_before_release, "host teardown should wait for the acquired callback to return")

	unix_callback_release(id)
	thread.join(worker)
	thread.destroy(worker)
	sync.mutex_lock(&state.mutex)
	completed_after_release := state.completed
	sync.mutex_unlock(&state.mutex)
	testing.expect(t, completed_after_release && host.unix_callback_id == 0,
		"host teardown should finish and clear its callback ID after release")

	replacement: Native_Accessibility_Host
	reused_id := unix_callback_register(rawptr(&replacement))
	if testing.expect(t, reused_id != 0, "the retired callback slot should become reusable") {
		ids[0] = reused_id
		reused_slot := -1
		sync.mutex_lock(&unix_callback_mutex)
		for index in 0..<UNIX_CALLBACK_SLOTS {
			if unix_callback_entries[index].id == reused_id {
				reused_slot = index
				break
			}
		}
		sync.mutex_unlock(&unix_callback_mutex)
		testing.expect(t, reused_id != id && reused_slot == original_slot,
			"the retired slot should be reused with a fresh registration ID")
	}
}

@(test)
test_native_accessibility_unix_adapter_lifecycle :: proc(t: ^testing.T) {
	sync.mutex_lock(&unix_callback_registry_test_mutex)
	defer sync.mutex_unlock(&unix_callback_registry_test_mutex)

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
