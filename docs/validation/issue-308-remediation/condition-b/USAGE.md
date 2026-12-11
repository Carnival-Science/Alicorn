# Cueboard B remediation copy

Run from the Alicorn root:

```sh
./tools/run.sh docs/validation/issue-308-remediation/condition-b
```

Actions opens the shared context menu. Reset rundown opens a modal with
Confirm and Cancel. Both describe in `render_overlays`; Escape dismisses each
and returns focus to Actions. The label editor and status sit outside a
scrollable details region containing the rundown, monitoring controls, bounded
virtual list, and toolbar. The text controls adjust text scale.

The app record survives the browser entry point returning. `on_start` creates
the buffer. Native catalog preparation uses a worker and a wake. The browser
build prepares its small deterministic catalog on the owner thread.
`on_stop` joins any worker and destroys the buffer.

See [the remediation record](../README.md) for replay and captures.
