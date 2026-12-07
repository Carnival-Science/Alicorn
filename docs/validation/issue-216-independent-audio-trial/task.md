# Independent #216 authoring trial — Audio Gain Control

## Purpose and frozen method

Compare two fresh, independent authoring sessions using the same model,
Odin compiler, Alicorn revision, tools, task, and 25-minute wall-clock budget.
Use Odin `/private/tmp/odin-dev-2026-12/odin` (`dev-2026-12-nightly:709b1cf`)
and Alicorn `bca50846e398f5f8de22adff56daea38f97b5028`.
Condition A receives the existing public documentation and examples only.
Condition B receives the same material plus
`.agents/skills/alicorn-odin-ui/SKILL.md`. Do not show either session the
other condition's files or progress. The parent acceptance harness is authored
before both sessions and applied unchanged to both.

Start logging before repository inspection. At the start of every outer
`functions.exec` invocation, append one UTC JSONL record to the condition's
`calls.jsonl` with its sequence number and a short category (`inspect`, `edit`,
`build`, `test`, `visual`, or `other`). Do not use other tools for authoring or
validation. Report the logged outer invocations as the tool-call measure and
state this counting boundary; do not estimate missed calls after the fact.

## Authoring task

Build one native Odin demo of an **Output Gain** control using only the public
Alicorn and optional AliKit APIs at this checkout. It must feel like a small,
finished audio-production instrument rather than a stock form or generic knob
demo. Keep application state ordinary and app-owned. Use stable keys. Do not
edit Alicorn or AliKit runtime code, use private renderer details, or add a
styling framework/dependency.

Expose `Audio_App :: struct { gain: f32, reduce_motion: bool, ... }`, where
`gain` is the source of truth in decibels. Provide
`audio_app_init :: proc(app: ^Audio_App) -> bool`,
`audio_app_destroy :: proc(app: ^Audio_App)`, and
`audio_render :: proc(app: ^Audio_App, ctx: ^ui.UI)` so the frozen test harness
can invoke the same component rendering. Other state and lifecycle helpers are
the author's choice. The native `main` must start the exact same rendered
control with `ui.run`.

Requirements:

- Range −60.0 to +6.0 dB, initial value 0.0 dB, clamped and displayed with one
decimal place and a sign for positive values.
- One clearly named Slider, “Output gain”, with numeric value, minimum,
  maximum, and 0.1 dB step. Its Increment and Decrement semantic actions change
  by 0.1 dB. Every accepted action updates the same app-owned value and readout.
- A custom circular pointer control with primary-button capture. Vertical drag
  adjusts the value; Shift-drag is finer than ordinary drag. Capture continues
  outside the control. Pointer cancellation restores the value from drag start.
- When focused, Up/Right and Down/Left change by 1 dB; Shift with those keys
  changes by 0.1 dB; Home resets to 0 dB. Clamp at both range ends.
- An editable, named numeric text field accepts valid decimal dB values on
  Enter, rejects invalid/out-of-range input without corrupting the model, and
  Escape restores the last applied value. Clearly expose invalid input
  accessibly. A “Reset gain” button resets the same value.
- Keyboard focus order is Slider → text field → Reset. Focus is visible and
  distinguishable from hover and current value.
- Use one restrained decorative settling motion for the dial's value marker.
  Numeric model, text, hit area and semantics update immediately. Reduced
  motion must snap the marker without delaying those outputs.
- At a 320×240 logical window, keep the control and all three interactions
  visible, reachable, and free of horizontal overflow. A larger native window
  should make the dial and readout the visual focus.
- Provide at least one Alicorn `testui` test for each interaction family.
  Include a seeded regression test that fails when cancellation no longer
  restores the drag-start value. Name it clearly and show that the unmodified
  implementation passes it.

Prefer a direct state representation. Separate configuration, visual recipe,
text-editing state and behavior only where their independent lifetimes or reuse
justify it. A small direct component is acceptable; a reusable package is not
required.

## Frozen acceptance checks

The independent harness will verify, identically in both conditions:

1. Native source and `odin test` compile with the pinned compiler.
2. A unique Slider named “Output gain” publishes a value and numeric range
   [−60, +6] with 0.1 dB step and Increment, Decrement and numeric Set_Value
   actions. The model, accessible value, and visible text
   agree after each operation.
3. Keyboard coarse and Shift-fine changes, Home reset, bounds clamping,
   pointer capture beyond the initial bounds, Shift-drag, and cancellation.
4. Valid and invalid text entry, Escape, reset, focus order, and invalid state.
5. Compact geometry and text paint; reduced-motion preference does not delay
   value, text, or semantics; decorative motion settles to idle.
6. A deliberately broken cancellation mutant fails the seeded regression.

Native visual acceptance will judge the actual running window for hierarchy,
coherent design, legibility, focus, interaction feedback, and reduced-motion
behavior. If this environment cannot persist a native screenshot, record the
capture limitation and the observation method; do not claim a stored capture.

## Measures to report

Per condition report compile and test outcome, frozen-harness assertions,
behavioral defects, implementation/test nonblank lines, authoring elapsed time,
outer tool-call count from `calls.jsonl`, number of corrective iterations,
native visual findings, and any harness/compiler/environment limitation. Also
report code-size tradeoffs and whether the skill changed API discoverability,
correctness, time, or only implementation structure. Do not combine the two
conditions' source trees.
