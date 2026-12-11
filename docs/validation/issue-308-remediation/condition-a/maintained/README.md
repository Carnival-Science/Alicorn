# Cueboard A remediation copy

Run from the Alicorn root:

```sh
./tools/run.sh docs/validation/issue-308-remediation/condition-a/maintained
```

The label editor, Actions button, and status remain above the scrollable
details. The rundown retains each recording's original key and checkbox state
when reversed. Monitoring keeps its three buttons and the original Home/End
behavior. The bounded virtual list is inside the details scroller.

The Actions click schedules menu opening after the frame, when the retained
button is available as an anchor. The menu and confirmation are described in
`render_overlays`. Alicorn retires the menu and restores its opener. The
application owns dialog dismissal and restores focus after the modal retires.

Package-level state supports both targets. `on_start` creates the text buffer
and starts catalog preparation. The native worker posts a wake and the UI
adopts readiness on its own thread. The browser prepares the deterministic
catalog on its owner thread. `on_stop` joins the native worker and releases
application storage.

See [the remediation record](../../README.md) for replay and captures.
