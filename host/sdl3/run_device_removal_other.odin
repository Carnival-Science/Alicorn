#+build !windows
#+build !js

package sdl3_host

import "vendor:wgpu"

when ALICORN_WEBGPU_TEST_D3D12_REMOVE_DEVICE {
	@(private)
	sdl3_webgpu_run_remove_adapter_d3d12_device :: proc(_: wgpu.Adapter) -> bool { return false }

	@(private)
	sdl3_webgpu_run_test_private_bytes :: proc() -> u64 { return 0 }
}
