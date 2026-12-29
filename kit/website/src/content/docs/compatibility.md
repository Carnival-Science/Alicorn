---
title: Compatibility and component maturity
description: How Kit components share Alicorn’s source distribution and public API compatibility policy.
---

AliKit is part of the Alicorn source distribution under `kit/`. Kit packages
import Alicorn packages from the same checkout, so consumers use one source
revision and one Odin collection. There is no separate Kit/Alicorn compatibility
pair or Kit dependency lock.

## Import migration

Older examples used the `alikit:` package namespace and a second collection.
Use the unified paths and one collection:

| Before | Now |
| --- | --- |
| `alikit:tree_view` | `alicorn:kit/tree_view` |
| `alikit:command_palette` | `alicorn:kit/command_palette` |
| `-collection:alicorn=<alicorn> -collection:alikit=<alicorn-kit>` | `-collection:alicorn=<alicorn-checkout>` |

For a consumer with Alicorn vendored at `vendor/alicorn`:

```sh
odin build . -collection:alicorn=vendor/alicorn
```

## Compatibility policy

Alicorn’s foundational APIs follow the repository’s
[API compatibility policy](https://github.com/Carnival-Science/Alicorn/blob/master/docs/api-compatibility.md).
Kit component maturity is documented with each package and in
[the component registry](https://github.com/Carnival-Science/Alicorn/blob/master/kit/components.json).
When a component changes its public contract, update its guide, examples, tests,
copy recipe, and catalog entry together.

Use the Alicorn repository’s supported Odin compiler and native setup from
[Getting Started](https://github.com/Carnival-Science/Alicorn/blob/master/docs/getting-started.md).
Run the repository checks for code changes and build the catalog website with:

```sh
cd kit/website
npm ci
npm run build
```

The website’s source maps point into `kit/`, while core UI/runtime documentation
lives at the repository root.
