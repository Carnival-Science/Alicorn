# WebGPU Windows Phase 4 live interaction and clean-machine simulation — 2026-12-08

## Candidate and environment

- Alicorn branch `codex/webgpu-migration-continue`, PR
  [#282](https://github.com/Carnival-Science/Alicorn/pull/282). Interactive
  checks were first run at `a1538517155abb8b3bfd9680084d8e9431fa74e9` and then
  re-run at the branch head `0ba3c8f4f4e4da73d127ad1eff7f4d2d78d62494`. That
  head adds `83398fa` (hosted surface republish after occlusion/reactivation)
  and two documentation commits. The package under test was rebuilt at
  `0ba3c8f`.
- Windows 10 22H2, build 19045. NVIDIA GeForce RTX 2080 SUPER, driver 595.97.
  Two monitors: primary 2560×1440 at 96 DPI (100 %) and secondary 1920×1080 at
  96 DPI (100 %). Both monitors run at the same scale, so a physical
  mixed-DPI drag could not be exercised.
- Odin `dev-2026-11-nightly:08539cd` at `C:\odin\odin.exe`. This is not the
  pinned `dev-2026-12-nightly:709b1cf`; the installed SDK's wgpu-native
  artifact hashes match the pinned `v29.0.1.1` shared and static artifacts, but
  hosted CI remains the pinned-toolchain evidence.
- SDL 3.4.20. WebGPU backends: D3D12 and Vulkan. Vulkan reports the RTX 2080
  SUPER as a discrete adapter.

## Item 1 — live interaction

### (a) Per-monitor DPI transitions

Command:

```powershell
.\tools\validate_native_webgpu_dpi.ps1 -Odin C:\odin\odin.exe -Backend d3d12
.\tools\validate_native_webgpu_dpi.ps1 -Odin C:\odin\odin.exe -Backend vulkan
```

Both backends passed on `0ba3c8f`, and had also passed on `a153851`. The
fixture creates two hosted windows, posts synthetic `WM_DPICHANGED` and
`WM_DISPLAYCHANGE`, and adopts 1.0/1.25/1.5/1.75/1.25/1.0 metric shapes. These
are the same counters on both backends:

| Scale | Adopted DPI | Presentation scale | Glyph ink | Midtones | Max delta |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1.000 baseline | 1.000 | 1.000 | 4,150 | — | 1,429 |
| 1.250 | 1.250 | 1.250 | 6,026 | 43,474 | 1,429 |
| 1.500 | 1.500 | 1.500 | 8,733 | 62,547 | 1,429 |
| 1.750 | 1.750 | 1.750 | 11,440 | 85,580 | 1,429 |
| 1.250 return | 1.250 | 1.250 | 6,026 | 43,474 | 1,429 |
| 1.000 return | 1.000 | 1.000 | 4,150 | 27,530 | 1,429 |

Layout stayed at 160×40 logical units, the hit test resolved the same button,
the text mesh and glyph rasterizations changed on each new scale, and six PPM
captures were written. The posted-message summary was
`posted_messages=WM_DPICHANGED,WM_DISPLAYCHANGE chrome_layouts=13->14
chrome_metrics=1->1 header_h=32.0`, and the independent windows reported
`primary scale=1.250 secondary scale=1.750`. The fixture verdict was `PASS`.

This is synthetic scale adoption plus the real 1.0 display scale. It is not a
physical drag between monitors with different Windows display scales, which
remains open on this machine.

Two initial `0ba3c8f` D3D12 invocations, run immediately after the branch
advanced while other validation work was using the GPU, stopped before the
baseline with `dpi_transition: in-flight presentation retirement timed out`.
The next D3D12 and Vulkan runs on a clean rebuild passed, and the failure did
not reproduce. It is recorded as an unexplained transient rather than a pass.

### (b) Live border resize

Example 16 was rebuilt at `0ba3c8f` and driven with real `SendInput` drags:

```powershell
.\tools\validate_native_webgpu_resize.ps1 `
  -Executable out\examples\16_native_webgpu_ui.exe `
  -Backend d3d12 `
  -OutputDir out\interactive-webgpu-resize-0ba3c8f
```

| Observation | D3D12 | Vulkan |
| --- | ---: | ---: |
| Result | 17 pass, 0 fail, 0 untested | 17 pass, 0 fail, 0 untested |
| Mid-drag resize frames | 71 | 75 |
| Distinct mid-drag widths | 24 (1,105→1,240) | 24 (1,105→1,240) |
| Drawable/client aspect delta | 0.00 % | 0.00 % |
| Caption-move frames | 24 | 24 |
| Resize inter-present p50 / p95 | 8.58 / 25.66 ms | 10.45 / 23.31 ms |
| Geometry-to-present p50 / p95 | 3.50 / 33.06 ms | 6.97 / 7.98 ms |
| Whole live frame p50 / p95 | 0.55 / 8.50 ms | 0.45 / 7.35 ms |
| Geometry adoptions | 24 | 24 |
| Surface configures | 36 | 36 |
| Move enter/exit | 2 / 2 | 2 / 2 |
| Move timer wakes | 25 | 27 |
| Deferred exposes / timer ticks | 0 / 0 | 0 / 0 |
| Step failures | 0 | 0 |
| Clean exit | yes, 0 | yes, 0 |

Every resize frame presented at the live client width, not a stretched
pre-drag frame. The earlier `a153851` run produced the same structural result
(70/73 frames, 24 distinct widths, 0.00 % aspect delta) with a lower D3D12
geometry-to-present p95 of 4.86 ms; the `0ba3c8f` D3D12 p95 of 33.06 ms is
recorded as measured, not smoothed away. The mixed-DPI drag during
`WM_DPICHANGED` is still a hands-on item because both monitors are at 100 %.

### (c) Minimize during active motion, restore, no catch-up storm

The authoritative per-sample counters exist on the reference SDL_GPU host.
Example 09 was run with `--motion-lifecycle-validation --diagnostics
--capture-after=4`; a local controller minimized the real window while the
certified response was active, left it hidden through the application's
`hidden_checkpoint`, and restored it before settlement. Event-log snapshots on
`0ba3c8f`:

| Snapshot | Active owners | Motion samples | Restore samples | GPU submissions | Deadline |
| --- | ---: | ---: | ---: | ---: | ---: |
| Minimized, response active | 1 | 33 | 0 | 34 | 0 |
| Restored | 1 | 34 | 1 | 34 | set |
| Native idle | 0 | 221 | 1 | 222 | 0 |

The restore produced exactly one current-time sample; submissions did not
increase while hidden and there was no replay burst. The final
`SDL application PASS` line reported `motion_samples 221`,
`motion_restore_samples 1`, `motion_missed_intervals 42`,
`motion_max_lateness_ns 139810833`, `event_wait_timeout_zero_ms 1`, and exit 0.
The `hidden_checkpoint` reported one active owner, confirming the response was
still alive while hidden.

The hosted WebGPU path does not expose a `restore_samples` counter, so the
equivalent uses the frame total. Example 16's continuously re-armed removal
probe was run with `--removal-motion-probe --timings`; the controller minimized
at about 1.05 s, hid the window for about 0.84 s, and restored at about 1.9 s
while the probe was active:

| Run | Frames | Steps | Zero-timeout iterations | Active ticks | Probe result |
| --- | ---: | ---: | ---: | ---: | --- |
| Baseline, no minimize | 129 | 259 | 0 | 122 | settled, exit 0 |
| Minimized/restored, run 1 | 86 | 307 | 0 | 128 | settled, exit 0 |
| Minimized/restored, run 2 | 89 | 335 | 0 | 132 | settled, exit 0 |

The minimized runs presented roughly 40–43 fewer frames than the baseline,
which is the size of the hidden interval at the normal cadence. A catch-up
storm would have raised the total above the baseline; none occurred. The probe
stayed active across the hide, settled naturally, and both runs exited 0 with
`motion_removal_smoke PASS ... settled_after_stop true quit_owners 0`. The
hosted one-sample restore rule is also covered by
`runtime/hosted_motion_test.odin`; this black-box run does not itself count
samples.

### (d) Hosted WebGPU equivalents

The DPI and resize fixtures above are the hosted WebGPU path on D3D12 and
Vulkan. The minimize/restore run uses the hosted WebGPU example. No additional
harness exists for a physical mixed-DPI drag or a driver-initiated loss.

## Item 2 — clean-machine package simulation

Package command:

```powershell
.\tools\build_native_release.ps1 `
  -Odin C:\odin\odin.exe `
  -Metadata examples\16_native_webgpu_ui\package.json `
  -SDLLinkage Shared `
  -OutputDirectory out\native-package\windows-webgpu-shared-x86_64-0ba3c8f `
  -WebGPU
```

The packager reported `System imports: 27; bundled private DLLs: 2` and its
empty-directory launch smoke passed. The package contains the executable,
`SDL3.dll`, `wgpu_native.dll`, the manifest, and license/notice files. AccessKit
is statically linked, so no AccessKit DLL is required. The manifest declares
`VCRUNTIME140.dll` as an installed runtime prerequisite and records
`alicornRevision 0ba3c8f...`, SDL `3.4.20`, wgpu-native `29.0.1.1`, and the
bundled hashes.

| File | SHA-256 |
| --- | --- |
| `AlicornWebGPUProbe.exe` | `5116A4DD1EE9BE8CC58390FC8D65D86914A8F833E62702C5F054C7E14B8C8BF3` |
| `SDL3.dll` | `66844F10251CC1C10619ED5D8E4E3224F564900EE6D69BA87D63DE782ADDAE40` |
| `wgpu_native.dll` | `5E26249C40DCDAC43F5ADCA3195FCF40E4EC6C67472B38510165F411FCC198E7` |

The package was copied to
`%LOCALAPPDATA%\Temp\opencode\alicorn-clean-0ba3c8f\app`, launched from an
empty working directory, and given only this environment block:

```text
SystemRoot=C:\Windows
windir=C:\Windows
PATH=C:\Windows\System32
TEMP=<session temp>
TMP=<session temp>
USERPROFILE=C:\Users\saman
APPDATA=C:\Users\saman\AppData\Roaming
LOCALAPPDATA=C:\Users\saman\AppData\Local
USERNAME=saman
COMPUTERNAME=SAMAN
PROCESSOR_ARCHITECTURE=AMD64
NUMBER_OF_PROCESSORS=12
```

`PATH` contains only System32; there is no Odin, Visual Studio, Windows Kits,
`INCLUDE`, `LIB`, `VSCMD_VER`, `ODIN_ROOT`, `ALICORN_ODIN`, or repository path.

| Launch | Exit | Evidence |
| --- | ---: | --- |
| `--smoke --timings --backend=d3d12` | 0 | `frames_presented=2`, D3D12 DiscreteGPU, RTX 2080 SUPER, empty stderr |
| `--smoke --timings --backend=vulkan` | 0 | `frames_presented=2`, Vulkan DiscreteGPU, RTX 2080 SUPER, empty stderr |
| Interactive `--timings`, then `WM_CLOSE` | 0 | 736×519 window, 155 distinct sample colors, rendered Native WebGPU UI screenshot |

The live process loaded 95 modules: 3 from the package directory (the
executable, `SDL3.dll`, `wgpu_native.dll`), 91 from `C:\Windows` including
WinSxS and the DriverStore, and one non-system module:
`C:\ProgramData\obs-studio-hook\graphics-hook64.dll`, an OBS capture hook
present on this development machine. There were zero modules from
`C:\odin`, the repository, Visual Studio, VCTools, or the Windows Kits.
`VCRUNTIME140.dll` loaded from `C:\Windows\System32` (version
14.51.36247.0); `msvcp140.dll` is installed but was not loaded.

True clean-machine limits: this is a stripped-environment launch on the same
Windows installation, not a fresh OS. The Visual C++ runtime is already
installed, the OBS hook is injected by this machine, and the user profile and
driver stack are unchanged. No installer, uninstall, non-admin-user, or
missing-VC++ run was performed. The package's declared
`VCRUNTIME140.dll` prerequisite therefore remains an installation requirement,
not something this run proves.

## Item 3 — remaining gates

### OS/driver-initiated device loss

Not run in this slice. `dxcap.exe` is not present in `C:\Windows\System32`;
DXCap ships with the Windows SDK Graphics Tools Feature on Demand, which is not
installed here. The founder previously deferred `dxcap -forcetdr` to a
controlled session. Forcing a TDR resets the whole GPU and can disrupt the
desktop and every running application, so it was not run while other validation
work and the user's desktop were active.

References:

- Microsoft Learn, [Handle device removed scenarios in Direct3D 11](https://learn.microsoft.com/en-us/windows/uwp/gaming/handling-device-lost-scenarios):
  documents `dxcap -forcetdr` as the way to force a GPU Timeout Detection and
  Recovery event and trigger `DXGI_ERROR_DEVICE_REMOVED`.
- Microsoft Learn, [WDDM Support for Timeout Detection and Recovery (TDR)](https://learn.microsoft.com/en-us/windows-hardware/drivers/display/timeout-detection-and-recovery):
  describes the OS recovery path and application device re-creation contract.

The harness-induced `ID3D12Device5::RemoveDevice` recovery runs remain
separate evidence and do not count as OS/driver-initiated loss.

### Punks full-track audio

`C:\Users\saman\dev\punks` exists and its toolchain is available (Cargo 1.98.1,
rustc 1.98.1, CMake, Odin, and multiple Windows audio endpoints). That tree is
the older SDL_GPU consumer; the hosted WebGPU UI port and the
`--smoke-full-track` harness live as uncommitted validation work in a separate
clean worktree, not in this tree.

A full-track record was already committed to this branch at `0ba3c8f`:
[Punks full-track audio through the WebGPU renderer — Windows (2026-12-07)](punks-webgpu-full-track-windows-2026-12-07.md).
It used a clean detached worktree at `a153851`, the pinned `dev-2026-12`
SDK, and a 32.271247-second WAV. Both hosted backends reached natural end of
file:

- Vulkan: end state `idle`, position 0, peak position 32.27 s, 2,027 presented
  frames, `punks_smoke complete true audio true builds 970 revision 968`; the
  Punks audio session meter had 304 nonzero peaks (maximum 1.894819) and its
  last nonzero sample at 31.296 s.
- D3D12: end state `idle`, position 0, peak position 32.25 s, 1,994 presented
  frames; the meter had 305 nonzero peaks with the same maximum and last
  nonzero at 31.500 s.
- After end of file the UI returned to Play at 0:00.00, no further frames were
  presented during the five-second idle hold, and the process exited 0.

The raw logs and meter CSVs were re-checked in
`C:\Users\saman\dev\alicorn-pr282-clean\out\punks-a153851-clean\`. This run
does not prove audible output; the session meter is an application-output
proxy, and the Punks port/harness remain local validation work. It was not
re-run at `0ba3c8f`; the only intervening code change is the hosted surface
occlusion/reactivation repaint, which does not alter the audio or transport
path.

## Remaining acceptance after this slice

- Physical mixed-DPI movement between monitors with different Windows scales.
- A true clean Windows installation or VM with no Visual C++ runtime, plus
  installer/uninstall coverage.
- Genuine OS/driver-initiated device loss, including Windows TDR in a controlled
  session.
- Physical macOS and Linux application/package runs.
- Physical browser IME, assistive-technology, and non-Chromium coverage.
- Audible Punks output and longer/varied-format playback.

Artifacts from this slice are under the git-ignored `out/` tree:
`out/interactive-webgpu-resize-0ba3c8f/`, `out/native-package/windows-webgpu-shared-x86_64-0ba3c8f/`,
`out/motion-lifecycle-0ba3c8f/`, and
`%LOCALAPPDATA%\Temp\opencode\alicorn-clean-0ba3c8f\evidence\` (including
`interactive-window.png` and `clean-launch.json`).
