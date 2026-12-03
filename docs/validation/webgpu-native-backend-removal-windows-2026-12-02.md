# Controlled D3D12 backend removal and recovery (Windows, 2026-12-02)

## Result

The current migration candidate passed all eight cases in
`tools/validate_wgpu_native_backend_removal.ps1`:

| Case | Result |
|---|---|
| Ordinary WebGPU smoke, no loss | PASS |
| Synthetic Alicorn loss callback | PASS; retained application state recovered |
| Primary D3D12 device removal | PASS; callback, host recovery, and a later present |
| Primary device removal, repeat 1 | PASS |
| Primary device removal, repeat 2 | PASS |
| Primary device removal, repeat 3 | PASS |
| Device removal during active retained motion | PASS; active motion owner survived reattachment and settled after recovery |
| Primary device removal with a secondary window | PASS |

The primary-removal cases observed the WGPU `DeviceLost` callback with reason
`Unknown`, then recreated the adapter/device and presenters and presented a new
frame. In the motion case, one active motion owner/property was present both
before removal and after reattachment. That case presented its first post-loss
frame about 157 ms after the removal request; this is one recovery sample, not a
latency distribution.

## Reproduction

```powershell
.\tools\validate_wgpu_native_backend_removal.ps1 `
  -Odin C:\odin\odin.exe `
  -RemovalRepetitions 3 `
  -OutputDir out\webgpu-phase0\backend-removal-2026-12-02
```

The runner built Example 16 with
`ALICORN_WEBGPU_TEST_D3D12_REMOVE_DEVICE=true` and used the pinned
wgpu-native v29.0.1.1 test library carrying
`dependencies/patches/wgpu-native-v29.0.1.1-test-remove-d3d12-device.patch`.
That test-only export invokes
`ID3D12Device5::RemoveDevice()` on the application's D3D12 device. The resulting
device loss is observed through the normal WGPU callback and host recovery path.

## Scope and limits

- Candidate: `f925647bcfa38fe4920988cfe19f7b060523ca0b`.
- Windows 10 22H2 x64, NVIDIA GeForce RTX 2080 SUPER, D3D12, Odin
  `dev-2026-11-nightly:08539cd`.
- This proves recovery from a controlled native backend removal. It does not
  prove Windows TDR, spontaneous OS/driver-initiated device loss, or physical
  hardware-failure recovery. Those remain outstanding.
- The synthetic callback case remains separately labeled from the backend
  removal cases; ordinary smoke verifies startup without loss.

The eight case logs are archived under
[`raw/webgpu-backend-removal-windows-2026-12-02`](raw/webgpu-backend-removal-windows-2026-12-02/).
