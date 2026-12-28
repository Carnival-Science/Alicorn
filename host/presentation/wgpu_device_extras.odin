#+build !js

package presentation_host

import "vendor:wgpu"

// WGPUDeviceExtras and WGPUMemoryHints as wgpu-native#619 extends them. Odin's
// vendor:wgpu still ends the struct at tracePath; chaining that shorter one to a
// library with #619 would make it read past the end. An older library reads
// only the fields it knows, so this layout is safe with both.
//
// Delete this file when vendor:wgpu has the fields.
// tools/check_wgpu_device_extras.ps1 compares it with a wgpu.h.
WGPU_Memory_Hints :: enum i32 {
	Undefined    = 0,
	Performance  = 1,
	Memory_Usage = 2,
	Manual       = 3,
}

WGPU_Device_Extras :: struct {
	using chain: wgpu.ChainedStruct,
	tracePath: wgpu.StringView,
	memoryHints: WGPU_Memory_Hints,
	suballocatedDeviceMemoryBlockSizeStart: u64,
	suballocatedDeviceMemoryBlockSizeEnd: u64,
}

when size_of(rawptr) == 8 {
	#assert(size_of(WGPU_Device_Extras) == 56)
	#assert(offset_of(WGPU_Device_Extras, tracePath) == 16)
	#assert(offset_of(WGPU_Device_Extras, memoryHints) == 32)
	#assert(offset_of(WGPU_Device_Extras, suballocatedDeviceMemoryBlockSizeStart) == 40)
	#assert(offset_of(WGPU_Device_Extras, suballocatedDeviceMemoryBlockSizeEnd) == 48)
}
// The new fields only append to what vendor:wgpu declares.
#assert(size_of(wgpu.DeviceExtras) == offset_of(WGPU_Device_Extras, memoryHints))
#assert(offset_of(wgpu.DeviceExtras, tracePath) == offset_of(WGPU_Device_Extras, tracePath))
