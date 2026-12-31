# #337: surviving repeated WebGPU device losses

Dated 2026-12-29. Windows 10 19045, RTX 2080 SUPER, driver 32.0.15.9597.

## Questions

1. Why does a second D3D12 device loss in one process abort, and does any
   available wgpu-native avoid it?
2. Why does memory stay after a simulated loss, and does a real one do the same?

## Decision

**GO for the host change. Hold #337 for a wgpu-native release with
[#650](https://github.com/gfx-rs/wgpu-native/pull/650).** Both are needed:

- With #650 and the host change, ten real D3D12 removals in one process recover
  in every run, with one window and with two, and memory does not grow.
- The shipped library aborts at the first real loss. The host cannot prevent
  that. Nothing here changes what Alicorn ships.
- #650 without the host change survives two losses and dies at the third.

#650 was open and unmerged on 2026-12-29; the newest release was `v29.0.1.1`.

## The four libraries

All are `v29.0.1.1` (`6aed5095`). Losses are `ID3D12Device5::RemoveDevice`, at
least 30 presented frames apart. Three runs per cell, and all three agreed in
every cell. Memory is the median peak of private bytes.

| Losses | Shipped | Checked-in patches | #650 | #650 + memory hints |
| --- | --- | --- | --- | --- |
| **Host before** | | | | |
| 1 | abort at 1 | recovers, 846 MiB | recovers, 846 MiB | recovers, 844 MiB |
| 2 | abort at 1 | abort at 2 | recovers, 1,231 MiB | recovers, 1,235 MiB |
| 5 | abort at 1 | abort at 2 | crash at 3 | crash at 3 |
| 10 | abort at 1 | abort at 2 | crash at 3 | crash at 3 |
| **Host after** | | | | |
| 1 | abort at 1 | recovers, 594 MiB | recovers, 595 MiB | recovers, 595 MiB |
| 2 | abort at 1 | abort at 2 | recovers, 586 MiB | recovers, 589 MiB |
| 5 | abort at 1 | abort at 2 | recovers, 667 MiB | recovers, 655 MiB |
| 10 | abort at 1 | abort at 2 | recovers, 668 MiB | recovers, 672 MiB |

More cases with the host change, ten losses, three runs each:

| Case | Library | Result | Peak MiB |
| --- | --- | --- | --- |
| Second window open at every loss | #650 | all recover | 1,059 |
| Second window open at every loss | #650 + hints | all recover | 1,058 |
| `MemoryUsage` hint, D3D12 | #650 + hints | all recover | 631 |
| `MemoryUsage` hint, Vulkan, simulated | #650 + hints | all recover | 204 |

### What kills each one

- **Shipped:** panics in `wgpuQueueSubmit` at the first loss.
- **Checked-in patches:** `wgpuTextureRelease` on the unpresented surface texture
  treats "Parent device is lost" as fatal. After a removal D3D12 can still accept
  a submit, so the loss sometimes appears only after the frame's texture was
  acquired. Not releasing that texture would keep its device alive, so the host
  has no clean way around it.
- **#650, old host:** not a panic. The third recovery finds no D3D12 adapter, and
  the process takes an access violation on a worker thread of `d3d10warp.dll`,
  Microsoft's software adapter. Neither wgpu-native nor Alicorn is on that stack.
  It never happened once the host released its handles. Why the adapter
  disappears is not established; two leaked removed devices are the difference.

### Callback reasons

The shipped library reports a real loss as `Destroyed`, which Alicorn takes for a
deliberate `DeviceDestroy` and does not recover from. #650 reports `Unknown`, and
`Destroyed` only for `DeviceDestroy`. The host's rule is therefore right for #650:
every loss callback in its ten-loss runs said `Unknown`. A `Destroyed` can also
arrive late, for the device just released. The callback now carries the device's
generation, and one for another generation is ignored.

## Where the memory stayed

Counts are handles still held, from `wgpu.GenerateReport`, after the host released
a lost device. Devices and queues were 0, surfaces 1 and pending callbacks 0 in
every case; none of those was the leak.

| Case (patched or #650 library) | Losses | Textures | Buffers | Bind groups | Pipelines | Private MiB |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| Before, real removal | 3 | 3,080 | 30 | 3,095 | 15 | 445 → 1,203 |
| Before, simulated, D3D12 | 10 | 10,269 | 100 | 10,319 | 50 | 453 → 3,650 |
| Before, simulated, Vulkan | 10 | 10,269 | 100 | 10,319 | 50 | 364 → 2,378 |
| Before + `DeviceDestroy` and poll, D3D12 | 10 | 10,269 | 100 | 10,319 | 50 | 446 → 3,052 |
| Before + `DeviceDestroy` and poll, Vulkan | 10 | 10,269 | 100 | 10,319 | 50 | 361 → 2,336 |
| After, real or simulated | 10 | 0 | 0 | 0 | 0 | no growth |

The renderer deliberately abandoned its handles after a loss. A wgpu-native handle
is a reference, and each resource keeps its device alive, so every lost device
stayed with all its memory.

- **The skipped `DeviceDestroy` was not the main cause.** Calling it freed about a
  fifth of the D3D12 growth and almost none on Vulkan. Once the handles are
  released it is not needed.
- **A real loss leaked too.** It kept about 380 MiB per loss, against about 355 for
  a simulated one on D3D12. This was measured, not inferred from the simulation.

Peak for ten simulated losses: D3D12 4,010 → 669 MiB, Vulkan 2,604 → 529 MiB.

## What changed

- `renderer/webgpu`: a lost presenter releases every handle. The
  `*_Abandon_After_Device_Loss` paths are gone. The plugin and browser hosts use
  the same presenter.
- `host/sdl3/run.odin`: loss callbacks are matched to a device generation.
- `ui/webgpu.run` returns the host's result. When four recovery attempts fail it
  returns `.Device_Lost` after `on_stop`, with the application's state untouched;
  it used to panic. A smoke run still panics, so a check cannot pass by losing its
  device. Callers that ignore the result still compile, and then exit normally.
  On the experimental WebGPU-default branch the native `ui.run` follows the same
  rule and `ui/webgpu.run` remains its compatibility alias.

Coverage:

- `test_webgpu_presenter_releases_every_handle_after_device_loss` counts handles
  after a loss, for a device that still works and for a destroyed one. It fails on
  the old renderer. Both test scripts run it; it skips without an adapter.
- `test_sdl3_webgpu_run_ignores_a_loss_reported_for_a_released_device`.
- Failed attempts were run by hand, once each: two failures and then a recovery;
  and all four failing, which ends with `on_stop` and `.Device_Lost`.
- The plugin host self-test, which simulates one loss, passes all 18 checks on D3D12
  and on Vulkan, with the shipped library.

## Limits

- Every loss was caused by `RemoveDevice` or a simulated callback. A driver reset
  or update was not tested.
- One GPU and one driver. Vulkan has simulated losses only. #650 documents a
  remaining Vulkan failure, fixed in wgpu 31, when a surface texture is held during
  a real loss. Linux and macOS were not run.
- The host files compile for Windows here. The Linux build of the new test-only
  file was checked only by swapping in its stub; the local SDK lacks the library.
- The browser host's loss path was type-checked, not run.

## Reproduce

| `wgpu_native.dll` | Contents | SHA-256 |
| --- | --- | --- |
| Shipped | from Odin | `5E26249C40DCDAC43F5ADCA3195FCF40E4EC6C67472B38510165F411FCC198E7` |
| Patched | the three [patch pins](../../dependencies/webgpu-toolchain.md#patch-pins) and the memory-hints patch | `FF5983861FF90441C46935EF7A8A74D8625E9C7E7FAB097F9806D27B77E460BC` |
| #650 | only its `src/lib.rs`, at `f5a76d821b19a01298cb65108b0c3e4f8d4b7aa0` | `75149F7A9A24F451C2156A50C44738C2A9A0013717744E4AAD2A66CA71139C3A` |
| #650 + hints | #650, the memory-hints patch and the test-only removal export | `294B782D9A1B126F82652F4A44F7FC3230AE3BFECA890C453FFF689F2041FE0F` |

#650 replaces the callback and routing patches; they edit the same lines and do not
combine. Built with Rust 1.91.1, `--release --locked`, as in the
[memory hints recipe](issue-292-wgpu-memory-hints.md#build-recipe). One deviation:
`libclang` was not available, so `build.rs` copied the `bindings.rs` generated by
the earlier hint build instead of running bindgen. The header of the combined build
is identical to the one it came from; #650 alone lacks the hint fields.

The shipped and #650 libraries have no removal export. The test build finds the
device itself: `D3D12CreateDevice` returns the process's existing device for an
adapter.

Build `tests/fixtures/webgpu_memory_hint_stress` with
`-define:ALICORN_WEBGPU_TEST_D3D12_REMOVE_DEVICE=true -define:WGPU_SHARED=true`, then:

```powershell
python docs\research\issue-337-device-loss\loss_matrix.py --root <folder> --exe after-release --out results.json
python docs\research\issue-337-device-loss\summarize.py results.json
```

[`results.json`](issue-337-device-loss/results.json) holds every run. `before` is
the old host with the counters, `only-destroy` adds `DeviceDestroy` and a poll,
`after-release` is the change, and `controlled` adds the returned result and the
second-window switch. Its `abort at 3` entries are the access violation above (exit
3221225477); the other aborts are Rust panics (3221226505).

| Flag of the test build | Effect |
| --- | --- |
| `--test-remove-d3d12-device` | Remove the D3D12 device |
| `--test-simulate-unexpected-device-loss` | Call the loss callback; the device stays alive |
| `--test-device-loss-count=N` | Repeat either |
| `--test-device-loss-needs-secondary` | Wait until the second window has presented |
| `--test-fail-recovery-attempts=N` | Fail the first N adapter requests of recovery |
