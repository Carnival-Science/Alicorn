# AliKit catalog website

This is the AliKit catalog source inside Alicorn at `kit/website/`. It documents
components maintained under `kit/` and links them to Alicorn’s UI and runtime
guides. Applications consume both through one Alicorn checkout and one
`alicorn` collection.

## Develop and build

Run these commands from the Alicorn repository root:

```sh
cd kit/website
npm ci
npm run dev      # http://localhost:4321
npm run build    # static output in kit/website/dist/
npm run preview
```

The pre-build hooks copy `kit/components.json` to the site’s public directory
and stage authored SVG targets from
`kit/docs/research/authoring-reliability/references/`. These targets are design
illustrations, not screenshots of desktop application output.

## Publication

The catalog is published as part of the Alicorn documentation site at
<https://carnival-science.github.io/Alicorn/components/>. Its source remains in
this repository at `kit/website/`; component guides and research records are
under `kit/docs/`. Update these sources and the registry together when a public
component contract changes.

The former standalone AliKit Pages address redirects to the Alicorn catalog.
The redirect files under `redirect/` preserve old catalog URLs.

## Content map

- `src/content/docs/index.mdx` — landing page and component cards.
- `src/content/docs/components.md` — package catalog and ownership overview.
- `src/content/docs/components/*.mdx` — runnable examples, copy guidance, parts,
  appearance, keyboard/accessibility, conformance, API, limits, and source maps.
- `src/content/docs/compatibility.md` — unified imports and component maturity.
- `src/content/docs/manifest.mdx` — registry fields and download.

The site publishes the actual Odin examples and API contracts. It does not
recreate components in JavaScript or embed desktop screenshots.
