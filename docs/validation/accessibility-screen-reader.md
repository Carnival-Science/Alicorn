# Screen-reader validation

The project maintainer confirmed the physical Windows and macOS screen-reader
checks summarized in the [final #103 acceptance matrix](issue-103-final.md).
The recorded scope includes Narrator/NVDA and VoiceOver interaction, editable
controls including slider adjustment, modal containment, and traversal of the
bounded million-row virtual collection.

The matrix preserves details not supplied with the confirmation, including
exact reader versions and some per-session traces. Automated Windows UI
Automation and native projection tests provide additional contract evidence.
This is representative physical validation, not comprehensive accessibility
conformance; some custom widget patterns may remain incomplete. Linux has an
experimental AccessKit AT-SPI adapter with automated client contract evidence
and a bounded-list keyboard traversal probe, but no physical Orca session yet.
The traversal probe has not yet been run in the recorded Linux session; see the
[Linux #167 research](../research/issue-167-linux-accesskit.md).
