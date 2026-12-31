# WebGPU toolchain

This document began as the narrow Phase 0 feasibility pairing. Its compiler
pin now follows Alicorn's project-wide baseline. On the experimental
`experimental/webgpu-default` branch, native `ui.run` and `testui/capture` use
this WebGPU toolchain by default, so wgpu-native is a standard native build
dependency. SDL_GPU remains an explicit development override
(`-define:ALICORN_RENDERER=sdl_gpu` / `--renderer=sdl-gpu`), though Odin's
`vendor:wgpu` package files still need to be present in the SDK because
`alicorn:ui` imports the default WebGPU host.

## Pinned pair

- Odin compiler baseline: official `dev-2026-12` release, reporting
  `dev-2026-12-nightly:709b1cf` (Windows CI via `laytan/setup-odin`; macOS
  arm64 and Linux x64 via the verified bootstrap scripts).
- Official Windows x64 compiler archive:
  [`odin-windows-amd64-dev-2026-12.zip`](https://github.com/odin-lang/Odin/releases/tag/dev-2026-12),
  SHA-256 `d2eb99e47200927217e45a7be8de807178bf635111ff43041795290fa2ddaea8`.
  This archive was downloaded and hash-verified locally on 2026-12-03, then
  installed side-by-side under `out/`; the existing `C:\odin` installation was
  not replaced.
- Odin `vendor:wgpu`/`vendor:wgpu/sdl3glue`: binding revision shipped with that
  compiler; its package documentation identifies wgpu-native `v29.0.1.1`.
- Native WebGPU implementation: wgpu-native `v29.0.1.1`, release commit
  `6aed50955d934ac36049ba8d002034841633ae02`.
- WASM target: `js_wasm32`; callbacks require
  `-extra-linker-flags:"--export-table"`.
- WASM linker: Odin invokes `wasm-ld`; the macOS official SDK archive omits it.
  Install Homebrew `lld` and put `$(brew --prefix lld)/bin` on `PATH` before
  building the browser target. The macOS foundation workflow does this
  explicitly and logs the linker version.
- Native platform integration: Odin `vendor:sdl3` plus
  `vendor:wgpu/sdl3glue`. SDL3 remains the window/input host.
- Linux x64 CI compiler: the official `dev-2026-12` archive, SHA-256
  `ba6a84b22abf05827792352b859a573ddca5c25c7fd1743ca9194609b11fec01`,
  installed by `tools/setup_linux_odin.sh` and checked for version
  `dev-2026-12-nightly:709b1cf`.
- Browser CI automation: Playwright `1.65.2`. The browser workflow installs
  this exact package version; its Chromium install is therefore tied to the
  corresponding Playwright browser revision rather than a moving `latest`.
  The 2026-12-03 hosted run used Chromium revision `1255` / Chrome for Testing
  `159.0.8154.6`.

Official package documentation says wgpu-native supplies native platforms and
Odin's WGPU JS wrapper calls browser WebGPU on WASM. It lists `js_wasm32` and
`js_wasm64p32`; this fixture starts with `js_wasm32`. The official SDL3 triangle
example uses one shared renderer module with compile-time-specific SDL and web
surface hosts. Its perpetual example frame loop is not adopted: this project
must schedule only dirty or animated frames.

## Local Windows x64 artifact evidence

The installed binding's static library and shared runtime were hashed locally:

| File | SHA-256 |
| --- | --- |
| `wgpu_native.lib` | `C47ED51546823C02C6D33E24A58E62E0535442CA1897A17D2305B2E55DF35729` |
| `wgpu_native.dll` | `5E26249C40DCDAC43F5ADCA3195FCF40E4EC6C67472B38510165F411FCC198E7` |

Location:
`C:\odin\vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release\lib\`.

The Windows compiler installed locally is x64. The Odin release page also
publishes Linux builds; the macOS and Linux CI jobs use separate official
archives with recorded version/hash checks. No macOS/Linux native SDK is
installed in this Windows environment. Package formats, code-signing and
redistribution still require platform-specific verification before support is
claimed.

The pinned release contains native archives for the current Odin binding's
desktop architecture selectors. The [official asset manifest](https://github.com/gfx-rs/wgpu-native/releases/expanded_assets/v29.0.1.1)
publishes these SHA-256 values for download verification. Non-Windows archives
have not been downloaded or verified locally; availability does not establish
successful linking or runtime behavior on the corresponding machines. Alicorn's
supported OS/architecture matrix is not yet explicitly declared, so this table
records binding/package coverage rather than a project support commitment.

The macOS arm64 foundation workflow downloads the exact release archive and
checks its SHA-256 with `tools/setup_macos_wgpu_native.sh` before installing it
under Odin's `vendor/wgpu/lib` tree. Getting Started and the consumer guide now
require that step for default native builds; the native packaging workflow uses
the same bootstrap and bundles the runtime in the standard package. The hosted
native build, Metal readback, resize, and patched explicit-destroy callback
probes have passed. This is hosted macOS arm64 evidence; it does not replace a
maintainer-run Metal session.
The Linux x64 WebGPU workflow similarly verifies the official wgpu-native
archive and exercises the native X11 surface through Xvfb with Mesa lavapipe.
That is software Vulkan evidence, not physical-GPU or Wayland validation.
The experimental default branch keeps the capability check
`tools/test_sdl_gpu_without_wgpu_native.ps1` for the explicit SDL_GPU override
(hiding the shared runtime and import library while leaving the static
`vendor:wgpu` package files in place). Building `alicorn:ui` still requires the
Odin SDK's `vendor:wgpu` package files; a renderer collection/file-path split is
recorded as a migration backlog item.

| Desktop target | Odin binding selection | Official release asset | SHA-256 | Observed validation |
| --- | --- | --- | --- | --- |
| Windows x64 MSVC | `.Windows` + `.amd64` → `x86_64-msvc` | `wgpu-windows-x86_64-msvc-release.zip` | `7e67d7445c42aeb85e30f88930fd8d7d83ee769e3390aeb1ada75ebf3cf78132` | Installed Odin package; patched static build and D3D12 probes passed |
| macOS arm64 | `.Darwin` + `.arm64` → `aarch64` | `wgpu-macos-aarch64-release.zip` | `a5797a37b1adf720bcd5dcffb291edbbd5b7b14be0a3874c28e6393a655a7a3e` | Hosted arm64 CI hash-verified the archive; native/JS, Metal readback/resize, and patched explicit-destroy callbacks passed on [`cde2f08`](https://github.com/samanshaiza004/alicorn/actions/runs/43756274305); no maintainer-local Mac validation |
| macOS x64 | `.Darwin` + `.amd64` → `x86_64` | `wgpu-macos-x86_64-release.zip` | `8e2f7378548ddd0e2cf21e7d864dda46e953f0af724855a33778b85ead206d41` | Not installed or run here |
| Linux arm64 | `.Linux` + `.arm64` → `aarch64` | `wgpu-linux-aarch64-release.zip` | `015fcdf1dbae82e614a783cc38017e5399ae0927a889fe9b69c9b664bc61b47a` | Not installed or run here |
| Linux x64 | `.Linux` + `.amd64` → `x86_64` | `wgpu-linux-x86_64-release.zip` | `95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a` | Hosted Ubuntu 26.04 Xvfb/llvmpipe native readback and resize passed; browser fixture built; no physical GPU or Wayland claim |

The release also publishes Windows ARM64 and i686 archives, but the current
Odin `vendor:wgpu` Windows selector only names `x86_64` for `.amd64` and
`.i386`, and rejects other architectures. Windows ARM64 is therefore not a
supported build target through this binding as currently shipped; the `.i386`
mapping appears inconsistent with the x86_64 archive and is not treated as
32-bit support. If either target becomes part of Alicorn's support matrix, the
binding/package selection needs a separate verified correction.

Reacquire only from the immutable
[wgpu-native v29.0.1.1 release](https://github.com/gfx-rs/wgpu-native/releases/tag/v29.0.1.1)
and verify the selected archive digest before extracting. The Odin bindings are
version-coupled to this release; do not update the binary independently.

## Binding issue and feasibility constraint

Odin issue [#8174](https://github.com/odin-lang/Odin/issues/8174) reports that
`vendor/wgpu/wgpu.js` offsets `DeviceDescriptor.requiredLimits` by eight bytes
before decoding its `Limits` value. The issue was open when audited. Until a
fixed binding is pinned and proven, the browser fixture requests default limits
(`requiredLimits = nil`) and does not depend on custom requested limits. Adapter
limits may still be queried and logged. This is a scoped feasibility workaround,
not permission to weaken the production device requirements.

The WebGPU bindings expose async adapter/device requests, async buffer mapping,
`QueueOnSubmittedWorkDone`, surface configuration/acquisition, queue
uploads/submission, and WGPU JS callbacks. The shared feasibility fixture has
verified asynchronous offscreen readback, nonzero-offset partial vertex-buffer
updates, WGSL uniform-buffer layout/binding, and queue-completion callbacks on
Windows native and browser WebGPU. Browser pixel-probe results are exposed in
the page's accessible live status as well as the developer console. Its opt-in
`DeviceDestroy` test
delivered the callback in browser WebGPU. The unmodified pinned native library
did not deliver it on Windows; a local patch to the same pinned source now
passes the native probes described below.

The Odin package already exposes the native-only `wgpu.DevicePoll` wrapper;
`InstanceProcessEvents` is also available. The SDL fixture calls both while
async work is pending, without busy waiting. Its opt-in destroy is deferred
until outside the map callback. On the unmodified Windows D3D12 binary, both a
full readback scenario and a zero-resource/zero-submission destroy scenario
failed to deliver the callback. The minimal scenario was tested with both
`AllowProcessEvents` and `AllowSpontaneous`; a blocking poll returned
`queue_empty=true`, and normal release completed without the callback. The
browser delivered `Destroyed` for the same fixture.

This was traced to the pinned wgpu-native C API source rather than an
unresolved Odin symbol: `wgpuAdapterRequestDevice` stored the C callback in its
error sink but did not register a wgpu-core lost closure, while
`wgpuDeviceDestroy` only calls `context.device_destroy`. Core poll-time destroy
notification is driven through that separate closure. The checked-in patch
[`dependencies/patches/wgpu-native-v29.0.1.1-device-lost-callback.patch`](patches/wgpu-native-v29.0.1.1-device-lost-callback.patch)
adds that registration and dispatches the one-shot callback outside the
error-sink mutex. It passed Windows D3D12 probes in both callback modes, plus a
probe that releases the device wrapper before polling (callback received with
`device_handle_present=false`), plus full offscreen readback followed by
destroy and clean fixture teardown. See
the [Windows patch validation record](../docs/validation/webgpu-device-loss-callback-patch-windows-2026-11-15.md)
for the exact build and repro commands. The patch SHA-256 is
`AE569A401C4014B96567F7BF459DF938ECAE96174C2C39E94336D86AE9243D5E`; the
validated `wgpu_native.lib` SHA-256 is
`B1E2660E4FB71FB77566D9997FB8D71BC029B4147F85002B7892E8171C19010B`. The
unmodified Odin binary still has the issue; the patch is not upstreamed. See the pinned
[native device request](https://github.com/gfx-rs/wgpu-native/blob/v29.0.1.1/src/lib.rs#L767-L827),
[native destroy function](https://github.com/gfx-rs/wgpu-native/blob/v29.0.1/src/lib.rs#L2399-L2406),
and [core closure/poll path](https://github.com/gfx-rs/wgpu/blob/v29.0.1/wgpu-core/src/device/global.rs#L1847-L1879).
This source finding explains why polling, callback mode, and an empty queue
didn't fix the original binary. No upstream report has been filed.

### Native error routing after device loss (2026-11-17)

The lost-callback registration patch does not by itself prevent every native
loss path from aborting. In wgpu-native v29.0.1.1,
`wgpuQueueSubmit` and `wgpuSurfaceGetCurrentTexture` route returned core errors
through `handle_error_fatal`. The checked-in
[`device-loss-routing` patch](patches/wgpu-native-v29.0.1.1-device-loss-routing.patch)
adapts [wgpu-native PR #641](https://github.com/gfx-rs/wgpu-native/pull/641)
to this pinned release. It sends those errors to the configured error sink and
returns `.Error` plus a null texture for surface acquisition.

The native D3D12 regression intentionally destroys a device, then submits a
valid pre-destroy empty command buffer and acquires from its configured
surface. On Windows x64 / NVIDIA RTX 2080 SUPER, both errors reached the
uncaptured-error callback, queue submission returned, surface acquisition
returned `.Error`, the one-shot `Destroyed` callback arrived, and teardown
completed. See the [Windows error-routing validation record](../docs/validation/webgpu-native-error-routing-windows-2026-11-17.md).

This test also established that wgpu-native's default uncaptured-error handler
panics if no C callback is installed. Both Alicorn WebGPU hosts now register a
logging callback; the dedicated device-lost callback remains the sole owner of
recovery state transitions. This prevents an uncaptured error from invoking
the default panic, but does not make every error recoverable.

The patch covers only queue submission and surface texture acquisition. Other
native C API operations may still use the fatal path, and the Odin SDK's
installed library remains unmodified. The patch has not been integrated into
the supported dependency bootstrap. The macOS native validation script now
applies both patches and runs this regression. Hosted macOS CI builds the probes
but does not run them. Neither this probe nor explicit-destroy callbacks establish genuine
driver/OS loss or successful recovery.

### Native AccessKit linkage

When a native executable links both the pinned AccessKit C static library and
Odin's static wgpu-native library, the link fails because both Rust runtimes
define `rust_eh_personality`. Windows now has two verified linkage choices for
WebGPU consumers:

- Shared wgpu-native with static AccessKit, the default for
  `tools/build_examples.ps1` and native Hosted_Runtime fixtures. The package
  includes Odin's hash-checked `wgpu_native.dll` and the SDL3 runtime DLL.
- Static wgpu-native with shared AccessKit. The executable links the pinned
  `accesskit.lib` import library and packages the matching `accesskit.dll`, so
  the two Rust runtimes remain in separate PE images. Both come from the
  binding's `bootstrap.ps1 -Linkage Shared`. Build and package Example
  16 with
  `tools/build_native_release.ps1 -WebGPU -SDLLinkage Shared -WgpuLinkage Static -AccessKitLinkage Shared`.

The second mode was built and launched from an empty working directory on
Windows x86-64 with Odin `dev-2026-11-nightly:08539cd`, the hash-checked
wgpu-native v29.0.1.1 static library, AccessKit C 0.23.1, SDL3, and an NVIDIA
RTX 2080 SUPER on D3D12. The package audit found `SDL3.dll` and `accesskit.dll`
as bundled dependencies, no `wgpu_native.dll`, and `VCRUNTIME140.dll` as an
installed prerequisite. This is physical local hardware evidence, not clean
machine installation evidence. Hosted Windows CI builds and audits the same package
without running it on a GPU.
Static wgpu-native plus static AccessKit remains unsupported. The native SDL_GPU
consumers continue using their existing link mode.

On macOS, ld64 rejects the duplicate even for binaries that only import the
accessibility host indirectly. `tools/common.sh` therefore defaults native
builds to `-define:WGPU_SHARED=true` and embeds an absolute `-Wl,-rpath` to the
installed `libwgpu_native.dylib`. The default `--webgpu` package mode bundles
that dylib into `Contents/Frameworks`, rewrites its dependency to a
bundle-relative name, and verifies first presentation.

The release helper now also supports
`--webgpu --wgpu-linkage static --accesskit-linkage shared`. It builds the
pinned Odin AccessKit binding with `-define:ACCESSKIT_SHARED=true`, which makes
its Darwin import name the C release's shared `libaccesskit.dylib`, and takes
that library's directory and file from the binding's
`bootstrap.sh --shared`. The package bundles AccessKit, checks that the executable has no
`libwgpu_native.dylib` dependency, records the static library checksum, and
requires an adapter plus a presented frame. This mode addresses the same Rust
runtime collision without adding a second renderer or changing the ordinary
native build defaults. Hosted macOS CI builds, audits and launches this package; that
is not physical Metal or clean-machine evidence. Other
platform runtime linkage and redistribution behavior remain unverified.

### wgpu-native package notices and provenance

The native dependency is pinned to wgpu-native `v29.0.1.1`, source commit
`6aed50955d934ac36049ba8d002034841633ae02`. That source declares `MIT OR
Apache-2.0` and carries the corresponding upstream `LICENSE.MIT` and
`LICENSE.APACHE` files. Their pinned copies live under
`dependencies/licenses/wgpu-native-v29.0.1.1/` and are required inputs to both
Windows and macOS WebGPU packaging. Packages include the two notices beside
the Windows executable or in the macOS app's `Contents/Resources`.

The package manifest records the wgpu-native version, source revision, linkage
mode, the runtime/library artifact checksum, and each included notice's path
and checksum. Shared packages also record the bundled runtime path and hash;
static packages identify the hashed linker archive without copying that build
input into the app. This records and ships the direct wgpu-native project
notices; it is not a complete license inventory for every transitive Rust
crate, SDL component, platform SDK, or driver dependency.

A related, separate wgpu-core issue is [#9579](https://github.com/gfx-rs/wgpu/issues/9579),
which remains open as of 2026-11-15. In the pinned v29.0.1 source, explicit
destroy marks the device invalid at the start, while the device-lost closure
and GPU-resource release are queued until maintenance observes an empty queue;
the v30.0.2 source retains the same queue-empty condition. The WebGPU spec
change in [gpuweb PR #4903](https://github.com/gpuweb/gpuweb/pull/4903) removed
the intermediate `destroy started` state and described waiting for outstanding
work before loss as unobservable. The local C-wrapper patch only registers and
dispatches the existing core closure; it does not change this queue-drain
policy. Our no-pending-work probes do not resolve #9579, emulate driver loss,
or prove recovery.

The Windows patch build used the release checkout's Rust channel `1.93`, Cargo
lockfile, LLVM 23.1.5 for bindgen, and `WGPU_NATIVE_VERSION=29.0.1.1` for Odin's
runtime version guard. It used `--no-default-features --features wgsl,dx12`;
equivalent patched Metal and Vulkan builds have not been compiled or tested.
Pending-callback shutdown safety beyond this explicit-destroy fixture, resource
retirement, and real device recovery remain unproven.

The JS wrapper reports `InstanceProcessEvents` as unimplemented, while browser
async completion uses promises/event-loop callbacks; the browser destruction
callback did arrive in the test. Browser pending-callback shutdown safety,
resource retirement, and actual recovery remain unproven.

### Odin browser one-shot callback correction (2026-11-16)

The Odin `dev-2026-11-nightly:08539cd` WGPU JS bridge contains eight
one-shot async callback chains shaped as `.catch(error).then(success)`. A
rejected promise runs the error handler, then `catch()` converts that rejection
to a fulfilled promise and the following `then()` also runs the success
handler. For queue completion this can call Alicorn's queue callback twice and
free its callback context twice; adapter/device bootstrap and the other affected
callbacks also receive contradictory outcomes. The local
`C:\odin\vendor\wgpu\wgpu.js` SHA-256 is
`B472D1EC21D204D73E52C5F29C5F638E3B308D1F71C288A184D52AB1719390CE`.

`tools/patch_odin_wgpu_js.js` changes those chains to `.then(success, error)`
on the generated browser copy only. It requires all eight expected patterns
and fails the build if the installed Odin SDK changes shape, so it neither
modifies the SDK nor silently accepts a drifted binding. Both browser build
scripts apply it after copying the upstream file. The regression
`tools/test_odin_wgpu_js_patch.js` exercises success and rejection and proves
exactly one callback per outcome. Browser fixture builds now require Node.js
to apply this small compatibility patch.

This is a local workaround, not an upstream Odin fix. The controlled Promise
regression does not simulate browser driver loss; genuine loss, callback
retirement, and resource recovery remain separate Phase 0/3 acceptance work.

## Patch pins

The three local wgpu-native patches are pinned by content. They apply in this
order to the unmodified `v29.0.1.1` commit
`6aed50955d934ac36049ba8d002034841633ae02`, and are applied only by the
documented runbooks (there is no automatic dependency bootstrap for them):

| Patch | SHA-256 |
| --- | --- |
| `dependencies/patches/wgpu-native-v29.0.1.1-device-lost-callback.patch` | `AE569A401C4014B96567F7BF459DF938ECAE96174C2C39E94336D86AE9243D5E` |
| `dependencies/patches/wgpu-native-v29.0.1.1-device-loss-routing.patch` | `81AB7D4F69A17F02FA7D9333E928C735BA0D5887EAE9EB9ED68E161C86D474F5` |
| `dependencies/patches/wgpu-native-v29.0.1.1-test-remove-d3d12-device.patch` | `22CBD1A12355A1DA317EAE1BA636283FF9B4E4EEDD26215184FE1BE5366871AF` |

Verify before applying:

```powershell
Get-FileHash dependencies\patches\*.patch -Algorithm SHA256
```

The `test-remove-d3d12-device` patch adds a validation-only export. It is never
part of a production build: Alicorn references it only through the
`ALICORN_WEBGPU_TEST_D3D12_REMOVE_DEVICE` define (default `false`) and a runtime
`dynlib` lookup, so default binaries contain no native-device accessor.

`wgpu-native-v29.0.1.1-memory-hints.patch` (upstream
[#619](https://github.com/gfx-rs/wgpu-native/pull/619)) is not part of that
sequence. Its pin is
`EE666A1AA04BFC32D9D640A1ECFD95DC06546686DF8117F6F78289E4A88EE5F7`; the
[memory hints record](../docs/research/issue-292-wgpu-memory-hints.md) has its
build recipe. `tools/build_wgpu_native.ps1 -MemoryHints` /
`tools/build_wgpu_native.sh --memory-hints` may apply it after `#650` for an
optional distribution build; it remains off by default.

Upstream [#650](https://github.com/gfx-rs/wgpu-native/pull/650), unmerged on
2026-12-29, replaces the callback and routing patches and does not combine with
them. With it Alicorn recovers from ten D3D12 removals in one process; with the two
patches it aborts at the second. See the
[device-loss record](../docs/research/issue-337-device-loss.md). The minimal
patch pin is
`dependencies/patches/wgpu-native-v29.0.1.1-upstream-650.patch`, SHA-256
`F35A15407FB7CBE8AA405E536DAE3AE1EFE7C0411BC51DEF742BEB76BDF18CA2`: the
functional commit `f80985b` (`src/lib.rs`) only. PR head `f5a76d8` also carries
the changelog and sits on newer-master commits, including OpenHarmony API types
absent from `v29.0.1.1`, so taking the whole PR branch file does not compile on
this pin.

## Alicorn-built wgpu-native distribution contract

The temporary distribution contract is the checked-in pin manifest
[`dependencies/wgpu-native-dist.json`](wgpu-native-dist.json). It is the single
deterministic source of supplier, version, URL, SHA-256 and provenance data;
builds never list or discover newer upstream releases.

### Manifest schema

`schemaVersion: 1` with:

- `upstream`: `repository`, `tag` (`v29.0.1.1`), `revision`
  (`6aed50955d934ac36049ba8d002034841633ae02`).
- `release`: the GitHub Release tag `wgpu-native-overlay-v2` carrying Alicorn's
  published overlay assets under `Carnival-Science/Alicorn`. Overlay v2 adds the
  relocatable macOS dylib contract; the earlier `wgpu-native-overlay-v1` release
  remains published unchanged for existing pins.
- `resolution`: `preference: official-when-capable`,
  `requiredCapabilities: ["device-loss-650", "memory-usage"]`,
  `preferredVariant: memory-hints`, and the test override environment variable
  name `ALICORN_WGPU_NATIVE_MANIFEST`.
- `official`: `tag: v29.0.1.1`, per-capability booleans (`device-loss-650` and
  `memory-usage` are both `false` for this release), `noticeSource`, and per
  platform (`windows-x86_64`, `linux-x86_64-gnu`, `macos-aarch64`) `asset`,
  `url`, `archiveSha256`, `binary`, `binarySha256`, `sourceRevision`, `patches`,
  and `licenses`.
- `variants`: the patch-set variants:
  - `baseline`: upstream `v29.0.1.1` + PR `#650`; provides `device-loss-650`;
  - `memory-hints`: upstream `v29.0.1.1` + PR `#650` + PR `#619`; provides
    `device-loss-650` and `memory-usage` (`WGPUMemoryHints_MemoryUsage`). This
    is the preferred overlay variant, so the overlay advertises the
    MemoryUsage capability without changing the host's default allocator policy
    (that policy change remains its own reviewable commit).
- Every variant/platform entry records `status` (`published` or
  `pending-independent-verification`), `asset`, `url` (GitHub Release asset),
  `archiveSha256`, `binary`, `binarySha256`, `sourceRevision`, `patches`
  (`file` + `sha256`), `toolchain` (`rust`, `rustc`, `libclangSha256`),
  `buildFlags`, `reproducibility`, and relative `licenses` references:
  `licenses/LICENSE-APACHE.txt`, `licenses/LICENSE-MIT.txt`,
  `licenses/THIRD-PARTY-NOTICES.md` (self-contained complete notice bundle with
  every crate license text), and `licenses/notices.json`.

`tools/wgpu_native_manifest.py` creates the scaffold, validates built archives
and generates the release manifest/checksums; `tools/test_wgpu_native_distribution.py`
checks its schema, patch pins and update behaviour.

### Resolution and caching

Both bootstrap paths read the manifest and never query GitHub for a newer
release:

- Windows: `Resolve-AlicornWgpuNative` in [`tools/common.ps1`](../tools/common.ps1),
  used by `tools/build.ps1`, `tools/run.ps1`, `tools/test.ps1`,
  `tools/build_examples.ps1`, packaging and `--print-config`.
- macOS/Linux: `alicorn_wgpu_native_resolve` in
  [`tools/wgpu_native.sh`](../tools/wgpu_native.sh), used by `tools/common.sh`,
  the application helpers, `--print-config`, the packaging scripts and
  `tools/setup_{linux,macos}_wgpu_native.sh`.

Resolution order:

1. If the manifest's `official.capabilities` satisfy every
   `requiredCapabilities` entry (and the official platform pin is published),
   select `official` and use its pinned upstream archive URL and SHA-256.
2. Otherwise select the preferred `alicorn-overlay` variant and verify its
   published GitHub Release archive by `archiveSha256` and the extracted binary
   by `binarySha256`.
3. Fail closed on any missing pin, pending platform, checksum mismatch or missing
   notice. There is no silent fallback to an unverified binary or dynamic
   discovery.

Verified downloads/extractions are cached under `.deps/wgpu-native/<source>/<platform>/<archiveSha256>`
(`source` is `official-v29.0.1.1` or `overlay-<variant>`), or under
`ALICORN_CACHE_DIR/wgpu-native`. The package is staged into Odin's vendor path
with the existing layout (`vendor/wgpu/lib/wgpu-windows-x86_64-msvc-release`,
`.../wgpu-linux-x86_64-release`, `.../wgpu-macos-aarch64-release`) and writes
`alicorn-resolution.json` beside the library. A matching vendor binary/notice
set needs no network; a populated cache rebuilds offline with
`ALICORN_OFFLINE=1` (which refuses network access and explains what to cache).
Notices are propagated from the installed package into `--print-config` and
packaging (`wgpu-native-LICENSE-APACHE.txt`, `wgpu-native-LICENSE-MIT.txt`,
`wgpu-native-THIRD-PARTY-NOTICES.md`, `wgpu-native-notices.json`). Package
notice audits (`tools/wgpu_native_license_audit.py`) derive the expected
inventory from the selected manifest entry's `licenses[]` references, so the
overlay's four notices and the official release's two notices each pass their
own validation path without hard-coded lists.

On macOS the distributed `libwgpu_native.dylib` is relocatable: publication
rewrites `LC_ID_DYLIB` to `@rpath/libwgpu_native.dylib`, removes any build-root
`LC_RPATH`, fails fast on non-standard `LC_RPATH` or absolute dependencies, and
re-signs the ad-hoc Mach-O. `tools/wgpu_native_macos.sh` is shared by the
builder, `tools/setup_macos_wgpu_native.sh`, and the distribution workflow audit.

Only `tools/build_wgpu_native.ps1` / `.sh` and the distribution workflow need
Rust, Cargo and LLVM. Application developers need only Odin (plus SDL3 and the
existing AccessKit bootstrap); the wgpu-native bootstrap uses git/curl/unzip,
SHA-256 and POSIX awk/PowerShell.

### Provenance

`tools/build.ps1 -PrintConfig` and `tools/build.sh --print-config` emit a
top-level `wgpuNative` object (or `null` for SDL_GPU-only builds):

```json
{
  "supplier": "alicorn-overlay",
  "variant": "memory-hints",
  "release": "wgpu-native-overlay-v2",
  "upstreamTag": "v29.0.1.1",
  "sourceRevision": "6aed50955d934ac36049ba8d002034841633ae02",
  "patches": [
    {"file": "wgpu-native-v29.0.1.1-upstream-650.patch", "sha256": "..."},
    {"file": "wgpu-native-v29.0.1.1-memory-hints.patch", "sha256": "..."}
  ],
  "binary": "lib/wgpu_native.dll",
  "binarySha256": "...",
  "archive": {"url": "https://github.com/...", "sha256": "..."},
  "licenses": ["licenses/LICENSE-APACHE.txt", "licenses/LICENSE-MIT.txt",
               "licenses/THIRD-PARTY-NOTICES.md", "licenses/notices.json"]
}
```

`dependencies[]` entries gain `supplier` and `sourceRevision`; native packaging
(`alicorn-package.json`) records the same supplier, variant, release, source
revision, applied patches, binary SHA-256 and all shipped notices.

### Publication and upstream migration

`.github/workflows/wgpu-native-distribution.yml` builds both variants on
Windows, Linux and macOS x86_64/aarch64, uploads per-platform archives with
checksums and notices, and on `workflow_dispatch` with `publish_release=true`
generates `wgpu-native-dist.json` from the built archives and publishes the
`wgpu-native-overlay-v2` GitHub Release. Publication status and verification
results are recorded in
[docs/validation/issue-292-wgpu-distribution-contract-2026-12-30.md](../docs/validation/issue-292-wgpu-distribution-contract-2026-12-30.md)
and [docs/validation/issue-337-webgpu-default-integration-2026-12-30.md](../docs/validation/issue-337-webgpu-default-integration-2026-12-30.md).

Route back to official releases (no application changes required): publish or
point the official entry at a release whose capability gate covers
`requiredCapabilities`, pin its archive and binary SHA-256 in
`dependencies/wgpu-native-dist.json`, set `official.capabilities` to match, and
run the same regression. The bootstrap switches supplier solely from the
manifest; `ALICORN_WGPU_NATIVE_MANIFEST` with a hypothetical official entry is
used by the migration rehearsal test. The overlay is temporary, not a fork.

## Reproducible local checks

```powershell
C:\odin\odin.exe version
Get-FileHash C:\odin\vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release\lib\wgpu_native.dll -Algorithm SHA256
Get-FileHash C:\odin\vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release\lib\wgpu_native.lib -Algorithm SHA256
```

Browser build must include Odin's `core/sys/wasm/js/odin.js`, WGPU's
`vendor/wgpu/wgpu.js`, an imported WebGPU interface, and WebAssembly memory
wiring. It is served from localhost/HTTPS because WebGPU requires a secure
context. No Emscripten toolchain is part of this setup.

## Browser adapter metadata bridge (2026-11-15)

The browser feasibility fixture was executed in a real browser WebGPU session,
and its shared asynchronous offscreen readback passed all thirteen pixel
probes, including partial buffer upload, uniform-buffer binding, and a padded
256-byte row layout for a 63-pixel RGBA8 texture.
That proves the browser runtime path works; the adapter classification probe
below adds evidence about the browser's fallback flag, but is not by itself a
physical-GPU or hardware-acceleration benchmark.

Source inspection of the Odin JS bridge at
`C:\odin\vendor\wgpu\wgpu.js` has a concrete defect: its
`genericGetAdapterInfo(infoPtr, info)` reads `info.vendor`, `info.architecture`,
and related fields, while `wgpuAdapterGetInfo(adapterIdx, infoPtr)` calls it
with only `infoPtr`. The feasibility page now overrides only that imported
function, obtains the exact selected adapter from Odin's JS object manager,
passes its `adapter.info` into the existing marshaller, and logs the standard
`isFallbackAdapter` property separately. It also maps WebGPU's lowercase
`subgroupMinSize`/`subgroupMaxSize` to the spelling expected by the pinned
Odin wrapper. Native adapter queries remain unchanged. No installed Odin files
were modified; the upstream binding defect remains to be reported or fixed in
the pinned toolchain.

The local browser session reported `fallback=false`, vendor `nvidia`, and
architecture `turing`; device and description were redacted. Odin's returned
`AdapterInfo` then reported backend `WebGPU`, type `Unknown`, and the same
vendor/architecture. The actual browser runtime readback passed all thirteen
pixel probes and settled without scheduling another frame. Per the WebGPU spec,
the flag says whether the selected adapter is a fallback adapter; a false value
is not a general proof of physical-GPU acceleration. Metadata may be redacted,
and other browser implementations may not expose the flag through this binding.
The JS wrapper's `AdapterInfoFreeMembers` is a no-op; this fixture queries the
metadata once at startup, so the four allocated adapter strings are bounded
to one call for the lifetime of this page.
