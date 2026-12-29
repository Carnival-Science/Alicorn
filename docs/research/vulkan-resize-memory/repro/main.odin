package surface_resize_memory

// A window that clears and presents, and reconfigures its surface every
// --every frames. It uses no Alicorn code. The same loop runs through
// wgpu-native or through plain Vulkan, making the calls wgpu-hal 29 makes, so
// memory that grows in both belongs to the driver.
//
//   --api=wgpu|vulkan       --backend=vulkan|d3d12 (wgpu only)
//   --gpu=high|low          --present=fifo|mailbox|immediate
//   --size=random|alternate|same|none   none never reconfigures
//   --configures=1000 --every=3 --idle=10
//   --replace=handoff|destroy|surface
//       handoff: the old swapchain is passed to the new one, then destroyed
//       destroy: the old swapchain is destroyed first
//       surface: the surface is created again too
//   --follow=45            draw for that many seconds and reconfigure when the
//                          window's size changes; something else resizes it
//   --late=0               with --follow, frames drawn at the old size first
//   --twice                with --follow, reconfigure twice for each new size
//   --still-window          change the surface size but not the window's

import "base:runtime"
import "core:fmt"
import "core:math/rand"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import "vendor:sdl3"
import vk "vendor:vulkan"
import "vendor:wgpu"
import "vendor:wgpu/sdl3glue"

option :: proc(name, default_value: string) -> string {
	for argument in os.args {
		if strings.has_prefix(argument, name) && strings.has_prefix(argument[len(name):], "=") {
			return argument[len(name)+1:]
		}
	}
	return default_value
}
option_int :: proc(name: string, default_value: int) -> int {
	value, ok := strconv.parse_int(option(name, ""))
	return value if ok else default_value
}
check :: proc(ok: bool, what: string, location := #caller_location) {
	if !ok { fmt.eprintln("[resize] FAILED", what, location, sdl3.GetError()); os.exit(1) }
}
vk_check :: proc(result: vk.Result, what: string, location := #caller_location) {
	if result != .SUCCESS && result != .SUBOPTIMAL_KHR { fmt.eprintln("[resize] FAILED", what, result, location); os.exit(1) }
}

window: ^sdl3.Window
present_name, replace, gpu: string

main :: proc() {
	present_name, replace, gpu = option("--present", "fifo"), option("--replace", "handoff"), option("--gpu", "high")
	api, size := option("--api", "wgpu"), option("--size", "random")
	configures, every, idle := option_int("--configures", 1000), option_int("--every", 3), option_int("--idle", 10)
	still, twice := false, false
	for argument in os.args {
		if argument == "--still-window" { still = true }
		if argument == "--twice" { twice = true }
	}

	check(sdl3.Init({.VIDEO}), "SDL_Init")
	flags := sdl3.WindowFlags{.RESIZABLE}
	if api == "vulkan" { flags += {.VULKAN} }
	window = sdl3.CreateWindow("surface resize memory", 1200, 760, flags)
	check(window != nil, "window")
	if api == "vulkan" { vulkan_start() } else { wgpu_start() }
	configure, frame, report := wgpu_configure, wgpu_frame, wgpu_report
	if api == "vulkan" { configure, frame, report = vulkan_configure, vulkan_frame, proc() {} }

	width, height := i32(1200), i32(760)
	configure(u32(width), u32(height))
	if follow := option_int("--follow", 0); follow > 0 {
		late, waiting, count := option_int("--late", 0), 0, 0
		start := time.tick_now()
		for time.duration_seconds(time.tick_since(start)) < f64(follow) {
			pump()
			new_width, new_height: i32
			sdl3.GetWindowSizeInPixels(window, &new_width, &new_height)
			if new_width != width || new_height != height {
				if waiting >= late {
					width, height, waiting = new_width, new_height, 0
					configure(u32(width), u32(height))
					count += 1
					if twice { configure(u32(width), u32(height)); count += 1 }
				} else { waiting += 1 }
			}
			frame()
		}
		report()
		fmt.println("[resize] configures=", count)
		os.exit(0)
	}
	for _ in 0..<120 { pump(); frame() }
	report()
	fmt.println("[resize] begin phase=resize")
	for index in 0..<configures {
		switch size {
		case "random": width, height = rand.int31_max(1200)+700, rand.int31_max(550)+500
		case "alternate": width, height = 1200+400*i32(index%2), 760+200*i32(index%2)
		}
		if !still && size != "same" && size != "none" { sdl3.SetWindowSize(window, width, height); sdl3.SyncWindow(window) }
		pump()
		if size != "none" { configure(u32(width), u32(height)) }
		for _ in 0..<every { frame() }
	}
	fmt.println("[resize] end phase=resize")
	report()
	fmt.println("[resize] begin phase=idle")
	for _ in 0..<idle*20 { pump(); sdl3.Delay(50) }
	fmt.println("[resize] end phase=idle")
	fmt.println("[resize] begin phase=redraw")
	for _ in 0..<300 { pump(); frame() }
	fmt.println("[resize] end phase=redraw")
	fmt.println("[resize] done")
	runtime._cleanup_runtime()
	os.exit(0)
}

pump :: proc() { event: sdl3.Event; for sdl3.PollEvent(&event) {} }

// ---- wgpu-native

instance: wgpu.Instance
surface: wgpu.Surface
adapter: wgpu.Adapter
device: wgpu.Device
queue: wgpu.Queue

wgpu_start :: proc() {
	d3d12 := option("--backend", "vulkan") == "d3d12"
	extras := wgpu.InstanceExtras{chain={sType=.InstanceExtras}, backends={.DX12} if d3d12 else {.Vulkan}}
	instance = wgpu.CreateInstance(&wgpu.InstanceDescriptor{nextInChain=&extras})
	surface = sdl3glue.GetSurface(instance, window)
	wgpu.InstanceRequestAdapter(instance, &wgpu.RequestAdapterOptions{compatibleSurface=surface,
		powerPreference=.LowPower if gpu == "low" else .HighPerformance,
	}, {mode=.AllowProcessEvents, callback=proc "c" (_: wgpu.RequestAdapterStatus, value: wgpu.Adapter, _: string, _, _: rawptr) { adapter = value }})
	for _ in 0..<100 { if adapter != nil { break }; wgpu.InstanceProcessEvents(instance); sdl3.Delay(10) }
	check(adapter != nil, "adapter")
	info, _ := wgpu.AdapterGetInfo(adapter)
	fmt.printf("[resize] adapter backend=%v device=%s %s\n", info.backendType, info.device, info.description)
	wgpu.AdapterRequestDevice(adapter, nil, {mode=.AllowProcessEvents,
		callback=proc "c" (_: wgpu.RequestDeviceStatus, value: wgpu.Device, _: string, _, _: rawptr) { device = value }})
	for _ in 0..<100 { if device != nil { break }; wgpu.InstanceProcessEvents(instance); sdl3.Delay(10) }
	check(device != nil, "device")
	queue = wgpu.DeviceGetQueue(device)
}

wgpu_configure :: proc(width, height: u32) {
	if replace != "handoff" { wgpu.SurfaceUnconfigure(surface) }
	if replace == "surface" { wgpu.SurfaceRelease(surface); surface = sdl3glue.GetSurface(instance, window) }
	wgpu.SurfaceConfigure(surface, &wgpu.SurfaceConfiguration{device=device, format=.BGRA8Unorm, usage={.RenderAttachment},
		width=width, height=height, alphaMode=.Opaque,
		presentMode=.Mailbox if present_name == "mailbox" else .Immediate if present_name == "immediate" else .Fifo})
}

wgpu_frame :: proc() {
	current := wgpu.SurfaceGetCurrentTexture(surface)
	if current.texture == nil { return }
	defer wgpu.TextureRelease(current.texture)
	if current.status != .SuccessOptimal && current.status != .SuccessSuboptimal { return }
	view := wgpu.TextureCreateView(current.texture)
	defer wgpu.TextureViewRelease(view)
	encoder := wgpu.DeviceCreateCommandEncoder(device)
	defer wgpu.CommandEncoderRelease(encoder)
	pass := wgpu.CommandEncoderBeginRenderPass(encoder, &wgpu.RenderPassDescriptor{colorAttachmentCount=1,
		colorAttachments=&wgpu.RenderPassColorAttachment{view=view, depthSlice=wgpu.DEPTH_SLICE_UNDEFINED,
			loadOp=.Clear, storeOp=.Store, clearValue={0.05, 0.1, 0.2, 1}}})
	wgpu.RenderPassEncoderEnd(pass)
	wgpu.RenderPassEncoderRelease(pass)
	command := wgpu.CommandEncoderFinish(encoder)
	defer wgpu.CommandBufferRelease(command)
	wgpu.QueueSubmit(queue, {command})
	wgpu.SurfacePresent(surface)
	wgpu.DevicePoll(device, false)
}

wgpu_report :: proc() {
	r := wgpu.GenerateReport(instance)
	count :: proc(r: wgpu.RegistryReport) -> uint { return r.numAllocated }
	fmt.printf("[resize] live surfaces=%d textures=%d views=%d command_buffers=%d buffers=%d bind_groups=%d\n",
		count(r.surfaces), count(r.hub.textures), count(r.hub.textureViews), count(r.hub.commandBuffers), count(r.hub.buffers), count(r.hub.bindGroups))
}

// ---- plain Vulkan

v: struct {
	instance: vk.Instance, physical: vk.PhysicalDevice, device: vk.Device, queue: vk.Queue,
	surface: vk.SurfaceKHR, swapchain: vk.SwapchainKHR,
	pool: vk.CommandPool, command: vk.CommandBuffer, submitted, acquired: vk.Fence,
	acquire: vk.Semaphore, images: [dynamic]vk.Image, presents: [dynamic]vk.Semaphore,
	created, destroyed: int,
}

vulkan_start :: proc() {
	vk.load_proc_addresses_global(rawptr(sdl3.Vulkan_GetVkGetInstanceProcAddr()))
	count: sdl3.Uint32
	extensions := sdl3.Vulkan_GetInstanceExtensions(&count)
	vk_check(vk.CreateInstance(&vk.InstanceCreateInfo{sType=.INSTANCE_CREATE_INFO,
		pApplicationInfo=&vk.ApplicationInfo{sType=.APPLICATION_INFO, apiVersion=vk.API_VERSION_1_3},
		enabledExtensionCount=u32(count), ppEnabledExtensionNames=extensions}, nil, &v.instance), "instance")
	vk.load_proc_addresses_instance(v.instance)
	check(sdl3.Vulkan_CreateSurface(window, v.instance, nil, &v.surface), "surface")
	devices: [8]vk.PhysicalDevice
	device_count := u32(len(devices))
	vk_check(vk.EnumeratePhysicalDevices(v.instance, &device_count, &devices[0]), "devices")
	wanted: vk.PhysicalDeviceType = .INTEGRATED_GPU if gpu == "low" else .DISCRETE_GPU
	for candidate in devices[:device_count] {
		properties: vk.PhysicalDeviceProperties
		vk.GetPhysicalDeviceProperties(candidate, &properties)
		if properties.deviceType == wanted {
			v.physical = candidate
			fmt.printf("[resize] adapter plain Vulkan device=%s\n", cstring(&properties.deviceName[0]))
		}
	}
	check(v.physical != nil, "physical device")
	supported: b32
	vk.GetPhysicalDeviceSurfaceSupportKHR(v.physical, 0, v.surface, &supported)
	check(bool(supported), "present support on queue family 0")
	priority := f32(1)
	swapchain_extension := cstring("VK_KHR_swapchain")
	vk_check(vk.CreateDevice(v.physical, &vk.DeviceCreateInfo{sType=.DEVICE_CREATE_INFO, queueCreateInfoCount=1,
		pQueueCreateInfos=&vk.DeviceQueueCreateInfo{sType=.DEVICE_QUEUE_CREATE_INFO, queueCount=1, pQueuePriorities=&priority},
		enabledExtensionCount=1, ppEnabledExtensionNames=&swapchain_extension}, nil, &v.device), "device")
	vk.load_proc_addresses_device(v.device)
	vk.GetDeviceQueue(v.device, 0, 0, &v.queue)
	vk_check(vk.CreateCommandPool(v.device, &vk.CommandPoolCreateInfo{sType=.COMMAND_POOL_CREATE_INFO, flags={.RESET_COMMAND_BUFFER}}, nil, &v.pool), "pool")
	vk_check(vk.AllocateCommandBuffers(v.device, &vk.CommandBufferAllocateInfo{sType=.COMMAND_BUFFER_ALLOCATE_INFO,
		commandPool=v.pool, level=.PRIMARY, commandBufferCount=1}, &v.command), "command buffer")
	vk_check(vk.CreateFence(v.device, &vk.FenceCreateInfo{sType=.FENCE_CREATE_INFO}, nil, &v.submitted), "fence")
}

vulkan_configure :: proc(width, height: u32) {
	if v.swapchain != 0 {
		vk_check(vk.DeviceWaitIdle(v.device), "wait idle")
		vk.DestroyFence(v.device, v.acquired, nil)
		vk.DestroySemaphore(v.device, v.acquire, nil)
		for semaphore in v.presents { vk.DestroySemaphore(v.device, semaphore, nil) }
		clear(&v.presents)
	}
	old := v.swapchain
	if replace != "handoff" && old != 0 { vk.DestroySwapchainKHR(v.device, old, nil); v.destroyed += 1; old = 0 }
	if replace == "surface" && v.created > 0 {
		vk.DestroySurfaceKHR(v.instance, v.surface, nil)
		check(sdl3.Vulkan_CreateSurface(window, v.instance, nil, &v.surface), "surface")
		supported: b32
		vk.GetPhysicalDeviceSurfaceSupportKHR(v.physical, 0, v.surface, &supported)
	}
	capabilities: vk.SurfaceCapabilitiesKHR
	vk_check(vk.GetPhysicalDeviceSurfaceCapabilitiesKHR(v.physical, v.surface, &capabilities), "capabilities")
	extent := vk.Extent2D{clamp(width, capabilities.minImageExtent.width, capabilities.maxImageExtent.width),
		clamp(height, capabilities.minImageExtent.height, capabilities.maxImageExtent.height)}
	result := vk.CreateSwapchainKHR(v.device, &vk.SwapchainCreateInfoKHR{sType=.SWAPCHAIN_CREATE_INFO_KHR, surface=v.surface,
		minImageCount=3, imageFormat=.B8G8R8A8_UNORM, imageColorSpace=.SRGB_NONLINEAR, imageExtent=extent, imageArrayLayers=1,
		imageUsage={.COLOR_ATTACHMENT, .TRANSFER_DST}, preTransform={.IDENTITY}, compositeAlpha={.OPAQUE},
		presentMode=.MAILBOX if present_name == "mailbox" else .IMMEDIATE if present_name == "immediate" else .FIFO,
		clipped=true, oldSwapchain=old}, nil, &v.swapchain)
	if old != 0 { vk.DestroySwapchainKHR(v.device, old, nil); v.destroyed += 1 }
	vk_check(result, "swapchain")
	v.created += 1
	count: u32
	vk.GetSwapchainImagesKHR(v.device, v.swapchain, &count, nil)
	resize(&v.images, int(count))
	vk.GetSwapchainImagesKHR(v.device, v.swapchain, &count, raw_data(v.images))
	vk_check(vk.CreateFence(v.device, &vk.FenceCreateInfo{sType=.FENCE_CREATE_INFO}, nil, &v.acquired), "fence")
	vk_check(vk.CreateSemaphore(v.device, &vk.SemaphoreCreateInfo{sType=.SEMAPHORE_CREATE_INFO}, nil, &v.acquire), "semaphore")
	for _ in 0..<count {
		semaphore: vk.Semaphore
		vk_check(vk.CreateSemaphore(v.device, &vk.SemaphoreCreateInfo{sType=.SEMAPHORE_CREATE_INFO}, nil, &semaphore), "semaphore")
		append(&v.presents, semaphore)
	}
}

vulkan_frame :: proc() {
	index: u32
	result := vk.AcquireNextImageKHR(v.device, v.swapchain, max(u64), v.acquire, v.acquired, &index)
	if result == .ERROR_OUT_OF_DATE_KHR { return }
	vk_check(result, "acquire")
	vk_check(vk.WaitForFences(v.device, 1, &v.acquired, true, max(u64)), "acquire fence")
	vk.ResetFences(v.device, 1, &v.acquired)
	range := vk.ImageSubresourceRange{aspectMask={.COLOR}, levelCount=1, layerCount=1}
	barrier := vk.ImageMemoryBarrier{sType=.IMAGE_MEMORY_BARRIER, dstAccessMask={.TRANSFER_WRITE}, oldLayout=.UNDEFINED,
		newLayout=.TRANSFER_DST_OPTIMAL, image=v.images[index], subresourceRange=range}
	vk.BeginCommandBuffer(v.command, &vk.CommandBufferBeginInfo{sType=.COMMAND_BUFFER_BEGIN_INFO, flags={.ONE_TIME_SUBMIT}})
	vk.CmdPipelineBarrier(v.command, {.TRANSFER}, {.TRANSFER}, {}, 0, nil, 0, nil, 1, &barrier)
	color := vk.ClearColorValue{float32={0.05, 0.1, 0.2, 1}}
	vk.CmdClearColorImage(v.command, v.images[index], .TRANSFER_DST_OPTIMAL, &color, 1, &range)
	barrier.srcAccessMask, barrier.dstAccessMask = {.TRANSFER_WRITE}, {}
	barrier.oldLayout, barrier.newLayout = .TRANSFER_DST_OPTIMAL, .PRESENT_SRC_KHR
	vk.CmdPipelineBarrier(v.command, {.TRANSFER}, {.BOTTOM_OF_PIPE}, {}, 0, nil, 0, nil, 1, &barrier)
	vk_check(vk.EndCommandBuffer(v.command), "record")
	stage := vk.PipelineStageFlags{.TRANSFER}
	vk_check(vk.QueueSubmit(v.queue, 1, &vk.SubmitInfo{sType=.SUBMIT_INFO, waitSemaphoreCount=1, pWaitSemaphores=&v.acquire,
		pWaitDstStageMask=&stage, commandBufferCount=1, pCommandBuffers=&v.command, signalSemaphoreCount=1,
		pSignalSemaphores=&v.presents[index]}, v.submitted), "submit")
	result = vk.QueuePresentKHR(v.queue, &vk.PresentInfoKHR{sType=.PRESENT_INFO_KHR, waitSemaphoreCount=1,
		pWaitSemaphores=&v.presents[index], swapchainCount=1, pSwapchains=&v.swapchain, pImageIndices=&index})
	if result != .ERROR_OUT_OF_DATE_KHR { vk_check(result, "present") }
	vk_check(vk.WaitForFences(v.device, 1, &v.submitted, true, max(u64)), "submit fence")
	vk.ResetFences(v.device, 1, &v.submitted)
}
