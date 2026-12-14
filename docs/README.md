# Documentation

The published site is <https://alicorn.carnival.science/>. It is maintained in
[alicorn-website](https://github.com/Carnival-Science/alicorn-website), with
component pages synced from AliKit at a pinned revision.

The current release is [v0.2.4](../CHANGELOG.md#024---2026-12-01). v0.2.5 is being
prepared; its [changelog](../CHANGELOG.md#025---unreleased) and
[upgrade notes](migrations/v0.2.5.md) describe what is on `master`.

## Build an application

Read these in order.

1. [Getting Started](getting-started.md) — install Odin, vendor Alicorn, build and
   test a first application.
2. [Application guide](guide.md) — from basic controls to native integration.
3. [Layout guide](layout.md) — choose a layout tool by the problem.
4. [Recipes](recipes.md) — copyable patterns, each with complete source.
5. [Examples](../examples/README.md) — runnable lessons.

Keep these at hand:

- [API reference](reference.md)
- [Themes](themes.md)
- [TestUI](../testui/README.md) — test an application without a window.
- [Component authoring](component-authoring.md) — the standard for reusable parts.
- [Using Alicorn in an application](consumer.md) — the source archive, offline
  builds, optional packages and packaging.
- [Upgrade notes](migrations/v0.2.5.md) and the
  [API compatibility policy](api-compatibility.md).
- [Choosing Alicorn](choosing-alicorn.md) — where it fits and where it does not.
- [Authoring skill](../.agents/skills/alicorn-odin-ui/SKILL.md) for coding agents.

## Integrate with a platform

- [Host-owned UI loops](hosted-runtime.md) — own the window and event loop.
- [WebGPU status and testing](webgpu-migration.md) — try the opt-in renderer.
- [Plugin editors](plugin-host.md)
- [Secondary windows](secondary-native-windows.md)
- [Native menus and title bars](native-menus-and-integrated-titlebar.md)
- [Scroll capture](scroll-capture.md)
- [Restoring UI state](durable-ui-restoration.md)
- [Packaging](packaging.md) and the [Windows link recipe](native-link-recipe.md)

## Understand the runtime

- [Architecture](architecture.md) — ownership, identity, invalidation, semantics.
- [Mutation diagnostics](application-mutation-diagnostics.md) — find out why work ran.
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
  [v0.2.5](releases/v0.2.5-commit-ledger.md) and
  [v0.2.4](releases/v0.2.4-commit-ledger.md).
- [Archive](archive/README.md) — superseded records.
