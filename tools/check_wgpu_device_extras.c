// Compiled by check_wgpu_device_extras.ps1 against wgpu-native's own wgpu.h.
// The numbers are the ones host/presentation/wgpu_device_extras.odin asserts.
#include <assert.h>
#include <stddef.h>
#include "wgpu.h"

static_assert(sizeof(WGPUDeviceExtras) == 56, "size");
static_assert(offsetof(WGPUDeviceExtras, chain) == 0, "chain");
static_assert(offsetof(WGPUDeviceExtras, tracePath) == 16, "tracePath");
static_assert(offsetof(WGPUDeviceExtras, memoryHints) == 32, "memoryHints");
static_assert(offsetof(WGPUDeviceExtras, suballocatedDeviceMemoryBlockSizeStart) == 40, "block size start");
static_assert(offsetof(WGPUDeviceExtras, suballocatedDeviceMemoryBlockSizeEnd) == 48, "block size end");
static_assert(sizeof(WGPUMemoryHints) == 4, "enum size");
static_assert(WGPUMemoryHints_Undefined == 0 && WGPUMemoryHints_Performance == 1 &&
	WGPUMemoryHints_MemoryUsage == 2 && WGPUMemoryHints_Manual == 3, "enum values");
static_assert(WGPUSType_DeviceExtras == 0x00030001, "sType");
