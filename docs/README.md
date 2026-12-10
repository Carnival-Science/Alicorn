# Documentation

The published documentation site is
<https://carnival-science.github.io/alicorn-website/>. It includes the guide,
the reference, the research records, and the AliKit component catalog. The site
is maintained in the separate
[Carnival-Science/alicorn-website](https://github.com/Carnival-Science/alicorn-website)
repository; component pages are authored in `alicorn-kit` and synced there at a
pinned revision. This repository keeps the former `/Alicorn/` Pages URL as a
redirect.

Application developers should start with
[Getting Started](getting-started.md): install Odin, obtain the consumer
archive, and build an external app with the consumer helper. The detailed
[consumer guide](consumer.md) covers offline rebuilds, TestUI, optional
packages, and application packaging.

Contributors who are changing Alicorn itself should use the
[Development guide](development.md) for the full checkout, maintainer
dependencies, and repository checks.

The current release is [Alicorn v0.2.4](../CHANGELOG.md), released 2026-12-01.
The same changelog contains the v0.1.0 through v0.2.4 release history, and the
[v0.2.4 commit ledger](releases/v0.2.4-commit-ledger.md) lists its commits
since v0.2.3.

## Use Alicorn

- [Progressive application guide](guide.md) — build interfaces from basic
  controls through native integration and accessibility.
- [Layout guide](layout.md) — choose Row, Column, grow, compression,
  fit-content, Grid, Split, adaptive regions, positioned children, scrolling,
  and virtualization by the problem you need to solve.
- [Component recipes](recipes.md) — copyable patterns behind the live
  [Control Gallery](../examples/08_control_gallery/README.md): forms,
  virtualization, tabs, drag reorder, split/Grid layout, positioned text,
  modals, menus, notices, themes, and motion.
- [Component authoring](component-authoring.md) — the five-point standard,
  document template, exemplars, extraction rule, and verification loop for
  reusable components.
- [Alicorn Odin UI skill](../.agents/skills/alicorn-odin-ui/SKILL.md) — a
  version-aware route from built-in controls to complete custom components,
  tests, and native review.
- [Consumer recipes](consumer-recipes.md) and
  [consumer component authoring](consumer-component-authoring.md) —
  archive-contained examples and reusable component contracts for external
  application work.
- [API reference](reference.md) — public Odin API and runtime contracts.
- [Choosing Alicorn](choosing-alicorn.md) — workload fit and architectural
  tradeoffs.
- [Typed themes](themes.md) — author, validate, and apply themes.

## Understand the runtime

- [Architecture](architecture.md) — ownership boundaries, retained execution,
  invalidation, semantics, and scheduling.
- [Host-owned UI loops](hosted-runtime.md) — the `Hosted_Runtime` contract,
  application callbacks, host services, menus, chrome, input, and diagnostics.
- [Embeddable plugin editors](plugin-host.md) — the Windows Phase B child-HWND
  adapter for CLAP/VST3-style hosts, scoped input, shared device, optional
  accessibility, device recovery, and the Wayland floating fallback.
- [SDL_GPU to WebGPU migration](webgpu-migration.md) — the opt-in renderer,
  phase status, slice records, and evidence.
- [Durable UI restoration](durable-ui-restoration.md) — persistent identity and
  restoration behavior.
- [Application mutation diagnostics](application-mutation-diagnostics.md) —
  diagnosing application-state changes and invalidation.
- [Native menus and integrated titlebars](native-menus-and-integrated-titlebar.md).
- [Secondary native windows](secondary-native-windows.md).
- [Scroll capture](scroll-capture.md).
- [Icon assets](icon-assets.md).
- [Unicode font fallback prototype](unicode-font-fallback.md) — current
  face-registry stage and remaining shaping/platform gates.

## Develop and distribute

- [Contributor guide](development.md) — repository map, checks, fixtures, and
  diagnostics.
- [Native linking recipe](native-link-recipe.md).
- [Native application packaging](packaging.md).
- [Performance evidence](performance.md) and the [benchmark index](benchmarks/README.md).

## Active research

- [#143 layout continuity](research/issue-143-layout-continuity.md) — the
  narrow opt-in class `ui.motion_continuity` supports, and what snaps.
- [#145 motion priority and clocks](research/issue-145-motion-qos.md) — why
  there is no motion QoS policy or second clock.
- [#244 and #246 styling foundation](research/issue-244-246-styling-foundation.md) —
  typed properties and named visual parts in AliKit Radio Group and Segmented Control.
- [#248 ordered visual effects](research/issue-248-effects.md) —
  benchmark-only ordered fill/stroke prototype; no public effect API decision yet.
- [#252 typed style reload and inspection](research/issue-252-typed-style-reload-inspection.md) —
  bounded candidate adoption and read-only provenance; no general styling
  language or mandatory watcher.
- [#162 host-owned presentation](research/issue-162-host-owned-presentation.md) —
  the bounded SDL_GPU presenter boundary is complete; the WebGPU renderer
  consumes the same borrowed paint list and caller-owned submission rules.
- [#168–#171 native presentation cost](research/issue-168-native-presentation.md) —
  Metal baseline; one render pass and merged glyph draws adopted; per-owner mesh
  caching and damage repaint rejected for SDL_GPU.
- [#169 native mesh locality](research/issue-169-native-mesh-locality.md) —
  fixes text-mesh invalidation when unrelated selection surfaces move in the
  paint stream.
- [#191 and #192 observed regions and keyed selection](research/issue-191-192-observed-regions.md) —
  NO-GO for observed-read or change-receipt APIs and for a keyed-invalidation
  primitive; explicit regions stay preferred, with a selection recipe.
- [#261 authoring audit](research/issue-261-authoring-audit.md) — ranked
  friction for new and existing authors: silently dropped repeated identities,
  `testui` and `ui.run` divergence, private Runtime reads in examples, and
  upgrade breakage.
- [#305 `ui.run` ownership and lifetime](research/issue-305-ui-run-ownership-and-lifetime.md) —
  why the browser `ui.run` returns before the session starts, the portable
  state/`on_start`/`on_stop` shape, what the host guarantees and rejects, and
  the browser evidence and its limits.
- [#109 typed sizing research](research/issue-109-completion-plan.md) —
  v0.3.0 follow-up research. v0.2.x includes fixed sizing, bounded fit-content
  width and height for Row/Column Containers, and definite-parent percentage
  width; broader allocated-parent sizing relationships remain deferred.

## Platform status and validation

- [Current validation records and runbooks](validation/README.md).
- [Final Windows/macOS acceptance matrix](validation/issue-103-final.md).
- [Linux NixOS/Mango validation](validation/linux-nixos-mangowc-2026-10-23.md).

Older research notes and point-in-time validation reports are preserved under
[the documentation archive](archive/README.md). They provide provenance; use
the current guides and acceptance matrix for present project status.
