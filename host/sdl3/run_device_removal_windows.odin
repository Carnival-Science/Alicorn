#+build windows

package sdl3_host

import "core:dynlib"
import win "core:sys/windows"
import "vendor:directx/d3d12"
import "vendor:directx/dxgi"
import "vendor:wgpu"

// Windows half of run_device_removal_test.odin. Both libraries are resolved at
// run time, so an ordinary build gains no import from this file.
when ALICORN_WEBGPU_TEST_D3D12_REMOVE_DEVICE {
	// sdl3_webgpu_run_remove_adapter_d3d12_device removes the D3D12 device that
	// wgpu made on this adapter. D3D12CreateDevice returns the process's existing
	// device for an adapter instead of a second one, so no wgpu-native export is
	// needed.
	@(private)
	sdl3_webgpu_run_remove_adapter_d3d12_device :: proc(adapter: wgpu.Adapter) -> bool {
		if adapter == nil { return false }
		info, info_status := wgpu.AdapterGetInfo(adapter)
		if info_status != .Success { return false }
		defer wgpu.AdapterInfoFreeMembers(info)
		if info.backendType != .D3D12 { return false }

		dxgi_library, dxgi_loaded := dynlib.load_library("dxgi.dll")
		d3d12_library, d3d12_loaded := dynlib.load_library("d3d12.dll")
		if !dxgi_loaded || !d3d12_loaded { return false }
		factory_symbol, factory_found := dynlib.symbol_address(dxgi_library, "CreateDXGIFactory1")
		device_symbol, device_found := dynlib.symbol_address(d3d12_library, "D3D12CreateDevice")
		if !factory_found || !device_found { return false }
		create_factory := cast(proc "system" (riid: ^dxgi.IID, factory: ^rawptr) -> dxgi.HRESULT)factory_symbol
		create_device := cast(proc "system" (
			adapter: ^dxgi.IUnknown, level: d3d12.FEATURE_LEVEL, riid: ^dxgi.IID, device: ^rawptr,
		) -> dxgi.HRESULT)device_symbol

		factory: ^dxgi.IFactory1
		if win.FAILED(create_factory(dxgi.IFactory1_UUID, cast(^rawptr)&factory)) { return false }
		defer factory->Release()
		for index := u32(0); ; index += 1 {
			candidate: ^dxgi.IAdapter1
			if win.FAILED(factory->EnumAdapters1(index, &candidate)) { return false }
			defer candidate->Release()
			description: dxgi.ADAPTER_DESC1
			if win.FAILED(candidate->GetDesc1(&description)) || description.VendorId != info.vendorID ||
			   description.DeviceId != info.deviceID { continue }
			device: ^d3d12.IDevice5
			if win.FAILED(create_device(candidate, ._11_0, d3d12.IDevice5_UUID, cast(^rawptr)&device)) { return false }
			device->RemoveDevice()
			device->Release()
			return true
		}
	}

	@(private)
	sdl3_webgpu_run_test_private_bytes :: proc() -> u64 {
		counters: win.PROCESS_MEMORY_COUNTERS_EX
		counters.cb = size_of(counters)
		if !win.GetProcessMemoryInfo(win.GetCurrentProcess(), cast(^win.PROCESS_MEMORY_COUNTERS)&counters, size_of(counters)) { return 0 }
		return u64(counters.PrivateUsage)
	}
}
