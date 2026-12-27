# Linux AccessKit bridge and AT-SPI screen-reader path

**Question:** Can Alicorn project its existing semantic tree through AccessKit
on Linux without adding an application-owned tree, expanding million-row
collections, or polling? What does the real Linux AT-SPI path support today?

**Decision (2026-12-25):** **GO for an experimental Linux AT-SPI adapter.**
The pinned AccessKit C archive already contains the Unix AT-SPI adapter, and
Alicorn can feed it through the existing semantic projection and action queue.
Automated AT-SPI client checks pass for roles, names, focus, activation,
disabled-state changes, `SetTextContents`, selection, caret placement, and
bounded tree export. Idle observation found no AccessKit wake or CPU growth.

**NO-GO for closing Linux screen-reader acceptance.** No physical Orca session
was performed, and AccessKit Unix 0.24.0 has concrete transport limits listed
below. Linux remains an experimental, automated-contract-validated adapter, not
a certified screen-reader experience.

## Environment

| Item | Value |
| --- | --- |
| Host | NixOS 26.11.20260831.34ab990 (Zokor), Linux 7.2.2 x86_64 |
| Session | Wayland (`WAYLAND_DISPLAY=wayland-0`), Mango 0.16.2, `NO_AT_BRIDGE=1` |
| Odin | `dev-2026-12-nightly:709b1cf` |
| SDL3 | 3.4.14 |
| wgpu-native | v29.0.1.1, installed by `tools/setup_linux_wgpu_native.sh` |
| AccessKit C | 0.23.1, static Linux x86_64 library |
| AccessKit Unix crate | 0.24.0 (dependency of AccessKit C 0.23.1) |
| `odin-accesskit` pin | `119494c05d1867bede38ce43175fd14c7b157efc` |
| AT-SPI test stack | at-spi2-core 2.60.6, pyatspi 2.58.1, dbus 1.16.2 |
| Head revision | `e304420e01a19a0a7af9e83b3c563fbf03075dd9` plus this branch |

The recorded session had `NO_AT_BRIDGE=1` and no system AT-SPI service running.
Validation started `at-spi-bus-launcher --launch-immediately` from a Nix shell,
set `org.a11y.Status.IsEnabled=true` on the session bus, and queried it with
`python3` + `pyatspi`. This is an explicit AT-SPI test setup, not a claim that
every Mango login starts an accessibility bus.

## Inventory

- **Alicorn semantic projection.** The backend-neutral snapshot/delta API and
  `host/sdl3/accessibility/projection.odin` already provide stable AccessKit
  node IDs, roles, bounds, states, actions, numeric ranges, text runs,
  text selections, live-region metadata, and bounded collection records. The
  native host calls `native_accessibility_sync` only after a description or
  geometry change; `native_accessibility_sync_plan` returns idle for unchanged
  revision/inset/scale. There is no second app-owned tree.
- **`odin-accesskit` binding.** The pinned standalone package wraps the
  AccessKit C ABI and the Windows/macOS subclassing adapters. It intentionally
  documents Linux x64 as core-binding-only; it does not wrap the Unix adapter.
  Its bootstrap already verifies and extracts
  `lib/linux/x86_64/static/libaccesskit.a` from the pinned ZIP and returns
  `-ldl -lpthread -lm` on Linux. Linux has no shared linkage because the
  release `.so` has no SONAME.
- **AccessKit C Unix adapter.** The AccessKit 0.23.1 header and archive expose:
  - `accesskit_unix_adapter_new(activation, action, deactivation)` — no window
    handle argument;
  - `accesskit_unix_adapter_free`;
  - `accesskit_unix_adapter_update_if_active`;
  - `accesskit_unix_adapter_update_window_focus_state`;
  - `accesskit_unix_adapter_set_root_window_bounds` (documented as meaningful
    only under X11 because Wayland has no global window position).
- **Threading and lifecycle.** AccessKit Unix owns a global background D-Bus
  thread using `async-io`/zbus. Activation, action, and deactivation handlers
  always run on another thread. Dropping an adapter sends an asynchronous
  `RemoveAdapter` message, so a handler can race with host teardown. This
  required a callback registration layer rather than passing `^Host` as C
  userdata.
- **Security.** AT-SPI is a session-bus protocol, with no additional OS
  permission prompt. Text payloads are copied out of the C request before it is
  freed, capped at 1 MiB, accepted only for text-input roles, and selection
  payloads are resolved against the current persistent projection. Unsupported
  actions are dropped rather than synthesized as pointer input.

## Implementation

- `host/sdl3/accessibility/unix_callbacks.odin` declares the small Unix adapter
  C boundary against the pinned `accesskit_c` archive and owns a fixed 64-slot
  callback registry. Handlers receive a monotonic registration ID rather than a
  host pointer. `unregister` marks the slot removing and waits for in-flight
  callbacks before the host can be retired; late callbacks fail lookup. This
  keeps memory bounded and prevents use-after-free after AccessKit's
  asynchronous adapter removal.
- `host/sdl3/accessibility/accesskit.odin` now compiles the tree-update builder,
  activation/action callbacks, and node actions on Linux, creates the Unix
  adapter with the three callbacks, forwards window focus changes, submits
  incremental revisions through `update_if_active`, and unregisters callbacks
  before destroying the adapter. Deactivation clears the adapter revision so a
  later activation sends a complete tree. Existing action parsing, ownership,
  text-selection validation, and host-wake routing are shared unchanged.
- `native/sdl_gpu/application_loop.odin`,
  `native/sdl_gpu/secondary_window_host.odin`, and
  `host/sdl3/application.odin` enable the existing adapter lifecycle on Linux
  for primary, secondary, and hosted WebGPU windows.
- `tools/common.sh` now defaults Linux native helpers to Odin's shared
  wgpu-native library with an SDK rpath, matching the existing macOS rule. This
  avoids the duplicate `rust_eh_personality` symbol when `host/sdl3` tests link
  both AccessKit and wgpu-native statically.
- `tests/fixtures/accessibility_contract` adds `Set_Text_Selection` to its
  field description and adds `query_linux.py`, an AT-SPI-only probe parallel to
  the existing UIA/AX probes.

No per-row expansion, new application semantic model, timer, or polling loop
was added. The Linux path consumes the same projection records and action queue
as Windows/macOS.

## Target matrix

| Target | Result | Evidence and boundary |
| --- | --- | --- |
| Wayland compositor / Mango | PASS (automated) | App launches and publishes an AT-SPI application/frame tree. AccessKit's root-window bounds are left unset; AT-SPI extents are therefore window-relative, not global screen coordinates. |
| AT-SPI / Orca availability | PARTIAL | AT-SPI D-Bus bus + `pyatspi` client passed with at-spi2-core 2.60.6. The recorded session had `NO_AT_BRIDGE=1`; the bus was explicitly launched for the test. Orca 50.2 was not run physically. |
| Focus and activation | PASS (automated) | AT-SPI `Component.grabFocus` produces focused state; button `Action.click` toggles the guarded action between enabled and disabled; button bounds are non-empty. Physical focus-ring/no-input checks remain manual. |
| Text input/selection | PARTIAL | `EditableText.setTextContents` updates the app-owned field; `Text.setSelection(0,1,5)` publishes selection `(1,5)`; `Text.setCaretOffset(3)` publishes caret 3 and no selection; focus is retained. AccessKit Unix 0.24.0 returns `editing operation is not supported` for `insertText`/`deleteText`, and it does not emit `ReplaceSelectedText`. |
| IME composition | PENDING | Runtime/input contracts exist, but no physical IME client was exercised. AccessKit intentionally publishes committed text and selection, not transient preedit. |
| Modal boundaries | PASS (automated) | On `20_responsive_overlays`, AT-SPI click on `Actions` opens a `menu` with `Remove from queue…`; clicking it opens a `dialog` named `Remove recording`. Initial focus is on `Cancel`; an AT-SPI `grabFocus` on the background `Actions` button did not steal focus, and clicking `Cancel` closed the dialog. Physical focus-ring review remains manual. |
| Virtualized collections | PASS for bounded export; PARTIAL for traversal | The 1,000,000-row fixture exports 48 list items (40 visible + 8 horizon rows) with 49 retained semantic entities. AT-SPI Action exposes `click`, not paging; horizon items have no Component interface. The pinned adapter does not offer direct offscreen-item lookup or a collection paging action. Keyboard/pointer scrolling remains the working-set mover. |
| Screen-reader announcements | NO-GO as-is | AccessKit Unix emits `Announcement` from a node's changed/changed name only; it does not expose a separate live-region string value, and status-bar roles here have no Text/Value interface. A status whose message changes only in `value` may be silent to an AT-SPI live-region listener. |
| Lifecycle and teardown | PASS (automated) | Adapter create/sync/focus/shutdown, late callback rejection, concurrent teardown waiting for an in-flight callback, fresh-ID slot reuse, and 44 `host/sdl3/accessibility` tests passed. |
| AccessKit packaging | Static only on Linux | The pinned release has no SONAME, so shared Linux AccessKit linkage is rejected; the static archive links `-ldl -lpthread -lm`. |
| Control Gallery | Blocked by an unrelated Linux chrome check | `examples/08_control_gallery` requests `window_decorations=.Integrated_Title_Bar`; the Linux SDL_GPU menu adapter accepts only `.System`, so startup fails before accessibility. The contract fixture, overlay fixture, and million-row fixture supplied the Linux evidence instead. |

## Validation evidence

### Automated checks

- `odin test host/sdl3/accessibility` with the pinned AccessKit archive:
  **44 tests passed**. Linux tests cover callback registration/removal,
  concurrent teardown, slot reuse, and adapter lifecycle; the existing
  projection-builder tests now also execute on Linux.
- `tools/test.sh --odin <Odin dev-2026-12>`: **PASS (exit 0)** after installing
  the pinned wgpu-native library. It ran the AccessKit binding ABI/external
  consumer checks, foundation (779 tests), host/fonts (31), host/sdl3 (21),
  host/sdl3/accessibility (43), native/sdl_gpu (166), gallery and other
  packages, text-input/navigation contracts, and restoration checks.
- `tests/fixtures/accessibility_contract/query_linux.py` produced JSON evidence
  with `"result": "PASS"` for focus, editable value, selection, caret, bounds,
  and guarded-action transitions through AT-SPI. The recorded JSON is
  [raw evidence](../validation/raw/issue-167-query-linux.json).
- `pyatspi` traversal of `./out/alicorn_sdl_gpu --accessibility-virtualization`
  showed one `list` with 48 `list item` children (Record 1 … Record 48), not one
  million, while the fixture reported 1,000,000 logical rows and 49 retained
  semantic entities.
- `tests/fixtures/accessibility_contract/query_linux_virtualization.py` now
  checks the bounded AT-SPI list and pages forward/back with synthetic keyboard
  events. It was added after the recorded session and has not yet been run;
  its output is not part of the validation evidence above. Even when it passes,
  it proves that ordinary key input refreshes the bounded working set, not that
  Orca can enumerate an arbitrary offscreen row by stable ID or announce it.

## Bounded AT-SPI traversal and #253

The host projection keeps the full logical collection count separate from its
currently exported child records. Linux therefore does not materialize one
AT-SPI child per logical row. The existing probe observed a bounded child list;
the new client probe exercises ordinary Page Down/Page Up input and checks that
the child list moves while staying under 64 items.

This gives Linux a usable bounded-tree path for keyboard-driven traversal, but
does not satisfy #253's stronger on-demand-addressing question. The pinned
AccessKit Unix adapter does not expose paging through `AT-SPI Action`, and its
unrealized horizon items have no `Component` interface. A client cannot request
an arbitrary offscreen item by stable identity through the current AT-SPI tree.
The remaining phase needs an AT-SPI collection/table provider contract or an
upstream adapter feature that can resolve an item and request realization; it
must preserve the existing bounded projection and should not add a million
retained nodes. The keyboard probe is automated contract coverage, not evidence
for direct lookup or physical Orca speech.

### Idle and update cost

- While the accessibility contract fixture sat idle for 5 seconds, the
  AccessKit `async-io` thread had **0 new voluntary context switches**
  (541 → 541), and process CPU ticks stayed at **21 user / 10 system**. No
  AccessKit idle wake occurred.
- The sync plan is a constant-time revision/inset/scale check when nothing
  changes; `native_accessibility_sync` returns without allocating a snapshot or
  calling the adapter. A clean update-volume probe (`ui.run`, one semantic
  revision per cycle) reported `revision=2, a11y_updates=2` at baseline and
  `revision=10, a11y_updates=10` after 8 cycles: **one submitted update per
  semantic revision, zero dropped actions**, with no per-frame update while
  idle. The same probe also showed `activation_wakes=1`. On a semantic change,
  one delta is submitted from the existing projection; activation or a
  geometry/scale change builds one bounded full update from the exported
  working set. Million-row logical collections retain only the working set, so
  no per-interaction whole-document expansion is introduced by the Linux
  adapter.

## Concrete gaps and next steps

1. **Physical Orca run.** Start the AT-SPI bus, set
   `org.a11y.Status.IsEnabled=true`, launch the Control Gallery, and record
   Orca speech with keyboard navigation, slider changes, text editing,
   selection, dialogs/modal focus, and notices. This is required before any
   Linux screen-reader parity claim.
2. **Upstream binding.** `odin-accesskit` still wraps only Windows and macOS
   adapters. Move the Unix declarations and callback adapter into that package
   and pin a new revision when it is published; until then Alicorn carries the
   small local ABI declaration.
3. **AccessKit Unix limits.** `insertText`/`deleteText`/`ReplaceSelectedText`
   are not available through the current AT-SPI bridge; live announcements do
   not carry `value` or description; status string values are not exposed by a
   Text/Value interface; collection paging actions and direct offscreen-item
   lookup are not exposed through AT-SPI; Wayland has no global window bounds.
   Treat these as upstream/platform limitations, not as Linux support. See also
   the separate [AccessKit scroll-position research](accesskit-scroll-upstream.md).
4. **Modal and IME validation.** Physical Orca modal and physical IME
   composition/commit checks remain pending; the automated modal contract
   passed on `20_responsive_overlays`. Keep the existing dirty-driven wake
   policy and do not add polling for either.
5. **Control Gallery startup.** On Linux the gallery currently requests an
   integrated title bar that `native_menu_prepare` rejects before any window is
   shown. Fix or gate that Linux chrome request before expecting a gallery
   Orca session; the contract, overlay, and million-row fixtures cover the
   accessibility transport independently.
6. **No broad-distribution claim.** The evidence is one NixOS/Mango x86_64
   session with a static AccessKit archive under explicit at-spi2-core setup.

## Reproduction

```sh
# Toolchain (explicit paths used in this pass)
sh tools/setup_linux_odin.sh /tmp/opencode/odin-dev-2026-12
sh tools/setup_linux_wgpu_native.sh /tmp/opencode/odin-dev-2026-12
sh tools/bootstrap_alikit.sh

# Project checks
nix shell nixpkgs#clang nixpkgs#binutils nixpkgs#python3 nixpkgs#unzip \
  nixpkgs#pkg-config -c sh -c '
  export ODIN_ROOT=/tmp/opencode/odin-dev-2026-12
  export PATH="/tmp/opencode/odin-dev-2026-12:$PATH"
  export LIBRARY_PATH=/nix/store/63ai3hhggv9r9bxvw2qmzml9gh108b9h-sdl3-3.4.14-lib/lib
  export NIX_LDFLAGS="-L$LIBRARY_PATH"
  export LD_LIBRARY_PATH="$LIBRARY_PATH"
  export CC=clang AR=ar
  sh tools/test.sh --odin /tmp/opencode/odin-dev-2026-12/odin
'

# AT-SPI fixture evidence (with at-spi2-core launched and IsEnabled=true)
sh tests/fixtures/accessibility_contract/run.sh
python3 tests/fixtures/accessibility_contract/query_linux.py

# Bounded million-row tree
./out/alicorn_sdl_gpu --accessibility-virtualization
```
