# Documentation

The published site is <https://alicorn.carnival.science/>. The component
catalog and its site source now ship in this repository: browse the
[AliKit catalog](../kit/docs/components.md), its
[machine-readable registry](../kit/components.json), and the
[catalog site source](../kit/website/).

These pages follow `master`. For the released API, use the
[v0.2.7 documentation](https://github.com/Carnival-Science/Alicorn/tree/v0.2.7/docs).
Read the [v0.2.7 upgrade notes](migrations/v0.2.7.md) before moving from v0.2.6,
and the [v0.3.0 upgrade notes](migrations/v0.3.0.md) before moving from v0.2.7 to
an unreleased revision.

## Build an application

1. [Getting Started](getting-started.md) — run, test and change a counter.
2. [Idiomatic Alicorn](idiomatic-alicorn.md) — build a checklist with stable task IDs.
3. [Learning path](../examples/README.md#learning-path) — pick the next runnable lesson.

Use the [application guide](guide.md) for larger programs, the
[layout guide](layout.md) for sizing and positioning, and the
[recipes](recipes.md) for individual controls.

Keep these at hand:

- [API reference](reference.md)
- [Themes](themes.md)
- [TestUI](../testui/README.md) — test an application without a window.
- [Component authoring](component-authoring.md) — the standard for reusable parts.
- [AliKit component catalog](../kit/docs/components.md) — packages, examples,
  composition guides, and source.
- [Using Alicorn in an application](consumer.md) — the source archive, offline
  builds, package imports and packaging.
- [Upgrade notes](migrations/v0.2.7.md), the
  [AliKit consolidation guide](migrations/kit-consolidation.md), and the
  [API compatibility policy](api-compatibility.md).
- [Choosing Alicorn](choosing-alicorn.md) — where it fits and where it does not.
- [Authoring skill](../.agents/skills/alicorn-odin-ui/SKILL.md) for coding agents.

## Integrate with a platform

- [Host-owned UI loops](hosted-runtime.md) — own the window and event loop.
- [WebGPU status and testing](webgpu-migration.md) – the default native renderer
  and the SDL_GPU development override.
- [Plugin editors](plugin-host.md)
- [Secondary windows](secondary-native-windows.md)
- [Native menus and title bars](native-menus-and-integrated-titlebar.md)
- [Scroll capture](scroll-capture.md)
- [Restoring UI state](durable-ui-restoration.md)
- [Build from another build system](build-contract.md) — compiler arguments,
  libraries and notices as JSON.
- [Packaging](packaging.md) and the [Windows link recipe](native-link-recipe.md)

## Understand the runtime

- [Architecture](architecture.md) — ownership, identity, invalidation, semantics.
- [Update diagnostics](application-mutation-diagnostics.md) — find old data on screen, and
  why work ran.
- [Performance evidence](performance.md)
- [Font fallback](unicode-font-fallback.md) and [icon assets](icon-assets.md)

## Work on Alicorn

- [Development](development.md) — repository map, checks, diagnostics and the
  release checklist.
- [WebGPU decision log](webgpu-architecture-decisions.md)

## Records

Dated evidence, kept for provenance. The guides above are current; these may not be.

- [Research](research/README.md) — questions, decisions and why.
- [Validation](validation/README.md) — what was run, and where.
- [Benchmarks](benchmarks/README.md) — measurements.
- [Commit ledgers](releases/) — every commit in
  [v0.2.7](releases/v0.2.7-commit-ledger.md),
  [v0.2.5](releases/v0.2.5-commit-ledger.md) and
  [v0.2.4](releases/v0.2.4-commit-ledger.md).
- [Archive](archive/README.md) — superseded records.
