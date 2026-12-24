package testui

import alicorn "alicorn:runtime"

// open runs the same render procedure or Program the application gives ui.run.
open :: proc{open_render, open_program}

open_render :: proc(
	state: ^$T,
	render: proc(^T, ^alicorn.UI),
	width: int = 720,
	height: int = 480,
	scale: f32 = 1,
	allocator := context.allocator,
	check_stale := CHECK_STALE_DEFAULT,
	// Overlays and setup for a render procedure used on its own. An
	// application with a Program passes that instead.
	render_overlays: proc(^T, ^alicorn.UI) = nil,
	initialize: Application_Initialize_Proc = nil,
) -> (handle: Test_Handle(T), status: Status) {
	return open_host(state, render, width, height, scale, allocator,
		initialize=initialize, render_overlays=render_overlays, check_stale=check_stale)
}

@(private)
Program_Bridge :: struct($T: typeid) {
	state:    ^T,
	program:  alicorn.Program(T),
	services: alicorn.Application_Host_Services,
}

// open_program borrows state until close. on_initialize and on_start run before
// the first description and on_stop runs from close. There is no window, so
// host requests report that they are unsupported; testui.wake delivers on_wake.
open_program :: proc(
	state: ^$T,
	program: alicorn.Program(T),
	width: int = 720,
	height: int = 480,
	scale: f32 = 1,
	allocator := context.allocator,
	check_stale := CHECK_STALE_DEFAULT,
) -> (handle: Test_Handle(T), status: Status) {
	if state == nil || program.render == nil { return {}, .Invalid_Application }
	bridge := new(Program_Bridge(T), allocator=allocator)
	if bridge == nil { return {}, .Allocation_Failed }
	bridge^ = {state=state, program=program}
	// The harness is the only consumer of the waker: tests call wake.
	bridge.services.waker = {data=rawptr(bridge), wake=proc(_: rawptr) {}}

	Window :: alicorn.Application_Context
	initialize :: proc(data: rawptr, rt: ^alicorn.Runtime) {
		b := cast(^Program_Bridge(T))data
		alicorn.application_services_bind(rt, &b.services)
		if b.program.on_initialize != nil { b.program.on_initialize(b.state, Window(rt)) }
		if b.program.on_start != nil { b.program.on_start(b.state, Window(rt)) }
	}
	stop :: proc(data: rawptr) {
		b := cast(^Program_Bridge(T))data
		if b.program.on_stop != nil { b.program.on_stop(b.state) }
	}
	wake :: proc(data: rawptr, rt: ^alicorn.Runtime) {
		b := cast(^Program_Bridge(T))data
		b.program.on_wake(b.state, Window(rt))
	}
	key :: proc(data: rawptr, rt: ^alicorn.Runtime, value: alicorn.Application_Key) -> bool {
		b := cast(^Program_Bridge(T))data
		return b.program.on_key(b.state, Window(rt), value)
	}
	text_key :: proc(data: rawptr, rt: ^alicorn.Runtime, owner: alicorn.Node_ID, event: alicorn.Application_Text_Key_Event) -> bool {
		b := cast(^Program_Bridge(T))data
		return b.program.on_text_key(b.state, Window(rt), owner, event)
	}
	text_change :: proc(data: rawptr, rt: ^alicorn.Runtime, change: alicorn.Text_Change) {
		b := cast(^Program_Bridge(T))data
		b.program.on_text_change(b.state, Window(rt), change)
	}
	text_input :: proc(data: rawptr, rt: ^alicorn.Runtime, owner: alicorn.Node_ID, event: alicorn.Application_Text_Input_Event) {
		b := cast(^Program_Bridge(T))data
		b.program.on_text_input(b.state, Window(rt), owner, alicorn.Hosted_Text_Input_Event{
			kind=alicorn.Hosted_Text_Input_Kind(event.kind),
			text=event.text,
			selection_start_byte=event.selection_start_byte,
			selection_end_byte=event.selection_end_byte,
		})
	}
	pointer :: proc(data: rawptr, rt: ^alicorn.Runtime, event: alicorn.Pointer_Event, target: alicorn.Node_ID) {
		b := cast(^Program_Bridge(T))data
		b.program.on_pointer(b.state, Window(rt), event, target)
	}
	drag :: proc(data: rawptr, rt: ^alicorn.Runtime, event: alicorn.Drag_Event) {
		b := cast(^Program_Bridge(T))data
		b.program.on_drag(b.state, Window(rt), event)
	}
	scroll_capture :: proc(data: rawptr, rt: ^alicorn.Runtime, event: alicorn.Scroll_Event, target: alicorn.Node_ID) -> bool {
		b := cast(^Program_Bridge(T))data
		return b.program.on_scroll_capture(b.state, Window(rt), event, target)
	}
	scroll :: proc(data: rawptr, rt: ^alicorn.Runtime, event: alicorn.Scroll_Event) {
		b := cast(^Program_Bridge(T))data
		b.program.on_scroll(b.state, Window(rt), event)
	}
	command :: proc(data: rawptr, rt: ^alicorn.Runtime, action: alicorn.Action_ID) {
		b := cast(^Program_Bridge(T))data
		b.program.on_command(b.state, Window(rt), action)
	}
	after_frame :: proc(data: rawptr, rt: ^alicorn.Runtime) {
		b := cast(^Program_Bridge(T))data
		b.program.on_after_frame(b.state, Window(rt))
	}

	// open_host does the runtime setup and first description; the bridge is in
	// place before either so initialize can use it.
	handle, status = open_host(state, program.render, width, height, scale, allocator,
		render_overlays=program.render_overlays,
		bindings=program.bindings,
		interaction_update_policy=alicorn.program_interaction_update_policy(program),
		wake_update_policy=alicorn.program_wake_update_policy(program),
		check_stale=check_stale,
		bridge=rawptr(bridge),
		bridge_initialize=initialize,
		bridge_hooks=Bridge_Hooks{
			on_stop=stop,
			on_wake=wake if program.on_wake != nil else nil,
			on_key=key if program.on_key != nil else nil,
			on_text_key=text_key if program.on_text_key != nil else nil,
			on_text_change=text_change if program.on_text_change != nil else nil,
			on_text_input=text_input if program.on_text_input != nil else nil,
			on_pointer=pointer if program.on_pointer != nil else nil,
			on_drag=drag if program.on_drag != nil else nil,
			on_scroll_capture=scroll_capture if program.on_scroll_capture != nil else nil,
			on_scroll=scroll if program.on_scroll != nil else nil,
			on_command=command if program.on_command != nil else nil,
			on_after_frame=after_frame if program.on_after_frame != nil else nil,
		},
	)
	if handle.runtime == nil && handle.bridge == nil { free(bridge, allocator=allocator) }
	return
}
