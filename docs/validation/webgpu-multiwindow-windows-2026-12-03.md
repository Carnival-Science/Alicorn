# Native WebGPU multiwindow validation — Windows, 2026-12-03

## Environment

- Alicorn branch: `codex/webgpu-migration-continue`.
- Code-bearing renderer/host merge: `1c957e6`; the checked-out `85e4274` is a
  documentation-only descendant.
- Windows x64, NVIDIA GeForce RTX 2080 SUPER; D3D12 and Vulkan both selected
  the discrete NVIDIA adapter. Vulkan reported driver `595.97`.
- Odin at `C:\odin\odin.exe`: `dev-2026-11-nightly:08539cd`, older than the
  repository's pinned `dev-2026-12-nightly:709b1cf`.

## Commands and result

Ran the production SDL3/WebGPU host around the retained two-window workload on
both adapters:

```powershell
.\tools\validate_webgpu_multiwindow.ps1 -Odin C:\odin\odin.exe -Backend d3d12
.\tools\validate_webgpu_multiwindow.ps1 -Odin C:\odin\odin.exe -Backend vulkan
```

Both commands passed. The fixture selected the requested adapter, observed one
description from each primary and auxiliary `Hosted_Runtime`, observed the
scheduled primary wake, and required at least two presented frames. Each run
reported 37 presentation samples from the primary host. Both runs used the same
retained scene and reported one solid/text/icon mesh build; the remaining
frames reused retained geometry. The auxiliary runtime reported one planned
frame and no wake delivery, as expected for this close-wake scenario.

The raw application output is preserved at:

- [`raw/webgpu-multiwindow-d3d12-windows-2026-12-03.txt`](raw/webgpu-multiwindow-d3d12-windows-2026-12-03.txt)
- [`raw/webgpu-multiwindow-vulkan-windows-2026-12-03.txt`](raw/webgpu-multiwindow-vulkan-windows-2026-12-03.txt)

## Sampled CPU stage timings

The runner collected 37 CPU wall-clock samples per backend. Values are
milliseconds and are not GPU execution, compositor, or scanout latency.

| Stage | D3D12 p50 / p95 / p99 | Vulkan p50 / p95 / p99 |
| --- | ---: | ---: |
| Runtime step | 0.0113 / 0.0191 / 0.0211 | 0.0075 / 0.0148 / 0.0168 |
| Surface acquire | 0.0098 / 0.0179 / 0.0188 | 0.0179 / 0.0374 / 0.0404 |
| Renderer encode | 0.1327 / 0.1969 / 0.2009 | 0.0557 / 0.1313 / 0.1498 |
| Queue submit call | 0.0690 / 0.1124 / 0.3983 | 0.0414 / 0.0755 / 0.0913 |
| Surface present call | 0.1117 / 0.2563 / 0.2611 | 0.0210 / 0.0315 / 0.0348 |
| Step through present call | 0.3597 / 0.5855 / 0.9782 | 0.1589 / 0.2723 / 0.2776 |

These are short smoke samples, not a controlled cross-backend benchmark. The
fixture records no input-to-submit samples. It did not exercise live resize;
the resize counters are zero and must not be interpreted as resize evidence.
The run's roughly 1.2-second idle interval is a bounded fixture shutdown check,
not a sustained application-idle measurement.

## Separate live-resize fixture attempt

Rebuilt Example 16 from this checkout and invoked
`tools/validate_native_webgpu_resize.ps1 -Executable out\examples\16_native_webgpu_ui.exe -Backend d3d12`.
The harness created the application window but Windows denied foreground
ownership to the runner. It therefore skipped both move and resize gestures,
reported them as `UNTESTED`, and exited nonzero because no product gesture
checks ran. This is an automation/session limitation, not a product failure and
not resize evidence. The exact harness output is preserved in
[`raw/webgpu-resize-runner-focus-block-windows-2026-12-03.txt`](raw/webgpu-resize-runner-focus-block-windows-2026-12-03.txt).

## Acceptance impact

This adds local Windows discrete-GPU evidence that primary and auxiliary
WebGPU windows can initialize, independently describe retained content, and
present through both D3D12 and Vulkan. It does not replace production-app
multiwindow workflows, physical mixed-DPI movement, clean-machine packaging,
physical macOS/Linux validation, or OS/driver-initiated device-loss testing.
