# Issue #198 — Grouped Select: Audacity Snap-to audit

Date: 2026-12-01. Disposition: **GO for the grouped-consumer contract**. The
original Audacity registry shape fits Alicorn's bounded single-level group API
without losing option identity, order, or category membership. This is an
adapter-feasibility audit and regression fixture; it is not an upstream
Audacity code migration.

## Source model checked

The audit pins Audacity source to commit
[b07d114150d44bc9bb8f61923ba0ff370ec12b93](https://github.com/audacity/audacity/tree/b07d114150d44bc9bb8f61923ba0ff370ec12b93).
The registry types in
[SnapUtils.h](https://github.com/audacity/audacity/blob/b07d114150d44bc9bb8f61923ba0ff370ec12b93/au3/libraries/au3-snapping/SnapUtils.h)
distinguish registry supergroups from visible SnapRegistryGroup nodes. The
toolbar orders registry branches as beats, triplets, time, video, cd in
[SnapUtils.cpp](https://github.com/audacity/audacity/blob/b07d114150d44bc9bb8f61923ba0ff370ec12b93/au3/libraries/au3-snapping/SnapUtils.cpp).

The visible registry contains exactly five option groups and 25 options:

| Visible group | Stable Audacity identifiers | Count | Existing presentation |
| --- | --- | ---: | --- |
| Beats | bar, bar_1_2, bar_1_4, bar_1_8, bar_1_16, bar_1_32, bar_1_64, bar_1_128 | 8 | Inlined items, separated from Triplets |
| Triplets | triplet_1_2, triplet_1_4, triplet_1_8, triplet_1_16, triplet_1_32, triplet_1_64, triplet_1_128 | 7 | Inlined items, separated from Beats |
| Seconds && samples | seconds, deciseconds, centiseconds, milliseconds, samples | 5 | Labeled submenu |
| Video frames | film_24_fps, ntsc_29.97_fps, ntsc_30_fps, film_25_fps | 4 | Labeled submenu |
| CD frames | cd_75_fps | 1 | Labeled submenu |

The leaf definitions and labels are in
[BeatsSnapFunctions.cpp](https://github.com/audacity/audacity/blob/b07d114150d44bc9bb8f61923ba0ff370ec12b93/au3/libraries/au3-snapping/details/BeatsSnapFunctions.cpp),
[TimeSnapFunctions.cpp](https://github.com/audacity/audacity/blob/b07d114150d44bc9bb8f61923ba0ff370ec12b93/au3/libraries/au3-snapping/details/TimeSnapFunctions.cpp),
and
[FrameSnapFunctions.cpp](https://github.com/audacity/audacity/blob/b07d114150d44bc9bb8f61923ba0ff370ec12b93/au3/libraries/au3-snapping/details/FrameSnapFunctions.cpp).
[SnappingToolBar.cpp](https://github.com/audacity/audacity/blob/b07d114150d44bc9bb8f61923ba0ff370ec12b93/au3/src/toolbars/SnappingToolBar.cpp)
confirms that Inlined groups share the menu level and get a separator at the
group end, while non-inlined groups become labeled submenus. The registry
currently declares no disabled item or disabled group state.

## Alicorn adaptation and regression

Alicorn Select groups are deliberately one level deep, capped at 32 groups and
128 options. Audacity's three supergroups are registry namespaces, not an
additional user-visible category level. The five visible groups therefore map
directly to five Select_Group values.

Audacity identifiers are stable strings while Select uses application-owned
u64 keys. A consumer should retain a bidirectional identifier-to-key table;
keys must not be derived from array positions. The headless fixture models that
table with disjoint key ranges (1001–1008 for Beats, 2001–2007 for Triplets,
3001–3005 for time, 4001–4004 for video, and 5001 for CD); it explicitly
checks the persisted default mapping bar_1_8 → 1004 and the returned mapping
5001 → cd_75_fps. A changed result key maps back to the string passed to
ProjectSnap::SetSnapTo. Existing all-enabled registry entries use
disabled=false; the Select API can still represent future disabled choices.

Alicorn renders the previously inlined Beats and Triplets categories with
labeled, semantic Group headers. This makes their boundary explicit to
keyboard and assistive-technology consumers. It differs visually from Audacity's
separator-only treatment while preserving each category and its option order.
No nested menu or extra framework is required.

The new headless regression fixture in runtime/select_audacity_test.odin mirrors
all five groups, all 25 labels/order positions, and the persisted bar_1_8 key.
It verifies End/Home navigation, type-ahead reveal into CD frames, controlled
selection of cd_75_fps, and focus restoration. Existing grouped Select tests
continue to cover pointer selection, disabled options and groups, long-list
virtualization, semantic group parenting, and flat-API compatibility.

Verification on 2026-12-01: `tools/test.ps1 -Odin C:\odin\odin.exe` passed;
the runtime suite reported 594 successful tests, including this fixture.

## Limits

This is a source-contract check against a pinned Audacity commit and an
Alicorn-side interaction test. The Audacity repository itself has not been
modified, and no application build or physical Audacity session is claimed.
A real port should keep the identifier map in Audacity and confirm the changed
Beats/Triplets header presentation with its owners.

## Decision

The original #198 acceptance—Audacity can adopt grouped Select without dropping
its Snap-to categories or stable item identity—is supported. Keep the bounded
single-level API and the explicit key map. Do not add nested groups for this
registry.
