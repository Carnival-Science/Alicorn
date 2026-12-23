# wgpu-native memory hints (issue #292)

Measured 2026-12-23. The question: how much memory does Scratchpad save if
wgpu-native creates its device with `MemoryHints::MemoryUsage`, and what does it
cost in speed?

## Decision

**Adopt with conditions.** Private memory falls by about 180 MiB, 34% of
Scratchpad's total after typing in a 1.4 MB file, and dedicated GPU memory by
120 MiB on D3D12 and about 180 MiB on Vulkan. No meaningful speed cost showed in
startup, typing, scrolling or resizing.

Nothing has been adopted yet, and the library Alicorn ships is unchanged.
Before it is:

1. **Decide where the library comes from.** The option is in wgpu-native
   [#619](https://github.com/gfx-rs/wgpu-native/pull/619), merged on 2026-08-14
   and in no release as of this record (the latest is `v29.0.1.1`). Waiting for
   a release, with matching Odin bindings, costs nothing to maintain. Taking it
   sooner means Alicorn builds, hashes, licenses and packages its own library
   for every platform and linkage it ships. Only the Windows x64 DLL was built
   here.
2. **Stress the allocator first.** `MemoryUsage` makes wgpu allocate in smaller
   blocks, and Scratchpad draws almost only text. Run
   `tools/validate_webgpu_descriptor_stress.ps1` (images, churn, large glyphs,
   secondary windows) with the hint, compare frame times for an image-heavy
   scene, and repeat on an integrated GPU.
3. **Expose it as a choice.** `WebGPU_Memory_Preference` already exists as the
   hook. Add a low-memory value and let the application ask for it.
4. **Pass the extended struct.** A library with #619 reads three fields after
   `tracePath`. Odin's `wgpu.DeviceExtras` ends at `tracePath`, so chaining it to
   such a library reads past the struct. Alicorn chains no `DeviceExtras` today.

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

## Not measured

Image-heavy or glyph-heavy scenes, secondary windows, an integrated GPU, a GPU
short of memory, sessions longer than a few minutes, macOS, Linux, static
linkage and device loss.

## Upstream

Nothing needs contributing: #619 already provides the option. Nothing was sent.
If a release is worth asking for, this is a draft:

> **A release containing #619?** `WGPUDeviceExtras::memoryHints` cuts a native
> text editor's private memory by about 180 MiB on Windows (D3D12 and Vulkan)
> with no frame-time change we could measure. It is on `trunk` but not in
> `v29.0.1.1`. Is a release planned that includes it?
