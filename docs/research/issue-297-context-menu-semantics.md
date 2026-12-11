# Issue #297: semantic roles for transient menus

Research and validation record, 2026-12-10.

## Finding

Generic transient context-menu rows and the default `Text_Field` editing menu
were emitted as ordinary Buttons. The SDL AccessKit and browser adapters
already mapped `Menu` and `Menu_Item`, but the shared runtime menu composition
did not publish those roles or the collection relationship. As a result,
assistive technology could encounter menu commands as unrelated buttons.

## Contract

- A transient menu with command rows publishes one stable `Menu` collection.
- Each command publishes a stable `Menu_Item` identity, parent and collection
  IDs pointing at that menu, and a zero-based position among command rows.
  Separators do not consume a position.
- The menu publishes its realized item count and `Dismiss` action.
- Enabled rows expose `Focus` and `Press`; disabled rows expose the
  `Disabled` state and no activation action.
- Menu dismissal retires the menu and its row semantics. Existing focus
  restoration and application command ownership are unchanged.
- Explicit non-menu semantics on a caller-owned popup remain authoritative.
- Native AccessKit keeps zero-based item positions. Browser ARIA payloads use
  one-based `aria-posinset` values and preserve `aria-setsize`.

The runtime publishes menu collection semantics after describing the shared
popup, so the semantic resolver also reads a collection's pending logical count
when synchronizing its rows before the collection entity is retained. This
keeps `size_of_set` valid on the first publication.

## Validation

| Check | Result |
| --- | --- |
| Runtime context-menu navigation, disabled item, activation, focus restore, dismissal and semantic retirement | Pass |
| TestUI default text editing menu roles, positions, count and enabled/disabled actions | Pass |
| Retained menu row-count change and removed-row semantic retirement | Pass |
| Browser accessibility payload roles, parent links, disabled state, count and one-based positions | Pass |
| Native SDL3 AccessKit projection roles, collection cardinality and item position | Pass |
| Full runtime package | 697/697 passed |
| Full TestUI package | 107/107 passed |
| Browser host package | 21/21 passed |
| Native SDL3 accessibility package | 25/25 passed |
| `js_wasm32` UI package build | Not run to completion: `wasm-ld` is unavailable in this environment |

The browser check validates the serialized accessibility payload; it does not
exercise a physical browser screen reader. The AccessKit projection tests
validate native publication data, not announcements from a physical assistive
technology session. Those remain platform acceptance checks.
