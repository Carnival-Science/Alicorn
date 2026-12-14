# Documentation archive

These files preserve research, release snapshots, and one-time validation
evidence. They are retained for technical history and reproducibility; they do
not override the [current documentation](../README.md) or
[acceptance records](../validation/README.md).

## Research

- [macOS integrated-titlebar investigation](research/macos-integrated-titlebar.md)
- [macOS bundle-launch investigation for #102](research/macos-bundle-launch-issue-102.md)

## WebGPU migration, 2026-11-15 to 2026-12-07

- [Migration journal](webgpu-migration-journal.md) — every renderer and host slice,
  with its method and limits. The [status page](../webgpu-migration.md) is current.
- Hosted CI runs for migration candidates:
  [continuation](validation/webgpu-ci-continuation-2026-12-03.md),
  [2026-12-02](validation/webgpu-ci-crossplatform-2026-12-02.md),
  [2026-12-03](validation/webgpu-ci-crossplatform-2026-12-03.md),
  [merged candidate](validation/webgpu-ci-merged-candidate-2026-12-03.md).
- [Windows merge check](validation/webgpu-migration-merge-windows-2026-12-03.md),
  superseded by the [PR #282 record](../validation/webgpu-integration-pr282-2026-12-08.md).
- Punks [boundary](validation/punks-webgpu-boundary-windows-2026-12-02.md) and
  [first consumer build](validation/punks-webgpu-consumer-windows-2026-12-02.md),
  superseded by [full-track playback](../validation/punks-webgpu-full-track-windows-2026-12-07.md).
- [macOS occlusion runbook](validation/webgpu-macos-occlusion-retest-runbook.md),
  completed in the [retest](../validation/webgpu-macos-occlusion-retest-2026-12-09.md).

## Dated validation and investigations

- [v0.2.1 release validation](validation/release-v0.2.1.md).
- [v0.3.0 rehearsal (2026-11-21)](validation/release-v0.3.0-validation.md) — a local
  release pass under an earlier version plan. That work shipped in v0.2.3, and
  v0.3.0 has not been released.
- [Odin `dev-2026-11` migration](validation/odin-dev-2026-11.md), replaced by
  [`dev-2026-12`](../validation/odin-dev-2026-12.md).
- [#146 motion progress](validation/issue-146-progress-2026-10-30.md), replaced by the
  [acceptance matrix](../validation/issue-146-motion-acceptance-matrix-2026-11-21.md).
- [Initial v0.2.1 release-candidate validation (2026-11-06)](validation/release-v0.2.1-initial-candidate-2026-11-06.md) —
  superseded by the [final release validation](validation/release-v0.2.1.md).
- [#103 platform and renderer evidence](validation/issue-103-windows-2026-10-27.md),
  [macOS evidence](validation/issue-103-macos-2026-10-27.md), and
  [blend readback](validation/issue-103-blend-readback-2026-10-27.md). The
  consolidated result is in the [final matrix](../validation/issue-103-final.md).
- [Release stabilization snapshot](validation/release-stabilization-2026-10-23.md)
- [macOS desktop launch acceptance](validation/macos-desktop-launch-2026-10-26.md)
- [macOS sync report](validation/macos-sync-2026-10-20.md)
- [macOS titlebar input fixture](validation/macos-titlebar-input-fixture.md)
- [Windows caption feasibility](validation/windows-captions.md)
- [Windows visual-inspector smoke](validation/visual-inspector-windows.md)
- [SDL 3.4.18 upgrade validation](validation/sdl-3.4.18.md)
- [Retained-layout v0.2 acceptance audit](validation/layout-v0.2-acceptance.md)
- [Workbench relief experiment](validation/workbench-relief-v0.2.md)

Raw test logs for the detailed #103 report are preserved in
[`validation/raw/`](validation/raw/).
