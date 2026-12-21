# Rounded clipping and Windows accessibility

## Plain panels reproduce the defect on master

The [baseline fixture](../../tests/fixtures/rounded_clip_baseline/main.odin)
ran against master `c0dc9cd` on Windows with SDL GPU and Direct3D 12.
Both panels use `clip=true`, a 28-unit corner radius and a 2-unit stroke.
Only the panel on the right has content. Its oversized blue child covers the
corners and the inside edge of the border. This happens without a scroll region.
Build the fixture against the baseline with the same Odin SDK and press F12
for a framebuffer capture.

![Empty rounded panel beside a clipped panel with square child paint](overflow-m5/rounded-panel-master.png)

The 470 × 255 framebuffer capture gives direct pixel evidence. The left
panel's top-left corner at (26, 74) matches the background RGB (14, 17, 23).
At the equivalent right-panel pixel (226, 74), the RGB is the child's
(76, 133, 166). The horizontal border pixels at (114, 72) and (314, 72)
are (240, 184, 89) and (76, 133, 166) respectively.

## Shared clipping design

[Paint composition](../../runtime/paint.odin) reduces inherited constraints to
rectangles. It intersects scroll content with the viewport and emits
scrollbar chrome after the children. The actual rounded contour lives in the
surface paint payload, which only shapes the surface itself. Ordinary pointer
targets, drag targets, wheel routing and scrollbar hit tests also use
rectangular checks in [input.odin](../../runtime/input.odin).

Retain the rectangular scissor for every draw. When a clipping surface has
rounded corners, carry an additional reference to its normalized inner
contour in sparse display metadata. Store the contour once per scope and link
to any rounded ancestor. Screens with rectangular clips need no contour
allocation or traversal. Whether the surface scrolls determines its
rectangular viewport. The clip should use the same finalized geometry,
stroke placement and visual-motion policy for painting and input.

The panel fill, material, border and effects keep the ancestor clip. Give
descendants both the panel's inner contour and its content viewport. Give
the tracks, thumbs and scrollbar corner the panel's inner contour with the
ancestor scissor, since they occupy space outside the content viewport.
Derive the inner contour from the existing surface radius normalization and
the inward part of the stroke. A centered stroke contributes half its
width, an inside stroke contributes all of it and an outside stroke
contributes zero. Asymmetric radii stay attached to their own corners.

Use the same contour chain to reject hits in invisible corners after the
cheap rectangle test. Apply it to the initial scrollbar hit and wheel
routing as well as child hit testing. Preserve pointer capture once a
visible thumb starts a drag. Keyboard focus and reveal still use the
allocated viewport and scroll state.

Prototype the renderer with nested stencil clip scopes first. Stencil tests
preserve painter order and handle textured content, text and custom geometry
without rewriting their vertices or changing their alpha. Verify antialiasing
at the boundary and track how the scope is restored when a backdrop pass
interrupts drawing. WebGPU prefix captures and SDL effect passes need the
same clip semantics as primary presentation. A binary single-sample
stencil alone can leave jagged edges. If multisampling and pass restoration
prove too costly, measure a cached coverage mask over the same shared
contours. Applying a fractional mask separately to overlapping children
can give a different result from clipping the combined subtree, so include
translucent overlaps in that comparison. CPU triangle clipping is practical
for a narrow solid-geometry prototype, but would also need UV interpolation,
cache invalidation and a separate treatment for backdrop composites.

Make the full composition path and the retained incremental splice agree
on clip metadata before enabling it for panels. Include contour changes in
the renderer's cache keys and the display damage calculation. Compare pixels
outside and inside the corner, across the stroke and at both scrollbars.
Exercise asymmetric nested clips, text and image draws, transparent material,
a backdrop pass and fractional presentation scales. Footprint and the
existing benchmark counters should be compared again once a renderer
implementation lands. The current investigation establishes the contract
and reproduction. The rendering fix remains a merge blocker.

## AccessKit startup failure

The standalone verifier at pin `51b85cd` enumerates top-level windows and
takes the first handle for the fixture's process. The process can own a
console window alongside its application window. In eight instrumented runs
it chose `ConsoleWindowClass`, whose accessibility tree lacks the fixture
button and field. Adding a five-second provider wait after binding that
same window failed all eight times.

Selecting the fixture's `OdinAccessKitNativeExample` class by process ID,
then waiting for its expected Button and Edit controls, passed eight of
eight runs. This ran the original invoke, value, text selection, limit and
shutdown assertions. The [verifier patch](overflow-m5/accesskit-window-selection.patch)
applies to the standalone AccessKit checkout. The dependency pin and its
verifier still need the correction for the normal suite to use it.

The full Windows suite completed with Runa 1.7.0 after substituting the
corrected verifier in a validation-only copy of the runner. The runner
built the same AccessKit example and ran its smoke test and UI Automation
assertions before running the rest of the suite. The standard runner
reproduced the original window-selection failure.

## Large-text menu baseline

Two Windows builds of Recording Review used the same Runa 1.7.0 candidate
and 430 × 540 logical viewport at 150% text scale. One used the original
`scroll_column` and one used `column(overflow=.Scroll_Y)`. Both displayed
the same truncated “Remove from queu...” label while the accessibility
tree exposed “Remove from queue…”. The new overflow call is not needed
to reproduce the truncation.

## M5 status

| Stage | Status |
| --- | --- |
| M5a rendering | Merge blocker reproduced on master and the overflow candidate. Shared shape clipping and pixel regressions pending. |
| M5b platforms | Windows verifier cause isolated with a tested correction. Remaining platform rendering, physical DPI and native IME coverage pending. |
| M5c consumers and performance | Previous Windows results stand. Repeat the paired CPU runs after clipping. Independent consumer migration remains open. |

The Scratchpad failures, menu truncation and deep nesting costs remain
separate from the clipping defect.
