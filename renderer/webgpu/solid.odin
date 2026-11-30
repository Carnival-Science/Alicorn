package webgpu_renderer

import "vendor:wgpu"
import math_bits "core:math/bits"
import alicorn "../../runtime"
import cpu_renderer "../cpu"

// Surface-only WebGPU pass used as the first production-paint migration slice.
// It consumes the same CPU mesh products as SDL_GPU, borrows the Runtime's
// completed paint list only for this call, and leaves target acquisition and
// queue submission to the platform host.
SOLID_INITIAL_VERTEX_CAPACITY :: 4096
ISSUE248_GRADIENT_MAX_GPU_RECORDS :: alicorn.ISSUE248_GRADIENT_MAX_GPU_RECORDS

SOLID_WGSL :: #load("shaders/solid.wgsl", string)
ISSUE248_GRADIENT_WGSL :: #load("shaders/issue248_gradient.wgsl", string)
ISSUE248_COORDINATE_DIAGNOSTIC_WGSL :: #load("shaders/issue248_gradient_coordinate_diagnostic.wgsl", string)
ISSUE248_SHADOW_WGSL :: #load("shaders/issue248_shadow.wgsl", string)

Solid_Result :: enum {
	Ok,
	Invalid_Input,
	Unsupported_Command,
	Resource_Failure,
}

Solid_Draw :: struct {
	first_vertex: u32,
	vertex_count: u32,
	command_index: int,
	translation_index: u32,
	gradient_index: u32,
	shadow_index: u32,
}

Solid_Renderer :: struct {
	device: wgpu.Device,
	queue: wgpu.Queue,
	format: wgpu.TextureFormat,
	shader: wgpu.ShaderModule,
	gradient_shader: wgpu.ShaderModule,
	gradient_coordinate_diagnostic: bool,
	bind_group_layout: wgpu.BindGroupLayout,
	pipeline_layout: wgpu.PipelineLayout,
	pipeline: wgpu.RenderPipeline,
	gradient_bind_group_layout: wgpu.BindGroupLayout,
	gradient_pipeline_layout: wgpu.PipelineLayout,
	gradient_pipeline: wgpu.RenderPipeline,
	gradient_bind_group: wgpu.BindGroup,
	gradient_buffer: wgpu.Buffer,
	gradient_capacity: int,
	gradient_records: [dynamic]alicorn.Issue248_Gradient_GPU_Record,
	gradient_keys: map[u64]u32,
	gradient_table_fingerprint: u64,
	gradient_table_valid: bool,
	shadow_shader: wgpu.ShaderModule,
	shadow_bind_group_layout: wgpu.BindGroupLayout,
	shadow_pipeline_layout: wgpu.PipelineLayout,
	shadow_pipeline: wgpu.RenderPipeline,
	shadow_bind_group: wgpu.BindGroup,
	shadow_buffer: wgpu.Buffer,
	shadow_capacity: int,
	shadow_records: [dynamic]cpu_renderer.Issue248_Shadow_GPU_Record,
	shadow_indices: [dynamic]u32,
	shadow_table_fingerprint: u64,
	shadow_table_valid: bool,
	uniform_buffer: wgpu.Buffer,
	bind_group: wgpu.BindGroup,
	vertex_buffer: wgpu.Buffer,
	vertex_capacity: int,
	translation_buffer: wgpu.Buffer,
	translation_capacity: int,
	vertices: [dynamic]cpu_renderer.Vertex,
	translations: [dynamic][2]f32,
	draws: [dynamic]Solid_Draw,
	mesh_cache_valid: bool,
	translation_cache_valid: bool,
	translation_buffer_dirty: bool,
	mesh_runtime: ^alicorn.Runtime,
	mesh_fingerprint: u64,
	mesh_gradient_shader_enabled: bool,
	mesh_shadow_shader_enabled: bool,
	translation_fingerprint: u64,
	mesh_width, mesh_height: u32,
	mesh_scale_x, mesh_scale_y: f32,
	viewport_uniform_valid: bool,
	viewport_width, viewport_height: u32,
	mesh_rebuild_count, vertex_upload_count, translation_upload_count, viewport_upload_count: u64,
	vertex_upload_bytes: u64,
	translation_upload_bytes: u64,
	shadow_record_upload_count, shadow_record_upload_bytes: u64,
}

Solid_Create :: proc(
	device: wgpu.Device,
	queue: wgpu.Queue,
	format: wgpu.TextureFormat,
) -> (renderer: Solid_Renderer, ok: bool) {
	if device == nil || queue == nil { return }
	renderer.device = device
	renderer.queue = queue
	renderer.format = format
	renderer.vertex_capacity = SOLID_INITIAL_VERTEX_CAPACITY
	renderer.vertices = make([dynamic]cpu_renderer.Vertex, 0, SOLID_INITIAL_VERTEX_CAPACITY)
	renderer.translations = make([dynamic][2]f32, 0, 1024)
	renderer.draws = make([dynamic]Solid_Draw, 0, 1024)
	defer if !ok { Solid_Destroy(&renderer) }

	renderer.uniform_buffer = wgpu.DeviceCreateBuffer(device, &wgpu.BufferDescriptor{
		label="Alicorn WebGPU solid viewport",
		usage={.Uniform, .CopyDst},
		size=VIEW_UNIFORM_BUFFER_BYTES,
	})
	if renderer.uniform_buffer == nil { return }

	attrs := [3]wgpu.VertexAttribute{
		{format=.Float32x3, offset=u64(offset_of(cpu_renderer.Vertex, position)), shaderLocation=0},
		{format=.Float32x4, offset=u64(offset_of(cpu_renderer.Vertex, color)), shaderLocation=1},
		{format=.Float32x2, offset=u64(offset_of(cpu_renderer.Vertex, uv)), shaderLocation=2},
	}
	translation_attrs := [1]wgpu.VertexAttribute{
		{format=.Float32x2, offset=0, shaderLocation=3},
	}
	vertex_layout := wgpu.VertexBufferLayout{
		stepMode=.Vertex,
		arrayStride=u64(size_of(cpu_renderer.Vertex)),
		attributeCount=uint(len(attrs)),
		attributes=&attrs[0],
	}
	translation_layout := wgpu.VertexBufferLayout{
		stepMode=.Instance,
		arrayStride=u64(size_of([2]f32)),
		attributeCount=uint(len(translation_attrs)),
		attributes=&translation_attrs[0],
	}
	vertex_layouts := [2]wgpu.VertexBufferLayout{vertex_layout, translation_layout}
	layout_entry := wgpu.BindGroupLayoutEntry{
		binding=0,
		visibility={.Vertex},
		buffer={type=.Uniform, hasDynamicOffset=true, minBindingSize=VIEW_UNIFORM_BYTES},
	}
	renderer.bind_group_layout = wgpu.DeviceCreateBindGroupLayout(device, &wgpu.BindGroupLayoutDescriptor{
		label="Alicorn WebGPU solid viewport layout",
		entryCount=1,
		entries=&layout_entry,
	})
	if renderer.bind_group_layout == nil { return }
	renderer.pipeline_layout = wgpu.DeviceCreatePipelineLayout(device, &wgpu.PipelineLayoutDescriptor{
		label="Alicorn WebGPU solid pipeline layout",
		bindGroupLayoutCount=1,
		bindGroupLayouts=&renderer.bind_group_layout,
	})
	if renderer.pipeline_layout == nil { return }
	renderer.shader = wgpu.DeviceCreateShaderModule(device, &wgpu.ShaderModuleDescriptor{
		label="Alicorn WebGPU solid WGSL",
		nextInChain=&wgpu.ShaderSourceWGSL{sType=.ShaderSourceWGSL, code=SOLID_WGSL},
	})
	if renderer.shader == nil { return }

	blend := wgpu.BlendState{
		color={operation=.Add, srcFactor=.SrcAlpha, dstFactor=.OneMinusSrcAlpha},
		alpha={operation=.Add, srcFactor=.One, dstFactor=.OneMinusSrcAlpha},
	}
	target := wgpu.ColorTargetState{format=format, blend=&blend, writeMask=wgpu.ColorWriteMaskFlags_All}
	fragment := wgpu.FragmentState{
		module=renderer.shader,
		entryPoint="fs_main",
		targetCount=1,
		targets=&target,
	}
	renderer.pipeline = wgpu.DeviceCreateRenderPipeline(device, &wgpu.RenderPipelineDescriptor{
		label="Alicorn WebGPU solid pipeline",
		layout=renderer.pipeline_layout,
		vertex={
			module=renderer.shader,
			entryPoint="vs_main",
			bufferCount=uint(len(vertex_layouts)),
			buffers=&vertex_layouts[0],
		},
		primitive={topology=.TriangleList, frontFace=.CCW, cullMode=.None},
		multisample={count=1, mask=0xFFFFFFFF},
		fragment=&fragment,
	})
	if renderer.pipeline == nil { return }
	renderer.bind_group = wgpu.DeviceCreateBindGroup(device, &wgpu.BindGroupDescriptor{
		label="Alicorn WebGPU solid viewport binding",
		layout=renderer.bind_group_layout,
		entryCount=1,
		entries=&wgpu.BindGroupEntry{
			binding=0,
			buffer=renderer.uniform_buffer,
			size=VIEW_UNIFORM_BYTES,
		},
	})
	if renderer.bind_group == nil { return }
	if !solid_vertex_buffer_ensure(&renderer, renderer.vertex_capacity) { return }
	ok = true
	return
}

@(private)
solid_gradient_pipeline_ensure :: proc(renderer: ^Solid_Renderer) -> bool {
	if renderer == nil || renderer.device == nil || renderer.pipeline == nil ||
	   renderer.bind_group_layout == nil { return false }
	if renderer.gradient_bind_group_layout == nil {
		entry := wgpu.BindGroupLayoutEntry{
			binding=0,
			visibility={.Fragment},
			buffer={type=.ReadOnlyStorage,
				minBindingSize=u64(size_of(alicorn.Issue248_Gradient_GPU_Record))},
		}
		renderer.gradient_bind_group_layout = wgpu.DeviceCreateBindGroupLayout(
			renderer.device, &wgpu.BindGroupLayoutDescriptor{
				label="Alicorn WebGPU multi-stop gradient table layout",
				entryCount=1,
				entries=&entry,
			})
		if renderer.gradient_bind_group_layout == nil { return false }
	}
	if renderer.gradient_shader == nil {
		shader_source := ISSUE248_GRADIENT_WGSL
		if renderer.gradient_coordinate_diagnostic { shader_source = ISSUE248_COORDINATE_DIAGNOSTIC_WGSL }
		renderer.gradient_shader = wgpu.DeviceCreateShaderModule(renderer.device, &wgpu.ShaderModuleDescriptor{
			label="Alicorn WebGPU issue 248 multi-stop gradient WGSL" if !renderer.gradient_coordinate_diagnostic else "Alicorn WebGPU coordinate diagnostic WGSL",
			nextInChain=&wgpu.ShaderSourceWGSL{sType=.ShaderSourceWGSL, code=shader_source},
		})
		if renderer.gradient_shader == nil { return false }
	}
	if renderer.gradient_pipeline_layout == nil {
		layouts := [2]wgpu.BindGroupLayout{renderer.bind_group_layout, renderer.gradient_bind_group_layout}
		renderer.gradient_pipeline_layout = wgpu.DeviceCreatePipelineLayout(renderer.device,
			&wgpu.PipelineLayoutDescriptor{
				label="Alicorn WebGPU multi-stop gradient pipeline layout",
				bindGroupLayoutCount=uint(len(layouts)),
				bindGroupLayouts=&layouts[0],
			})
		if renderer.gradient_pipeline_layout == nil { return false }
	}
	if renderer.gradient_pipeline == nil {
		attrs := [3]wgpu.VertexAttribute{
			{format=.Float32x3, offset=u64(offset_of(cpu_renderer.Vertex, position)), shaderLocation=0},
			{format=.Float32x4, offset=u64(offset_of(cpu_renderer.Vertex, color)), shaderLocation=1},
			{format=.Float32x2, offset=u64(offset_of(cpu_renderer.Vertex, uv)), shaderLocation=2},
		}
		translation_attrs := [1]wgpu.VertexAttribute{{format=.Float32x2, offset=0, shaderLocation=3}}
		vertex_layout := wgpu.VertexBufferLayout{
			stepMode=.Vertex,
			arrayStride=u64(size_of(cpu_renderer.Vertex)),
			attributeCount=uint(len(attrs)),
			attributes=&attrs[0],
		}
		translation_layout := wgpu.VertexBufferLayout{
			stepMode=.Instance,
			arrayStride=u64(size_of([2]f32)),
			attributeCount=1,
			attributes=&translation_attrs[0],
		}
		layouts := [2]wgpu.VertexBufferLayout{vertex_layout, translation_layout}
		blend := wgpu.BlendState{
			color={operation=.Add, srcFactor=.SrcAlpha, dstFactor=.OneMinusSrcAlpha},
			alpha={operation=.Add, srcFactor=.One, dstFactor=.OneMinusSrcAlpha},
		}
		target := wgpu.ColorTargetState{format=renderer.format, blend=&blend, writeMask=wgpu.ColorWriteMaskFlags_All}
		fragment := wgpu.FragmentState{
			module=renderer.gradient_shader,
			entryPoint="fs_main",
			targetCount=1,
			targets=&target,
		}
		renderer.gradient_pipeline = wgpu.DeviceCreateRenderPipeline(renderer.device,
			&wgpu.RenderPipelineDescriptor{
				label="Alicorn WebGPU multi-stop gradient pipeline",
				layout=renderer.gradient_pipeline_layout,
				vertex={
					module=renderer.gradient_shader,
					entryPoint="vs_main",
					bufferCount=uint(len(layouts)),
					buffers=&layouts[0],
				},
				primitive={topology=.TriangleList, frontFace=.CCW, cullMode=.None},
				multisample={count=1, mask=0xFFFFFFFF},
				fragment=&fragment,
			})
		if renderer.gradient_pipeline == nil { return false }
	}
	return true
}

@(private)
solid_gradient_index :: proc(renderer: ^Solid_Renderer, gradient: alicorn.Issue248_Linear_Gradient) -> u32 {
	if renderer == nil || renderer.gradient_pipeline == nil {
		return 0
	}
	if renderer.gradient_keys == nil {
		renderer.gradient_keys = make(map[u64]u32, allocator=context.allocator)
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
		if len(renderer.gradient_records) >= ISSUE248_GRADIENT_MAX_GPU_RECORDS {
			return 0
		}
		append(&renderer.gradient_records, record)
		index := u32(len(renderer.gradient_records))
		renderer.gradient_keys[key] = index
		return index
	}
}

@(private)
solid_gradient_fingerprint :: proc(records: []alicorn.Issue248_Gradient_GPU_Record) -> u64 {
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

@(private)
solid_gradient_table_sync :: proc(renderer: ^Solid_Renderer) -> bool {
	if renderer == nil || len(renderer.gradient_records) == 0 { return true }
	required := len(renderer.gradient_records)
	if required > ISSUE248_GRADIENT_MAX_GPU_RECORDS { return false }
	if required > renderer.gradient_capacity || renderer.gradient_buffer == nil {
		new_capacity := max(renderer.gradient_capacity, 16)
		for new_capacity < required {
			if new_capacity > ISSUE248_GRADIENT_MAX_GPU_RECORDS/2 {
				new_capacity = ISSUE248_GRADIENT_MAX_GPU_RECORDS
				break
			}
			new_capacity *= 2
		}
		if new_capacity < required { return false }
		buffer := wgpu.DeviceCreateBuffer(renderer.device, &wgpu.BufferDescriptor{
			label="Alicorn WebGPU multi-stop gradient records",
			usage={.Storage, .CopyDst},
			size=u64(new_capacity*size_of(alicorn.Issue248_Gradient_GPU_Record)),
		})
		if buffer == nil { return false }
		if renderer.gradient_bind_group != nil {
			wgpu.BindGroupRelease(renderer.gradient_bind_group)
			renderer.gradient_bind_group = nil
		}
		if renderer.gradient_buffer != nil { wgpu.BufferRelease(renderer.gradient_buffer) }
		renderer.gradient_buffer = buffer
		renderer.gradient_capacity = new_capacity
		renderer.gradient_table_valid = false
	}
	if renderer.gradient_bind_group == nil {
		entry := wgpu.BindGroupEntry{
			binding=0,
			buffer=renderer.gradient_buffer,
			size=u64(renderer.gradient_capacity*size_of(alicorn.Issue248_Gradient_GPU_Record)),
		}
		renderer.gradient_bind_group = wgpu.DeviceCreateBindGroup(renderer.device,
			&wgpu.BindGroupDescriptor{
				label="Alicorn WebGPU multi-stop gradient records",
				layout=renderer.gradient_bind_group_layout,
				entryCount=1,
				entries=&entry,
			})
		if renderer.gradient_bind_group == nil { return false }
	}
	fingerprint := solid_gradient_fingerprint(renderer.gradient_records[:])
	if !renderer.gradient_table_valid || renderer.gradient_table_fingerprint != fingerprint {
		bytes := len(renderer.gradient_records)*size_of(alicorn.Issue248_Gradient_GPU_Record)
		wgpu.QueueWriteBuffer(renderer.queue, renderer.gradient_buffer, 0,
			raw_data(renderer.gradient_records[:]), uint(bytes))
		renderer.gradient_table_fingerprint = fingerprint
		renderer.gradient_table_valid = true
	}
	return true
}

@(private)
solid_shadow_pipeline_ensure :: proc(renderer: ^Solid_Renderer) -> bool {
	if renderer == nil || renderer.device == nil || renderer.pipeline == nil ||
	   renderer.bind_group_layout == nil { return false }
	if renderer.shadow_bind_group_layout == nil {
		entry := wgpu.BindGroupLayoutEntry{
			binding=0,
			visibility={.Fragment},
			buffer={type=.ReadOnlyStorage,
				minBindingSize=u64(size_of(cpu_renderer.Issue248_Shadow_GPU_Record))},
		}
		renderer.shadow_bind_group_layout = wgpu.DeviceCreateBindGroupLayout(
			renderer.device, &wgpu.BindGroupLayoutDescriptor{
				label="Alicorn WebGPU issue 248 shadow record layout",
				entryCount=1,
				entries=&entry,
			})
		if renderer.shadow_bind_group_layout == nil { return false }
	}
	if renderer.shadow_shader == nil {
		renderer.shadow_shader = wgpu.DeviceCreateShaderModule(renderer.device, &wgpu.ShaderModuleDescriptor{
			label="Alicorn WebGPU issue 248 analytic shadow WGSL",
			nextInChain=&wgpu.ShaderSourceWGSL{sType=.ShaderSourceWGSL, code=ISSUE248_SHADOW_WGSL},
		})
		if renderer.shadow_shader == nil { return false }
	}
	if renderer.shadow_pipeline_layout == nil {
		layouts := [2]wgpu.BindGroupLayout{renderer.bind_group_layout, renderer.shadow_bind_group_layout}
		renderer.shadow_pipeline_layout = wgpu.DeviceCreatePipelineLayout(renderer.device,
			&wgpu.PipelineLayoutDescriptor{
				label="Alicorn WebGPU issue 248 shadow pipeline layout",
				bindGroupLayoutCount=uint(len(layouts)),
				bindGroupLayouts=&layouts[0],
			})
		if renderer.shadow_pipeline_layout == nil { return false }
	}
	if renderer.shadow_pipeline == nil {
		attrs := [3]wgpu.VertexAttribute{
			{format=.Float32x3, offset=u64(offset_of(cpu_renderer.Vertex, position)), shaderLocation=0},
			{format=.Float32x4, offset=u64(offset_of(cpu_renderer.Vertex, color)), shaderLocation=1},
			{format=.Float32x2, offset=u64(offset_of(cpu_renderer.Vertex, uv)), shaderLocation=2},
		}
		translation_attrs := [1]wgpu.VertexAttribute{{format=.Float32x2, offset=0, shaderLocation=3}}
		vertex_layout := wgpu.VertexBufferLayout{
			stepMode=.Vertex,
			arrayStride=u64(size_of(cpu_renderer.Vertex)),
			attributeCount=uint(len(attrs)),
			attributes=&attrs[0],
		}
		translation_layout := wgpu.VertexBufferLayout{
			stepMode=.Instance,
			arrayStride=u64(size_of([2]f32)),
			attributeCount=1,
			attributes=&translation_attrs[0],
		}
		layouts := [2]wgpu.VertexBufferLayout{vertex_layout, translation_layout}
		blend := wgpu.BlendState{
			color={operation=.Add, srcFactor=.SrcAlpha, dstFactor=.OneMinusSrcAlpha},
			alpha={operation=.Add, srcFactor=.One, dstFactor=.OneMinusSrcAlpha},
		}
		target := wgpu.ColorTargetState{format=renderer.format, blend=&blend, writeMask=wgpu.ColorWriteMaskFlags_All}
		fragment := wgpu.FragmentState{
			module=renderer.shadow_shader,
			entryPoint="fs_main",
			targetCount=1,
			targets=&target,
		}
		renderer.shadow_pipeline = wgpu.DeviceCreateRenderPipeline(renderer.device,
			&wgpu.RenderPipelineDescriptor{
				label="Alicorn WebGPU issue 248 analytic shadow pipeline",
				layout=renderer.shadow_pipeline_layout,
				vertex={
					module=renderer.shadow_shader,
					entryPoint="vs_main",
					bufferCount=uint(len(layouts)),
					buffers=&layouts[0],
				},
				primitive={topology=.TriangleList, frontFace=.CCW, cullMode=.None},
				multisample={count=1, mask=0xFFFFFFFF},
				fragment=&fragment,
			})
		if renderer.shadow_pipeline == nil { return false }
	}
	return true
}

@(private)
solid_shadow_index :: proc(
	renderer: ^Solid_Renderer,
	rt: ^alicorn.Runtime,
	draw: alicorn.Paint_Command,
	scale_x, scale_y: f32,
) -> u32 {
	if renderer == nil || !solid_shadow_pipeline_ensure(renderer) { return 0 }
	if renderer.shadow_records == nil {
		renderer.shadow_records = make([dynamic]cpu_renderer.Issue248_Shadow_GPU_Record,
			0, 16, allocator=context.allocator)
	}
	record, valid := cpu_renderer.Issue248_Shadow_GPU_Record_Build(rt, draw, scale_x, scale_y)
	if !valid || len(renderer.shadow_records) >= cpu_renderer.ISSUE248_SHADOW_MAX_GPU_RECORDS { return 0 }
	append(&renderer.shadow_records, record)
	return u32(len(renderer.shadow_records))
}

@(private)
solid_shadow_state_refresh :: proc(
	renderer: ^Solid_Renderer,
	rt: ^alicorn.Runtime,
	commands: []alicorn.Paint_Command,
	scale_x, scale_y: f32,
	enabled: bool,
) -> bool {
	if renderer == nil || rt == nil { return false }
	clear(&renderer.shadow_records)
	clear(&renderer.shadow_indices)
	if renderer.shadow_indices == nil {
		renderer.shadow_indices = make([dynamic]u32, 0, max(16, len(commands)), allocator=context.allocator)
	}
	for command, command_index in commands {
		append(&renderer.shadow_indices, 0)
		if !enabled || !alicorn.paint_command_is_surface(command) || command.issue248_effect_layer_index == 0 {
			continue
		}
		layer, _, layer_ok := alicorn.issue248_surface_effect_layer_resolve(
			rt, command.owner, command.issue248_effect_layer_index,
		)
		if !layer_ok || (layer.kind != .Outer_Shadow && layer.kind != .Inner_Shadow) { continue }
		index := solid_shadow_index(renderer, rt, command, scale_x, scale_y)
		if index == 0 { return false }
		renderer.shadow_indices[command_index] = index
	}
	return true
}

@(private)
solid_shadow_draw_parameters_refresh :: proc(
	renderer: ^Solid_Renderer,
	commands: []alicorn.Paint_Command,
) {
	// Shader draws replace the CPU-expanded shadow mesh with one bounded quad.
	// When the shader is disabled (or an individual shadow has no shader
	// record), preserve the CPU reference geometry emitted during mesh build.
	if renderer == nil || !renderer.mesh_shadow_shader_enabled { return }
	for draw_index in 0..<len(renderer.draws) {
		draw := renderer.draws[draw_index]
		if draw.command_index >= len(commands) { continue }
		command := commands[draw.command_index]
		if command.issue248_effect_layer_index == 0 { continue }
		layer, _, layer_ok := alicorn.issue248_surface_effect_layer_resolve(
			renderer.mesh_runtime, command.owner, command.issue248_effect_layer_index,
		)
		if !layer_ok || (layer.kind != .Outer_Shadow && layer.kind != .Inner_Shadow) { continue }
		index := u32(0)
		if draw.command_index < len(renderer.shadow_indices) {
			index = renderer.shadow_indices[draw.command_index]
		}
		if index == 0 || index > u32(len(renderer.shadow_records)) { continue }
		draw.shadow_index = index
		draw.vertex_count = 0
		record := renderer.shadow_records[index-1]
		if record.effect[3] > 0 && record.color[3] > 0 { draw.vertex_count = 6 }
		renderer.draws[draw_index] = draw
	}
}

@(private)
solid_shadow_fingerprint :: proc(records: []cpu_renderer.Issue248_Shadow_GPU_Record) -> u64 {
	hash := alicorn.hash_mix(u64(1469598103934665603), u64(len(records)))
	for record in records {
		rows := [5][4]f32{record.source_bounds, record.corner_radii, record.effect, record.color, record.scale_kind}
		for row in rows {
			for value in row { hash = alicorn.hash_mix(hash, u64(transmute(u32)value)) }
		}
	}
	return hash if hash != 0 else 1
}

@(private)
solid_shadow_table_sync :: proc(renderer: ^Solid_Renderer) -> bool {
	if renderer == nil || len(renderer.shadow_records) == 0 { return true }
	required := len(renderer.shadow_records)
	if required > cpu_renderer.ISSUE248_SHADOW_MAX_GPU_RECORDS { return false }
	if required > renderer.shadow_capacity || renderer.shadow_buffer == nil {
		new_capacity := max(renderer.shadow_capacity, 16)
		for new_capacity < required {
			if new_capacity > cpu_renderer.ISSUE248_SHADOW_MAX_GPU_RECORDS/2 {
				new_capacity = cpu_renderer.ISSUE248_SHADOW_MAX_GPU_RECORDS
				break
			}
			new_capacity *= 2
		}
		if new_capacity < required { return false }
		buffer := wgpu.DeviceCreateBuffer(renderer.device, &wgpu.BufferDescriptor{
			label="Alicorn WebGPU issue 248 shadow records",
			usage={.Storage, .CopyDst},
			size=u64(new_capacity*size_of(cpu_renderer.Issue248_Shadow_GPU_Record)),
		})
		if buffer == nil { return false }
		if renderer.shadow_bind_group != nil {
			wgpu.BindGroupRelease(renderer.shadow_bind_group)
			renderer.shadow_bind_group = nil
		}
		if renderer.shadow_buffer != nil { wgpu.BufferRelease(renderer.shadow_buffer) }
		renderer.shadow_buffer = buffer
		renderer.shadow_capacity = new_capacity
		renderer.shadow_table_valid = false
	}
	if renderer.shadow_bind_group == nil {
		entry := wgpu.BindGroupEntry{
			binding=0,
			buffer=renderer.shadow_buffer,
			size=u64(renderer.shadow_capacity*size_of(cpu_renderer.Issue248_Shadow_GPU_Record)),
		}
		renderer.shadow_bind_group = wgpu.DeviceCreateBindGroup(renderer.device,
			&wgpu.BindGroupDescriptor{
				label="Alicorn WebGPU issue 248 shadow records",
				layout=renderer.shadow_bind_group_layout,
				entryCount=1,
				entries=&entry,
			})
		if renderer.shadow_bind_group == nil { return false }
	}
	fingerprint := solid_shadow_fingerprint(renderer.shadow_records[:])
	if !renderer.shadow_table_valid || renderer.shadow_table_fingerprint != fingerprint {
		bytes := len(renderer.shadow_records)*size_of(cpu_renderer.Issue248_Shadow_GPU_Record)
		wgpu.QueueWriteBuffer(renderer.queue, renderer.shadow_buffer, 0,
			raw_data(renderer.shadow_records[:]), uint(bytes))
		renderer.shadow_table_fingerprint = fingerprint
		renderer.shadow_table_valid = true
		renderer.shadow_record_upload_count += 1
		renderer.shadow_record_upload_bytes += u64(bytes)
	}
	return true
}

// Solid_Prepare consumes the surface commands in a borrowed finalized display
// list and uploads their cached CPU mesh before a render pass begins. Text
// commands may be interleaved; other command families are rejected so callers
// cannot mistake a partial frame for complete rendering.
Solid_Prepare :: proc(
	renderer: ^Solid_Renderer,
	rt: ^alicorn.Runtime,
	display: alicorn.Paint_Display_List_View,
	target_width, target_height: u32,
	scale_x, scale_y: f32,
	enable_issue248_gradient_shader := true,
	enable_issue248_shadow_shader := true,
) -> Solid_Result {
	if renderer == nil || rt == nil ||
	   renderer.device == nil || renderer.queue == nil || renderer.pipeline == nil ||
	   renderer.bind_group == nil || renderer.vertex_buffer == nil ||
	   target_width == 0 || target_height == 0 ||
	   u64(target_width) > u64(math_bits.INT_MAX) || u64(target_height) > u64(math_bits.INT_MAX) ||
	   !alicorn.number_is_finite(scale_x) || !alicorn.number_is_finite(scale_y) || scale_x <= 0 || scale_y <= 0 {
		return .Invalid_Input
	}
	commands := display.commands

	for command in commands {
		if !alicorn.paint_command_is_surface(command) && !alicorn.paint_command_is_geometry(command) && !alicorn.paint_command_is_text(command) &&
		   !alicorn.paint_command_is_icon(command) && !alicorn.paint_command_is_image(command) &&
		   !alicorn.paint_command_is_backdrop_effect(command) {
			return .Unsupported_Command
		}
	}

	fingerprint := cpu_renderer.Solid_Surface_Mesh_Fingerprint(
		rt, commands, scale_x, scale_y, int(target_width), int(target_height),
		shader_shadow_enabled=enable_issue248_shadow_shader,
	)
	mesh_changed := !renderer.mesh_cache_valid || renderer.mesh_runtime != rt ||
		renderer.mesh_fingerprint != fingerprint || renderer.mesh_scale_x != scale_x || renderer.mesh_scale_y != scale_y ||
		renderer.mesh_gradient_shader_enabled != enable_issue248_gradient_shader ||
		renderer.mesh_shadow_shader_enabled != enable_issue248_shadow_shader
	if !solid_shadow_state_refresh(renderer, rt, commands, scale_x, scale_y, enable_issue248_shadow_shader) {
		return .Resource_Failure
	}
	if mesh_changed {
		renderer.mesh_cache_valid = false
		clear(&renderer.vertices)
		clear(&renderer.draws)
		clear(&renderer.gradient_records)
		if renderer.gradient_keys != nil { clear(&renderer.gradient_keys) }
		required_vertices := 0
		for command, command_index in commands {
			if !alicorn.paint_command_is_surface(command) { continue }
			mesh_command := command
			mesh_command.translation = {}
			gradient_index := u32(0)
			shadow_index := u32(0)
			if command_index < len(renderer.shadow_indices) {
				shadow_index = renderer.shadow_indices[command_index]
			}
			if enable_issue248_gradient_shader && mesh_command.semantic_surface_gradient {
				multi_gradient, declared, enabled := alicorn.issue248_surface_gradient_resolve(rt, mesh_command.owner)
				material, surface, shape, _, material_valid := cpu_renderer.Solid_Material_For_Command(rt, mesh_command)
				shader_supported := material_valid &&
					(material.kind != .Analytic_Relief || surface.physical_height == 0) &&
					(shape.kind == .Rectangle || cpu_renderer.Shape_Is_Rounded(shape))
				if declared && enabled && shader_supported && solid_gradient_pipeline_ensure(renderer) {
					gradient_index = solid_gradient_index(renderer, multi_gradient)
				}
			}
			count, visible := cpu_renderer.Solid_Surface_Vertex_Count(
				rt, mesh_command, scale_x, scale_y, int(target_width), int(target_height), unbounded=true,
				shader_gradient_index=gradient_index, shader_shadow_index=shadow_index,
			)
			if visible {
				if count < 0 || required_vertices > math_bits.INT_MAX-count { return .Resource_Failure }
				required_vertices += count
			}
		}
		if required_vertices > 0 {
			if !solid_vertex_buffer_ensure(renderer, required_vertices) { return .Resource_Failure }
			reserve(&renderer.vertices, required_vertices)
		}
		for command, command_index in commands {
			if !alicorn.paint_command_is_surface(command) { continue }
			mesh_command := command
			mesh_command.translation = {}
			gradient_index := u32(0)
			if enable_issue248_gradient_shader && mesh_command.semantic_surface_gradient {
				multi_gradient, declared, enabled := alicorn.issue248_surface_gradient_resolve(rt, mesh_command.owner)
				material, surface, shape, _, material_valid := cpu_renderer.Solid_Material_For_Command(rt, mesh_command)
				shader_supported := material_valid &&
					(material.kind != .Analytic_Relief || surface.physical_height == 0) &&
					(shape.kind == .Rectangle || cpu_renderer.Shape_Is_Rounded(shape))
				if declared && enabled && shader_supported && solid_gradient_pipeline_ensure(renderer) {
					gradient_index = solid_gradient_index(renderer, multi_gradient)
				}
			}
			shadow_index := u32(0)
			if command_index < len(renderer.shadow_indices) {
				shadow_index = renderer.shadow_indices[command_index]
			}
			mesh := cpu_renderer.Append_Surface_Mesh(
				&renderer.vertices, rt, mesh_command, scale_x, scale_y,
				int(target_width), int(target_height), unbounded=true,
				shader_gradient_index=gradient_index, shader_shadow_index=shadow_index,
			)
			if mesh.vertex_count <= 0 { continue }
			if mesh.first_vertex < 0 || mesh.vertex_count > math_bits.INT_MAX-mesh.first_vertex ||
				u64(mesh.first_vertex+mesh.vertex_count) > 0xFFFFFFFF {
				return .Resource_Failure
			}
			if u64(len(renderer.draws)) >= 0xFFFFFFFF { return .Resource_Failure }
			append(&renderer.draws, Solid_Draw{
				first_vertex=u32(mesh.first_vertex),
				vertex_count=u32(mesh.vertex_count),
				command_index=command_index,
				translation_index=u32(len(renderer.draws)),
				gradient_index=gradient_index,
				shadow_index=shadow_index,
			})
		}
		if len(renderer.vertices) != required_vertices {
			// The shared CPU count is an allocation preflight, not an exact
			// geometry contract. A connected top-edge gap can split one optical
			// edge into two quads or omit a zero-width side, so the emitter may
			// produce fewer vertices than the reservation. Only growth beyond the
			// reservation needs a new GPU buffer; a smaller result is safe.
			if len(renderer.vertices) > required_vertices &&
			   !solid_vertex_buffer_ensure(renderer, len(renderer.vertices)) {
				return .Resource_Failure
			}
		}
		if len(renderer.vertices) > 0 {
			upload_bytes := len(renderer.vertices)*size_of(cpu_renderer.Vertex)
			wgpu.QueueWriteBuffer(renderer.queue, renderer.vertex_buffer, 0, raw_data(renderer.vertices[:]), uint(upload_bytes))
			renderer.vertex_upload_count += 1
			renderer.vertex_upload_bytes += u64(upload_bytes)
		}
		if !solid_gradient_table_sync(renderer) { return .Resource_Failure }
		renderer.mesh_runtime = rt
		renderer.mesh_fingerprint = fingerprint
		renderer.mesh_gradient_shader_enabled = enable_issue248_gradient_shader
		renderer.mesh_shadow_shader_enabled = enable_issue248_shadow_shader
		renderer.mesh_scale_x, renderer.mesh_scale_y = scale_x, scale_y
		renderer.mesh_cache_valid = true
		renderer.mesh_rebuild_count += 1
	}
	solid_shadow_draw_parameters_refresh(renderer, commands)
	if !solid_shadow_table_sync(renderer) { return .Resource_Failure }
	renderer.mesh_width, renderer.mesh_height = target_width, target_height
	if !solid_translation_sync(renderer, commands, scale_x, scale_y) {
		return .Resource_Failure
	}
	if !renderer.viewport_uniform_valid || renderer.viewport_width != target_width || renderer.viewport_height != target_height {
		if !webgpu_view_uniform_write(renderer.queue, renderer.uniform_buffer, target_width, target_height) {
			return .Resource_Failure
		}
		renderer.viewport_uniform_valid = true
		renderer.viewport_width, renderer.viewport_height = target_width, target_height
		renderer.viewport_upload_count += 1
	}
	return .Ok
}

@(private)
solid_translation_sync :: proc(
	renderer: ^Solid_Renderer,
	commands: []alicorn.Paint_Command,
	scale_x, scale_y: f32,
) -> bool {
	if len(renderer.draws) > 0 && !solid_translation_buffer_ensure(renderer, len(renderer.draws)) {
		return false
	}
	clear(&renderer.translations)
	translation_hash := u64(1469598103934665603)
	translation_hash = alicorn.hash_mix(translation_hash, u64(len(renderer.draws)))
	for &draw in renderer.draws {
		if draw.command_index < 0 || draw.command_index >= len(commands) { return false }
		command := commands[draw.command_index]
		translation := [2]f32{command.translation[0]*scale_x, command.translation[1]*scale_y}
		append(&renderer.translations, translation)
		translation_hash = alicorn.hash_mix(translation_hash, u64(draw.command_index))
		translation_hash = alicorn.hash_mix(translation_hash, u64(transmute(u32)translation[0]))
		translation_hash = alicorn.hash_mix(translation_hash, u64(transmute(u32)translation[1]))
	}
	if !renderer.translation_cache_valid || renderer.translation_fingerprint != translation_hash ||
	   renderer.translation_buffer_dirty {
		if len(renderer.translations) > 0 {
			upload_bytes := len(renderer.translations)*size_of([2]f32)
			wgpu.QueueWriteBuffer(renderer.queue, renderer.translation_buffer, 0,
				raw_data(renderer.translations[:]), uint(upload_bytes))
			renderer.translation_upload_count += 1
			renderer.translation_upload_bytes += u64(upload_bytes)
		}
		renderer.translation_fingerprint = translation_hash
		renderer.translation_cache_valid = true
		renderer.translation_buffer_dirty = false
	}
	return true
}

// Solid_Draw_Command draws the prepared solid geometry associated with one
// command. It is intentionally render-pass agnostic so a shared compositor
// can preserve paint order with text and later renderer families.
Solid_Draw_Command :: proc(
	renderer: ^Solid_Renderer,
	pass: wgpu.RenderPassEncoder,
	command_index: int,
	command: alicorn.Paint_Command,
	target_width, target_height: u32,
	scale_x, scale_y: f32,
	view_slot: u32 = 0,
	capture_origin_px: [2]int = {},
	prepared_width: u32 = 0,
	prepared_height: u32 = 0,
) -> Solid_Result {
	if renderer == nil || pass == nil || renderer.pipeline == nil || renderer.vertex_buffer == nil ||
	   renderer.bind_group == nil || command_index < 0 || target_width == 0 || target_height == 0 ||
	   u64(target_width) > u64(math_bits.INT_MAX) || u64(target_height) > u64(math_bits.INT_MAX) ||
	   !alicorn.number_is_finite(scale_x) || !alicorn.number_is_finite(scale_y) || scale_x <= 0 || scale_y <= 0 {
		return .Invalid_Input
	}
	if !alicorn.paint_command_is_surface(command) { return .Ok }
	mesh_width, mesh_height := prepared_width, prepared_height
	if mesh_width == 0 { mesh_width = target_width }
	if mesh_height == 0 { mesh_height = target_height }
	if !renderer.mesh_cache_valid || renderer.mesh_width != mesh_width || renderer.mesh_height != mesh_height ||
	   renderer.mesh_scale_x != scale_x || renderer.mesh_scale_y != scale_y {
		return .Invalid_Input
	}
	if len(renderer.vertices) == 0 { return .Ok }
	if len(renderer.draws) > 0 && (renderer.translation_buffer == nil ||
	   len(renderer.translations) != len(renderer.draws)) {
		return .Invalid_Input
	}
	if !webgpu_view_bind_group_set(pass, 0, renderer.bind_group, view_slot) { return .Invalid_Input }
	wgpu.RenderPassEncoderSetVertexBuffer(pass, 0, renderer.vertex_buffer, 0,
		u64(len(renderer.vertices)*size_of(cpu_renderer.Vertex)))
	if len(renderer.translations) > 0 {
		wgpu.RenderPassEncoderSetVertexBuffer(pass, 1, renderer.translation_buffer, 0,
			u64(len(renderer.translations)*size_of([2]f32)))
	}
	for draw in renderer.draws {
		if draw.command_index != command_index { continue }
		if draw.translation_index >= u32(len(renderer.translations)) { return .Invalid_Input }
		if draw.shadow_index > 0 {
			if renderer.shadow_pipeline == nil || renderer.shadow_bind_group == nil {
				return .Invalid_Input
			}
			wgpu.RenderPassEncoderSetPipeline(pass, renderer.shadow_pipeline)
			wgpu.RenderPassEncoderSetBindGroup(pass, 1, renderer.shadow_bind_group)
		} else if draw.gradient_index > 0 {
			if renderer.gradient_pipeline == nil || renderer.gradient_bind_group == nil {
				return .Invalid_Input
			}
			wgpu.RenderPassEncoderSetPipeline(pass, renderer.gradient_pipeline)
			wgpu.RenderPassEncoderSetBindGroup(pass, 1, renderer.gradient_bind_group)
		} else {
			wgpu.RenderPassEncoderSetPipeline(pass, renderer.pipeline)
		}
		scissor_width, scissor_height := int(target_width), int(target_height)
		if view_slot != 0 {
			scissor_width, scissor_height = int(mesh_width), int(mesh_height)
		}
		scissor := cpu_renderer.Solid_Pixel_Scissor(command, scale_x, scale_y, scissor_width, scissor_height)
		if view_slot != 0 {
			scissor = cpu_renderer.Pixel_Rect_Translate_Clip(
				scissor, capture_origin_px[0], capture_origin_px[1], int(target_width), int(target_height),
			)
		}
		if scissor.w <= 0 || scissor.h <= 0 { continue }
		wgpu.RenderPassEncoderSetScissorRect(pass, u32(scissor.x), u32(scissor.y), u32(scissor.w), u32(scissor.h))
		wgpu.RenderPassEncoderDraw(pass, draw.vertex_count, 1, draw.first_vertex, draw.translation_index)
	}
	return .Ok
}

// Solid_Encode is a surface-only convenience path retained for early
// feasibility probes. Production composition should use Solid_Prepare and
// Solid_Draw_Command from the shared WebGPU compositor.
Solid_Encode :: proc(
	renderer: ^Solid_Renderer,
	rt: ^alicorn.Runtime,
	display: alicorn.Paint_Display_List_View,
	target: wgpu.TextureView,
	target_width, target_height: u32,
	scale_x, scale_y: f32,
	encoder: wgpu.CommandEncoder,
	clear_target: bool,
	clear_color: wgpu.Color,
) -> Solid_Result {
	if target == nil || encoder == nil { return .Invalid_Input }
	for command in display.commands {
		if !alicorn.paint_command_is_surface(command) { return .Unsupported_Command }
	}
	if result := Solid_Prepare(renderer, rt, display, target_width, target_height, scale_x, scale_y); result != .Ok {
		return result
	}
	attachment := wgpu.RenderPassColorAttachment{
		view=target,
		depthSlice=wgpu.DEPTH_SLICE_UNDEFINED,
		loadOp=.Load,
		storeOp=.Store,
	}
	if clear_target {
		attachment.loadOp = .Clear
		attachment.clearValue = clear_color
	}
	pass := wgpu.CommandEncoderBeginRenderPass(encoder, &wgpu.RenderPassDescriptor{
		colorAttachmentCount=1,
		colorAttachments=&attachment,
	})
	if pass == nil { return .Resource_Failure }
	defer {
		wgpu.RenderPassEncoderEnd(pass)
		wgpu.RenderPassEncoderRelease(pass)
	}
	for command, command_index in display.commands {
		if result := Solid_Draw_Command(renderer, pass, command_index, command,
			target_width, target_height, scale_x, scale_y); result != .Ok {
			return result
		}
	}
	return .Ok
}

// The host must ensure the renderer is no longer used before destroying it.
// Replacing a grown buffer only releases this renderer's reference; it does
// not explicitly destroy a buffer that an earlier queue submission may use.
Solid_Destroy :: proc(renderer: ^Solid_Renderer) {
	solid_destroy(renderer, true)
}

@(private)
Solid_Abandon_After_Device_Loss :: proc(renderer: ^Solid_Renderer) {
	solid_destroy(renderer, false)
}

@(private)
solid_destroy :: proc(renderer: ^Solid_Renderer, release_gpu: bool) {
	if renderer == nil { return }
	if release_gpu {
		if renderer.vertex_buffer != nil { wgpu.BufferRelease(renderer.vertex_buffer) }
		if renderer.translation_buffer != nil { wgpu.BufferRelease(renderer.translation_buffer) }
		if renderer.shadow_bind_group != nil { wgpu.BindGroupRelease(renderer.shadow_bind_group) }
		if renderer.shadow_buffer != nil { wgpu.BufferRelease(renderer.shadow_buffer) }
		if renderer.shadow_pipeline != nil { wgpu.RenderPipelineRelease(renderer.shadow_pipeline) }
		if renderer.shadow_shader != nil { wgpu.ShaderModuleRelease(renderer.shadow_shader) }
		if renderer.shadow_pipeline_layout != nil { wgpu.PipelineLayoutRelease(renderer.shadow_pipeline_layout) }
		if renderer.shadow_bind_group_layout != nil { wgpu.BindGroupLayoutRelease(renderer.shadow_bind_group_layout) }
		if renderer.gradient_bind_group != nil { wgpu.BindGroupRelease(renderer.gradient_bind_group) }
		if renderer.gradient_buffer != nil { wgpu.BufferRelease(renderer.gradient_buffer) }
		if renderer.gradient_pipeline != nil { wgpu.RenderPipelineRelease(renderer.gradient_pipeline) }
		if renderer.gradient_shader != nil { wgpu.ShaderModuleRelease(renderer.gradient_shader) }
		if renderer.gradient_pipeline_layout != nil { wgpu.PipelineLayoutRelease(renderer.gradient_pipeline_layout) }
		if renderer.gradient_bind_group_layout != nil { wgpu.BindGroupLayoutRelease(renderer.gradient_bind_group_layout) }
		if renderer.bind_group != nil { wgpu.BindGroupRelease(renderer.bind_group) }
		if renderer.pipeline != nil { wgpu.RenderPipelineRelease(renderer.pipeline) }
		if renderer.shader != nil { wgpu.ShaderModuleRelease(renderer.shader) }
		if renderer.pipeline_layout != nil { wgpu.PipelineLayoutRelease(renderer.pipeline_layout) }
		if renderer.bind_group_layout != nil { wgpu.BindGroupLayoutRelease(renderer.bind_group_layout) }
		if renderer.uniform_buffer != nil { wgpu.BufferRelease(renderer.uniform_buffer) }
	}
	delete(renderer.vertices)
	delete(renderer.translations)
	delete(renderer.draws)
	delete(renderer.gradient_records)
	delete(renderer.shadow_records)
	delete(renderer.shadow_indices)
	if renderer.gradient_keys != nil { delete(renderer.gradient_keys) }
	renderer^ = {}
}

solid_vertex_buffer_ensure :: proc(renderer: ^Solid_Renderer, required_vertices: int) -> bool {
	if required_vertices <= renderer.vertex_capacity && renderer.vertex_buffer != nil { return true }
	if required_vertices < 0 || required_vertices > math_bits.INT_MAX/size_of(cpu_renderer.Vertex) { return false }
	new_capacity := max(renderer.vertex_capacity, SOLID_INITIAL_VERTEX_CAPACITY)
	for new_capacity < required_vertices {
		if new_capacity > math_bits.INT_MAX/2 { new_capacity = required_vertices; break }
		new_capacity *= 2
	}
	buffer := wgpu.DeviceCreateBuffer(renderer.device, &wgpu.BufferDescriptor{
		label="Alicorn WebGPU solid vertices",
		usage={.Vertex, .CopyDst},
		size=u64(new_capacity*size_of(cpu_renderer.Vertex)),
	})
	if buffer == nil { return false }
	if renderer.vertex_buffer != nil { wgpu.BufferRelease(renderer.vertex_buffer) }
	renderer.vertex_buffer = buffer
	renderer.vertex_capacity = new_capacity
	return true
}

solid_translation_buffer_ensure :: proc(renderer: ^Solid_Renderer, required_translations: int) -> bool {
	if required_translations <= renderer.translation_capacity && renderer.translation_buffer != nil { return true }
	if required_translations <= 0 || required_translations > math_bits.INT_MAX/size_of([2]f32) { return false }
	new_capacity := max(renderer.translation_capacity, 64)
	for new_capacity < required_translations {
		if new_capacity > math_bits.INT_MAX/2 { new_capacity = required_translations; break }
		new_capacity *= 2
	}
	buffer := wgpu.DeviceCreateBuffer(renderer.device, &wgpu.BufferDescriptor{
		label="Alicorn WebGPU solid per-draw transforms",
		usage={.Vertex, .CopyDst},
		size=u64(new_capacity*size_of([2]f32)),
	})
	if buffer == nil { return false }
	if renderer.translation_buffer != nil { wgpu.BufferRelease(renderer.translation_buffer) }
	renderer.translation_buffer = buffer
	renderer.translation_capacity = new_capacity
	renderer.translation_buffer_dirty = true
	return true
}
