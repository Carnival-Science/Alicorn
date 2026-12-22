# Recording review

This native example keeps its action bar on screen while the recording details
scroll. At a 430 × 540 logical window and 1.5× text, the note cards grow to fit
wrapped text and the details viewport takes the remaining height.

From the repository root:

```sh
./tools/run.sh examples/20_responsive_overlays -- --large-text
./tools/test.sh examples/20_responsive_overlays
```

The `--large-text` preview sets the scale on the content so a later system
appearance update keeps the preview intact. Omit the flag to follow the
system text size. Resize the window and
scroll to “The original recording is preserved in the session archive.” The
Actions button stays available at the bottom.

Click Actions to open its menu, or right-click it to open the same menu at the
pointer. “Publish review” is intentionally disabled. Choose “Remove from
queue…” to open the confirmation, then use Escape or Cancel to return focus to
Actions. Remove updates the status card. Both launch paths use the same menu
commands and semantics.

`render` describes the ordinary content and opens the menu by request.
`render_overlays` describes the menu and modal after that content closes.
The application owns the dialog's open flag and marks Cancel with
`ui.initial_focus`. Alicorn restores focus when the menu or the dialog closes.

The tests exercise both menu launch paths, semantic roles, disabled state,
Escape, focus restoration, and compact layout. One assertion finds a
published note below the scroll clip, while the glyph visibility assertion
fails until a scroll reveals it. Native window review checks rendered pixels.
