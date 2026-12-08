package alicorn_sdl_gpu

import "core:c"
import "core:mem"
import "core:time"
import alicorn "../../runtime"
import cpu_renderer "../../renderer/cpu"
import "vendor:sdl3"

// Solid rectangles use the same simple sampled-white shader contract as the
// geometry renderer, but own their vertex storage so surface batches cannot
// overwrite a geometry mesh that is still needed later in the display list.
// Geometry is clipped on the CPU; text and geometry remain ordering barriers.
NATIVE_SOLID_INITIAL_VERTICES :: 65536
// The build-sample ring is bounded like the host diagnostics sample windows.
// It records one pass through native_solid_build per presented application
// frame so exit reports can print a real distribution instead of a mean.
NATIVE_SOLID_BUILD_SAMPLES :: 240

Native_Solid_Draw :: struct {
	first_vertex:  sdl3.Uint32,
	vertex_count:  sdl3.Uint32,
	scissor:      sdl3.Rect,
	has_scissor:   bool,
	gradient_index: u32,
	shadow_index: u32,
}

Native_Solid_Renderer :: struct {
	icons: Native_Icon_Renderer,
	images: Native_Image_Renderer,
	device:          ^sdl3.GPUDevice,
	swapchain_format: sdl3.GPUTextureFormat,
	runtime:         ^alicorn.Runtime,
	// The solid renderer owns its CPU caches; do not allocate them from a
	// Runtime that may be replaced or retired while this renderer remains live.
	allocator:       mem.Allocator,
	pipeline:        ^sdl3.GPUGraphicsPipeline,
	gradient_pipeline: ^sdl3.GPUGraphicsPipeline,
	sampler:         ^sdl3.GPUSampler,
	white_texture:   ^sdl3.GPUTexture,
	vertex_buffer:   ^sdl3.GPUBuffer,
	vertex_transfer: ^sdl3.GPUTransferBuffer,
	gradient_buffer: ^sdl3.GPUBuffer,
	gradient_transfer: ^sdl3.GPUTransferBuffer,
	gradient_capacity: int,
	gradient_records: [dynamic]alicorn.Issue248_Gradient_GPU_Record,
	gradient_keys: map[u64]u32,
	gradient_table_fingerprint: u64,
	gradient_table_valid: bool,
	gradient_upload_pending: bool,
	shadow_pipeline: ^sdl3.GPUGraphicsPipeline,
	shadow_buffer: ^sdl3.GPUBuffer,
	shadow_transfer: ^sdl3.GPUTransferBuffer,
	shadow_capacity: int,
	shadow_records: [dynamic]cpu_renderer.Issue248_Shadow_GPU_Record,
	shadow_table_fingerprint: u64,
	shadow_table_valid: bool,
	shadow_upload_pending: bool,
	shadow_record_upload_count, shadow_record_upload_bytes: u64,
	shadow_draw_calls: u64,
	vertices:        [dynamic]Native_Text_Vertex,
	vertex_capacity: int,
	draws:           [dynamic]Native_Solid_Draw,
	white_initialized: bool,
	upload_pending:  bool,
	batches:         u64,
	vertices_uploaded: u64,
	vertex_upload_bytes: u64,
	// Measurement-only attribution. native_solid_build rebuilds the complete
	// solid stream on every presentation; these counters separate visibility
	// resolution from vertex expansion and expose draw-call and buffer-growth
	// pressure without changing the path.
	capacity:            Native_Device_Stall_Stats,
	build_calls:         u64,
	build_ns:            u64,
	visibility_ns:       u64,
	expand_ns:           u64,
	build_samples:       [NATIVE_SOLID_BUILD_SAMPLES]u64,
	build_sample_count:  int,
	draw_calls:          u64,
	commands_considered: u64,
	commands_visible:    u64,
}

native_solid_make :: proc(device: ^sdl3.GPUDevice, swapchain_format: sdl3.GPUTextureFormat, runtime: ^alicorn.Runtime) -> (renderer: Native_Solid_Renderer, ok: bool) {
	renderer.device = device
	renderer.swapchain_format = swapchain_format
	renderer.runtime = runtime
	renderer.allocator = context.allocator
	defer if !ok { native_solid_destroy(&renderer) }
	renderer.vertex_capacity = NATIVE_SOLID_INITIAL_VERTICES
	renderer.capacity.peak_capacity = renderer.vertex_capacity
	renderer.vertices = make([dynamic]Native_Text_Vertex, 0, 4096, allocator=renderer.allocator)
	renderer.draws = make([dynamic]Native_Solid_Draw, 0, 1024, allocator=renderer.allocator)

	vertex_shader := native_text_shader(device, .VERTEX, false)
	fragment_shader := native_text_shader(device, .FRAGMENT, true)
	if vertex_shader == nil || fragment_shader == nil {
		if vertex_shader != nil { sdl3.ReleaseGPUShader(device, vertex_shader) }
		if fragment_shader != nil { sdl3.ReleaseGPUShader(device, fragment_shader) }
		return renderer, false
	}
	vertex_buffers := [1]sdl3.GPUVertexBufferDescription{{slot=0, pitch=sdl3.Uint32(size_of(Native_Text_Vertex)), input_rate=.VERTEX}}
	attributes := [3]sdl3.GPUVertexAttribute{
		{location=0, buffer_slot=0, format=.FLOAT3, offset=0},
		{location=1, buffer_slot=0, format=.FLOAT4, offset=sdl3.Uint32(size_of([3]f32))},
		{location=2, buffer_slot=0, format=.FLOAT2, offset=sdl3.Uint32(size_of([3]f32) + size_of([4]f32))},
	}
	targets := [1]sdl3.GPUColorTargetDescription{{format=swapchain_format, blend_state=NATIVE_SOURCE_OVER_BLEND}}
	pipeline_info := sdl3.GPUGraphicsPipelineCreateInfo{
		vertex_shader=vertex_shader, fragment_shader=fragment_shader,
		vertex_input_state=sdl3.GPUVertexInputState{
			vertex_buffer_descriptions=&vertex_buffers[0], num_vertex_buffers=1,
			vertex_attributes=&attributes[0], num_vertex_attributes=3,
		},
		primitive_type=.TRIANGLELIST,
		rasterizer_state=sdl3.GPURasterizerState{fill_mode=.FILL, cull_mode=.NONE, front_face=.COUNTER_CLOCKWISE, enable_depth_clip=true},
		target_info=sdl3.GPUGraphicsPipelineTargetInfo{color_target_descriptions=&targets[0], num_color_targets=1},
	}
	renderer.pipeline = sdl3.CreateGPUGraphicsPipeline(device, pipeline_info)
	sdl3.ReleaseGPUShader(device, vertex_shader)
	sdl3.ReleaseGPUShader(device, fragment_shader)
	if renderer.pipeline == nil { return renderer, false }

	renderer.sampler = sdl3.CreateGPUSampler(device, sdl3.GPUSamplerCreateInfo{
		min_filter=.NEAREST, mag_filter=.NEAREST, mipmap_mode=.NEAREST,
		address_mode_u=.CLAMP_TO_EDGE, address_mode_v=.CLAMP_TO_EDGE, address_mode_w=.CLAMP_TO_EDGE,
		max_lod=1,
	})
	renderer.white_texture = sdl3.CreateGPUTexture(device, sdl3.GPUTextureCreateInfo{
		type=.D2, format=.R8G8B8A8_UNORM,
		usage=sdl3.GPUTextureUsageFlags{.SAMPLER, .COLOR_TARGET},
		width=1, height=1, layer_count_or_depth=1, num_levels=1, sample_count=._1,
	})
	renderer.vertex_buffer = sdl3.CreateGPUBuffer(device, sdl3.GPUBufferCreateInfo{
		usage=sdl3.GPUBufferUsageFlags{.VERTEX},
		size=sdl3.Uint32(renderer.vertex_capacity * size_of(Native_Text_Vertex)),
	})
	renderer.vertex_transfer = sdl3.CreateGPUTransferBuffer(device, sdl3.GPUTransferBufferCreateInfo{
		usage=.UPLOAD,
		size=sdl3.Uint32(renderer.vertex_capacity * size_of(Native_Text_Vertex)),
	})
	if renderer.sampler == nil || renderer.white_texture == nil || renderer.vertex_buffer == nil || renderer.vertex_transfer == nil {
		return renderer, false
	}
	icon_ok := false
	renderer.icons, icon_ok = native_icon_make(device, swapchain_format, runtime)
	if !icon_ok { return renderer, false }
	image_ok := false
	renderer.images, image_ok = native_image_make(device, swapchain_format, runtime)
	if !image_ok { return renderer, false }
	return renderer, true
}

native_solid_gradient_pipeline_ensure :: proc(renderer: ^Native_Solid_Renderer) -> bool {
	if renderer == nil || renderer.device == nil { return false }
	if renderer.gradient_pipeline != nil { return true }
	vertex_shader := native_issue248_gradient_shader(renderer.device, .VERTEX)
	fragment_shader := native_issue248_gradient_shader(renderer.device, .FRAGMENT)
	if vertex_shader == nil || fragment_shader == nil {
		if vertex_shader != nil { sdl3.ReleaseGPUShader(renderer.device, vertex_shader) }
		if fragment_shader != nil { sdl3.ReleaseGPUShader(renderer.device, fragment_shader) }
		return false
	}
	defer {
		sdl3.ReleaseGPUShader(renderer.device, vertex_shader)
		sdl3.ReleaseGPUShader(renderer.device, fragment_shader)
	}
	vertex_buffers := [1]sdl3.GPUVertexBufferDescription{{
		slot=0,
		pitch=sdl3.Uint32(size_of(Native_Text_Vertex)),
		input_rate=.VERTEX,
	}}
	attributes := [3]sdl3.GPUVertexAttribute{
		{location=0, buffer_slot=0, format=.FLOAT3, offset=0},
		{location=1, buffer_slot=0, format=.FLOAT4, offset=sdl3.Uint32(size_of([3]f32))},
		{location=2, buffer_slot=0, format=.FLOAT2, offset=sdl3.Uint32(size_of([3]f32)+size_of([4]f32))},
	}
	targets := [1]sdl3.GPUColorTargetDescription{{
		format=renderer.swapchain_format,
		blend_state=NATIVE_SOURCE_OVER_BLEND,
	}}
	info := sdl3.GPUGraphicsPipelineCreateInfo{
		vertex_shader=vertex_shader,
		fragment_shader=fragment_shader,
		vertex_input_state=sdl3.GPUVertexInputState{
			vertex_buffer_descriptions=&vertex_buffers[0],
			num_vertex_buffers=1,
			vertex_attributes=&attributes[0],
			num_vertex_attributes=3,
		},
		primitive_type=.TRIANGLELIST,
		rasterizer_state=sdl3.GPURasterizerState{
			fill_mode=.FILL,
			cull_mode=.NONE,
			front_face=.COUNTER_CLOCKWISE,
			enable_depth_clip=true,
		},
		target_info=sdl3.GPUGraphicsPipelineTargetInfo{
			color_target_descriptions=&targets[0],
			num_color_targets=1,
		},
	}
	renderer.gradient_pipeline = sdl3.CreateGPUGraphicsPipeline(renderer.device, info)
	return renderer.gradient_pipeline != nil
}

native_solid_shadow_pipeline_ensure :: proc(renderer: ^Native_Solid_Renderer) -> bool {
	if renderer == nil || renderer.device == nil { return false }
	if renderer.shadow_pipeline != nil { return true }
	vertex_shader := native_issue248_gradient_shader(renderer.device, .VERTEX)
	fragment_shader := native_issue248_shadow_shader(renderer.device)
	if vertex_shader == nil || fragment_shader == nil {
		if vertex_shader != nil { sdl3.ReleaseGPUShader(renderer.device, vertex_shader) }
		if fragment_shader != nil { sdl3.ReleaseGPUShader(renderer.device, fragment_shader) }
		return false
	}
	defer {
		sdl3.ReleaseGPUShader(renderer.device, vertex_shader)
		sdl3.ReleaseGPUShader(renderer.device, fragment_shader)
	}
	vertex_buffers := [1]sdl3.GPUVertexBufferDescription{{
		slot=0,
		pitch=sdl3.Uint32(size_of(Native_Text_Vertex)),
		input_rate=.VERTEX,
	}}
	attributes := [3]sdl3.GPUVertexAttribute{
		{location=0, buffer_slot=0, format=.FLOAT3, offset=0},
		{location=1, buffer_slot=0, format=.FLOAT4, offset=sdl3.Uint32(size_of([3]f32))},
		{location=2, buffer_slot=0, format=.FLOAT2, offset=sdl3.Uint32(size_of([3]f32)+size_of([4]f32))},
	}
	targets := [1]sdl3.GPUColorTargetDescription{{
		format=renderer.swapchain_format,
		blend_state=NATIVE_SOURCE_OVER_BLEND,
	}}
	info := sdl3.GPUGraphicsPipelineCreateInfo{
		vertex_shader=vertex_shader,
		fragment_shader=fragment_shader,
		vertex_input_state=sdl3.GPUVertexInputState{
			vertex_buffer_descriptions=&vertex_buffers[0],
			num_vertex_buffers=1,
			vertex_attributes=&attributes[0],
			num_vertex_attributes=3,
		},
		primitive_type=.TRIANGLELIST,
		rasterizer_state=sdl3.GPURasterizerState{
			fill_mode=.FILL,
			cull_mode=.NONE,
			front_face=.COUNTER_CLOCKWISE,
			enable_depth_clip=true,
		},
		target_info=sdl3.GPUGraphicsPipelineTargetInfo{
			color_target_descriptions=&targets[0],
			num_color_targets=1,
		},
	}
	renderer.shadow_pipeline = sdl3.CreateGPUGraphicsPipeline(renderer.device, info)
	return renderer.shadow_pipeline != nil
}

native_solid_shadow_index :: proc(
	renderer: ^Native_Solid_Renderer,
	rt: ^alicorn.Runtime,
	draw: alicorn.Paint_Command,
	scale_x, scale_y: f32,
) -> u32 {
	if renderer == nil || !native_solid_shadow_pipeline_ensure(renderer) ||
	   len(renderer.shadow_records) >= cpu_renderer.ISSUE248_SHADOW_MAX_GPU_RECORDS {
		return 0
	}
	if renderer.shadow_records == nil {
		allocator := renderer.allocator
		if allocator.procedure == nil { allocator = context.allocator; renderer.allocator = allocator }
		renderer.shadow_records = make([dynamic]cpu_renderer.Issue248_Shadow_GPU_Record, 0, 16, allocator=allocator)
	}
	record, valid := cpu_renderer.Issue248_Shadow_GPU_Record_Build(
		rt, draw, scale_x, scale_y, include_translation=true,
	)
	if !valid { return 0 }
	append(&renderer.shadow_records, record)
	return u32(len(renderer.shadow_records))
}

native_solid_gradient_index :: proc(
	renderer: ^Native_Solid_Renderer,
	gradient: alicorn.Issue248_Linear_Gradient,
) -> u32 {
	if renderer == nil || renderer.gradient_pipeline == nil {
		return 0
	}
	if renderer.gradient_keys == nil {
		allocator := renderer.allocator
		if allocator.procedure == nil { allocator = context.allocator; renderer.allocator = allocator }
		renderer.gradient_keys = make(map[u64]u32, allocator=allocator)
	}
	if cap(renderer.gradient_records) == 0 {
		allocator := renderer.allocator
		if allocator.procedure == nil { allocator = context.allocator; renderer.allocator = allocator }
		renderer.gradient_records = make([dynamic]alicorn.Issue248_Gradient_GPU_Record, 0, 16, allocator=allocator)
	}
	record := alicorn.issue248_gradient_gpu_record(gradient)
	base_key := alicorn.issue248_gradient_hash(gradient)
	key := base_key
	for salt := u64(0); ; salt += 1 {
		if index, found := renderer.gradient_keys[key]; found {
			if index > 0 && int(index) <= len(renderer.gradient_records) &&
			   renderer.gradient_records[int(index)-1] == record {
				return index
			}
			key = alicorn.hash_mix(base_key, salt+1)
			continue
		}
		if len(renderer.gradient_records) >= alicorn.ISSUE248_GRADIENT_MAX_GPU_RECORDS {
			return 0
		}
		append(&renderer.gradient_records, record)
		index := u32(len(renderer.gradient_records))
		renderer.gradient_keys[key] = index
		return index
	}
}

native_solid_gradient_table_fingerprint :: proc(records: []alicorn.Issue248_Gradient_GPU_Record) -> u64 {
	hash := alicorn.hash_mix(u64(1469598103934665603), u64(len(records)))
	for record in records {
		for lane in record.metadata { hash = alicorn.hash_mix(hash, u64(lane)) }
		for row in record.positions {
			for value in row { hash = alicorn.hash_mix(hash, u64(transmute(u32)value)) }
		}
		for row in record.colors {
			for value in row { hash = alicorn.hash_mix(hash, u64(transmute(u32)value)) }
		}
	}
	return hash if hash != 0 else 1
}

native_solid_gradient_table_prepare :: proc(renderer: ^Native_Solid_Renderer) -> bool {
	if renderer == nil || len(renderer.gradient_records) == 0 { return true }
	if renderer.device == nil { return false }
	required := len(renderer.gradient_records)
	if required > alicorn.ISSUE248_GRADIENT_MAX_GPU_RECORDS { return false }
	if required > renderer.gradient_capacity || renderer.gradient_buffer == nil || renderer.gradient_transfer == nil {
		new_capacity := max(renderer.gradient_capacity, 16)
		for new_capacity < required {
			if new_capacity > alicorn.ISSUE248_GRADIENT_MAX_GPU_RECORDS/2 {
				new_capacity = alicorn.ISSUE248_GRADIENT_MAX_GPU_RECORDS
				break
			}
			new_capacity *= 2
		}
		if new_capacity < required { return false }
		new_size := sdl3.Uint32(new_capacity*size_of(alicorn.Issue248_Gradient_GPU_Record))
		buffer := sdl3.CreateGPUBuffer(renderer.device, sdl3.GPUBufferCreateInfo{
			usage=sdl3.GPUBufferUsageFlags{.GRAPHICS_STORAGE_READ},
			size=new_size,
		})
		if buffer == nil { return false }
		transfer := sdl3.CreateGPUTransferBuffer(renderer.device, sdl3.GPUTransferBufferCreateInfo{
			usage=.UPLOAD,
			size=new_size,
		})
		if transfer == nil {
			sdl3.ReleaseGPUBuffer(renderer.device, buffer)
			return false
		}
		if renderer.gradient_buffer != nil || renderer.gradient_transfer != nil {
			if !sdl3.WaitForGPUIdle(renderer.device) {
				sdl3.ReleaseGPUTransferBuffer(renderer.device, transfer)
				sdl3.ReleaseGPUBuffer(renderer.device, buffer)
				return false
			}
		}
		if renderer.gradient_transfer != nil { sdl3.ReleaseGPUTransferBuffer(renderer.device, renderer.gradient_transfer) }
		if renderer.gradient_buffer != nil { sdl3.ReleaseGPUBuffer(renderer.device, renderer.gradient_buffer) }
		renderer.gradient_buffer, renderer.gradient_transfer = buffer, transfer
		renderer.gradient_capacity = new_capacity
		renderer.gradient_table_valid = false
	}
	fingerprint := native_solid_gradient_table_fingerprint(renderer.gradient_records[:])
	if !renderer.gradient_table_valid || renderer.gradient_table_fingerprint != fingerprint {
		renderer.gradient_table_fingerprint = fingerprint
		renderer.gradient_table_valid = true
		renderer.gradient_upload_pending = true
	}
	return true
}

native_solid_gradient_upload :: proc(
	renderer: ^Native_Solid_Renderer,
	command: ^sdl3.GPUCommandBuffer,
) -> bool {
	if renderer == nil || !renderer.gradient_upload_pending { return true }
	if command == nil || renderer.gradient_buffer == nil || renderer.gradient_transfer == nil ||
	   len(renderer.gradient_records) > renderer.gradient_capacity {
		return false
	}
	mapped := sdl3.MapGPUTransferBuffer(renderer.device, renderer.gradient_transfer, true)
	if mapped == nil { return false }
	destination := cast([^]alicorn.Issue248_Gradient_GPU_Record)mapped
	for record, index in renderer.gradient_records { destination[index] = record }
	sdl3.UnmapGPUTransferBuffer(renderer.device, renderer.gradient_transfer)
	copy_pass := sdl3.BeginGPUCopyPass(command)
	if copy_pass == nil { return false }
	source := sdl3.GPUTransferBufferLocation{transfer_buffer=renderer.gradient_transfer, offset=0}
	destination_region := sdl3.GPUBufferRegion{
		buffer=renderer.gradient_buffer,
		offset=0,
		size=sdl3.Uint32(len(renderer.gradient_records)*size_of(alicorn.Issue248_Gradient_GPU_Record)),
	}
	sdl3.UploadToGPUBuffer(copy_pass, source, destination_region, true)
	sdl3.EndGPUCopyPass(copy_pass)
	return true
}

native_solid_shadow_fingerprint :: proc(records: []cpu_renderer.Issue248_Shadow_GPU_Record) -> u64 {
	hash := alicorn.hash_mix(u64(1469598103934665603), u64(len(records)))
	for record in records {
		rows := [5][4]f32{record.source_bounds, record.corner_radii, record.effect, record.color, record.scale_kind}
		for row in rows {
			for value in row { hash = alicorn.hash_mix(hash, u64(transmute(u32)value)) }
		}
	}
	return hash if hash != 0 else 1
}

native_solid_shadow_table_prepare :: proc(renderer: ^Native_Solid_Renderer) -> bool {
	if renderer == nil || len(renderer.shadow_records) == 0 { return true }
	if renderer.device == nil || len(renderer.shadow_records) > cpu_renderer.ISSUE248_SHADOW_MAX_GPU_RECORDS { return false }
	required := len(renderer.shadow_records)
	if required > renderer.shadow_capacity || renderer.shadow_buffer == nil || renderer.shadow_transfer == nil {
		new_capacity := max(renderer.shadow_capacity, 16)
		for new_capacity < required {
			if new_capacity > cpu_renderer.ISSUE248_SHADOW_MAX_GPU_RECORDS/2 {
				new_capacity = cpu_renderer.ISSUE248_SHADOW_MAX_GPU_RECORDS
				break
			}
			new_capacity *= 2
		}
		if new_capacity < required { return false }
		new_size := sdl3.Uint32(new_capacity*size_of(cpu_renderer.Issue248_Shadow_GPU_Record))
		buffer := sdl3.CreateGPUBuffer(renderer.device, sdl3.GPUBufferCreateInfo{
			usage=sdl3.GPUBufferUsageFlags{.GRAPHICS_STORAGE_READ},
			size=new_size,
		})
		if buffer == nil { return false }
		transfer := sdl3.CreateGPUTransferBuffer(renderer.device, sdl3.GPUTransferBufferCreateInfo{
			usage=.UPLOAD,
			size=new_size,
		})
		if transfer == nil { sdl3.ReleaseGPUBuffer(renderer.device, buffer); return false }
		if renderer.shadow_buffer != nil || renderer.shadow_transfer != nil {
			if !sdl3.WaitForGPUIdle(renderer.device) {
				sdl3.ReleaseGPUTransferBuffer(renderer.device, transfer)
				sdl3.ReleaseGPUBuffer(renderer.device, buffer)
				return false
			}
		}
		if renderer.shadow_transfer != nil { sdl3.ReleaseGPUTransferBuffer(renderer.device, renderer.shadow_transfer) }
		if renderer.shadow_buffer != nil { sdl3.ReleaseGPUBuffer(renderer.device, renderer.shadow_buffer) }
		renderer.shadow_buffer, renderer.shadow_transfer = buffer, transfer
		renderer.shadow_capacity = new_capacity
		renderer.shadow_table_valid = false
	}
	fingerprint := native_solid_shadow_fingerprint(renderer.shadow_records[:])
	if !renderer.shadow_table_valid || renderer.shadow_table_fingerprint != fingerprint {
		renderer.shadow_table_fingerprint = fingerprint
		renderer.shadow_table_valid = true
		renderer.shadow_upload_pending = true
	}
	return true
}

native_solid_shadow_upload :: proc(
	renderer: ^Native_Solid_Renderer,
	command: ^sdl3.GPUCommandBuffer,
) -> bool {
	if renderer == nil || !renderer.shadow_upload_pending { return true }
	if command == nil || renderer.shadow_buffer == nil || renderer.shadow_transfer == nil ||
	   len(renderer.shadow_records) > renderer.shadow_capacity {
		return false
	}
	mapped := sdl3.MapGPUTransferBuffer(renderer.device, renderer.shadow_transfer, true)
	if mapped == nil { return false }
	destination := cast([^]cpu_renderer.Issue248_Shadow_GPU_Record)mapped
	for record, index in renderer.shadow_records { destination[index] = record }
	sdl3.UnmapGPUTransferBuffer(renderer.device, renderer.shadow_transfer)
	copy_pass := sdl3.BeginGPUCopyPass(command)
	if copy_pass == nil { return false }
	source := sdl3.GPUTransferBufferLocation{transfer_buffer=renderer.shadow_transfer, offset=0}
	destination_region := sdl3.GPUBufferRegion{
		buffer=renderer.shadow_buffer,
		offset=0,
		size=sdl3.Uint32(len(renderer.shadow_records)*size_of(cpu_renderer.Issue248_Shadow_GPU_Record)),
	}
	sdl3.UploadToGPUBuffer(copy_pass, source, destination_region, true)
	sdl3.EndGPUCopyPass(copy_pass)
	renderer.shadow_record_upload_count += 1
	renderer.shadow_record_upload_bytes += u64(destination_region.size)
	return true
}

native_solid_destroy :: proc(renderer: ^Native_Solid_Renderer) {
	native_image_destroy(&renderer.images)
	native_icon_destroy(&renderer.icons)
	if renderer.vertex_transfer != nil { sdl3.ReleaseGPUTransferBuffer(renderer.device, renderer.vertex_transfer) }
	if renderer.vertex_buffer != nil { sdl3.ReleaseGPUBuffer(renderer.device, renderer.vertex_buffer) }
	if renderer.gradient_transfer != nil { sdl3.ReleaseGPUTransferBuffer(renderer.device, renderer.gradient_transfer) }
	if renderer.gradient_buffer != nil { sdl3.ReleaseGPUBuffer(renderer.device, renderer.gradient_buffer) }
	if renderer.shadow_transfer != nil { sdl3.ReleaseGPUTransferBuffer(renderer.device, renderer.shadow_transfer) }
	if renderer.shadow_buffer != nil { sdl3.ReleaseGPUBuffer(renderer.device, renderer.shadow_buffer) }
	if renderer.white_texture != nil { sdl3.ReleaseGPUTexture(renderer.device, renderer.white_texture) }
	if renderer.sampler != nil { sdl3.ReleaseGPUSampler(renderer.device, renderer.sampler) }
	if renderer.gradient_pipeline != nil { sdl3.ReleaseGPUGraphicsPipeline(renderer.device, renderer.gradient_pipeline) }
	if renderer.shadow_pipeline != nil { sdl3.ReleaseGPUGraphicsPipeline(renderer.device, renderer.shadow_pipeline) }
	if renderer.pipeline != nil { sdl3.ReleaseGPUGraphicsPipeline(renderer.device, renderer.pipeline) }
	delete(renderer.vertices)
	delete(renderer.draws)
	delete(renderer.gradient_records)
	if renderer.gradient_keys != nil { delete(renderer.gradient_keys) }
	delete(renderer.shadow_records)
	renderer^ = {}
}

// native_solid_record_build appends one build duration to the bounded sample
// ring. The ring keeps exit and diagnostics reports distributional (p50/p95/p99)
// without allocating a growing log.
native_solid_record_build :: proc(renderer: ^Native_Solid_Renderer, elapsed_ns: u64) {
	renderer.build_calls += 1
	renderer.build_ns += elapsed_ns
	if renderer.build_sample_count >= NATIVE_SOLID_BUILD_SAMPLES {
		for index in 1..<NATIVE_SOLID_BUILD_SAMPLES {
			renderer.build_samples[index-1] = renderer.build_samples[index]
		}
		renderer.build_samples[NATIVE_SOLID_BUILD_SAMPLES-1] = elapsed_ns
	} else {
		renderer.build_samples[renderer.build_sample_count] = elapsed_ns
		renderer.build_sample_count += 1
	}
}

native_solid_build :: proc(
	renderer: ^Native_Solid_Renderer,
	display: []alicorn.Paint_Command,
	scale_x, scale_y: f32,
	target_w, target_h: sdl3.Uint32,
	enable_issue248_gradient_shader := true,
	enable_issue248_shadow_shader := true,
) -> bool {
	clear(&renderer.vertices)
	clear(&renderer.draws)
	clear(&renderer.gradient_records)
	clear(&renderer.shadow_records)
	if renderer.gradient_keys != nil { clear(&renderer.gradient_keys) }
	build_start := time.now()
	required_vertices := 0
	renderer.commands_considered += u64(len(display))
	for _ in display { append(&renderer.draws, Native_Solid_Draw{}) }
	for draw, draw_index in display {
		shadow_index := u32(0)
		if enable_issue248_shadow_shader && draw.issue248_effect_layer_index > 0 {
			layer, _, layer_ok := alicorn.issue248_surface_effect_layer_resolve(
				renderer.runtime, draw.owner, draw.issue248_effect_layer_index,
			)
			if layer_ok && (layer.kind == .Outer_Shadow || layer.kind == .Inner_Shadow) {
				shadow_index = native_solid_shadow_index(renderer, renderer.runtime, draw, scale_x, scale_y)
				if shadow_index == 0 { return false }
			}
		}
		renderer.draws[draw_index].shadow_index = shadow_index
		gradient_index := u32(0)
		if enable_issue248_gradient_shader && draw.semantic_surface_gradient {
			gradient, declared, enabled := alicorn.issue248_surface_gradient_resolve(renderer.runtime, draw.owner)
			material, surface, shape, _, material_valid := cpu_renderer.Solid_Material_For_Command(renderer.runtime, draw)
			shader_supported := material_valid &&
				(material.kind != .Analytic_Relief || surface.physical_height == 0) &&
				(shape.kind == .Rectangle || cpu_renderer.Shape_Is_Rounded(shape))
			if declared && enabled && shader_supported && native_solid_gradient_pipeline_ensure(renderer) {
				gradient_index = native_solid_gradient_index(renderer, gradient)
			}
		}
		count, visible := cpu_renderer.Solid_Surface_Vertex_Count(
			renderer.runtime, draw, scale_x, scale_y, int(target_w), int(target_h),
			shader_gradient_index=gradient_index, shader_shadow_index=shadow_index,
		)
		if visible {
			required_vertices += count
			renderer.commands_visible += 1
		}
	}
	visibility_done := time.now()
	renderer.visibility_ns += u64(time.duration_nanoseconds(time.since(build_start)))
	if required_vertices > cap(renderer.vertices) {
		reserve(&renderer.vertices, required_vertices)
	}
	for draw, index in display {
		shadow_index := renderer.draws[index].shadow_index
		gradient_index := u32(0)
		if enable_issue248_gradient_shader && draw.semantic_surface_gradient {
			gradient, declared, enabled := alicorn.issue248_surface_gradient_resolve(renderer.runtime, draw.owner)
			material, surface, shape, _, material_valid := cpu_renderer.Solid_Material_For_Command(renderer.runtime, draw)
			shader_supported := material_valid &&
				(material.kind != .Analytic_Relief || surface.physical_height == 0) &&
				(shape.kind == .Rectangle || cpu_renderer.Shape_Is_Rounded(shape))
			if declared && enabled && shader_supported && native_solid_gradient_pipeline_ensure(renderer) {
				gradient_index = native_solid_gradient_index(renderer, gradient)
			}
		}
		mesh := cpu_renderer.Append_Surface_Mesh(
			&renderer.vertices, renderer.runtime, draw,
			scale_x, scale_y, int(target_w), int(target_h),
			shader_gradient_index=gradient_index, shader_shadow_index=shadow_index,
		)
		if mesh.vertex_count <= 0 { continue }
		renderer.draws[index] = Native_Solid_Draw{
			first_vertex=sdl3.Uint32(mesh.first_vertex),
			vertex_count=sdl3.Uint32(mesh.vertex_count),
			scissor=sdl3.Rect{
				c.int(mesh.scissor.x), c.int(mesh.scissor.y),
				c.int(mesh.scissor.w), c.int(mesh.scissor.h),
			},
			has_scissor=mesh.has_scissor,
			gradient_index=gradient_index,
			shadow_index=shadow_index,
		}
	}
	renderer.expand_ns += u64(time.duration_nanoseconds(time.since(visibility_done)))
	if len(renderer.vertices) > renderer.vertex_capacity && !native_vertex_buffer_ensure_capacity(
		renderer.device, &renderer.vertex_buffer, &renderer.vertex_transfer,
		&renderer.vertex_capacity, len(renderer.vertices), &renderer.capacity,
	) {
		return false
	}
	if !native_solid_gradient_table_prepare(renderer) { return false }
	if !native_solid_shadow_table_prepare(renderer) { return false }
	native_solid_record_build(renderer, u64(time.duration_nanoseconds(time.since(build_start))))
	renderer.upload_pending = len(renderer.vertices) > 0
	return true
}

// native_solid_render_batch records a batch in a render pass of its own, for
// overlays drawn after the display list.
native_solid_render_batch :: proc(
	renderer: ^Native_Solid_Renderer,
	command: ^sdl3.GPUCommandBuffer,
	target: ^sdl3.GPUTexture,
	target_w, target_h: sdl3.Uint32,
	draws: []Native_Solid_Draw,
) -> bool {
	frame := Native_Frame_Pass{command=command, target=target}
	defer native_frame_pass_close(&frame)
	pass := native_frame_pass_open(&frame)
	if pass == nil { return false }
	return native_solid_encode_batch(renderer, command, pass, target_w, target_h, draws)
}

native_solid_encode_batch :: proc(
	renderer: ^Native_Solid_Renderer,
	command: ^sdl3.GPUCommandBuffer,
	pass: ^sdl3.GPURenderPass,
	target_w, target_h: sdl3.Uint32,
	draws: []Native_Solid_Draw,
) -> bool {
	has_draw := false
	for draw in draws {
		if draw.vertex_count > 0 { has_draw = true; break }
	}
	if !has_draw { return true }
	uniforms := Native_Text_Uniforms{
		proj_view = [4][4]f32{
			{2/f32(target_w), 0, 0, 0},
			{0, -2/f32(target_h), 0, 0},
			{0, 0, 1, 0},
			{-1, 1, 0, 1},
		},
		model = [4][4]f32{{1,0,0,0},{0,1,0,0},{0,0,1,0},{0,0,0,1}},
	}
	sdl3.PushGPUVertexUniformData(command, 0, &uniforms, sdl3.Uint32(size_of(Native_Text_Uniforms)))
	sdl3.SetGPUViewport(pass, sdl3.GPUViewport{0, 0, f32(target_w), f32(target_h), 0, 1})
	binding := sdl3.GPUBufferBinding{buffer=renderer.vertex_buffer, offset=0}
	sdl3.BindGPUVertexBuffers(pass, 0, &binding, 1)
	texture_binding := sdl3.GPUTextureSamplerBinding{texture=renderer.white_texture, sampler=renderer.sampler}
	sdl3.BindGPUFragmentSamplers(pass, 0, &texture_binding, 1)
	gradient_buffers := [1]^sdl3.GPUBuffer{renderer.gradient_buffer}
	shadow_buffers := [1]^sdl3.GPUBuffer{renderer.shadow_buffer}
	for draw in draws {
		if draw.vertex_count > 0 {
			if draw.shadow_index > 0 {
				if renderer.shadow_pipeline == nil || renderer.shadow_buffer == nil {
					return false
				}
				sdl3.BindGPUGraphicsPipeline(pass, renderer.shadow_pipeline)
				sdl3.BindGPUFragmentStorageBuffers(pass, 0, &shadow_buffers[0], 1)
				renderer.shadow_draw_calls += 1
			} else if draw.gradient_index > 0 {
				if renderer.gradient_pipeline == nil || renderer.gradient_buffer == nil {
					return false
				}
				sdl3.BindGPUGraphicsPipeline(pass, renderer.gradient_pipeline)
				sdl3.BindGPUFragmentStorageBuffers(pass, 0, &gradient_buffers[0], 1)
			} else {
				sdl3.BindGPUGraphicsPipeline(pass, renderer.pipeline)
			}
			if draw.has_scissor { sdl3.SetGPUScissor(pass, draw.scissor) }
			else { sdl3.SetGPUScissor(pass, sdl3.Rect{0, 0, c.int(target_w), c.int(target_h)}) }
			sdl3.DrawGPUPrimitives(pass, draw.vertex_count, 1, draw.first_vertex, 0)
			renderer.draw_calls += 1
		}
	}
	renderer.batches += 1
	return true
}

native_solid_commit_submission :: proc(renderer: ^Native_Solid_Renderer) {
	renderer.icons.upload_pending = false
	renderer.upload_pending = false
	renderer.gradient_upload_pending = false
	renderer.shadow_upload_pending = false
	renderer.images.upload_pending = false
	native_image_commit_submission(&renderer.images)
}
