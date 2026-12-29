# wgpu-native memory hints (issue #292)

Measured 2026-12-23 in Scratchpad and 2026-12-28 under stress. The question: how much memory does Scratchpad save if
wgpu-native creates its device with `MemoryHints::MemoryUsage`, and what does it
cost in speed?

## Decision

**Adopt `MemoryUsage` as the native default, from an official wgpu-native
release that contains it, and not before.** The stress runs found no crash,
error or failed recovery that the default hint does not also have. In every
short scene except rapid turnover of large images, peak private memory is about
100 to 180 MiB lower, and frame times stay within the spread between runs.

The exception is a real cost. A scene that replaces five images of up to
3000×3000 every four frames has a P95 frame interval of about 104 ms instead of
20 on Vulkan with the RTX 2080 SUPER, and 29 ms instead of 17 on D3D12. Its peak
private memory is also higher. Holding 112 MiB of images, or
releasing them once, leaves frame times unchanged. An application that streams large images should ask
for `.Performance`, which is why the choice stays in `WebGPU_Memory_Config`.

`master` and the shipped library are unchanged. The branch
`experimental/issue-292-memory-usage-default` holds the binding and the default.
The shipped library ignores the request, so merging the branch early would change
no behavior. Before the default is adopted:

1. **An official release must contain
   [#619](https://github.com/gfx-rs/wgpu-native/pull/619)**, merged on
   2026-08-14. On 2026-12-28 the latest release was still `v29.0.1.1`. The
   project is [short of maintainers](https://github.com/gfx-rs/wgpu-native/issues/657),
   so this may take a while.
2. **Repeat `stress_hint.py` on that release.** These numbers are for wgpu 29.0.3's
   allocator. A release may well bring wgpu 30 or 31.
3. **Run it on the hardware [listed below](#needs-other-hardware)**, Linux with
   Vulkan first.
4. **Document the image-streaming cost** next to `memory_preference`.

## Results

Scratchpad release build, D3D12 on an RTX 2080 SUPER unless stated. "Shipped" is
Odin's `wgpu_native.dll`, "source" is the same version built unmodified, "hint"
is that build with #619 and `MemoryUsage` requested. Each cell is the median of
three runs. Memory is in MiB.

### Memory

| D3D12 | shipped | source | hint | hint − shipped |
| --- | ---: | ---: | ---: | ---: |
| Private at startup | 371 | 372 | 193 | −178 |
| Private, 1.4 MB file opened | 474 | 473 | 296 | −177 |
| Private after 640 typed characters | 521 | 521 | 343 | −178 |
| Private after 30 s idle | 525 | 526 | 329 | −196 |
| GPU dedicated | 157 | 157 | 37 | −120 |
| GPU shared, 1.4 MB file | 92 | 92 | 32 | −60 |
| Private after 360 resizes | 478 | 479 | 305 | −173 |

| Vulkan | shipped | source | hint | hint − shipped |
| --- | ---: | ---: | ---: | ---: |
| Private at startup | 419 | 419 | 239 | −180 |
| Private after 640 typed characters | 572 | 570 | 388 | −184 |
| Private after 30 s idle | 577 | 556 | 381 | −196 |
| GPU dedicated | 239 | 235 | 59 | −180 |
| GPU shared | 39 | 39 | 39 | 0 |

`tools/measure_frontend.py`, which types in a 20,000-line file and pages through
it, agrees: 534, 534 and 295 MB private, then 574, 574 and 338.

### Startup

Twelve launches each. Times are in ms.

| | shipped | source | hint |
| --- | ---: | ---: | ---: |
| Launch to first present, median | 331 | 352 | 329 |
| Device creation, median | 50 | 47 | 38 |

Each variant had one launch near 1 s or above.

### Frame time and latency

P50 / P95 / P99 in ms. Frame time is the CPU wall time from the runtime step to
the return of the present call. It is not GPU execution or scanout.

| | shipped | source | hint |
| --- | --- | --- | --- |
| Frame while typing | 3.8 / 5.7 / 6.2 | 3.7 / 5.8 / 6.0 | 3.8 / 5.7 / 6.2 |
| Frame while typing, Vulkan | 3.7 / 5.5 / 6.1 | 3.7 / 5.1 / 6.0 | 3.7 / 5.4 / 5.8 |
| Frame while scrolling | 4.4 / 4.8 / 5.1 | 4.2 / 4.7 / 4.9 | 4.2 / 4.7 / 4.9 |
| Frame while resizing | 8.6 / 9.8 / 10.3 | 8.6 / 9.9 / 10.4 | 8.7 / 10.0 / 10.5 |
| Key to present | 5.0 / 6.6 / 9.3 | 5.0 / 6.9 / 9.6 | 5.0 / 6.5 / 9.6 |
| Scroll, present to present | 6.1 / 6.3 / 11.4 | 6.1 / 6.3 / 11.5 | 6.1 / 6.3 / 11.6 |

Frame percentiles cover the last 256 frames of a run; the table gives the median
run. The last two rows pool every sample of three runs (240 keys, 600 scroll
intervals). Taken run by run, the hint build's scroll interval P99 had a median
of 12.7 ms against 11.5 and 11.7, within a range (11.6–12.7) that overlaps the
source build's.

### Resizing

360 size changes about 20 ms apart. Times are in ms.

| | shipped | source | hint |
| --- | ---: | ---: | ---: |
| `SetWindowPos` P50 | 0.78 | 0.78 | 0.78 |
| `SetWindowPos` P95 | 6.1 | 6.6 | 6.4 |
| `SetWindowPos` P99 | 9.8 | 10.5 | 9.6 |
| CPU per size change | 12.9 | 12.4 | 13.0 |
| Frames drawn | 657 | 658 | 656 |

## Stress results

2026-12-28, on this machine's two GPUs: the RTX 2080 SUPER and the Ryzen 7600X's
integrated Radeon. Both columns use the same hint library; "default" asks for
`Performance`, which is what wgpu does when it is not asked. Each cell is the
median of three runs, and memory is in MiB. All 72 runs of these scenes finished
without an error.

### Peak private memory

| Scene | RTX D3D12 | RTX Vulkan | Radeon D3D12 | Radeon Vulkan |
| --- | --- | --- | --- | --- |
| 22 glyph atlas pages | 330 → 176 | 374 → 211 | 394 → 241 | 391 → 230 |
| Second window opened and closed 8 times | 880 → 707 | 424 → 247 | 966 → 866 | 463 → 285 |
| 112 MiB of images, held | 545 → 383 | 588 → 429 | 609 → 446 | 607 → 462 |
| The same images released (median) | 433 → 191 | 416 → 255 | 456 → 262 | 429 → 298 |
| **Large images replaced every 4 frames** | **490 → 619** | **473 → 633** | **513 → 706** | **487 → 682** |

Each cell is default → `MemoryUsage`. Dedicated GPU memory falls as well: with
the glyph atlas from 155 to 51 (RTX D3D12), 232 to 68 (RTX Vulkan), 152 to 47
(Radeon D3D12) and 217 to 52 (Radeon Vulkan). Windows on D3D12 vary: the three
RTX runs with the hint peaked at 580, 707 and 835.

### Frame intervals

P95 in ms, default → `MemoryUsage`. The interval is from one frame's description
to the next.

| Scene | RTX D3D12 | RTX Vulkan | Radeon D3D12 | Radeon Vulkan |
| --- | --- | --- | --- | --- |
| Glyph atlas growing | 7.7 → 7.7 | 7.5 → 7.5 | 7.5 → 7.6 | 8.0 → 7.7 |
| Second window opening and closing | 13.4 → 11.4 | 10.9 → 13.6 | 13.0 → 12.1 | 12.6 → 12.6 |
| Images held | 7.5 → 7.6 | 7.5 → 7.5 | 7.5 → 7.4 | 7.9 → 7.7 |
| **Large images replaced every 4 frames** | **16.9 → 29.3** | **19.7 → 103.6** | **17.9 → 29.5** | **18.4 → 39.8** |

In that last scene 27 to 65 of 240 frames took over 25 ms with the hint, against
0 to 4 without. All twelve pairs agree. The window
scene differs in both directions, and its runs overlap. The scene is far heavier than ordinary UI:
each step releases and creates five square images of about 256, 512, 1024, 2048 and
3000 pixels, about 55 MiB in all. The likely reason is that small blocks are
created and freed with the images where large ones are kept, but no profile was
taken. `Manual` with a block size in between might avoid it and was not tried.

### Five minutes of animation and resizing

1,024 moving images and one 256×256 upload per frame, while the window is resized
about 5,800 times. One run for each hint and backend, on the RTX.

| | D3D12 | Vulkan |
| --- | --- | --- |
| Interval P95, ms | 17.9 → 17.7 | 25.3 → 26.4 |
| Interval P99, ms | 25.6 → 25.4 | 32.8 → 44.5 |
| Private, first and last full 30 s | 468, 508 → 426, 467 | 378, 415 → 197, 234 |
| GPU dedicated, first and last full 30 s | 156, 156 → 149, 147 | 284, 2361 → 101, 2500 |

Two kinds of growth appear with either hint, so neither counts against this one:

- **Resizing on Vulkan** makes the dedicated-memory counter climb by about 7 to 8 MiB
  per second. A [follow-up](vulkan-resize-memory.md) found that this counter
  overcounts after swapchains are replaced: the driver's own total stays flat. The
  Vulkan figures in the last row above are therefore not real use. Without resizing
  the counter is right, and stays flat (234 and 52 MiB).
- **Private memory** rises about 8 MiB a minute, with or without resizing.

### Device loss

On the RTX, with a library that also has the
[device-loss patches](../../dependencies/webgpu-toolchain.md#patch-pins).

| Case | Runs per hint | Default | `MemoryUsage` |
| --- | ---: | --- | --- |
| D3D12 device removed once | 10 | all recover | all recover |
| D3D12 device removed twice in one process | 3 | all abort at the second | all abort at the second |
| 10 simulated losses, D3D12 | 3 | all recover, peak 4,012 private | all recover, peak 3,541 |
| 10 simulated losses, Vulkan | 3 | all recover, peak 2,604 private | all recover, peak 636 |

The abort is wgpu-native's: `wgpuTextureRelease` on a surface texture that was not
presented treats "Parent device is lost" as fatal. The checked-in routing patch
does not cover it; the open
[#650](https://github.com/gfx-rs/wgpu-native/pull/650) says it does.

Memory climbs with each simulated loss with either hint. Alicorn does not destroy
or poll a device it considers lost, and a simulated loss leaves it alive, so this
may not happen with a real loss. It was not investigated.

## Is the source build the shipped library?

Close enough to carry the comparison. Against the shipped DLL the source build
has the same 228 exports, the same 120 imports from 14 DLLs, `.text`, `.data`
and `.pdata` of the same size, and `.rdata` 2,944 bytes smaller (the builds
embed different source paths). Both report version `29.0.1.1`, and the shipped
DLL carries the compiler hash of Rust 1.91.1. Memory, frame times and latency
match in the tables above. The files are not bit-identical.

| `wgpu_native.dll` | Bytes | SHA-256 |
| --- | ---: | --- |
| Shipped | 9,117,696 | `5E26249C40DCDAC43F5ADCA3195FCF40E4EC6C67472B38510165F411FCC198E7` |
| Source | 9,114,624 | `85928F4F768E64D4C4C7DFAD06DF75A9DE147933E8106B5E4EC125DE9C1BAD65` |
| Hint | 9,114,624 | `305FC9A77747BCC63456EECE0590B5EAD0D5DB9F0036C1530136B1840C636E5F` |

A build in another directory will hash differently for the same reason.

## Build recipe

Needs Visual Studio C++ build tools, `rustup`, and `libclang`. The release
workflow pins Rust 1.91 (the checkout's `rust-toolchain.toml` says 1.93, which is
not what the shipped DLL was built with).

```powershell
git clone --recurse-submodules --branch v29.0.1.1 https://github.com/gfx-rs/wgpu-native.git out\wgpu-native
git -C out\wgpu-native rev-parse HEAD   # 6aed50955d934ac36049ba8d002034841633ae02
rustup toolchain install 1.91.1 --profile minimal
```

`libclang` came from LLVM 23.1.5,
[`clang+llvm-23.1.5-x86_64-pc-windows-msvc.tar.zst`](https://github.com/llvm/llvm-project/releases/tag/llvmorg-23.1.5),
SHA-256 `B2BE33385DDC86E83511417A060DE927AE8B09D1F3017CC3CDCE5C73CD5029D7`.
Extract `bin\libclang.dll` and `lib\clang\*\include`; `zstd` needs `--long=31`.

Build the source DLL, keep a copy, then apply
[the patch](../../dependencies/patches/wgpu-native-v29.0.1.1-memory-hints.patch)
and build again for the hint DLL. The patch is #619's change to `ffi/wgpu.h` and
`src/conv.rs`, SHA-256
`EE666A1AA04BFC32D9D640A1ECFD95DC06546686DF8117F6F78289E4A88EE5F7`.

```powershell
$env:LIBCLANG_PATH = 'C:\path\to\llvm-23.1.5\bin'
$env:WGPU_NATIVE_VERSION = 'v29.0.1.1'
cargo +1.91.1 build --manifest-path out\wgpu-native\Cargo.toml --release --locked --target x86_64-pc-windows-msvc
git -C out\wgpu-native apply "$PWD\dependencies\patches\wgpu-native-v29.0.1.1-memory-hints.patch"
```

The patch also applies after the three patches in the
[toolchain notes](../../dependencies/webgpu-toolchain.md#patch-pins); those were
not part of any build measured here.

## Method

One Scratchpad executable ran all three libraries, from three folders that
differed only in `wgpu_native.dll`. It always asks for `MemoryUsage`
([the Alicorn change](issue-292-wgpu-memory-hints/alicorn-measurement.patch));
a library without #619 ignores the extra fields. The memory runs checked which
DLL the process had loaded.

| Input | Pin |
| --- | --- |
| Scratchpad | `5240cf2`, `alicorn-dev build --release` |
| Alicorn | `43993fa` plus the measurement change |
| Caliber | `197cd96` |
| Odin | `dev-2026-12-nightly:709b1cf` |
| Machine | Windows 10 19045, Ryzen 5 7600X, RTX 2080 SUPER, driver 32.0.15.9597 |

[`measure_hint.py`](issue-292-wgpu-memory-hints/measure_hint.py) drives the runs,
rotating the order of the variants each round, and
[`results.json`](issue-292-wgpu-memory-hints/results.json) holds every run.
[`pe_compare.py`](issue-292-wgpu-memory-hints/pe_compare.py) compares the DLLs
from a folder with `shipped`, `stock` (source) and `hint` subfolders.

```powershell
python measure_hint.py --tools <scratchpad>\tools --runs <folder of variant folders> --out <results folder>
```

The driver imports Scratchpad's `measure_frontend.py`, `memory_matrix.py` and
`measure_latency.py`. The last was not yet committed to Scratchpad; the copy used
has SHA-256 `EE3E5741590FB668B1FF1DE7C78A8BF055866EB82F71E11FC7E45FCF6AC76090`.
Runs that take the keyboard or pointer started after three idle minutes and were
repeated if someone used the machine. Other work may have run in the background.
`memory_matrix.py`'s own cells, which instrument the Go heap, were not run.

### Stress runs

[`tests/fixtures/webgpu_memory_hint_stress`](../../tests/fixtures/webgpu_memory_hint_stress/main.odin)
is the program, built with `-o:speed`, and
[`stress_hint.py`](issue-292-wgpu-memory-hints/stress_hint.py) runs it. The hints
alternate which goes first. Every run waited for four idle minutes and was
repeated if someone used the machine.
[`stress-results.json`](issue-292-wgpu-memory-hints/stress-results.json) holds every
run; memory there is `[private, GPU dedicated, GPU shared]`.

```powershell
python stress_hint.py --hint <folder> --loss <folder> --out stress-results.json
```

| `wgpu_native.dll` | Contents | SHA-256 |
| --- | --- | --- |
| `--hint` | the hint build above | `305FC9A77747BCC63456EECE0590B5EAD0D5DB9F0036C1530136B1840C636E5F` |
| `--loss` | `v29.0.1.1`, the three device-loss patches, then the hint patch | `FF5983861FF90441C46935EF7A8A74D8625E9C7E7FAB097F9806D27B77E460BC` |

The binding is `host/presentation/wgpu_device_extras.odin`. It asserts its size and
field offsets when compiled. `tools/check_wgpu_device_extras.ps1 -WgpuNative
<checkout>` asserts the same numbers against the real C header. It passes on the
patched `v29.0.1.1` and on `trunk`, and fails on the unpatched header, as it should.

## Needs other hardware

| Where | Why |
| --- | --- |
| Linux, Vulkan on a physical GPU (Mesa AMD, Intel, NVIDIA) | The hint applies there, and other drivers may make small allocations cost more or less. The most important gap |
| AMD laptop or APU, and Intel integrated | Only a desktop Ryzen's small Radeon was tested, with a discrete card present |
| Discrete AMD and Intel | Only NVIDIA was tested |
| macOS | wgpu 29's Metal backend ignores the hint. Confirm that nothing changes |
| A GPU short of memory | Small blocks may help or hurt under pressure |

wgpu 29's GLES backend ignores the hint too, so a Linux fallback to GL gains
nothing.

## Not measured

More than one secondary window at a time (the host allows one), sessions over five
minutes, static linkage, a loss caused by a driver or the system, and the plugin
host, which does not send the hint yet. The long run was not repeated and ran on
the RTX only, so its higher Vulkan P99 with the hint is unconfirmed.

## Upstream

Nothing needs contributing: #619 already provides the option. **Nothing was
sent.** This draft asks for the release and needs the maintainer's approval before
it is posted, either as a new issue or as a comment on
[#657](https://github.com/gfx-rs/wgpu-native/issues/657):

> **Could there be a release containing #619 (`memoryHints` in `WGPUDeviceExtras`)?**
>
> #619 was merged in August, after `v29.0.1.1`, so no release has it yet. We would
> like to use it from an official build instead of shipping our own.
>
> We build a native GUI runtime on wgpu-native. With `v29.0.1.1` plus #619, asking
> for `WGPUMemoryHints_MemoryUsage` instead of the default lowers a text editor's
> private memory by about 180 MiB on Windows, on both D3D12 and Vulkan, with no
> change in frame time that we could measure. A growing glyph atlas takes about
> 155 MiB less on an RTX 2080 SUPER and on a Radeon integrated GPU. The one case
> that got slower was replacing several large textures every few frames.
>
> A `v29.0.1.2` from `trunk`, or a release based on a newer wgpu, would both work
> for us. We can test a release candidate on Windows and report back.
