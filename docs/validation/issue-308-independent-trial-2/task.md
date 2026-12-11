# Field Session Cueboard

Build a small native application for preparing a field-recording session. Use the supplied Alicorn consumer archive, versioned public docs, examples, and UI authoring skill. Keep behavior in ordinary Odin application state; do not create a new framework.

- Start with a **Session label** text field containing `Marshlight — Session 04`. It accepts Unicode editing, has a visible focus indicator, and a meaningful accessible name.
- Show a **Rundown** with Opening ambience, Wind pass, Footsteps, and Closing call in that order. Each entry has its own enabled checkbox; Opening and Closing start enabled, the other two start disabled. One reusable row procedure owns all four entries. **Reverse rundown** changes visual order without transferring enabled state, selection, or retained identity to another entry. The procedure that draws Rundown owns its content-sized container and nests another container for the rows.
- An **Actions** control opens a menu with **Reset rundown**. That action asks for confirmation before restoring the session label and rundown defaults. Escape dismisses either transient surface and returns focus to its opener. Confirm and Cancel have distinct actions.
- Display a scrollable **Cue library** with 1,000 deterministic entries (`Take 0001` through `Take 1000`). Realize only the visible range and a small overscan. Prepare cue metadata asynchronously on native builds and show **Library ready: 1000 takes** when the result is adopted. Avoid polling or recurring redraw after loading. Reuse the supplied catalog-status component where suitable, adapting its copy and appearance in the app.
- Compose a **Monitoring** choice with Stereo, Mid-side, and Mono options. It starts in Stereo, supports pointer and keyboard interaction, exposes an accessible name and selected state, and keeps selection visible. The supplied copyable segmented-control example is available if useful; do not depend on AliKit.
- The app follows host light/dark appearance and keeps text, selected state, and keyboard focus legible. Use Alicorn's supported application entry point and lifetime contract.
- Expose a small app package with `App` and `render(^App, ^ui.UI)` so independent checks can exercise it. Include a short usage note explaining initialization, async completion, and teardown.
- Supply deterministic checks for the main interaction paths. Record the compiler version, Alicorn revision, docs/examples consulted, elapsed time, commands run, and unfinished work. Keep the feature set small enough to review.

This is a product brief, not a visual benchmark. A clear, coherent field-session tool is the goal.
