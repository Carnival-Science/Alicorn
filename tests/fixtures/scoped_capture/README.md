# Scoped pointer capture: Windows review fixture

This fixture uses the public interaction-scope API to claim a pointer down on
an ordinary button. It shows the number of events delivered to the scope and
the last pointer position. It is intended for display-backed validation; it
does not simulate input or assert results automatically.

Build from the repository root on Windows with the pinned AccessKit dependency:

```powershell
. .\tools\common.ps1
$access = Get-AlicornAccessKit
$repo = (Get-Location).Path
& C:\odin\odin.exe build tests\fixtures\scoped_capture "-collection:alicorn=$repo" '-out:out\scoped_capture.exe' @($access.CompilerArguments)
Copy-Item C:\odin\vendor\sdl3\SDL3.dll out\SDL3.dll
.\out\scoped_capture.exe
```

Adjust the Odin path for the local installation. If the DLL is already in use,
close the fixture before copying it or running `tools/test.ps1`. Drag the button beyond the
window and release; check that Down and Up each advance once, Move advances,
and the final coordinates fall outside the client area. Resize by dragging a
window edge, check that the contents redraw during the drag, and repeat the
capture gesture. An unexpected Cancel, missing Up, or stuck button is a failure
to investigate. This manual check does not prove reentrancy or event ordering
inside a modal resize loop; the host and runtime automated tests cover their
respective dispatch and cancellation paths.
