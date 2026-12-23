# Issue #313: accessibility sync arena and host temporary-allocator audit

Date: 2026-12-08 record (implemented and verified 2026-12-22 on branch
`fix/issue-313-accesskit-arena`, based on `30cecb7`).

## What changed

`native_accessibility_sync` allocated every full semantic snapshot (cloned
strings, sorted node arrays, text-run lengths) on the thread's
`context.temp_allocator`. Odin's default temporary allocator is a growing
thread-local arena whose `Free` is not implemented; the existing
`defer semantic_snapshot_destroy` therefore reclaimed nothing. Every
accessibility description pass leaked the complete snapshot. A 1.4 MB document
typing pass leaked roughly 1.4 MB per semantic revision on the host thread.

Resolution: Option A, an explicitly owned scratch arena with lifetime bounded to
one synchronization.

- `Native_Accessibility_Sync_Arena` owns one `mem.Dynamic_Arena` and its
  callbacks. `native_accessibility_sync_arena_make` creates it from the caller's
  allocator; `native_accessibility_sync_arena_destroy` destroys and frees it.
- `native_accessibility_sync` creates it **after** input validation and the idle
  plan check, immediately before `semantic_snapshot`, and installs
  `defer native_accessibility_sync_arena_destroy(&scratch)`. Every subsequent
  return — snapshot revision mismatch, host deactivation, initial projection
  failure, full-snapshot rebuild failure, incremental fallback failure, and the
  normal return — runs both defers.
- The snapshot is allocated from `scratch.allocator`, not
  `context.temp_allocator`. The thread's temporary allocator is never borrowed
  or reset, so unrelated application temporary allocations survive the call.
- Persistent data ownership was audited end to end:
  - `accessibility_projection_from_snapshot` clones root and node
    label/description/value/text-run lengths and children into its
    `projection.allocator` (`context.allocator`); `apply_update` clones working
    nodes and changed delta nodes into the same persistent allocator.
  - AccessKit node setters copy string bytes (`*_with_length` C ABI), and
    `tree_update_push_node` transfers owned node handles to the update. The
    ownership test also destroys the runtime, then builds an AccessKit node from
    the persistent projection and compares its copied label.

### Early-return and failure-path coverage map

| `native_accessibility_sync` return path | Coverage |
| --- | --- |
| `host == nil || rt == nil || host.mutex == nil` (before arena) | `test_native_accessibility_sync_early_returns_do_not_leak` |
| `!host.active` before snapshot (before arena) | `test_native_accessibility_sync_early_returns_do_not_leak` (after shutdown) |
| `!plan.required` (before arena) | `test_native_accessibility_sync_plan_idle_returns_without_allocating` |
| `scratch.arena == nil` allocation failure (no owned allocation exists) | Guard path; destructive fail-injection is not needed because nothing is owned yet |
| `snapshot.revision != revision` | `test_native_accessibility_sync_revision_mismatch_releases_arena` (allocator hook advances revision during arena creation) |
| `!host.active` after snapshot | `test_native_accessibility_sync_deactivation_during_snapshot_releases_arena` |
| Initial `accessibility_projection_from_snapshot` failure | `test_native_accessibility_sync_initial_projection_failure_releases_arena` |
| `update.requires_snapshot` rebuild failure | `test_native_accessibility_sync_full_snapshot_failure_releases_arena` |
| Incremental `accessibility_projection_apply_update` -> `Requires_Snapshot` fallback failure | `test_native_accessibility_sync_incremental_fallback_failure_releases_arena` |
| Normal return (`host_revision == revision`) | repeated-sync, ownership, multi-window/activation-cycle tests; `defer` destroys the arena after projection/update-consumption |

## Host temporary-allocator audit

Scope: production host/native code (`host/sdl3/**`, `host/plugin/**`,
`host/menus/**`, `host/fonts/**`, `host/stale_check/**`, `host/web/**`,
`native/sdl_gpu/**`). Classification:
- **Fixed leak**: allocation on the thread temporary allocator that accumulated
  across repeated calls; changed to explicit ownership/free or an owned scoped
  arena.
- **Caller-owned scratch**: the API accepts a scratch allocator; production
  callers pass a host frame scratch arena reset at the frame boundary (no
  ambient thread-temp dependency on the live path). Defaults are only used by
  short-lived validation/tests, or still name `context.temp_allocator` because
  the contract is caller-supplied scratch.
- **Test/fixture only**: diagnostic/validation code not part of the live host
  loop.

| Location | Classification | Action |
| --- | --- | --- |
| `host/sdl3/accessibility/accesskit.odin:561` `native_accessibility_sync` | Fixed leak (unbounded per sync; the #313 bug) | Option A owned per-sync `mem.Dynamic_Arena`; snapshot uses its allocator; deferred destroy on all exits |
| `host/sdl3/accessibility/accesskit.odin:472` `native_accessibility_prepare_platform` (Darwin) | Fixed startup allocation on temp | Explicit `context.allocator` + delete after AccessKit class registration |
| `host/sdl3/window_service.odin:104` `sdl3_webgpu_window_set_title` | Fixed leak (per title request) | Explicit clone/free with `context.allocator` |
| `host/sdl3/window_service.odin:212` `sdl3_webgpu_window_create_pending` | Fixed leak (per window create) | Explicit clone/free; SDL copies title |
| `host/sdl3/run.odin:774` `sdl3_webgpu_run` title | Fixed startup allocation | Explicit clone/free |
| `host/sdl3/dialogs/dialogs.odin:451-467` `ShowSimpleMessageBox`, `ShowMessageBox` | Fixed leak (per modal dialog) | Explicit allocator and cleanup defers for title, message, button array, and every button string on all paths |
| `host/sdl3/file_drag/file_drag_windows.odin:390` `windows_file_drag_object_create` | Fixed leak (per drag-out) | Explicit `context.allocator` clone, freed after OLE object copies to `CoTaskMem` |
| `host/sdl3/diagnostics.odin:516,522,564,568` capture path strings (`fmt.tprintf`) | Fixed manual-capture allocation | `fmt.aprintf(..., context.allocator)` + deferred delete |
| `host/menus/chrome_windows.odin:942-944` `win32_chrome_frame_hit_test` | Fixed leak (per hit test / pointer message) | Explicit labels slice allocator + delete |
| `host/menus/adapter_darwin.odin:54-56` `darwin_menu_string` | Fixed leak (menu build/refresh) | Explicit `context.allocator`, freed after `NSString` copies |
| `host/menus/adapter_darwin.odin:115` `darwin_menu_key_string` | Fixed leak (returned temp string never freed) | Explicit allocator; callers free; missing key release on failure also fixed |
| `host/menus/adapter_windows.odin` menu labels/accelerators (`fmt.tprintf`) | Fixed leak (menu rebuild/rebind) | Allocated on `state.allocator`, freed after `utf8_to_utf16`; helper takes allocator |
| `host/menus/adapter_windows.odin:413,419` `native_menu_adapter_chrome_paint` default | Caller-owned scratch | Production `host/sdl3/application.odin` passes the hosted runtime scratch allocator; default only used by tests |
| `host/menus/adapter_linux.odin:49`, `host/menus/chrome_darwin.odin:501` chrome paint defaults | No allocation | Returns nil |
| `host/plugin/plugin_windows.odin:120` class registration | Fixed one-shot temp allocation | Explicit `context.allocator` + delete after `RegisterClassExW` |
| `host/plugin/plugin_windows.odin:633-634` editor create | Fixed leak (per editor instance) | Explicit allocator + deferred delete after `CreateWindowExW` |
| `host/plugin/plugin_unsupported.odin:27-28` Wayland env probe | Fixed leak (per capability probe) | Explicit allocator, freed per lookup |
| `host/fonts/font_bytes_windows.odin:25-31` `stable_font_path` | Fixed leak (per font open/resolve) | Explicit allocator + deferred free of root/fonts/lower/full/wide buffers |
| `host/fonts/font_bytes_posix.odin:27` `stable_font_path` | Fixed leak (per font open) | Explicit allocator cstring + deferred delete |
| `host/fonts/font_bytes.odin:23` `open_font_bytes` | Fixed leak (per font open) | Stable path allocated/freed with `context.allocator` |
| `host/fonts/fonts.odin:54` `font_data_covers` | Fixed leak (per fallback validation) | `runa.font_load`/`font_destroy` on `context.allocator` so frees are real |
| `host/fonts/fonts_windows.odin:168,184` DirectWrite UTF-16 helpers; `:316,359,362` local path/UTF-16 | Fixed leak (per DirectWrite mapping/probe) | Explicit allocator + deferred deletes; `win32_dwrite_local_path` takes allocator |
| `host/fonts/fonts_linux.odin:84,95,112,114,115,123,148` Fontconfig/env | Fixed leak (per fallback resolve/candidate list) | Allocator-owned clone/process outputs; languages passed to caller and freed |
| `host/fonts/fallback_candidates.odin:164,173,175,334` list/languages/inventory | Fixed leak (per runtime lifecycle) | Candidate list and languages allocated from state/passed allocator and freed after cloning; `find` callback takes allocator; color inventory uses runtime allocator |
| `host/fonts/fonts_darwin.odin:20` preferred languages default | Caller-owned scratch | `platform_fallback_candidates` passes explicit allocator and frees each language |
| `host/stale_check/stale_check.odin:82,94` | Fixed debug leak | Explicit allocator + deferred free of report/event strings |
| `host/web/accessibility_dom.odin:115-222,432,467,487-491` sync/payload/event temp | Fixed leak (per sync and per mirrored event) | `Browser_Scratch` owned arena; `browser_accessibility_sync`, unavailable path, input/commit/selection/text-position scopes redirect temp inside the arena and destroy it; persistent bindings still clone with `accessibility.allocator` |
| `host/web/accessibility.odin:103,220,221` semantic DOM ID formatting (`fmt.tprintf`) | Fixed at sync boundary | Allocations occur inside the sync/event `Browser_Scratch`; persistent binding copies use `accessibility.allocator` |
| `host/web/scratch.odin` (new) | Fix infrastructure | Owned `Browser_Scratch` dynamic arena + `browser_evaluate_format` heap format/evaluate/free helper |
| `host/web/browser_input.odin:209` text value buffer | Fixed leak (per input/composition event) | Owned `Browser_Scratch` scope in `browser_input_text_input` and `browser_input_composition_end` |
| `host/web/browser_input.odin:335-337`, `host/web/mirror_input.odin:231-232` style strings | Fixed `fmt.tprintf` leak per caret move | Stack `[32]byte` + `fmt.bprintf` |
| `host/web/key_mapping.odin:327` `browser_platform_from_string` | Fixed leak (startup/tests) | Explicit allocator + delete |
| `host/web/dom_scripts.odin:8,17`, `host/web/webgpu_run.odin:125` | Fixed script/selector formatting | Explicit allocator + caller free |
| `host/web/clipboard.odin:65,86` | Fixed per-request script formatting | `browser_evaluate_format` |
| `host/web/mirror_input.odin` DOM-key/root-key event handlers | Fixed leak (per mirrored key/composition event) | Owned `Browser_Scratch` scope in each handler; nested helper scopes independent |
| `native/sdl_gpu/main.odin:88` window title | Fixed startup allocation | Explicit clone/free |
| `native/sdl_gpu/secondary_window_host.odin:140,193` titles | Fixed leak (per title change/window create) | Explicit clone/free |
| `native/sdl_gpu/appearance_preferences_windows.odin:189` WinRT class name | Fixed leak (per window init) | Explicit UTF-16 allocation + delete after `WindowsCreateString` |
| `native/sdl_gpu/appearance_preferences_darwin.odin:53-55` selector lookup | Fixed leak (per appearance refresh) | Explicit cstring allocator + free |
| `native/sdl_gpu/menus_windows.odin:442-444` frame hit test labels | Fixed leak (per pointer message) | Explicit allocator + delete |
| `native/sdl_gpu/menus_windows.odin:208,1447` menu labels (`fmt.tprintf`) | Fixed leak (menu rebuild/rebind) | `state.allocator` allocation + free after wide conversion |
| `native/sdl_gpu/menus_darwin.odin:36-38,94` menu strings/keys | Fixed leak (menu build/refresh) | Explicit allocator; callers free keys; missing key release fixed |
| `native/sdl_gpu/presentation.odin:252` public `Sdl_GPU_Presenter` encode omitted scratch | Fixed leak (per encoded frame) | Presenter owns `Native_Host_Scratch`: make at create, reset before encode, pass to `draw_display_list`, destroy at release |
| `native/sdl_gpu/text.odin:429,541`, `native/sdl_gpu/gpu_frame.odin:107`, `native/sdl_gpu/inspector_overlay.odin:189` default scratch | Caller-owned scratch | Production `application_loop` / `window_host` / `secondary_window_host` / `render_capture` callers pass `Native_Host_Scratch` or runtime scratch |
| `native/sdl_gpu/render_capture.odin:35` default scratch | Caller-owned scratch | Primary diagnostic capture now passes `host_scratch.allocator`; secondary already passes `child.host_scratch.allocator` |
| `native/sdl_gpu/surface.odin:159,212` | Test/fixture only | `native_surface_geometry_self_test` validation path; not a live host loop |
| `native/sdl_gpu/application_loop.odin:1227,1233`, `native/sdl_gpu/window_diagnostics.odin:117,121,123` capture paths | Fixed manual-capture formatting | `fmt.aprintf(..., context.allocator)` + deferred delete |
| `native/sdl_gpu` validation/diagnostic fixtures (`wx_reference`, `*_validation`, fixtures, postmortem, observability error strings) | Test/fixture/error path | Left as validation-only scratch; no live per-frame host path |

### Residual observation (not a host leak)

The native probe reports `temp_used = 34,536` bytes after 400 semantic revisions
on the fixed build, versus `561,770,315` bytes on the old build. The fixed
residual grows about 86 B/revision from runtime trace-reason `fmt.tprintf`
formatting in layout/measure trace recording (outside the host temp-allocator
scope of this issue); it is recorded here so the bounded result is not
overstated as literally zero. The runtime persistent-byte oracle stays identical
between old and fixed builds.

## Regression tests

`host/sdl3/accessibility/accesskit_sync_arena_test.odin` adds:

- `test_native_accessibility_sync_does_not_touch_thread_temp_allocator`:
  Models the thread temp allocator with a growing `mem.Dynamic_Arena` wrapped by
  a tracking allocator, allocates an unrelated sentinel there, then runs 16
  syncs over a 48-node/1 KiB fixture. Asserts zero new allocations and zero
  byte growth on the ambient temporary arena and verifies the sentinel bytes are
  untouched. **This fails against the previous implementation**: with the old
  line restored, cycle 0 reports `145` ambient allocations and `167,307` bytes
  (cycle 15 reports `2,675,937` bytes instead of 128), then passes after the
  fix.
- `test_native_accessibility_sync_repeated_updates_bound_owned_memory`:
  64 cycles of semantic revisions plus geometry-forced full passes; tracked
  live bytes return exactly to the warmup baseline each cycle, runtime
  `persistent_requested_bytes_live` is stable after the first revision, and the
  transient high-water mark stays within the bounded 1 MiB window.
- `test_native_accessibility_projection_owns_copied_data_after_snapshot_and_runtime`:
  Destroys the runtime after sync and verifies the persistent projection still
  owns label/description/value; then builds an AccessKit node and checks the
  label copy.
- `test_native_accessibility_sync_early_returns_do_not_leak`,
  `...plan_idle_returns_without_allocating`,
  `...revision_mismatch_releases_arena`,
  `...deactivation_during_snapshot_releases_arena`,
  `...initial_projection_failure_releases_arena`,
  `...full_snapshot_failure_releases_arena`,
  `...incremental_fallback_failure_releases_arena`: Cover every return path in
  the coverage map above and assert tracked memory returns to the host baseline.
- `test_native_accessibility_sync_multiple_windows_and_activation_cycles`:
  Two independent window hosts/runtimes sync over 32 cycles with strict
  per-window baselines, verify projections do not cross-contaminate, destroy one
  window host independently, shut down a host (sync rejected), and reattach a
  fresh host to an existing runtime.

Test result: `host/sdl3/accessibility` 39/39 passed. Full repository
`tools\test.ps1 -Odin C:\odin\odin.exe` passed: runtime 752, host/fonts 31,
host/sdl3 19, host/sdl3/accessibility 39, host/menus 10, host/plugin 12,
host/plugin/accessibility 1, host/web 26, native/sdl_gpu 193, testui 130, ui
119, plus examples/theme/restoration and WASM package/lifetime checks. AccessKit
ABI contract, static/shared consumer smoke, and UIA checks also passed.

## Native probe: before and after

Fixture: `tests/fixtures/issue313_accessibility_memory/main.odin`. It runs on the
native SDL_GPU host with the AccessKit adapter enabled, retains a stationary
1.4 MB semantic value, and advances one small semantic node per 16.7 ms tick to
force a new semantic revision and accessibility snapshot each cycle.

Environment: Windows 10 Home 10.0.19045, NVIDIA GeForce RTX 2080 SUPER (driver
32.0.15.9597), real SDL_GPU Direct3D 12 device, Odin `dev-2026-11-nightly:08539cd`.
Build command (old binary was built by temporarily restoring the pre-fix
`semantic_snapshot(rt, context.temp_allocator)` line and rebuilding the same
source):

```powershell
. .\tools\common.ps1
$ak = Get-AlicornAccessKit -Odin C:\odin\odin.exe
& C:\odin\odin.exe build tests\fixtures\issue313_accessibility_memory `
  "-collection:alicorn=$PWD" @($ak.CompilerArguments) `
  -out:out\issue313_probe_new\issue313_probe.exe
Copy-Item (Join-Path (Split-Path -Parent C:\odin\odin.exe) 'vendor\sdl3\SDL3.dll') `
  out\issue313_probe_new\SDL3.dll -Force
```

Each run: `issue313_probe.exe --cycles=400`; `PrivateMemorySize64` sampled every
50 ms via PowerShell `Start-Process`/`Refresh`, plus the fixture's own Odin
`base:runtime` default temp-arena counters and runtime persistent oracle.

| Measurement | Pre-fix | With owned sync arena |
| --- | ---: | ---: |
| `temp_used` at baseline (cycle 0) | 1,402,167 B | 1,336 B |
| `temp_used` at cycle 400 | 561,770,315 B | 34,536 B |
| `temp_capacity` at cycle 400 | 843,055,104 B (804 MiB) | 4,194,304 B (4 MiB) |
| `persistent_requested_bytes_live` at cycle 0 → 400 | 2,960,000 → 3,212,183 B | 2,960,000 → 3,212,183 B |
| Process private bytes at 1.5 s | 267.3 MB | 163.4 MB |
| Process private bytes at 4.0 s | 556.3 MB | 163.4 MB |
| Peak private bytes during run | 961.7 MB | 166.0 MB |
| Final sampled private bytes before exit | 816.9 MB | 106.5 MB |

The old process grows linearly with typed semantic revisions; the fixed process
is flat in committed private bytes and flat in the Odin persistent-byte oracle.
The 400-revision delta on the old build is ~804 MiB of temporary-arena capacity.

## Integration note

This makes Scratchpad's application-side workaround (resetting the host-owned
thread temporary arena per description pass in its local branch) unnecessary.
No Scratchpad files were touched here; Scratchpad should remove that reset after
integrating this branch, per the founder's integration order.
