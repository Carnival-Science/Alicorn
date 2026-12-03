# WebGPU hosted checks — merged migration candidate, 2026-12-03

Candidate `da334ba090d8827fea08997499befde011568704` includes latest Alicorn
`master` through `8d5221d1800c44cfab9dccb7cc22b9cc7e46a168`, merged as
`a601ef4dc5a9f216b0d21dcde93954dec6ebbe4c`. All five hosted workflows for the
candidate completed successfully:

| Workflow | Result | Run |
| --- | --- | --- |
| Alicorn foundation (Windows) | Passed; D3D12 readback, native/browser fixture, multi-window runtime clocks, examples, and retained-work checks | [47122401980](https://github.com/Carnival-Science/Alicorn/actions/runs/47122401980) |
| Alicorn foundation (macOS) | Passed; Metal readback and callback checks, native text input, examples, and retained-work checks | [47122401999](https://github.com/Carnival-Science/Alicorn/actions/runs/47122401999) |
| Native packaging | Passed on Windows and macOS, including static wgpu-native package audits | [47122402087](https://github.com/Carnival-Science/Alicorn/actions/runs/47122402087) |
| WebGPU feasibility (browser) | Passed; Chromium headless browser readback and shared-renderer showcase | [47122402154](https://github.com/Carnival-Science/Alicorn/actions/runs/47122402154) |
| Icon asset reproducibility | Passed | [47122402050](https://github.com/Carnival-Science/Alicorn/actions/runs/47122402050) |

The pinned Windows Punks consumer was also reviewed live on Vulkan: its
waveform rendered, seek moved the playhead, and play/pause responded. The review
did not confirm audible output. Hosted workflow results and this single
consumer session do not replace physical-device validation on every supported
platform, assistive-technology and browser IME checks, device-loss recovery,
or clean-machine packaging acceptance.

## Migration gate

Phase 4 remains in progress. The pinned Odin Windows Punks build, Vulkan
directory-listing smoke, and visible waveform/transport review pass; audible
output and the remaining platform/packaging gates are open. Phase 5 (removing
SDL_GPU as the supported renderer) has not started; SDL_GPU remains the
production reference/default.
