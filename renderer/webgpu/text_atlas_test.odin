#+build !js
package webgpu_renderer

import "core:fmt"
import "core:log"
import "core:testing"
import alicorn "../../runtime"
import runa "../../third_party/Runa"
import "vendor:wgpu"

// Atlas upload accounting needs a real device. The test logs and passes where
// no adapter exists.

Webgpu_Test_GPU :: struct {
	instance: wgpu.Instance,
	adapter: wgpu.Adapter,
	device: wgpu.Device,
	queue: wgpu.Queue,
}

webgpu_test_adapter_callback :: proc "c" (
	status: wgpu.RequestAdapterStatus, adapter: wgpu.Adapter, _: wgpu.StringView, userdata1, _: rawptr,
) {
	if status == .Success { (cast(^Webgpu_Test_GPU)userdata1).adapter = adapter }
}

webgpu_test_device_callback :: proc "c" (
	status: wgpu.RequestDeviceStatus, device: wgpu.Device, _: wgpu.StringView, userdata1, _: rawptr,
) {
	if status == .Success { (cast(^Webgpu_Test_GPU)userdata1).device = device }
}

// wgpu-native runs both request callbacks before the request returns.
webgpu_test_gpu_open :: proc(gpu: ^Webgpu_Test_GPU) -> bool {
	gpu.instance = wgpu.CreateInstance(nil)
	if gpu.instance == nil { return false }
	_ = wgpu.InstanceRequestAdapter(gpu.instance, &wgpu.RequestAdapterOptions{}, {
		mode=.AllowProcessEvents, callback=webgpu_test_adapter_callback, userdata1=gpu,
	})
	wgpu.InstanceProcessEvents(gpu.instance)
	if gpu.adapter == nil { return false }
	_ = wgpu.AdapterRequestDevice(gpu.adapter, &wgpu.DeviceDescriptor{}, {
		mode=.AllowProcessEvents, callback=webgpu_test_device_callback, userdata1=gpu,
	})
	wgpu.InstanceProcessEvents(gpu.instance)
	if gpu.device == nil { return false }
	gpu.queue = wgpu.DeviceGetQueue(gpu.device)
	return gpu.queue != nil
}

webgpu_test_gpu_close :: proc(gpu: ^Webgpu_Test_GPU) {
	if gpu.queue != nil { wgpu.QueueRelease(gpu.queue) }
	if gpu.device != nil { wgpu.DeviceRelease(gpu.device) }
	if gpu.adapter != nil { wgpu.AdapterRelease(gpu.adapter) }
	if gpu.instance != nil { wgpu.InstanceRelease(gpu.instance) }
}

webgpu_text_atlas_test_rows :: proc(rt: ^alicorn.Runtime, rows: []string) {
	alicorn.invalidate_root(rt, "atlas fixture rows changed")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin(&ui, .Root, key="atlas-root", style=alicorn.layout_style(.Column, grow=1))
	for row, index in rows {
		alicorn.text_ex(
			&ui, row, key=fmt.tprintf("atlas-row-%d", index), explicit_key=true,
			font=.Monospace, style=alicorn.layout_style(.Row, height=20),
		)
	}
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
}

@(test)
test_webgpu_text_atlas_uploads_each_dirty_page_once :: proc(t: ^testing.T) {
	gpu: Webgpu_Test_GPU
	defer webgpu_test_gpu_close(&gpu)
	if !webgpu_test_gpu_open(&gpu) {
		log.warn("no WebGPU adapter; atlas upload accounting not checked")
		return
	}
	renderer, created := Text_Create(gpu.device, gpu.queue, .RGBA8Unorm)
	if !testing.expect(t, created, "the text renderer should initialize") { return }
	defer Text_Destroy(&renderer)

	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)
	if !testing.expect(t, alicorn.text_engine_load_font(&rt.text_engine, WEBGPU_TEXT_SPAN_TEST_FONT),
		"the fixture should load a shaped font") { return }

	prepare :: proc(t: ^testing.T, renderer: ^Text_Renderer, rt: ^alicorn.Runtime) {
		display, ok := alicorn.paint_display_list(rt)
		testing.expect(t, ok, "the runtime should publish a display list")
		testing.expect_value(t, Text_Prepare(renderer, rt, display, 320, 120, 1, 1), Text_Result.Ok)
	}
	dirty_pages :: proc(rt: ^alicorn.Runtime) -> int {
		return len(runa.atlas_dirty_snapshot(&rt.text_engine.atlas, context.temp_allocator))
	}

	// Several draws share one new page: one upload.
	webgpu_text_atlas_test_rows(&rt, {"alpha", "bravo", "charlie"})
	prepare(t, &renderer, &rt)
	if !testing.expect(t, len(renderer.draws) > 1 && len(renderer.atlas_pages) == 1,
		"the fixture needs several draws on one atlas page") { return }
	testing.expect_value(t, renderer.atlas_upload_count, 1)
	testing.expect_value(t, len(renderer.pending_dirty), 1)

	// An abandoned frame is not acknowledged, so the page uploads once more.
	prepare(t, &renderer, &rt)
	testing.expect_value(t, renderer.atlas_upload_count, 2)
	testing.expect_value(t, dirty_pages(&rt), 1)
	Text_Commit_Submission(&renderer, &rt)
	testing.expect_value(t, dirty_pages(&rt), 0)

	// New glyphs on an initialized page: one upload of the dirty rectangle.
	bytes_before := renderer.atlas_upload_bytes
	webgpu_text_atlas_test_rows(&rt, {"DELTA 123", "ECHO 456", "FOXTROT 789"})
	prepare(t, &renderer, &rt)
	testing.expect_value(t, renderer.atlas_upload_count, 3)
	page := renderer.atlas_pages[0]
	testing.expect(t, renderer.atlas_upload_bytes-bytes_before < u64(page.width)*u64(page.height),
		"an initialized page uploads only its dirty rectangle")
	Text_Commit_Submission(&renderer, &rt)
	testing.expect_value(t, dirty_pages(&rt), 0)

	// Nothing new: no upload.
	prepare(t, &renderer, &rt)
	testing.expect_value(t, renderer.atlas_upload_count, 3)
}
