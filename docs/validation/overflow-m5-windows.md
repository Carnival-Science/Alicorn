# Overflow M5 Windows validation

Status: **not accepted**. Rounded scrolling panels have a visible clipping
problem. Cross-platform and consumer validation remain incomplete.

![Rounded panel clipping failure](overflow-m5/rounded-panel-sdl.png)

## Test environment

Windows 10 Home 19045 x64, Odin dev-2026-12-nightly 709b1cf, optimized
benchmarks, NVIDIA GeForce RTX 2080 SUPER driver 32.0.15.9597. The native SDL
fixture selected Direct3D 12. The WebGPU fixture was inspected with Vulkan and Direct3D 12 on that GPU.

The overflow candidate runtime was f8dde72. Its direct pre-overflow ancestor
was c706e8a. Current master c0dc9cd has unrelated changes and is not a direct
ancestor. The fixture source and compiler were identical for all three builds.

## Controlled headless benchmark

Each executable ran alone. Sixteen paired runs alternated which executable ran
first. Each warm result below is the median of the sixteen per-run percentiles,
each calculated from 80 frames. Times include application description and
layout, and exclude the input dispatch that sets the offset. These are CPU
measurements, not GPU or visible-frame latency.

| Workload | Parent p50 / p95 / p99 | Candidate p50 / p95 / p99 |
| --- | --- | --- |
| 10,000 unchanged containers, root invalidated | 4.331 / 5.214 / 6.421 ms | 4.314 / 5.230 / 6.307 ms |
| 1,000 scroll regions, one scrolled | 1.176 / 1.842 / 2.397 ms | 1.211 / 1.670 / 2.365 ms |
| 32 nested scroll regions, alternating widths | 3.717 / 4.131 / 4.632 ms | 3.716 / 4.111 / 4.596 ms |

The 10,000-container cold run requested 70,154 allocations and 83,300,853
bytes on both revisions. The 1,000-region cold run requested 39,170 allocations
and 30,698,156 bytes on both. During 80 scrolling frames both requested 1,841
allocations totaling 3,955,736 bytes, with 560 measurements and 720 layout
visits. Inserting one child caused 9 measurements and 11 layout visits on both.
These are cumulative allocator requests, not peak resident memory.

The 32-level resize workload performed 124,857 measurements and 7,306 shaping
requests over 80 alternating-width frames on both revisions. A further
single-run depth sweep found 8,453, 32,153, 124,857 and 415,840 measurements
at depths 8, 16, 32 and 64 respectively, with identical counts on the parent
and candidate. The growth is substantial and predates overflow in this
fixture. These measurements do not establish a general complexity bound.
The fixture does not exercise a real native resize or nested wheel routing.

The same sixteen-pair procedure against current master gave 1,000-region warm
p50 / p95 / p99 of 1.049 / 1.641 / 2.293 ms on master and
1.284 / 2.114 / 2.699 ms on the candidate. These branches diverged, so this
difference cannot be attributed to overflow without further isolation.

A separate twelve-run comparison in the candidate measured 1,000 regions with
an explicit 120-unit content extent against `ui.column(overflow=.Scroll_Y)`
with automatically measured content. Median cold time was 14.349 ms versus
18.540 ms. Explicit regions requested 32,207 allocations totaling 32,042,022
bytes and zero measurements. Automatic regions requested 40,207 allocations
totaling 32,739,022 bytes and 7,000 measurements. The scroll p50 / p95 / p99
was 1.059 / 1.486 / 2.274 ms versus 1.091 / 1.549 / 2.200 ms. The explicit
extent requires correct application-provided content sizing, while the
automatic version measures the three children in each region.

Raw runs are in [overflow-m5](overflow-m5/). Rebuild
[the runtime fixture](../../benchmarks/overflow_m5/main.odin) against a target
checkout using the same Odin compiler and `-o:speed`, with
`-collection:alicorn=<checkout>`. The
[authoring comparison](../../benchmarks/overflow_authoring_m5/main.odin)
requires Alicorn's usual Windows AccessKit compiler arguments, provided by
`tools/build.ps1`.

## Native rendering and input

A [Windows fixture](../../tests/fixtures/overflow_visual/main.odin) renders
zero-padding rounded panels with a border and oversized colored children.
With SDL GPU / Direct3D 12 and WebGPU / Vulkan and Direct3D 12, the children cover the
rounded corners and border, leaving visibly square edges. The scrollbar can
also occupy the corner. Runtime child clipping intersects rectangular bounds;
the surface's rounded shape is not used as a child clip. This is an acceptance
blocker, not a passing material or shape test. The fixture's two-axis panel
responded to wheel scrolling in both renderers. In the SDL fixture a focused
text field accepted typed text after its panel scrolled. Selection, IME,
shadows, backdrop effects, fractional scaling for this specific fixture and
nested pointer hit testing were not established.

The existing native WebGPU DPI transition fixture passed on Windows D3D12 at
1.0, 1.25, 1.5 and 1.75 simulated scales. It does not contain the overflow
panel and is not evidence of rounded overflow correctness at those scales.

## Consumers and tests

Punks commit 100a346 compiled against the candidate with its vendored AliKit
snapshot. Its 11 UI tests passed. Its native SDL GPU / Direct3D 12 smoke test
passed with a generated WAV folder. This covers the application's existing
workflows, not a Punks migration to the overflow property.

The Recording Review example replaced one `scroll_column` with a Column
using `overflow=.Scroll_Y`, retaining its remaining-height sizing and default
scroll step. Its three tests passed. On Windows at 150% text scale, the migrated example
scrolled back to its first item, kept its Actions button visible and opened
its menu. The first menu item was visually truncated at that scale. This
observation was not compared with the pre-migration example. Control Gallery's
23 tests and native seven-section smoke passed. A new UI test covers all six overflow modes on a
panel. The 104 UI tests, 706 runtime tests and 191 SDL GPU tests passed in
targeted runs.

Scratchpad commit adb28fc was tested in an isolated checkout. Its pinned
Alicorn 0beff9d could not compile the current frontend because the WebGPU UI
and CPU renderer packages are absent there. Against both candidate f8dde72
and master c0dc9cd, the checkout required the same temporary handlers for the
lighting paint marker. In each case, 254 of 257 frontend tests passed. The
same two pinned-menu tests and the warm-palette inspector test failed. Go tests
passed. The failures cannot be attributed to the overflow change from these
runs. The user's Scratchpad checkout was not changed.

The final full Windows suite was attempted three times. Each stopped in the
AccessKit native UI Automation startup check with “Accessible Button missing”.
The same full suite passed on the candidate and master in the earlier M5
baseline. This repeat was not a full-suite pass.

The ten earlier allocator leak entries matched by site, size and count between
master and candidate. Their cause and disposition remain unresolved.

macOS, Linux, physical multi-DPI changes, native IME and independent
application migration remain unvalidated.
