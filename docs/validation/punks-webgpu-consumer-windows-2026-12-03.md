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

## Remaining acceptance

- The smoke log has no total presented-frame assertion. Its live-resize counter
  is zero because no resize interaction occurred, so it is not pixel or
  presentation evidence.
- A normal interactive launch created a native `Punks` window, but the Windows
  Computer Use helper did not expose it through its targetable window list; no
  screenshot or visual review was obtained.
- The no-audio smoke does not validate waveform playback or audio-backed
  waveform updates.
- Rebuild with the migration-pinned Odin compiler, then complete a visible
  D3D12/Vulkan run that verifies file browsing, waveform rendering/playback,
  interaction, and idle shutdown. Punks source changes remain uncommitted and
  outside this Alicorn branch.
