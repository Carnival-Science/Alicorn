# Native accessibility contract fixture

This small app exposes a named button, an editable text field, a stateful
button that can become disabled, and a named status value that changes when
the button is activated. It exercises the native UIA, AX, and AT-SPI trees
produced by the Alicorn integration.

The Windows, macOS, and Linux probes use their operating-system accessibility
APIs. They do not import Alicorn semantic IDs or inspect Alicorn runtime data.

## Build and launch

From the repository root, run the platform script:

```sh
sh tests/fixtures/accessibility_contract/run.sh
```

On Windows PowerShell:

```powershell
.\tests\fixtures\accessibility_contract\run.ps1
```

Keep the fixture open while running a query probe in a second terminal.

## Query the native tree

On macOS, from the repository root:

```sh
swift tests/fixtures/accessibility_contract/query_macos.swift
```

The first run may prompt for Accessibility permission for Terminal (or the
Swift runner). If macOS denies the query, enable that app under System
Settings → Privacy & Security → Accessibility, then rerun the probe.

On Windows PowerShell, from the repository root:

```powershell
.\tests\fixtures\accessibility_contract\query_windows.ps1
```

The Windows AccessKit fragment root currently exposes the generic name
`Alicorn`; the probe uses that root name to find the fixture window. The
macOS probe finds the native window by its application title.

On Linux, the probe requires Python 3 with `pyatspi` and a running AT-SPI
accessibility bus on the session bus. With an AT-SPI-enabled desktop session:

```sh
python3 tests/fixtures/accessibility_contract/query_linux.py
```

If the desktop session has not started the AT-SPI bus, start
`at-spi-bus-launcher --launch-immediately` and expose
`org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled` as `true` before
launching the fixture. The Linux probe verifies roles, names, focus, editable
text `SetTextContents`, text selection, caret placement, button activation,
and the guarded-button enabled sequence through AT-SPI. It does not claim
window-resize control, because the AccessKit Unix adapter has no Wayland
window-position API.

The million-row fixture has a separate Linux traversal probe. Start it in one
terminal:

```sh
./out/alicorn_sdl_gpu --accessibility-virtualization
```

Then run this in another terminal:

```sh
python3 tests/fixtures/accessibility_contract/query_linux_virtualization.py
```

The probe finds the collection through AT-SPI, checks that its exported items
are ordered and bounded, focuses it, sends Page Down and Page Up through the
AT-SPI device-event API, and checks that each new working set remains bounded.
AT-SPI keyboard event synthesis must be available in the desktop session. The
probe does not speak the rows or replace a physical Orca pass; it records the
limits of the adapter's current exported tree.

The probes check the window and control names/roles, field value and focus,
native value setting, and activation that changes the status value. The fixture
adopts AccessKit `SetValue` requests into its application-owned controlled text
buffer on the next wake; this is the application-side action handling required
by Alicorn's explicit ownership model. The Windows and macOS probes
resize the window through the platform accessibility API and verify that
the editable field's native bounds grow with it. The probes also invoke the
state toggle through that API and require the guarded button to report enabled,
disabled, then enabled. Successful probes emit JSON evidence, including
before/after bounds and the guarded-button state sequence; a failed property,
resize, or action exits with a diagnostic.

## Screen-reader check for a virtualized collection

The native host executable also includes Alicorn's million-row collection
fixture. Build it with the normal platform test command, then launch:

```sh
./out/alicorn_sdl_gpu --accessibility-virtualization
```

On Windows, use `.\out\alicorn_sdl_gpu.exe --accessibility-virtualization` after
running `tools/test.ps1`. Navigate the list with VoiceOver, Narrator, or NVDA;
confirm the collection announces its million-item size and the current row,
and that moving beyond the initially exposed rows continues to reveal rows.
The fixture prints the exported working-set range and handled focus, paging,
and reveal requests to its launching terminal. Record where navigation stops
or whether it requires an explicit scroll/reveal action. This is a bounded
working-set acceptance check, not a promise that every logical row is retained
in the platform tree simultaneously.

## Manual screen-reader validation

The project maintainer confirmed physical VoiceOver, Narrator, and NVDA checks
on the integrated #103 candidate, including traversal across the million-item
collection's bounded exported working set. Exact reader versions and detailed
session traces were not recorded. See the [final acceptance matrix](../../../docs/validation/issue-103-final.md)
and the [validation record](../../../docs/validation/accessibility-screen-reader.md).
The UIA/AX probes remain useful for repeatable checks of roles, names, values,
actions, focus, status, and bounds; they complement physical screen-reader
testing. The Linux AT-SPI probes add automated contract and bounded traversal
coverage; physical Orca navigation and speech are recorded in the
[#167 research record](../../../docs/research/issue-167-linux-accesskit.md).

The bounded-memory tests alone do not prove navigation across gaps in the
exported platform tree. The physical traversal check confirmed the tested
working-set path; repeat it when changing semantic projection or host actions.
