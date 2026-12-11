# Maintenance request

Apply this change to your existing Field Session Cueboard. Preserve behavior not mentioned here and keep the first version available for comparison.

- Support a compact 430 by 540 logical viewport at 1.5× text size. Keep Actions and its confirmation reachable, keep Rundown sized to its entries, and let Cue library scroll when space is limited.
- Change the initial rundown order to Footsteps, Closing call, Wind pass, Opening ambience. Keep each entry's initial enabled state with the same recording and preserve retained identity through reordering.
- Edit the supplied catalog-status component into a compact card. Keep the loaded count visible and add a full-width line reading **Available for this take** when ready. At enlarged text, the note must wrap inside the card.
- Give Monitoring a clearer persistent selected treatment. Add Home and End behavior while the Monitoring control owns keyboard focus: Home selects Stereo, End selects Mono, regardless of which child option currently has focus. Tab continues out of the control.
- Extend the app's deterministic checks for these changes. Report changed files and the exact check commands.
