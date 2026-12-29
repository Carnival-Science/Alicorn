# GPU memory while resizing on Vulkan

Measured 2026-12-29. The question: the
[memory-hint stress runs](issue-292-wgpu-memory-hints.md#five-minutes-of-animation-and-resizing)
showed Alicorn's dedicated GPU memory climbing past 2 GiB in five minutes of
resizing on Vulkan. What holds it, and does it stop?

## Answer

**Nothing we could find is leaking. The Windows counter is wrong.** The process
counter `\GPU Process Memory(*)\Dedicated Usage` climbs with every swapchain that
is replaced on Vulkan. The NVIDIA driver's own total for the card does not, and
neither does system memory. The counter also climbs for a small program that uses
plain Vulkan, without Alicorn or wgpu.

One limit: the first run, which reached 2.4 to 2.7 GiB, did not record the
driver's total. Repeating it gave the same shape at 582 and 654 MiB by the
counter, with the driver's total flat.

The investigation did find a real fault: **Alicorn configured the surface about
2.5 times for every resize.** That is fixed. It cost time, not memory.

## Evidence

Five minutes of resizing on an RTX 2080 SUPER, Vulkan, one run each. Memory is in
MiB, just before the first resize → just after the last.

| Program | Resizes | Windows counter, this process | NVIDIA driver, whole card |
| --- | ---: | --- | --- |
| Alicorn, animated images | 5,891 | 52 → 528 | 1,330 → 1,343 |
| The same, with the fix below | 5,893 | 52 → 239 | 1,330 → 1,334 |
| Original run repeated, `Performance` | 5,799 | 232 → 582 | 1,515 → 1,521 |
| Original run repeated, `MemoryUsage` | 5,800 | 52 → 654 | 1,330 → 1,343 |
| Plain Vulkan, one swapchain per resize | 5,898 | 40 → 101 | 1,318 → 1,332 |
| Plain Vulkan, two swapchains per resize | 5,896 | 40 → 161 | 1,318 → 1,332 |

- **The driver's total does register real memory.** Loading 112 MiB of images moved
  it from 1,334 to 1,448, and releasing them moved it back to 1,336. The counter
  agreed there: 52, 166, 54. It is wrong only after swapchains are replaced.
- **System memory is flat.** RAM in use and commit stayed within normal variation in
  every run.
- **The integrated Radeon shows it more strongly.** Plain Vulkan reached 29 GiB of
  *shared* GPU memory after 1,000 resizes. Shared GPU memory is system RAM, and in
  the runs that recorded RAM it did not move while the counter rose by 3 to 6 GiB.
- **wgpu releases what it should.** wgpu-hal 29 destroys the old swapchain as soon as
  the new one exists.
- **D3D12 is not affected** on either GPU.

[gfx-rs/wgpu#5212](https://github.com/gfx-rs/wgpu/issues/5212) reports growth while
resizing on Windows, NVIDIA and Vulkan. It may be the same thing; it does not say
which figure was read.

## The fault that was fixed

SDL reports one resize as `WINDOW_RESIZED` and `WINDOW_PIXEL_SIZE_CHANGED`, and the
exposure that follows adopted the size again. Each configured the surface, so
swapchains were built and replaced without presenting. The presenter now configures
only when the pixel size changes. An exposure on macOS still configures at the same
size, because the platform can replace the drawable of a covered window.

157 resizes in 8 s, empty window, RTX, one run each:

| | Configures | Time spent configuring |
| --- | ---: | ---: |
| Vulkan, before | 396 | 2,918 ms |
| Vulkan, after | 158 | 1,575 ms |
| D3D12, before | 396 | 1,534 ms |
| D3D12, after | 158 | 1,123 ms |

## Not measured

Linux, where these counters do not exist and the driver differs; Intel; a manual
window drag, which runs through the live-resize path; and macOS, where the fix has
not been run. The NVIDIA total covers the whole card, so growth under about 30 MiB
would not stand out. Nothing equivalent was read for the Radeon's dedicated memory.

Private memory in the animated scene rises about 9 MiB a minute, with or without
resizing and on both backends. It is flat in the empty and static scenes. That is
separate and has not been looked into; the test program itself may cause it.

## Method

[`repro/main.odin`](vulkan-resize-memory/repro/main.odin) is the standalone program,
and [`measure_resize.py`](vulkan-resize-memory/measure_resize.py) runs it and
Alicorn's `webgpu_memory_hint_stress` fixture. "Resized from outside" runs are
resized by the driver about 20 times a second while the program keeps presenting.
Runs waited for four idle minutes. Every run is in
[`results.json`](vulkan-resize-memory/results.json) as `[seconds, private, GPU
dedicated, GPU shared, RAM in use, commit, NVIDIA total]`; the earliest ones have
only the first four.

```powershell
odin build docs/research/vulkan-resize-memory/repro -define:WGPU_SHARED=true -o:speed -out:out/resize/resize.exe
python docs/research/vulkan-resize-memory/measure_resize.py --repro out/resize --alicorn out/hint --out results.json
```

The machine, compiler and `wgpu_native.dll` are those of the
[memory-hint record](issue-292-wgpu-memory-hints.md#method). Windows 10 19045, NVIDIA
driver 32.0.15.9597, AMD 31.0.24002.92.
