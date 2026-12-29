# Kit agent guidance

AliKit is Alicorn’s reusable component collection, maintained in this repository
under `kit/`. Keep application commands, domain state, ranking, routing, and
dispatch in the consuming application. Keep reusable interaction behavior in
Kit and use Alicorn’s public UI and runtime APIs. Do not add a second component
lifecycle or access private runtime storage.

All Kit packages use the Alicorn collection. Public import paths have the form
`alicorn:kit/<package>`; consumers do not configure a separate `alikit`
collection or pin a second checkout.

## Before changing a component

- Read the repository map and change boundaries in [Development](../docs/development.md).
- Check the [component catalog](docs/components.md) to confirm what exists and
  which layer owns each responsibility.
- Read that component’s API guide. For the Command Palette, start with the
  minimal [Quick Start](examples/command_palette_quick_start/main.odin) and use
  the [reference app](examples/command_palette/main.odin) for its composed
  workspace. Dialog and Data Grid also have small Quick Starts.
- For tree integrations, follow [Tree View](docs/tree-view.md) and
  [its example](examples/tree_view/main.odin). Keep the hierarchy,
  visible-row projection, expansion/loading policy, and item actions in the
  application.
- For copyable composites, follow [Icon Picker](docs/icon-picker.md) and
  [its example](examples/icon_picker/main.odin). Keep named parts, change
  drawing locally, and express bespoke behavior as ordinary application state
  plus public scoped input.
- Preserve caller-owned state and stable item identities. Check the API guide
  for borrowed-value lifetimes before retaining data.
- Follow Alicorn’s [five-point component authoring standard](../docs/component-authoring.md):
  a complete copyable implementation, composable parts, styling and motion,
  keyboard/accessibility contracts, and TestUI conformance.
- Apply the two-consumer rule before moving shared behavior into the runtime.
  Two closely related Kit components do not count as independent consumers.

## Validation

Run a focused package check from the Alicorn repository root:

```sh
./tools/test.sh kit/command_palette
```

Run the full repository suite before proposing a Kit behavior change:

```sh
./tools/test.sh
```

On Windows, `kit/tools/test.ps1 -Odin odin` runs the Kit package and example
suite. Native host setup and AccessKit requirements are documented in
[Getting Started](../docs/getting-started.md). Headless tests do not validate
operating-system IME candidate windows, physical screen-reader sessions, or
native pixels; state those limits when relevant.

Keep the external-consumer fixtures under `kit/tests/external_consumer/` and
the copy recipes in `kit/components.json` working when changing public packages.
Update the catalog and component guide when a public package, ownership
contract, or copy closure changes. Record measured decisions in
[the component research records](docs/research/issue-003-parts-pilot.md) or a
successor record.
