# Punks full-track audio through the WebGPU renderer — Windows, 2026-12-07

## Candidate and environment

- Alicorn: PR
  [#282](https://github.com/Carnival-Science/Alicorn/pull/282) head
  `a1538517155abb8b3bfd9680084d8e9431fa74e9`, built from a clean detached
  worktree created with
  `git worktree add --detach C:\Users\saman\dev\alicorn-pr282-clean a153851`.
  Another local working tree at the same commit had unrelated uncommitted
  macOS exposure/repaint edits; those edits were excluded from this run.
- Punks: local `codex/webgpu-validation` worktree at
  `4813c1adcfabfa65d68aa3d7954f23c12a891e27`. Its pre-existing uncommitted
  UI-host port from `alicorn:native/sdl_gpu` to `alicorn:ui/webgpu.run` was used
  unchanged. For this run only, a local `--smoke-full-track` harness was added
  to `punks-standalone/odin/main.odin`; that harness is not committed or pushed.
- Odin: official `dev-2026-12-nightly:709b1cf` from the previously
  hash-verified SDK at
  `C:\Users\saman\.codex\worktrees\alicorn-webgpu-migration\alicorn\out\odin-dev-2026-12\sdk\dist\odin.exe`.
- wgpu-native: v29.0.1.1. The staged `wgpu_native.dll` SHA-256 is
  `5E26249C40DCDAC43F5ADCA3195FCF40E4EC6C67472B38510165F411FCC198E7`, matching
  [`dependencies/webgpu-toolchain.md`](../../dependencies/webgpu-toolchain.md).
- Machine: Windows 10 22H2, NVIDIA GeForce RTX 2080 SUPER, driver 595.97.
- Audio endpoint: the system default `Speakers (2- AudioBox USB 96)`, unmuted,
  master volume 1.0. The endpoint and volume were not changed during the runs.

## Build

The Punks Odin frontend was compiled against the clean PR-head checkout as the
`alicorn` collection, Punks' vendored AliKit collection, `-define:WGPU_SHARED=true`,
and the PR checkout's AccessKit compiler arguments. The existing
`target/debug/punks_caliber.dll` from the Punks validation worktree was reused.

- Output: `out/punks-a153851-clean/punks.exe`, 10,041,856 bytes, SHA-256
  `B64DA698B7702A811BD8D2E8652AB5406CD233FD63439918AD8F3660CBC52E39`.
- Staged beside it: `SDL3.dll`, `wgpu_native.dll`, `punks_caliber.dll`.
- PE string inspection found `wgpu_native.dll`, `wgpuCreateInstance`, and
  `wgpuDeviceCreateShaderModule`, and did not find `SDL_CreateGPUDevice` or
  `SDL_CreateGPUGraphicsPipeline`. The build is a WebGPU consumer build.
- Compiler output contained non-failing large-stack and borrow warnings from
  Alicorn test files; no Punks or renderer errors.

## Fixture and harness

- `full-track.wav` is a copy of a 32.271247-second, 44.1 kHz, stereo, 32-bit
  float PCM WAV (11,385,562 bytes). It is shorter than Punks' 120-second
  preview threshold, so the engine decoded and played the whole source rather
  than a bounded preview window.
- The local harness was invoked as
  `punks.exe --smoke-full-track --folder <fixture> --timings`. It waits for
  the listing, selects the first file with audition enabled, waits for the
  backend state to report `playing`, logs position/build/revision once per
  whole second, waits for the state to leave `playing` at natural end of file,
  records the terminal state, waits five seconds, records the idle state, and
  quits. The application's normal transport supplies all playback behavior;
  the harness only observes the published state.
- Audio proxy: the Windows Core Audio session peak meter
  (`IAudioMeterInformation::GetPeakValue()`) for the Punks process, read
  through pycaw every 100 ms. This measures the application's own render
  session, not a system-wide mix.
- UI evidence: a GDI `CopyFromScreen` capture of the live Punks window at
  approximately 2.7 s, 13 s, 27.7 s, immediately after end, and 2.5 s into the
  idle wait.

## Results

### Vulkan (default backend)

| Observation | Result |
| --- | --- |
| Adapter | `Vulkan` `DiscreteGPU`, NVIDIA GeForce RTX 2080 SUPER, driver 595.97 |
| Track | 32.271247166 s reported duration, played from position 0 |
| Progress | Logged once per second from 1 s through 32 s with monotonically advancing position |
| End state | `idle`, position 0, peak position 32.27 s, builds 969, revision 968 |
| Idle state, 5 s later | `idle`, position 0, builds 970, revision 968 |
| Smoke summary | `punks_smoke complete true audio true builds 970 revision 968` |
| Presented frames | 2027 in 4640 host steps, 2613 of which drew no frame |
| Idle after last present | 4.473 s, i.e. the whole idle wait minus the final idle repaint |
| `step_to_present` p50/p95/p99 | 1.052 / 1.877 / 2.076 ms |
| Queue submit p50/p95/p99 | 0.073 / 0.112 / 0.159 ms |
| Meter | 424 polls; Punks session present in 355; 304 nonzero peak samples; maximum 1.894819; last nonzero at 31.296 s |

The peak meter reported values above 1.0 on this endpoint. Treat the result as
nonzero-versus-zero session-output evidence, not as a calibrated loudness
measurement. The fixture has a quiet passage roughly between 10 and 15 seconds,
which is why some 100 ms polls in that interval read zero.

### D3D12

| Observation | Result |
| --- | --- |
| Adapter | `D3D12` `DiscreteGPU`, NVIDIA GeForce RTX 2080 SUPER |
| End state | `idle`, position 0, peak position 32.25 s, builds 971, revision 970 |
| Idle state, 5 s later | `idle`, position 0, builds 972, revision 970 |
| Smoke summary | `punks_smoke complete true audio true builds 972 revision 970` |
| Presented frames | 1994 in 2900 host steps, 906 of which drew no frame |
| Idle after last present | 4.565 s |
| `step_to_present` p50/p95/p99 | 1.294 / 2.048 / 2.143 ms |
| Meter | 305 nonzero peak samples; maximum 1.894819; last nonzero at 31.500 s |

## UI behavior during playback

The live windows rendered normally on both backends. The Vulkan capture below
shows the waveform, a filled playhead at 0:12.97 of 0:32.27, the `Playing`
label, and the pause transport icon. The D3D12 capture shows the same UI at
0:13.48. The build/revision counters advanced continuously while the playhead
advanced (about 30 builds per second in the log), and the window stayed
responsive; the captures at 2.7 s, 13 s, and 27.7 s all show different playhead
positions on the same stable layout.

![Punks playing a full WAV track on the hosted Vulkan WebGPU renderer](punks-webgpu-full-track-windows-2026-12-07-playing.png)

![Punks playing the same track on the hosted D3D12 WebGPU renderer](punks-webgpu-full-track-windows-2026-12-07-d3d12-playing.png)

## End-of-track and idle behavior

Both backends stopped at natural end of file with no loop. The published state
became `idle` with position reset to 0, the UI left the `Playing` state and
returned the transport to Play, and the playhead returned to 0:00.00. A
representative after-end capture:

![Punks after the track ended, with the transport idle and the playhead reset](punks-webgpu-full-track-windows-2026-12-07-ended.png)

After the final idle repaint the application presented nothing for the rest of
the five-second wait (`idle_after_last_present_ns` is approximately the full
wait). Build count increased by exactly one and revision did not change. The
process then exited cleanly through the smoke path, and the Windows audio
session disappeared; the meter reported zero peaks and then no session for the
rest of its polling window.

## Limits

- The audio was not heard by a person. The session meter proves that Punks'
  own process produced nonzero audio samples throughout playback and none
  after it ended; it does not prove that speakers or headphones were audible
  in the room, nor does it measure downstream hardware or routing.
- The screenshots are live desktop captures, not GPU readback, so they show
  the presented window but are not pixel-parity evidence.
- Only a 32.27-second WAV was exercised. Files longer than the 120-second
  preview threshold, MP3/FLAC/OGG, playlists and track advance, mid-track
  seek/pause, loop or repeat modes, output-device hot-swap, and extended
  interaction during playback remain unverified.
- The Punks UI-host port and the `--smoke-full-track` harness remain local
  validation work, outside this Alicorn branch.

## Artifacts

Committed here: the three screenshots above. Raw logs and meter CSVs remain in
the git-ignored `out/` trees:

- `alicorn-pr282-clean/out/punks-a153851-clean/fulltrack-a153851-clean.log`,
  `-meter.csv`, `-meter.txt`, and `-shots/`
- `.../fulltrack-d3d12-a153851-clean.log`, `-meter.csv`, `-meter.txt`, and
  `-shots/`
- `alicorn-pr282-clean/out/punks-build.log`

The Punks worktree diff (adapter port plus the local harness) was not committed
or pushed.
