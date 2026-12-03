# #260 follow-ups — sidecar ownership cleanup and pending-buffer retention

These are the two final bounded investigations of the ordinary-path campaign
after the [#260 baseline refresh](../benchmarks/issue260-profiling-dec-2026-macos-arm64.md#refresh-after-265-phase-2-283-and-284-2026-12-03).
Both keep the semantic reference path and the #284 oracle. Neither changes
`Pending_Item` or `Node`.

Apple Silicon (arm64 macOS), Odin `dev-2026-12-nightly:709b1cf`, `-o:speed`,
headless CPU. Arms were built from one checkout path, and A/B rounds
alternate order. Raw captures:
[issue-260-sidecar-pending-pilot-dec2026-macos-arm64.txt.gz](issue-260-sidecar-pending-pilot-dec2026-macos-arm64.txt.gz).

## Decisions

| Candidate | Decision |
| --- | --- |
| Drop computed styles and region appearance revisions only on ownership transitions | **GO** |
| Pending-buffer retention window (right-size capacity to the windowed peak plus one eighth) | **GO** |
| Optional-payload compaction of `Pending_Item` | **NO-GO / not needed**: capacity management removed the dominant overhead |
| Sized frees for per-object persistent allocations (accounting) | **Kept**: makes `persistent_requested_bytes_live` match reality under churn |

## 1. Redundant sidecar map operations

### What happened per description

- **Computed styles:** the copy path and the exact-reuse tail called
  `delete_key(&rt.computed_styles, id)` for every node that was not a
  Button, Text_Field or Scroll_Region and had no semantic surface.
- **Region revisions:** every described non-region node called
  `delete_key(&rt.region_appearance_revisions, id)`.

At 3,000 rows (9,301 nodes, with a slider on every tenth row):

| | Base | Ownership cleanup |
| --- | --- | --- |
| Computed-style deletes per unchanged frame | 6,301 attempted, 300 successful | 0 |
| Computed-style deletes on label / value / reorder frames | 6,301 attempted, 0–300 successful | 0 |
| Region-revision deletes per frame | 9,301 attempted, 0 successful | 0 |
| Mount deletes | 6,301 + 9,301, none successful | 9,300, none successful (new nodes count as a kind change) |
| Retained computed styles after the run | 3,300 | 3,300 |

The 300 "successful" deletes were not cleanup at all. Checkbox and Slider
store computed styles (paint resolves them through the cache), but the
delete condition omitted those kinds. So every description dropped their
cache entries, the next repaint rebuilt them, and the style inspector
reported them as `Missing` in between.

### Ownership

A computed style belongs to the family implied by a node's kind and its
semantic surface. A cache hit already requires a matching family,
provenance and dependency generations, so a retained entry cannot be reused
for different inputs. Exact reuse requires an identical kind and semantic
surface, so it never changes ownership.

Region appearance revisions are written only for descriptions that are
regions. `invalidate_region` can clear `region_cached` while the entry
remains, so the previous `region` flag, not `region_cached`, decides
whether an entry can exist.

### Change

- **Copy path:** drop the computed style only when the kind or semantic-surface
  presence changes.
- **Reuse tail:** no delete.
- **Regions:** drop the appearance revision only when the previous description
  was a region and this one is not.
- **Unchanged:** retirement and the theme-generation wrap still clear
  wholesale.

### Validation

`test_style_sidecars_follow_ownership_transitions` keeps one identity
through these steps:

- Checkbox → Container → Slider;
- semantic surface added, then removed;
- in-place theme replacement;
- Button;
- region on, unchanged, then off;
- a second node omitted, retired and recreated under the same key;
- back to Checkbox.

After every step it requires three things:

- retained order, bounds and paint commands equal to a fresh runtime;
- every computed style belonging to its node's current family;
- region revisions existing exactly for active region nodes.

Unmodified base fails only the final check, that a repaint of an unchanged
checkbox reuses its computed style. A negative control that ignores surface
transitions fails the ownership invariant after the surface is removed.

### Results

Base vs cleanup, 8 rounds:

| Workload | Change | Faster in |
| --- | ---: | ---: |
| #190 identical write (18,004 nodes) | −2.6% | 6/8 |
| #190 one label, region / app | −3.0% / −4.4% | 6/8, 7/8 |
| `ordinary_path` rows 1k / 3k unchanged | −3.0% / −8.2% | 8/8 |
| `ordinary_path` mixer unchanged / fader | −6.1% / −8.1% | 8/8 |
| Editor-shaped interactions | −0.4 to −2.5% | 5–8/8 |
| Identity benchmark; mounts | ±2% | — |

The pre-change profile attributed about 8% of self time to these deletes.
The measured saving is smaller: sampled delete cost overstated what removing
them saves.

## 2. Pending-buffer memory pilot

### Two overheads

- **Representation:** each record is 1,384 bytes (`Description` 736 plus 648
  of metadata).
- **Capacity:** the buffer is cleared, not freed, between descriptions. With
  the December toolchain's doubling growth, #190's 18,004 items sit in 32,768
  slots, so 45.35 MB is retained against 24.9 MB in use. The slack never
  shrinks, even after the tree does. (The November runtime grew this
  fixture's buffers to exact sizes; the overhead depends on the growth
  policy.)

### Policy, without changing `Pending_Item`

`pending_buffer_begin_description` records the largest previous description
over a window of 8 described frames. At the end of a window, if the retained
capacity exceeds the peak plus one eighth by more than a quarter, the empty
buffer is freed and then reallocated at the peak plus one eighth. Freeing
first means a trim never raises the peak; an allocation failure falls back
to an empty buffer. Growth within a frame is unchanged.
`Frame_Stats.pending_buffer_trims` counts trims.

### Memory

The live column is real live memory: `mem.Tracking_Allocator` was the
persistent backing allocator, so it includes every allocation and sidecar.

| Scenario | Base buffer → policy | Live memory, base → policy | Peak | Allocations | Trims |
| --- | --- | --- | --- | --- | ---: |
| Steady, 18,004 nodes, 40 frames | 45.35 → 28.03 MB | 140.3 → 122.9 MB (−12%) | unchanged | +1 | 1 |
| Large → small (3,000 → 100 rows) | 45.35 → 0.94 MB | 78.4 → 34.0 MB | unchanged | +2 | 2 |
| Small → large | 45.35 → 29.98 MB | 139.5 → 124.2 MB | lower (129 vs 145 MB) | +1 | 1 |
| Alternating 3,000/100 every frame | 45.35 → 28.03 MB | 144.8 → 127.5 MB | unchanged | +1 | 1 (no thrash) |
| ±5% churn | 45.35 → 29.38 MB | 144.7 → 128.7 MB | unchanged | +1 | 1 |
| Two runtimes (outputs), large / small | 45.35 → 28.03 / 2.83 → 2.83 MB | 139.8 → 122.5 / 12.7 → 12.7 MB | unchanged | +1 / 0 | 1 / 0 |
| 6,002 nodes (moderate slack) | 11.34 → 11.34 MB | unchanged | unchanged | 0 | 0 |

Frame times were unchanged in every scenario. Against HEAD, the combined
change set (cleanup, retention and sized frees) produced:

- #190 identical write −7.7% and label −5 to −8%;
- mixer −3 to −8%;
- rows −1 to −9%;
- editor-shaped interactions within ±2.5%.

One noisy `ordinary_path` resize result (+6%, faster in 1 of 6 rounds) came
out −0.6% (faster in 6 of 8) on an 8-round rerun.

### Compaction not needed

With capacity right-sized, the buffer holds what the live tree needs. The
largest optional payload, `semantic_surface_style` (200 bytes), would save at
most about 3.6 MB at 18k nodes (about 3% of live memory). That would require
a new sidecar with its own allocation, plus changes to every writer and to
the reuse gate. It isn't worth that against the 17 MB the policy saved.

### Accounting fix found along the way

Before this pilot, churn appeared to leak 35 MB per cycle in
`persistent_requested_bytes_live`.

- **Ground truth:** the tracking allocator showed real live memory identical
  on every cycle.
- **Cause:** retired nodes and other per-object state were freed with a
  size-less `free`, so the tracking allocator counted the call without
  subtracting the bytes.
- **Fix:** `persistent_free_object` frees these with `size_of(T)`, which
  removes about 85% of the drift.
- **Remaining drift:** what is left (about 5.6 MB per cycle) comes from
  frees that report fewer bytes than were requested, such as strings built
  with spare capacity.
- **Implication:** churn memory claims should use tracking-allocator ground
  truth, as this record does. The mount-time storage profiles in earlier
  records involve no frees and are unaffected.

## Validation

- `./tools/test.sh` (Odin `dev-2026-11`): all packages pass, including 641
  runtime tests and the native contracts.
- `odin test runtime` with `dev-2026-12-nightly`: 641 pass.
- The retention tests reserve capacity explicitly, so they hold under either
  compiler's growth policy. The first version assumed doubling and failed
  under `dev-2026-11`.
- Scratchpad `main`: 262 of 262 frontend tests pass, plus the inert harness.
