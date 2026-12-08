# Punks WebGPU consumer follow-up — Windows, 2026-12-03

## Candidate and environment

- Alicorn source: `codex/webgpu-migration-continue` at `cbde083cc2e8e355171abe9b9fac395f3d923dc2`; renderer code is unchanged from the hosted-validated code candidate `f3260f17343162a3f50a23d00438796ff4fecc86`.
- Punks source: local `codex/webgpu-validation` at `4813c1adcfabfa65d68aa3d7954f23c12a891e27`, with pre-existing uncommitted changes in `punks-standalone/odin/library_view.odin`, `main.odin`, and `waveform.odin`. This validation did not modify those files.
- Odin: `C:\odin\odin.exe`, `dev-2026-11-nightly:08539cd`. The migration pins `dev-2026-12-nightly:709b1cf`, so this is a consumer integration smoke with the installed compiler, not a pinned-toolchain acceptance run.
- GPU: NVIDIA GeForce RTX 2080 SUPER, driver `595.97`.
- Native WebGPU runtime: wgpu-native `v29.0.1.1`; the staged `wgpu_native.dll` SHA-256 is `5E26249C40DCDAC43F5ADCA3195FCF40E4EC6C67472B38510165F411FCC198E7`, matching the Windows SDK file hash recorded in [`dependencies/webgpu-toolchain.md`](../../dependencies/webgpu-toolchain.md).

## Build

Rebuilt the Punks Odin frontend from the existing local validation worktree,
overriding its Alicorn collection to point at this migration branch and using
the Punks `vendor/alicorn-kit` collection. The build used
`-define:WGPU_SHARED=true`, the current Alicorn checkout's full AccessKit
compiler arguments, and Punks' existing `target/debug/punks_caliber.dll`.
Runtime files were staged beside the executable.

Output: `out/punks-webgpu-current-2026-12-03/punks.exe` (9,802,752 bytes).

## Fixture-backed native smoke

Launched with:

```text
punks.exe --smoke --no-audio --folder <generated smoke-media directory>
```

Result: exit code 0. The log records successful Vulkan device creation on the
RTX 2080 SUPER, directory enumeration start and completion, and
`punks_smoke complete true audio false builds 7 revision 6`. This verifies the
consumer's no-audio listing, selection, search, idle, and shutdown path against
the current Alicorn source.

An earlier attempt in this session omitted `--folder`; the smoke's stage 0
requires a ready listing containing a file, so that invocation was invalid and
returned an incomplete-smoke result. The corrected invocation above passes.
This does not by itself explain the separate 45-second timeout recorded for
the older December 2 executable.

## Pinned compiler follow-up against latest master (2026-12-03)

- Alicorn migration source: merge commit `a601ef4dc5a9f216b0d21dcde93954dec6ebbe4c`,
  which integrates the latest `master` commit
  `8d5221d1800c44cfab9dccb7cc22b9cc7e46a168`.
- Odin: official `dev-2026-12-nightly:709b1cf`; the Windows x64 archive
  SHA-256 was verified as
  `d2eb99e47200927217e45a7be8de807178bf635111ff43041795290fa2ddaea8`.
- Punks source remains `codex/webgpu-validation` at
  `4813c1adcfabfa65d68aa3d7954f23c12a891e27`. Three pre-existing uncommitted
  Punks frontend edits were preserved; this work did not modify or commit the
  Punks checkout.
- The pinned compiler built the Punks Odin frontend against this Alicorn
  checkout, Punks' `vendor/alicorn-kit`, the pinned AccessKit arguments, and
  Punks' existing `target/debug/punks_caliber.dll`, with
  `-define:WGPU_SHARED=true`.
- Output: `out/punks-webgpu-pinned-2026-12-03/punks.exe` (10,028,544 bytes),
  SHA-256 `fcd6f20be7963fe16ae3e2615b7007880bdeee4dfc23e2f12fb989a59feeb1d8`,
  alongside `SDL3.dll`, `wgpu_native.dll`, and `punks_caliber.dll`.
- `punks.exe --smoke --no-audio --folder <smoke-media>` exited 0 on the
  NVIDIA GeForce RTX 2080 SUPER (driver 595.97), selecting Vulkan DiscreteGPU.
  The WAV directory enumeration completed and the app reported
  `punks_smoke complete true audio false builds 7 revision 6`. The captured
  log is `out/punks-webgpu-pinned-2026-12-03/punks-smoke-no-audio.log`.

The no-audio smoke itself does not validate presentation. A separate native
visual review of this pinned executable was completed on Windows:

- The runtime selected Vulkan `DiscreteGPU` on the NVIDIA GeForce RTX 2080 SUPER
  (driver 595.97).
- The existing `december 2022` library opened with seven results. Selecting
  `monster_cat_2.mp3` rendered its 12.55-second waveform and the player showed
  `Playing` while its playhead advanced.
- Clicking the waveform moved the playhead and paused the player; Play resumed
  from that position, and Pause stopped it again. The application remained
  responsive, and the window was left open paused for review.

This verifies visible Vulkan presentation and the basic waveform/transport
interaction for the pinned consumer build. The screenshot was inspected live
but was not saved as a repository artifact. Audible output was not independently
confirmed.

## Additional Vulkan resize review (2026-12-03)

The preserved `punks-d3d12-visual.exe` was launched without a backend argument.
Its console reported `backend=Vulkan`, so this run is Vulkan evidence despite
the executable's filename. The window showed the 13-item `Audio` library. I
selected `bass (consolidated)_5.wav`; its 6.53-second waveform rendered, and
maximizing the window caused a full-size redraw without a blank or stale
surface. Playback and audible output were not tested in this pass. The screenshot
was inspected live and was not saved to the repository.

## Explicit D3D12 consumer smoke (2026-12-03)

Ran the same executable with an explicit D3D12 request:

```powershell
out\punks-webgpu-pinned-2026-12-03\punks.exe --smoke --no-audio `
  --folder out\punks-webgpu-pinned-2026-12-03\smoke-media --backend=d3d12
```

It exited 0, reported `device callback status=Success`, selected
`backend=D3D12 type=DiscreteGPU` on the NVIDIA GeForce RTX 2080 SUPER, completed
the seven-result directory enumeration, and reported
`punks_smoke complete true audio false builds 7 revision 6`. The log is
`out/punks-webgpu-pinned-2026-12-03/punks-smoke-d3d12.log`.

This establishes consumer initialization and directory enumeration on D3D12,
not visible presentation. The D3D12 smoke reported zero present intervals; the
live waveform reviews used Vulkan. Interactive D3D12 presentation was verified
later; see the follow-up below.

## Remaining acceptance

- Neither smoke log has a total presented-frame assertion. The D3D12 run
  reported zero present intervals; its live-resize counter is zero because no
  resize interaction occurred during that smoke.
- Vulkan visual evidence covers the WAV library, waveform selection, maximize
  redraw, and (in the earlier review) seek/play/pause. D3D12 waveform
  rendering, seeking, maximize/restore, folder switching, and a brief longer
  playback sample are now recorded below. Full-track playback, audible output,
  D3D12 drag-resize/live-present metrics, and idle shutdown remain unverified.
- Punks source changes remain uncommitted and outside this Alicorn branch.

## Interactive D3D12 follow-up (2026-12-03)

The earlier statement that the interactive D3D12 window could not be inspected
has been superseded. Launched the pinned consumer executable with an explicit
D3D12 request and the generated `smoke-media` fixture. Its console reported a
successful device callback and `backend=D3D12 type=DiscreteGPU` on the NVIDIA
GeForce RTX 2080 SUPER, driver 595.97; directory enumeration completed.

The targetable Punks window displayed `tone.wav` (47.0 KB, 0.50 seconds).
Selecting it rendered a visible waveform. Clicking the waveform moved the
paused playhead to 0.35 seconds, and maximizing the window redrew the waveform
and seek marker at the new size. No playback was started, so audible output and
sustained playback remain unverified. The visual result was inspected live and
is not saved as a repository screenshot.

This verifies D3D12 waveform presentation, seeking, and maximize redraw. It
does not provide a total presented-frame assertion or live drag-resize metrics.

## Interactive D3D12 playback and folder follow-up (2026-12-03)

Continued using the same pinned D3D12 process on the RTX 2080 SUPER. In the
`febuary` tab, selecting `dwums_2.mp3` (567.1 KB, 24.19 seconds) loaded its
waveform and entered the `Playing` state. Successive live UI observations showed
the playhead advancing; a later observation showed `Paused` at 10.81 seconds.
This was an interaction smoke, not a calibrated playback-duration or audio
output test.

Navigated from `febuary` into its `march` child (which contained no matching
audio files), then used Up to return to `febuary`. The selected track and its
waveform remained available in the player. Maximizing changed the captured
window from 962×752 to 2560×1400; the waveform and playhead redrew, and the
window was restored to its previous size with the same track and paused
playhead visible.

This adds D3D12 evidence for brief playback progress, folder navigation, and
maximize/restore redraw. Audible output, a full-track run, direct border-drag
resize, live-present counters during resize, and idle shutdown remain open.

## Full-track follow-up (2026-12-07)

A later run exercised a 32.271-second WAV through a Punks build of PR #282
head `a1538517155abb8b3bfd9680084d8e9431fa74e9` and reached natural end of
file on both hosted Vulkan and D3D12. The Punks audio-session peak meter was
nonzero throughout playback and zero afterward; the UI returned to idle at
0:00.00, rendering stopped, and the process exited cleanly. See
[Punks full-track audio through the WebGPU renderer — Windows (2026-12-07)](punks-webgpu-full-track-windows-2026-12-07.md).
That follow-up still does not establish that a person heard the output.
