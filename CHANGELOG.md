# Changelog

All notable Alicorn and included AliKit changes are recorded here. The Kit
source retains its project history and attribution.

## [Unreleased]

A deliberate source break for applications. Read the
[v0.3.0 upgrade notes](docs/migrations/v0.3.0.md).

### Changed
- **AliKit ships with Alicorn.** Import a component as `alicorn:kit/<package>`
  and use the single `alicorn` collection. Applications no longer need a
  separate AliKit checkout, revision pin, or bootstrap command. See the
  [consolidation guide](docs/migrations/kit-consolidation.md).
- **One program value.** Callbacks, overlays, bindings, menus and window chrome
  move from `ui.run` parameters into `ui.Program(T)`, which also drives
  `ui/webgpu.run`, the browser `run`, `ui.open_window` and `testui.open`.
- **Callbacks receive `ui.Application_Context`** in place of `^ui.Runtime`, and
  `on_start` in place of a waker.
- **Host services are procedures.** `ui.quit(ctx)`, `ui.clipboard_get(ctx)` and
  the rest replace `UI_Host_Services`, `on_services` and the `ui_*` procedures.
- `ui.window_open` is now `ui.open_window`.
- `testui.open` takes a program; the callback-by-callback form is
  `testui.open_host`. The stale description check is on by default.
- **Windows that share state stay current.** When your code runs in one window, the
  other is described too, on both native hosts and in `testui.open`. Remove any
  `ui.wake` or `invalidate_root` whose only purpose was to update another window.
  The SDL_GPU host no longer describes the main window for every pointer movement
  in the second one. See [secondary windows](docs/reference.md#secondary-windows).
- **`align=.Center` and `.End` align text in Rows and Columns.** A text with no
  height took the whole height of its Row and drew at the top, so its label sat above
  the button beside it; a text with no width filled its Column and drew at the left.
  Both now place the text's own box. Labels in existing windows move; `.Stretch` and
  authored sizes do not change, and long text wraps where it did. See
  [what to check](docs/migrations/v0.3.0.md#text-in-rows-and-columns).
- **Tree View rows show hover, selection and keyboard focus.** They drew no background
  at all. Set `Options.hide_row_surface` if your `row_hook_proc` draws one, or replace
  `tree_view.ROW` in your theme.
- **Palette rows take their appearance from `palette_parts.ROW`,** and the highlight fills
  the row where it stopped 2 units short. `ROW_HOVER_KEY`, `ROW_PRESSED_KEY` and
  `ROW_VISUAL_PADDING` are gone. Pass `presentation=.Custom` to `item_begin` for a row
  that draws its own background.

### Added
- **Motion can be inspected without a window.** `testui.moment` is where everything is
  drawn right now, and `moment_compare` tells two of them apart in words. `expect_still`,
  `expect_settled` and `expect_no_jump` check it frame by frame. A captured application
  takes `--frames 0,50,100,200` for a strip of one change and what moved, and `--watch KEY`
  ([#346](https://github.com/Carnival-Science/Alicorn/issues/346)). See
  [TestUI](testui/README.md#motion).
- **Your own button looks.** `ui.button_look("app.play", recipe)` declares an appearance,
  and `look=` uses it. There is nothing to register and no limit to share. A component
  brings its default and `Style_Theme.button_looks` replaces it. `Button_Recipe.outline`
  draws an outline that follows selected and disabled. This replaces
  `Button_Variant.Custom_1` to `.Custom_8`, which were on master but in no release;
  [move them](docs/migrations/v0.3.0.md#button-looks). See
  [looks of your own](docs/reference.md#looks-of-your-own).
- `presentation=.Surface` on `ui.button_begin` paints a button's look under content you
  describe.
- **Experimental: drag files out of what they are described on.** `ui.drag_file(ctx, path)`
  after a row, picture, panel or canvas makes it a source, tells a drag from a press, and
  returns how the drag ended. `ui.can_drag_files` says whether the host can. Windows only.
  A host with its own `File_Drag_Service` changes `start` to take `paths: []string` and
  return a `File_Drag_Outcome`; calls to `ui.start_file_drag` stay as they are. See
  [dragging files out](docs/reference.md#dragging-files-out).
- **Experimental: point at what a canvas draws.** `ui.canvas_targets` and
  `ui.canvas_target` make markers, clips or handles something to hover, press, drag and
  reach by arrow keys and screen reader, with one retained node for all of them. See
  [targets](docs/reference.md#canvas-targets).
- **Experimental: select the targets in an area of a canvas**, by a rectangle or a free
  outline, with `area` in `ui.canvas_targets`. Alicorn draws the outline, and describes
  nothing until it is finished
  ([#345](https://github.com/Carnival-Science/Alicorn/issues/345)). See
  [an area](docs/reference.md#canvas-area). `testui.drag_through` drags along a path.
- **Experimental: parts of a canvas go to their new places.** Draw each under a number with
  `ui.canvas_part_push`, and when it is described somewhere else it is shown on its way,
  with no description and no upload for the frames between
  ([#340](https://github.com/Carnival-Science/Alicorn/issues/340)). Lines can join two
  parts and names can follow one. See [parts](docs/reference.md#canvas-parts).
- **Experimental: new parts of a canvas can come in, and pulse.** `ui.canvas_part_reveal`
  fades, grows and moves one to its place after a delay, and `ui.canvas_part_pulse` repeats
  until it is no longer wanted. Alicorn keeps the time, with no description for the frames
  between ([#354](https://github.com/Carnival-Science/Alicorn/issues/354)).
- A picture travels on (`ui.motion_travel`) from a canvas that stays and shows nothing any more.
- **Experimental: gradients and glows on `ui.canvas`,** with `ui.canvas_gradient_push`
  and `ui.glow`, and a `shadow` on `ui.panel`. All give way to flat colors for increased
  contrast and reduced transparency.
- `--contrast increased` and `--transparency reduced` for headless captures.
- `ui.set_primary_window_always_on_top` keeps an application's own window above others.
  `ui.set_window_always_on_top` still acts only on a secondary window.
- **Smooth drawing on `ui.canvas`, always.** Lines, polylines, circles and waveforms
  have smooth edges and even thickness at every angle and scale, and a polyline is one
  connected stroke. Level and upright shapes sit on whole pixels. `ui.ring` and `ui.arc`
  are new; use them in place of rings built from lines. Nothing needs to be turned on.
  A canvas holds four times as many vertices, and a small circle takes 6 of them in
  place of 48. See the [quality record](docs/research/canvas-rendering-quality.md).
- **`ui.canvas_waveform` is continuous.** It drew at most 512 separate bars, which came
  apart on wide windows. It now fills every physical pixel and draws the samples
  themselves when zoomed in. `style=.Bars` draws separate bars, evenly spaced, and none where it is silent.
- **Experimental: `ui.canvas`.** Describe lines, rectangles, circles and waveforms
  where you describe controls. Alicorn detects changes, keeps the geometry, resolves
  it at the final size, and reports a stale drawing. A drawing too large to show
  whole is a hard error that names the canvas and the first command left out. See
  [described drawing](docs/reference.md#described-drawing-experimental).
- **Build Alicorn from any build system.** `tools/build.sh --print-config` and
  `tools/build.ps1 -PrintConfig` print the compiler arguments, libraries and notices
  an application needs as JSON, from the code that `tools/build` runs. Use it in
  place of sourcing files from `tools/`. See the [build contract](docs/build-contract.md).
- **Your own linker flags.** `tools/build`, `run` and `test` accept
  `-extra-linker-flags` and merge it with Alicorn's. Odin rejected the second one.
- `ALICORN_CACHE_DIR` shares AccessKit between checkouts.
- `package_macos.py --build-config` takes libraries and notices from the build
  contract, and removes the development search paths of libraries it bundles.
- `ui.dialog`, `ui.geometry_surface`, `ui.open_context_menu`, and `width`,
  `height` and `grow` on `ui.text`.
- `testui.click` by accessible name and `testui.press_key`.
- **Test menus, dialogs, closing, timers and windows without a window.**
  `testui.open` now runs a program on the host code `ui.run` uses, so menu
  shortcuts, `on_dialog`, `on_close_requested`, `ui.schedule_after`,
  `ui.open_window`, window activation, file drops and drag autoscroll behave as
  they do in the application. See
  [TestUI](testui/README.md#menus-dialogs-windows-and-time).
- `testui.type_text`, and `testui.advance_time` running every timer due on the
  way. The stale description check covers every open window.
- `testui.scheduled_work` names what a window waits for (a timer, motion, a tooltip,
  the caret), so a test can tell future work from an idle window.
  `testui.advance_time` also takes a `time.Duration`.
- **A test fails when a window may never sleep.** `testui` returns the new
  `Status.Repeating_Wake` when describing the application calls `ui.schedule_after`
  with no input, and names the line. It uses the description the stale check already makes, so it adds
  none and moves no time. Arm the wake from a handler or callback instead. See
  [a wake that repeats](testui/README.md#a-wake-that-repeats).
- **See an application without a window.** `testui/capture` draws a frame to a PNG
  with the renderer `ui.run` uses, and writes its layout, semantics, focus and
  paint order as JSON. Run it from your executable
  (`--capture out/dialog --click "Open" --press Tab`) or from a test. Linux needs
  no display server. See the [capture guide](testui/capture/README.md)
  ([#314](https://github.com/Carnival-Science/Alicorn/issues/314)).
- **Capture is checked on Windows and can draw with WebGPU.**
  `tools/validate_capture.ps1` runs it in Windows CI and checks that no window
  appears. An application on `ui/webgpu` calls
  `capture_webgpu.use()` from `alicorn:testui/capture/webgpu` to be captured by
  the renderer its window uses; a test holds the two renderers' pixels together
  ([#332](https://github.com/Carnival-Science/Alicorn/issues/332)).
- **Follow a clock of your own.** `ui.motion_follow` places a playhead or anything
  else that moves steadily by a value and the time it was true. A sound can play
  without a single description or publication. See
  [motion_follow](docs/reference.md#follow)
  ([#145](https://github.com/Carnival-Science/Alicorn/issues/145)).
- **A drawing travels to where it is shown next (experimental).**
  `ui.motion_travel` starts a canvas at the place and size of the one that showed
  the same thing before, in another part of the window. See
  [motion_travel](docs/reference.md#travel)
  ([#328](https://github.com/Carnival-Science/Alicorn/issues/328)).
- **Number Field and XY Pad in AliKit.** `alicorn:kit/number_field` is dragged,
  stepped or typed with units, and gives one event for each step to undo.
  `alicorn:kit/xy_pad` sets two values with one point, and each also as a number,
  for the keyboard and assistive technology. See the
  [number field](kit/docs/number-field.md) and [XY pad](kit/docs/xy-pad.md) guides
  ([#173](https://github.com/Carnival-Science/Alicorn/issues/173),
  [#221](https://github.com/Carnival-Science/Alicorn/issues/221)).
- **A list keeps its current row in view.** Pass
  `current=ui.current_row(selected, query)` to `ui.virtual_list`: it scrolls when the
  row or the search text changes and lets the person scroll away in between. Do not
  save the list's node or call `virtual_list_ensure_visible` for this. See the
  [searchable list recipe](docs/recipes.md#a-searchable-list).
- **A search field tells assistive technology which row is highlighted.** Add
  `field=field.node` to `ui.current_row`. The keyboard stays in the field, and the
  native and browser hosts publish the row as its active descendant. A row that is
  filtered out or scrolled away is no longer named. `testui` reads it as
  `Element.active_descendant_id`. Not yet heard with a screen reader; see
  [what is outstanding](docs/research/searchable-lists.md#hearing-the-highlighted-row).
- [Eleven ideal programs](tests/ideal), each with a headless test, that the
  application API is designed against.

### Fixed
- **Tooltips follow the theme.** They were blue-grey in every theme. A tooltip now takes
  its background, border and text from the theme of the control it belongs to, follows a
  theme change while it shows, and keeps its text at 4.5:1 contrast or better. An
  application without a theme keeps the blue-grey. See
  [tooltips](docs/reference.md#tooltips).
- **The press that activates a window now acts on Windows and Linux,** as in other
  programs. It was dropped, so nothing could be dragged out of a window while another
  program was active, and a button needed two clicks. `SDL_MOUSE_FOCUS_CLICKTHROUGH=0` in
  the environment brings the old behavior back.
- WebGPU: a panel's shadow follows the panel while it moves. Its softness was
  measured where the panel had been laid out, so a drawer slid in with a gap
  beside it.
- Reduced transparency no longer turns a fill without any alpha into a solid one, which
  painted white behind outlines.
- ~~**A lost WebGPU device no longer keeps its memory.** The renderer abandoned its
  GPU handles after a device loss, which kept the old device and everything on it:
  about 380 MiB per loss in a scene with 1,024 images. It now releases them, on the
  native, plugin and browser hosts. If recovery fails four times, native `ui.run`
  (and `ui/webgpu.run`) returns `.Device_Lost` after `on_stop` instead of panicking.
  A real loss on D3D12 still aborts inside the shipped wgpu-native; see the
  [device-loss record](docs/research/issue-337-device-loss.md).~~ Implemented; the
  repeated D3D12 removal survival still waits on wgpu-native #650.
- **SDL_GPU override capture builds no longer link the WebGPU compositor.**
  `-define:ALICORN_RENDERER=sdl_gpu` selects the SDL_GPU offscreen capture path at
  compile time, so design-review captures build without the shared wgpu-native
  runtime and without the duplicate `rust_eh_personality` link error.
- **`--capture-after` captures an idle window.** The SDL_GPU host did not wait for
  the deadline, so an untouched window captured only when something else woke it,
  if at all. It now wakes once for the deadline, without drawing a frame or
  polling. The WebGPU host, which caught the deadline only on its periodic
  device-loss check and could be up to 250 ms late, waits for it too. This
  includes the default 2 s capture of `--diagnostics`, and adds
  `wait_deadline_capture_after` to the SDL_GPU exit summary.
  `tools/validate_capture_after.ps1` checks both hosts on real windows.
- **A tab on a draggable title bar can be dragged on macOS.** On the WebGPU host a
  region declared `.Interactive` inside a `.Window_Drag` one moved the whole window:
  AppKit decides from the last hover, and the hover looked only at the drag region.
  A window without menus, and every second window, also ignored `.Content_Title_Bar`.
  `tools/validate_titlebar_drag.py` drags a tab and the empty bar with real mouse
  events, on both hosts, title bar kinds and windows.
- **Closing a second window on macOS gives the main window the keyboard.** The main
  window looked active, but the first press only activated it.
- **macOS menu commands reach the window you are in.** The one menu bar sent every
  command to the main window, so Cut or Save with a second window in front acted on
  the wrong document. A command now goes to the second window when its own menus have
  it. In a system file panel, Select All, Cut, Copy, Paste, Undo and Redo edit the
  panel's text field. `testui` follows the same rule.
- **A screen reader hears each window's title.** Every window was announced as
  "Alicorn". The name follows `ui.set_window_title`.
- **AT-SPI reports where elements are on an X11 screen.** Positions were relative to
  the window. They still are in a Wayland session, which does not tell an application
  where its window is; see
  [accessible names and positions](docs/hosted-runtime.md#accessible-names-and-positions).
- **The Windows packager checks every bundled DLL.** It followed imports from the
  executable only, so a private library loaded at run time could need a DLL that the
  target machine does not have, such as `VCRUNTIME140.dll`, and still pass.
- **Controls inside a reused region work.** A region whose revision had not moved was
  skipped even when a control inside it had just been clicked, so the handler never
  ran and nothing reported it. A region, and each region around it, is now described
  when a control inside it has input waiting: a press from any device, a checkbox,
  slider, text field or Select value, or input for an interaction scope. Other regions
  are still skipped, and the handler still advances the revision. A reused region also
  keeps its interaction scopes, and a Select inside one can open. See
  [the reference](docs/reference.md#input-inside-a-region).
- **A closed Select leaves nothing for a screen reader.** Its list and its selected
  option stayed in the accessibility tree after the popup closed, with no place on
  screen and still offering Select. `testui.find` by the Select's label is no longer
  ambiguous after it has been opened once.
- **A handler may return early.** A description that delivered input is thrown
  away and described again before layout, so what a `return` skipped keeps its
  scroll position, focus and caret. Requests made once, such as `ui.after_frame`,
  `ui.motion` and `ui.initial_focus`, are kept. The discarded
  description is not reconciled either, which is a third to a half less of that
  work per input ([#324](https://github.com/Carnival-Science/Alicorn/issues/324)).
- **An interface that never settles is explained.** Development builds report which
  input started it and what kept asking, once per occurrence.
- **Tab bar scroll buttons** can take focus again after a scroll reaches one end and
  comes back.
- **An assistive press focuses the control it activates**, as a click does.
  Closing a dialog opened that way now returns focus to its opener, not to
  whatever had focus before.
- **Focus stays nearby when its control is disabled or removed.** It moves to the
  control beside it, where it used to go to a focusable ancestor or the first
  control in the window. The same applies when a dialog's opener has gone. See
  [the reference](docs/reference.md#when-a-focused-control-goes-away).
- **A handler can free text that was already described.** Alicorn kept pointers
  to the labels, text and keys it was given until the description ended, so
  clearing a field on submit, or deleting a labelled row, made it read freed
  memory. A description that delivers input now takes its own copies first. A
  description without input copies nothing. The [reference](docs/reference.md#how-long-arguments-must-live)
  lists how long each kind of argument must live
  ([#323](https://github.com/Carnival-Science/Alicorn/issues/323)).

### Documentation
- **[Delete what you are describing](docs/guide.md#delete-what-you-are-describing)**
  replaces the advice to queue deletions: change your state where the control
  returns, and return if the rest of the procedure would read what you destroyed.
  `ui.after_frame` remains the answer for [replacing a whole
  model](docs/guide.md#replace-a-whole-model)
  ([#325](https://github.com/Carnival-Science/Alicorn/issues/325)).

## [0.2.7] - 2026-12-24

Writing a correct Alicorn application is simpler. Ordinary handlers change state
and return, development checks name a screen that fell behind, and dialogs and
keys behave without application code. The release also fixes memory growth,
skips frames that would look the same, finds the pointer target faster and
renders multilingual text on every desktop.

Read the [upgrade notes](docs/migrations/v0.2.7.md) before moving from v0.2.6.
The [commit ledger](docs/releases/v0.2.7-commit-ledger.md) lists every change.

Compare: [v0.2.6...v0.2.7](https://github.com/Carnival-Science/Alicorn/compare/v0.2.6...v0.2.7).

### Documentation and examples
- **The docs and examples describe the current update model.** Applications
  started with `ui.run` change their state and the host describes the interface
  again. The guide now lists [when the interface
  updates](docs/guide.md#when-the-interface-updates) and the few places that
  still ask. Choosing Alicorn, Architecture and the reference no longer tell
  application authors to invalidate after ordinary changes, and they state what
  the lower-level hosts leave to you. No defaults changed.
- **The examples dropped their redundant invalidation calls.** Those that remain
  say why. Inspector and Secondary Windows now use `ui.run` and
  `ui.window_open`.
- **New example: [State and Reuse](examples/22_state_and_reuse/README.md).** It
  shows an ordinary update, the work a click reuses, and a deliberate stale value
  reported with its source line.
- `tools/run_example` accepts examples 20 to 22, and `tools/test` runs the tests
  of examples 18 and 22.
- The macOS menu smoke of example 16 uses Command, so it passes.

### Fixed
- **Assistive technology can press rows and menu items.** A `Press` on a button
  that published another role (tree item, list option, menu item, table cell)
  was queued for the application instead of activating the button. It now
  returns the button's ordinary result. An application that handled the queued
  request for such a button can drop that code.
- **macOS smoke runs no longer time out behind other windows.** A smoke window
  could open fully covered by another application, so it never presented. It now
  stays above other windows without taking keyboard focus, and a smoke timeout
  prints which condition was not met.
- **Accessibility no longer costs the size of a document on every frame.** With
  an assistive technology or any other UI Automation client active, each changed
  frame copied all published text twice. Scrolling an 8 MB file spent 12.5 ms a
  frame on it and now spends 0.2 ms. `semantic_snapshot_borrow` reads the
  semantic tree without copying its text.

- **A macOS menu shortcut runs once.** The SDL3 WebGPU host ran a menu command
  both for the key press and for the menu's own key equivalent, so Cmd+V pasted
  twice and a toggle undid itself.
- **Scoped input, Select choices and notice actions update the whole screen.**
  Under `.Correct_After_Interaction`, reading one of these while describing now
  requests the corrective description that buttons, text fields and sliders
  already had. Content described before the control no longer stays stale, and a
  component does not need `ui.invalidate` after `ui.interaction_event_next`.

- **A keyboard-focused list shows its outline.** A focused scroll region or
  virtual list painted its outline under its own rows, so a full list looked
  unfocused. It now paints above them and follows rounded corners. A focused
  button with children likewise outlines itself above them.
- **testui routes input in the hosts' order.** The SDL3 WebGPU host, the web
  host and testui now share one routing order. A test that sends a physical key
  gets the command or editing intent the SDL3 host would give it, `on_key` is
  asked before a focused slider or scroll region, composition keeps its keys, and
  a live drag owns the pointer. Tests that relied on the old order need updating.
- **Typed text reaches a scope's `on_text_change`** in hosted applications, as
  cut, paste and undo already did. So do edits made through
  `hosted_runtime_text_command`.
- **A focused text owner's key is offered to scopes once.** The SDL3 host no
  longer offers a key the text owner kept a second time. Declare it in
  `text_preempt_keys` to take it.
- **Web: select type-ahead and field submit work.** Typing now moves through an
  open select, and Enter in a controlled text field reports `submitted`.
- **A canceled composition reaches a suspended text target.**
- **Escape cancels a live drag** in the SDL3 and web hosts and in testui, as
  documented. That press reaches nothing else, so a drag inside a dialog leaves
  the dialog open. Holding Escape no longer goes on to end a second interaction.

- **Focused buttons and checkboxes answer their own keys.** Inside a dialog, or
  whenever the keyboard focus ring shows, Enter and Space reach the control
  before a modal key scope or `on_key`. Applications can remove code that
  forwards or declines those keys. Global Enter or Space shortcuts belong in
  bindings or menu accelerators, which still run first.
- **Holding Enter or Space presses a control once.** Repeats no longer press
  buttons or checkboxes, choose menu items, or reach a modal scope as Enter. See
  [scoped component input](docs/reference.md#scoped-component-input).

- **Rounded panels clip their children to the corners.** A child of a clipped
  surface with rounded corners painted square over the corners and the inside of
  the border. Both GPU renderers now follow the rounded contour, inset effect
  layers included, and clicks in the cut-off corners no longer hit the child.
- **A growing, fit-content scroll region keeps its scroll position** when the
  screen is described again. The offset could return to the start.
- **The hosts no longer leak temporary memory.** With accessibility active, every
  semantic update kept a whole copy of the semantic tree, about 1.4 MB for each
  change to a 1.4 MB document. Font, menu, dialog, clipboard, browser and trace
  code also left temporary allocations behind
  ([#313](https://github.com/Carnival-Science/Alicorn/issues/313)).

### Added

- **Scrolling is a property of rows, columns and panels.** `ui.row`,
  `ui.column`, their `_begin` forms and panels take `overflow=`: `.Visible`,
  `.Clip`, `.Scroll_X`, `.Scroll_Y` or `.Scroll_Both`. A scrolling container
  keeps its identity, is keyboard focusable and is named for screen readers by
  `label`. Horizontal scrolling measures the content's natural width.
  `ui.scroll_column` still works, and the default behaves as before. See
  [content that overflows](docs/layout.md#choose-what-happens-when-content-overflows).

- **Capture a slow frame.** Run a native application with `--slow-frame-ms=16
  --slow-frame-dir=PATH` to save diagnostics around the first presented frame
  that takes that long. WebGPU timing also records how long each input waited,
  which inputs a frame answered and how long startup took.
  `tools/timeline_to_perfetto.py` opens a recorded timeline in Perfetto.

- **WebGPU backend and memory settings.** `webgpu.run` and
  `Hosted_Runtime_Config.webgpu_memory` take an `alicorn.WebGPU_Memory_Config`
  with a backend policy and a binding limit
  ([#292](https://github.com/Carnival-Science/Alicorn/issues/292)).

- **Modal overlays manage their own focus.** Closing one returns focus to the
  control that had it, through nested and replaced overlays, and
  `ui.initial_focus` picks the control that gets focus on opening. Both happen in
  the frame that opens or closes the overlay. Applications can delete their saved
  opener and after-frame retries; an explicit `alicorn.focus` after closing still
  wins. An overlay that opens while nothing has focus now focuses its first
  control too. See
  [focus in modal overlays](docs/reference.md#focus-in-modal-overlays).

- **Find screens that no longer match the application.** `testui.open(...,
  check_stale=true)` describes the application again after each turn and names
  every node that changed, with its source line and both values.
  `-define:ALICORN_CHECK_STALE=true` does the same in a running SDL_GPU or
  SDL3/WebGPU application. See the
  [stale description check](docs/application-mutation-diagnostics.md#stale-description-check).

- **Dialogs, timers and deferred closes update the screen.**
  `wake_update_policy` now also applies after `on_scheduled_wake` and
  `on_dialog`, and after `on_close_requested` returns `.Defer`. `ui.run`,
  `ui/webgpu.run` and the browser `run` select
  `.Invalidate_Root`, so these callbacks no longer need `invalidate_root`. An
  app whose timer only moves a GPU surface can pass `.Explicit`. The SDL3/WebGPU
  loop now describes these at once instead of at the next event.

- **Debug builds report a wake loop.** When application wakes keep describing
  a window and nothing changes, Alicorn says so once on standard error (the
  console in a browser). It changes nothing else. See
  [wake loop report](docs/reference.md#wake-loop-report).

- **`Visual_Part_Visibility.Owner_Selected`** shows a part only while its owner
  is selected.
  It and `testui.Status.Stale_Description` are new enum cases, so a `switch`
  without a default needs them.

- **Shared color math.** `ui.rgba8` joins `ui.rgb`, and `color_mix`,
  `color_over`, `color_luminance`, `color_contrast_ratio`, `color_is_dark`,
  `color_to_linear` and `color_from_linear` replace the private copies the
  runtime and hosts each had. Contrast counts a translucent foreground as it
  looks on its background.

- **GPU readbacks check authored colors.** One scene covers theme files,
  literals, images, gradients and transparency through SDL_GPU and WebGPU.

- **Typed secondary windows.** `ui.window_open` takes the same typed state,
  render and callbacks as `ui.run`, so a second window no longer needs `rawptr`
  `Hosted_Runtime_Config` callbacks. See
  [secondary windows](docs/reference.md#secondary-windows).

- **Read a retained node without reaching into `Runtime`.**
  `alicorn.node_presentation`, `retained_node_order` and `node_is_within` cover
  what traces and inspectors read.

- **Find cut off text and labels.** `testui.expect_no_cut_text` asserts that no
  label is ellipsized or too large for its button or text box, which bounds
  checks cannot see. `alicorn.Node_Presentation.text_cut` answers for one node.
  See [cut off text](testui/README.md#cut-off-text-and-labels).

- **`testui` can ask what a node paints.** `node_fill` and `paint_commands` catch
  a surface that hides what is behind it, which text and layout queries cannot.

- **`ui.*` can describe a whole application.** Porting Scratchpad showed which
  descriptions still needed `alicorn:runtime`: surfaces with roles and materials,
  exact-style containers, scroll regions and offset-following content, styled and
  variable virtual lists, splits, modals, context menus, custom-anatomy buttons,
  select, tab bar, image, grid, adaptive regions, style scopes, tooltips, text
  spans, drag and drop, semantics and GPU surfaces. Each now has a `ui.*` form,
  with `ui.last_node` for controls that return only `bool`. `ui.text_field` takes
  `label_visible=false`, `ui.layout` takes a flat `color` (unlike `ui.surface`,
  an empty one paints nothing), and `ui.virtual_list` takes a style. See
  [composition beyond rows and columns](docs/reference.md#composition-beyond-rows-and-columns).

- **A custom host can register a mapped font file** with
  `text_engine_font_file_adopt`. `Font_Registry_Stats` reports mapped bytes and
  files apart from copies.

- **Scroll regions can be accessible.** Describe one as a `Scroll_View` and
  screen readers can scroll the controls inside it into view, with no
  application code. While content overflows, the runtime also pages the region
  for `Scroll_Forward` and `Scroll_Backward` and publishes its position and range as
  `Semantic_Node.scroll`. AccessKit's Windows and macOS adapters do not read the
  position yet. See the [reference](docs/reference.md).

- **Chinese, Japanese, Korean and Arabic text renders on macOS and Linux.** It
  showed `.notdef` boxes before. Each face is read only when text needs it, so
  startup is unchanged. macOS uses fixed system fonts and Linux asks Fontconfig.
  macOS color emoji still needs `alicorn:emoji`. See the
  [limits](docs/unicode-font-fallback.md#limits-on-macos-and-linux).

### Changed

- **Opening a long screen is faster.** The first description of a screen copied
  every earlier node for each new one. A list of 8,000 rows took 1.7 s to
  describe the first time in an optimized build and now takes 47 ms.

- **Unchanged screens are not drawn again.** A description or worker wake that
  leaves the picture as it was no longer submits a GPU frame, so it no longer
  delays the next one behind the display's refresh. Accessibility is still
  updated. New `Frame_Stats` counters and `presentation_last_reasons` say how
  many frames were skipped and why the others were drawn. A custom host that
  updated accessibility or window chrome only after submitting must now do it
  after every step. See
  [when a step needs a frame](docs/hosted-runtime.md#when-a-step-needs-a-frame).

- **Finding what is under the pointer is faster.** Nodes that cannot take the
  pointer are skipped before their ancestors are checked, so the cost no longer
  grows with nesting depth. What is hit does not change.

- **The native WebGPU host uses less memory by default.** It starts only the
  platform's primary backend (D3D12 on Windows with Vulkan as a fallback, Metal
  on macOS, Vulkan on Linux with GL as a fallback) and asks for 16,384 bindings
  instead of 1,000,000, which removes about 30 MB of descriptor heap for each
  D3D12 device. `--wgpu-backend-policy=all` starts every backend again. See
  [Try WebGPU](docs/webgpu-migration.md#try-webgpu).

- **Small updates rebuild less.** Retained motion, edits behind a backdrop blur,
  tooltips and small reorders of siblings now update only the affected part of
  the display list.

- **The text engine is Runa 1.7.0**, up from 1.5.3. Alicorn's own additions are
  listed in its [changelog](third_party/Runa/CHANGELOG.md).

- **Theme file colors show as written.** `#C3935B` in a theme file used to
  display as `#8B4A1B`, darker and more saturated, while `ui.rgb(0xC3935B)` was
  right. The theme compiler converted colors to linear light and nothing
  converted them back. A `Color` is now sRGB-encoded everywhere. Code literals,
  the built-in theme, images and blending look the same as before. See the
  [color contract](docs/themes.md#color-and-length-runtime-contract).

- **Small text is drawn at its size.** At 11, 13 and 15 device pixels lowercase
  letters were rounded down 6-8%, so 13 px text had the letter height of 12 px.
  They are now 6, 7 and 8 px high instead of 5, 6 and 7. Capitals
  and tall letters follow. Widths, wrapping and text from 20 device pixels up do
  not change.

- **The primary font sets the line height.** A symbol, emoji or word from a
  fallback font used to make its line taller and push the text down, so a button
  labelled "Open →" did not line up with one labelled "Open". Every line now has
  the primary font's height and baseline. Lines move apart only where fallback
  letters would touch the next line, as in Burmese. See the
  [line box contract](docs/unicode-font-fallback.md#line-height-and-baseline).

- **`ui/webgpu.run` opens the root, like `ui.run`.** It was the one `ui.run`
  variant whose `render` had to open and close its own `.Root`. Remove that pair
  from a `render` passed to `webgpu.run`; one left in place is a hard authoring
  error. `render_overlays` is unchanged. A hosted runtime configured directly
  still owns its root.

- **A text field given an uninitialized buffer is a hard authoring error.** It
  drew nothing and said nothing. Create the buffer with `ui.text_buffer` first.

- **A secondary window's `render` owns its root on every host.** `ui.run`'s
  native window bridge added a second one.

- **Shared AccessKit packaging uses the binding's `ACCESSKIT_SHARED` option.**
  `--accesskit-linkage shared` and `-AccessKitLinkage Shared` now take the
  shared library from the binding's bootstrap.
  `tools/patch_odin_accesskit_shared.py`, which rewrote a copy of the binding,
  has been removed.

- **odin-accesskit is pinned at `119494c`.** It adds the `ACCESSKIT_SHARED`
  option, typed action payload accessors and scroll properties. A failed `action_request_snapshot_and_destroy` no longer returns a
  snapshot that holds the freed request's text pointer.

- **The native host's `deferred_system_fonts_enabled` result field reads 0 for
  `--eager-system-fonts`.** It read 1 on macOS and Linux, where eager loading also
  installs the on-demand resolver.

- **Installed system fonts are mapped, not copied.** Their pages are shared and
  no longer count against the registry's copy budget, so application fonts and
  the platform faces stop competing for it. Application bytes and other files are
  still copied. See
  [how font files are held](docs/unicode-font-fallback.md#how-font-files-are-held).
- **Desktop hosts read a fallback font only when text needs it**
  ([#233](https://github.com/Carnival-Science/Alicorn/issues/233)). Startup no
  longer reads the system stack. The first text that needs a face loads only that
  face, in the same shaping call, so it measures correctly on its first frame.
  An application whose text the bundled faces cover reads no system font. See
  [Unicode font fallback](docs/unicode-font-fallback.md#platform-fallbacks-load-per-need)
  and the [measurements](docs/benchmarks/font-fallback-per-need-2026-12-14.md).
- **Windows fallback faces can differ for shared characters.** Characters that
  Segoe UI or Consolas cover (Greek, Cyrillic, Arabic, arrows) now use those
  faces; before, a CJK face that also covered them came first.
- **Loading fonts costs less.** Font files are deduplicated by comparing bytes
  instead of hashing every byte.

- **Long lines are measured in linear time.** Shaping a line and finding its
  caret compared every character with every other one. In a debug build the caret
  of a 2,560-character line took over 100 ms and now takes 2 ms.

- **A screen that shows which control has focus no longer lags behind it.** When
  a description reads the focused node and the Runtime then moves focus (the
  owner is removed or disabled, a context menu opens or closes, arrow keys in a
  menu), it describes once more, at most twice in a row. Geometry reads still
  come from the last layout. See
  [frame and invalidation](docs/reference.md#frame-and-invalidation).

- **Typing in one long line no longer grows memory quadratically.** The shape
  cache was limited to 4,096 entries but not by size, and each key cached the
  whole line again. It now also stays within 8 MiB.

- **Redrawing colored text with WebGPU no longer grows memory.** Text whose color
  spans overlap, such as syntax highlighting, left its working memory in the
  thread's temporary arena on every redraw.

- **Browser WASM builds no longer abort in LLVM.** The stale description
  checker called `reflect.equal`, which pulled half-precision comparisons into
  `js_wasm32`; Odin `dev-2026-12` on Linux aborted compiling them. It now
  compares rendered values. See the
  [issue #292 crash record](docs/validation/issue-292-wasm-compiler-crash.md).

- **WebGPU captures include the second window.** `windows.json` now describes
  it, with real window ids, positions and focus, and the bundle adds its
  inspector text and screenshot. Before, the entry was always `null`.

- **A label that may shrink grows back with its text.** Text with a
  `compress_weight` in a row kept the width it had before its text changed, so a
  longer value was cut off beside free space.

- **Long Select lists showed the wrong rows.** After an arrow key, End or any
  later update, the active option was drawn far outside the popup.

- **Menus kept the old row highlighted.** The highlight now follows the keyboard
  in context menus and the text editing menu.

- **Notices stayed hidden after a dialog closed.** A notice waiting behind a
  dialog or menu now appears as soon as it closes.

- **Combining marks sat inside their letter.** A mark that the font raises was
  lowered by the same amount, on every backend. Accented letters with a glyph of
  their own, such as é, were already right.

- **Indic and Burmese lines split after their first letter.** After a line break,
  a syllable drawn with several glyphs, such as हि, put each glyph on its own
  line. This affected Hindi, Bengali, Tamil, Punjabi, Malayalam and Burmese.
  Wrapping at a width was already right.

- **Moved content was blurred at 125% and 150%.** A drag preview or a finished
  translation could stop between device pixels, which softened every glyph and
  edge in it. It now rests on whole pixels. Motion still passes smoothly between
  them, and layout coordinates are unchanged.

- **SDL_GPU diagnostic screenshots left out backdrop blur and lighting.** Text
  behind a translucent modal looked sharp in `screenshot.ppm` although the window
  blurred it. The capture now draws with the same retained effects.

- **`ui.scroll_content` could not be sized from its children.** An auto-height
  scroll region gave it no height, and a `FIT_CONTENT` or auto-height one
  squeezed its rows to nothing, so a list could vanish with only a trace line to
  show for it. It now measures as a Row or Column container does. See
  [composition beyond rows and columns](docs/reference.md#composition-beyond-rows-and-columns).

- **SDL_GPU secondary windows delivered fewer callbacks than the others.**
  `on_start` received an empty waker, and `on_after_frame` and
  `render_overlays` were never called.

- **An accepted secondary window could end with no final callback, or two.**
  It now ends with exactly one of `on_stop` or `on_open_failed`: a request still
  pending at shutdown (SDL_GPU), an early WebGPU initialization failure, and a
  WebGPU failure after callbacks had started were the exceptions.

### Upgrade notes

- **Regenerate compiled themes, then look at your theme files.** Run
  `theme compile` again for every checked-in generated theme; an old one keeps
  the darker colors. A theme whose values were lightened to make up for the
  darkening will now look pale. To keep the look it had, replace each component
  `c` with `c / 12.92` if `c <= 0.04045`, else `((c + 0.055) / 1.055) ^ 2.4`.

- **Update pictures and heights that contain fallback text.** A line with a
  fallback glyph is now as high as any other. With the bundled fonts at 16 px it
  is 20.80 px, where Segoe UI Symbol made it 21.28. Reference screenshots with
  text at 11, 13 or 15 device pixels also change.

- **Renamed color procedures.** `alicorn.style_color_mix`,
  `style_color_luminance` and `style_color_contrast_ratio` are now `color_mix`,
  `color_luminance` and `color_contrast_ratio`, and
  `theme.theme_json_srgb_to_linear` is `alicorn.color_to_linear`. The old names
  still compile with a deprecation warning until v0.2.8, as does
  `arm_deferred_system_fallbacks`.

- An application that wants the whole stack at startup, as before, calls
  `load_system_fallback_fonts(rt)` (`alicorn:host/fonts`) from `on_initialize`.
  On macOS and Linux that now includes the Chinese, Japanese, Korean and Arabic
  faces.
- `load_default_fonts` takes `System_Fallbacks` (`.Per_Need`, the default, or
  `.Eager`) in place of the `defer_system_fallbacks` flag.
  `arm_deferred_system_fallbacks` is now `arm_system_fallbacks`, and
  `load_default_fonts` calls it.
- `text_engine_arm_system_fallback_loader` is replaced by
  `text_engine_arm_system_fallback_resolver`, which is asked per grapheme
  cluster.
- The native host flag `--deferred-system-fonts` is gone;
  `--eager-system-fonts` selects the old behavior.

## [0.2.6] - 2026-12-14

A corrective release for v0.2.5. Source compatible; no migration is needed.

Compare: [v0.2.5...v0.2.6](https://github.com/Carnival-Science/Alicorn/compare/v0.2.5...v0.2.6).

### Fixed

- **Korean and emoji render on Windows.** The fallback fonts need more than the
  font registry's 64 MiB, so the last ones, Korean and color emoji, were silently
  left out. The total is now 128 MiB; one file is still limited to 64 MiB. Only
  fonts that are registered use memory, so these two now add about 25 MiB.

### Added

- **A rejected font says why.** `alicorn.font_registry_stats(rt)` counts
  rejections as unavailable, unsupported format, file too large or registry
  full, and each records a `.Font_Diagnostic` trace event. `Trace_Kind` gains
  that member.

## [0.2.5] - 2026-12-13

Alicorn is an experimental native GUI runtime for Odin. v0.2.5 is an authoring
and stability release: ordinary applications fail loudly instead of silently,
behave the same on native and browser hosts, and can be tested the way they run.

**This is the last release planned with SDL_GPU as the default renderer.**
WebGPU stays opt-in here, and this is the release to try it in a real
application: see [Try WebGPU](docs/webgpu-migration.md#try-webgpu). v0.3.0 is
planned to make WebGPU the only renderer. SDL3 stays as the native platform host.

Compare: [v0.2.4...v0.2.5](https://github.com/Carnival-Science/Alicorn/compare/v0.2.4...v0.2.5).
The [commit ledger](docs/releases/v0.2.5-commit-ledger.md) lists all 230 commits
since v0.2.4, through `d076bf0b`.

### Upgrade notes

Most applications only need the new compiler. The
[v0.2.5 migration notes](docs/migrations/v0.2.5.md) have the exact changes.

- **Compiler.** Odin `dev-2026-12` is required.
- **Tests.** `testui.open` now updates after an interaction as `ui.run` does, and
  a hard authoring error fails the turn with `Status.Hard_Error`.
- **Wake callbacks.** Several wake requests can arrive as one `on_wake` call, so
  adopt every ready result in it. An ordinary wake now requests a description
  unless you pass `wake_update_policy=.Explicit`.
- **Browser applications.** Keep application state in package-level or heap
  storage. Remove page script that reports text size or forwards keys.
- **Dialogs and context menus** now follow the application's theme. One that
  relied on the old default looks different.
- **Context menu rows** publish `Menu_Item`, not `Button`. Tests or tools that
  look them up by semantic role need the new one.
- **Text fields** open an editing menu on a secondary click. Pass
  `context_menu=false` if the application uses that click itself.
- **Exhaustive switches** over `Application_Text_Navigation_Key`, `Text_Command`,
  `Font_Role`, `testui.Key` or `testui.Status` need the new cases.

### Highlights

- **Mistakes are visible.** Every host reports a hard authoring error instead of
  silently dropping a widget ([#301](https://github.com/Carnival-Science/Alicorn/issues/301)).
- **Tests behave like the application.** TestUI matches the ordinary host and can
  check the text a user can actually read
  ([#302](https://github.com/Carnival-Science/Alicorn/issues/302)).
- **Procedures can own containers** through matched begin and end calls
  ([#303](https://github.com/Carnival-Science/Alicorn/issues/303)).
- **Asynchronous work is safe by default** and is delivered the same way on every
  host ([#304](https://github.com/Carnival-Science/Alicorn/issues/304),
  [#309](https://github.com/Carnival-Science/Alicorn/issues/309)).
- **Browser applications** have a stated lifetime contract, follow the user's
  appearance settings, and work from the keyboard without page script
  ([#305](https://github.com/Carnival-Science/Alicorn/issues/305),
  [#310](https://github.com/Carnival-Science/Alicorn/issues/310),
  [#308](https://github.com/Carnival-Science/Alicorn/issues/308)).
- **Text fields** have undo, redo, an editing menu and matching clipboard
  behavior on every host ([#293](https://github.com/Carnival-Science/Alicorn/issues/293)–[#295](https://github.com/Carnival-Science/Alicorn/issues/295),
  [#297](https://github.com/Carnival-Science/Alicorn/issues/297)).
- **Typography.** Themes can bind font families, italics and a display role
  ([#274](https://github.com/Carnival-Science/Alicorn/issues/274)).
- **Faster ordinary rebuilds** and far fewer native render passes
  ([#260](https://github.com/Carnival-Science/Alicorn/issues/260),
  [#283](https://github.com/Carnival-Science/Alicorn/issues/283),
  [#284](https://github.com/Carnival-Science/Alicorn/issues/284),
  [#171](https://github.com/Carnival-Science/Alicorn/issues/171)).
- **Simpler onboarding.** A reduced source archive, one set of application
  scripts, and a support policy for upgrades
  ([#281](https://github.com/Carnival-Science/Alicorn/issues/281),
  [#306](https://github.com/Carnival-Science/Alicorn/issues/306),
  [#307](https://github.com/Carnival-Science/Alicorn/issues/307)).

### Added

**Authoring**

- **Procedure-owned composition scopes ([#303](https://github.com/Carnival-Science/Alicorn/issues/303)).**
  `ui.row_begin`, `ui.column_begin` and `ui.panel_begin` open the same containers
  as the lexical helpers and return a `ui.Scope` and an `ok` flag. Close with the
  matching `_end`, normally through `defer`. A repeated, out-of-order, stale or
  wrong-helper end is a hard authoring error that closes nothing.
  `ui.current_container` returns the innermost open container. Alicorn does not
  diagnose a lexical helper wrapped in a procedure, because at run time it looks
  like a valid empty container; the guide teaches the explicit form.
- **Read-only public queries.** `description_is_open`, `description_requested`,
  `accessibility_preferences`, `style_environment_snapshot`, `style_active_theme`
  and `modal_overlay_pending` replace reads of private `Runtime` fields.
- **Hard authoring errors on every host ([#301](https://github.com/Carnival-Science/Alicorn/issues/301)).**
  Native, SDL3 WebGPU, browser and plugin hosts print one
  `[alicorn] hard authoring error` report per episode, to standard error or the
  browser console, in debug and unoptimized builds.
  `-define:ALICORN_HARD_ERROR_OUTPUT` overrides the default, and the
  `hard_error_*` procedures let a host route the text. A repeated identity is
  still rejected in every build: the first declaration wins.
- **Safe wake callbacks ([#304](https://github.com/Carnival-Science/Alicorn/issues/304)).**
  `Wake_Update_Policy` makes the host request one description after an ordinary
  `on_wake`. `ui.run`, `ui/webgpu.run`, the browser `run` and `testui.open`
  default to `.Invalidate_Root`; `host.Application` and `Hosted_Runtime_Config`
  default to `.Explicit`. Scheduled wakes are unchanged. A wake that adopts
  nothing now costs one description: about 0.4 ms for 1,000 rows in the
  [recorded fixture](docs/research/issue-304-wake-invalidation.md).
- **Keyboard modifiers in interaction scopes ([#286](https://github.com/Carnival-Science/Alicorn/issues/286)).**
  `Interaction_Event.modifiers` reports the physical modifiers held for a key
  event, separately from the platform-normalized shortcut modifiers.
- **Layout continuity ([#143](https://github.com/Carnival-Science/Alicorn/issues/143)).**
  `ui.motion_continuity` slides the direct children of a container from their old
  position when a description moves them without resizing them. Movement is paint
  only. `Tab_Bar_Options.layout_continuity` and `Virtual_List_Handle.content`
  apply it to tabs and virtual rows. `.Slide` also moves children that change size.
- **Visible exits and entrances ([#142](https://github.com/Carnival-Science/Alicorn/issues/142)).**
  `ui.motion_presence` lets a node fade and slide in when it is first described and
  out when it no longer is. Input, focus, layout and accessibility drop it at once,
  and the application keeps no state for it. `ui.motion_cut` marks a description
  that shows something else, such as another tab. `delay` holds an entrance back
  until siblings have cleared its place. See the
  [reference](docs/reference.md#presence).
- **Overlays cover scrollbars and split dividers.** A control in a positioned
  child now takes the pointer over a scrollbar or divider beneath it. Before,
  both answered through whatever lay on top of them.
- **Captures can show a transition.** `--capture PATH --motion running` draws
  motion where the last step left it instead of letting it finish.

**Testing**

- **TestUI matches the ordinary host ([#302](https://github.com/Carnival-Science/Alicorn/issues/302)).**
  `interaction_update_policy` defaults to `.Correct_After_Interaction`. New
  `testui.refresh`, `find_text`, `expect_text`, `text_diagnostic`,
  `Query.value`, `hard_error_text` and `hard_error_active`.
- **Wakes and appearance in tests.** `testui.wake`, `Input_Kind.Wake` and
  `testui.set_appearance`, with `Frame_Stats.application_wake_callbacks` and
  `wake_root_invalidations` to assert the work.

**Text and controls**

- **Undo and redo ([#295](https://github.com/Carnival-Science/Alicorn/issues/295)).**
  Each field keeps a bounded history under one 256 KiB budget. The application
  still owns the value and receives an undo as an ordinary change; replacing the
  value discards that field's history.
- **Editing menu ([#297](https://github.com/Carnival-Science/Alicorn/issues/297)).**
  A secondary click, Control+click on macOS or the Context Menu key offers Undo,
  Redo, Cut, Copy, Paste, Delete and Select All. Application menus take
  precedence. Transient menus publish `Menu` and `Menu_Item` semantics with
  positions, counts and disabled states.
- **Caret and cursor.** A focused caret blinks, and stays solid with a selection
  or composition, under reduced motion and in an inactive window. A blink
  repaints only the field. `pointer_cursor` reports text and resize cursors.
- **Interaction feedback.** Editing-menu, context-menu and Select rows show
  hover, keyboard-active and pressed states through the new `Owner_Pressed`
  visual-part visibility. `focus_visual=.Content` leaves a field's focus to its
  caret.
- **Font families ([#274](https://github.com/Carnival-Science/Alicorn/issues/274)).**
  Themes bind registered families to roles, with a new `.Display` role, real
  italic and oblique faces, and ordered fallback. The built-in UI and Monospace
  defaults are unchanged.
- **Gradients on circles ([#273](https://github.com/Carnival-Science/Alicorn/issues/273)).**
  Filled Circles accept the two-stop semantic gradients. Arc and Bezier strokes,
  Circle relief and backdrop effects remain unsupported.

**Hosts**

- **Appearance settings ([#310](https://github.com/Carnival-Science/Alicorn/issues/310)).**
  `system_color_scheme` returns `.Light`, `.Dark` or `.Unknown` on the SDL_GPU,
  SDL3 WebGPU and browser hosts. The browser also reports contrast, reduced
  motion, reduced transparency and text size, live. Alicorn never switches themes
  itself. The [research record](docs/research/issue-310-host-appearance.md) lists
  what each host reports.
- **Browser ownership and lifetime ([#305](https://github.com/Carnival-Science/Alicorn/issues/305)).**
  `ui.run` states where state may live and when `on_start` and `on_stop` run. The
  browser host panics, naming the rule, if the state is on `main`'s stack, and
  nothing reaches the application after shutdown.
- **Opt-in WebGPU ([#282](https://github.com/Carnival-Science/Alicorn/pull/282)).**
  Native WebGPU applications can be packaged on Windows and macOS, with license
  notices and a provenance manifest. SDL_GPU remains the default.

**Tools and examples**

- **Consumer source archive ([#281](https://github.com/Carnival-Science/Alicorn/issues/281)).**
  A deterministic archive of the public packages, assets, pins, build helpers,
  authoring skill and five complete examples, without the maintainer tree. The
  AccessKit cache expands only the files the host needs, checks each against a
  pinned hash, and repairs damage from the retained download.
- **Application scripts ([#288](https://github.com/Carnival-Science/Alicorn/pull/288)).**
  `tools/run`, `build`, `test`, `check` and `package` work the same on a
  repository example and on an application that vendors Alicorn.
- **API support policy ([#307](https://github.com/Carnival-Science/Alicorn/issues/307)).**
  [Supported surfaces and change rules](docs/api-compatibility.md), checked
  against real consumers.
- **Examples.** [Timeline Lab](examples/19_timeline_lab/README.md) for native
  scrolling, an [AliKit showcase](examples/19_browser_alikit_showcase/README.md)
  shared by native and browser WebGPU,
  [Recording Review](examples/20_responsive_overlays/README.md) for compact
  layouts and overlays, and [Portable Lifetime](examples/21_portable_lifetime/README.md)
  for native and browser lifetime, asynchronous work and appearance.
- **Authoring skill.** A [version-aware source map](.agents/skills/alicorn-odin-ui/SKILL.md)
  for agents that build Alicorn interfaces.

### Changed

- **Wake delivery is bounded ([#309](https://github.com/Carnival-Science/Alicorn/issues/309)).**
  Each native window queues at most one wake event. Native hosts and TestUI now
  hand application-owned accessibility actions to `on_wake`, as hosted ones did.
  A worker wake and pending requests in one turn share one callback.
- **Dialogs, menus and editing menus use the application's theme.** A context menu
  takes the theme of the control it was opened on. A dialog starts in the
  application's theme when one scope covers the window. Push a theme inside the
  dialog to choose another.
- **Split dividers follow the theme ([#272](https://github.com/Carnival-Science/Alicorn/issues/272)).**
  `split_divider` rests in the `Border` role and accepts a role or color override.
- **Hard errors clear.** `Runtime.hard_error` and `Runtime.diagnostic` clear on the
  first clean description instead of lasting for the Runtime's lifetime.
- **Examples use public API only.** Control Gallery, Retained Motion and Composable
  Select no longer read private `Runtime` state in application code; the
  [#303 record](docs/research/issue-303-explicit-composition.md) lists what
  remains in tests and diagnostics.

### Deprecated

- **Application-specific `testui.Key` values** such as `Workspace_Search`,
  `Find_Next`, `Tab_Next` and `Zoom_*` remain as aliases. Use a physical key with
  modifiers through a `Binding_Table`, or a semantic action. The
  [migration notes](docs/migrations/v0.2.5.md#testui-shortcuts) list them all.

### Fixed

**Text fields**

- The browser host detects the platform, counts multi-clicks, and handles line
  deletion, Select All and line edges as native hosts do
  ([#293](https://github.com/Carnival-Science/Alicorn/issues/293)).
- Copy, cut and paste never change text after a refused or stale clipboard
  result, and each edit reaches the application once. Pasted line breaks become
  spaces ([#294](https://github.com/Carnival-Science/Alicorn/issues/294)).
- Browser clipboard requests complete. The page script passed the Odin context in
  the wrong position, so none ever did.
- A scope's `text_preempt_keys` no longer takes modified arrows, Home or End from
  a built-in field.

**Browser**

- Typing, arrows, Home, End and Escape reach a control focused with Tab, only
  controls the runtime can focus are Tab stops, and Tab leaves the application at
  either end. Input methods, paste and undo take the same route.
- The host leaves a key alone when the page has already handled it.
- The canvas follows its own layout size instead of only the window's, so it no
  longer draws stretched or misses clicks after the page around it changes.
- A deadline that passed while its frame was running no longer leaves the page
  idle.

**Layout, identity and semantics**

- Text inside a clamped, nested fit-content container no longer keeps its old
  height after a text-scale change
  ([#265](https://github.com/Carnival-Science/Alicorn/issues/265)).
- A true 64-bit identity collision is reported with both declarations instead of
  being described as a duplicate at one site
  ([#283](https://github.com/Carnival-Science/Alicorn/issues/283)).
- `ui.run` applies assistive Increment, Decrement and numeric Set_Value actions
  to built-in sliders ([#279](https://github.com/Carnival-Science/Alicorn/issues/279)).
  Sliders with an application-assigned semantic ID keep the request queue.
- The requested font weight is resolved against the selected slant's face.
- `persistent_requested_bytes_live` no longer grows with every retired node.

**Rendering and windows**

- A presenter created for a Runtime that had already presented draws its text
  ([#168](https://github.com/Carnival-Science/Alicorn/issues/168)).
- A hosted WebGPU window repaints after being hidden, covered or reactivated on
  macOS instead of staying black.
- Opening a second hosted WebGPU window no longer fails with
  `secondary runtime step failed`.

**Build and packaging**

- A first build prints no warnings from Alicorn, and an incomplete Odin install or
  stale `ODIN_ROOT` is named before compiling
  ([#306](https://github.com/Carnival-Science/Alicorn/issues/306)).
- The packagers find the shared AccessKit library on a fresh checkout.
- The retired documentation URL redirects to the live site.

**Control Gallery**

- The AliKit dialog pushed its theme where no container existed, so the theme was
  never applied. The new TestUI error check found it.

### Performance and measurement

Each result is one machine and one workload; the linked records have the method.

- **Ordinary rebuilds.** An unchanged root rebuild of an 18,000-node tree falls
  from 15.8 ms to 9.6 ms on an Apple M1, and a 1,000-row scene by about half. The
  gains come from in-place descriptions
  ([#260](docs/research/issue-260-sidecar-and-pending-pilot.md)), cheaper identity
  ([#283](docs/research/issue-283-identity-generation.md)) and semantic reuse
  ([#284](docs/research/issue-284-semantic-sync.md)). See the
  [campaign report](docs/benchmarks/ordinary-path-campaign-dec-2026-macos-arm64.md).
- **Memory.** The same steady tree keeps 123 MB instead of 146 MB.
- **Native presentation ([#171](docs/research/issue-168-native-presentation.md)).**
  A Scratchpad-shaped frame falls from 115 Metal passes to 2 and encodes in about
  0.4 ms instead of 3 ms, with identical pixels.
- **WebGPU glyph uploads.** Each atlas page uploads once per frame. A cold first
  frame falls from 50 uploads to 1.
- **Motion ([#145](docs/research/issue-145-motion-qos.md)).** Motion is sampled
  once per timestamp. A drag beside 1,000 animating owners falls from 2.03 ms to
  1.04 ms at p95 on an M1.
- **Benchmark correction.** The shared Scratchpad-shaped scene drew one editor row
  and one tree row until 2026-12-07. Do not compare numbers across that date; see
  the [repair record](docs/benchmarks/scratchpad-scene-repair-dec-2026-macos-arm64.md).
  Performance runs now fail when their workload does not appear.

### Decisions recorded

- **No observed-region or keyed-selection API**
  ([#191 and #192](docs/research/issue-191-192-observed-regions.md)). Both saved no
  description work. A [selection recipe](docs/recipes.md#selection-without-waking-every-row)
  covers the case.
- **No motion priority classes and no second clock**
  ([#145](docs/research/issue-145-motion-qos.md)).
- **No per-owner mesh cache or damage repaint for SDL_GPU**
  ([#168–#171](docs/research/issue-168-native-presentation.md)).

### Documentation

- New [layout guide](docs/layout.md), rewritten
  [Getting Started](docs/getting-started.md), and a
  [research index](docs/research/README.md) with each record's outcome.
- The WebGPU page is now a short status and test guide. Its 5,500-line slice
  journal moved to the [archive](docs/archive/webgpu-migration-journal.md).
- Two short consumer guides were folded into the [recipes](docs/recipes.md) and the
  [component standard](docs/component-authoring.md), which the source archive
  already carried. The validation, benchmark and archive indexes were rewritten.

### Validation

- **Hosted CI.** All eight workflows passed on `835f1ecb`, the last revision that
  changed product code: foundation on Windows and macOS, native packaging,
  consumer distribution, icon reproducibility, and WebGPU on Linux, macOS and
  Chromium.
- **Independent authoring trial ([#308](docs/validation/issue-308-independent-trial-3/README.md)).**
  Two fresh authors built and then changed an application using only the consumer
  archive. Both applications pass the corrected acceptance tests and a
  keyboard-only run of the whole brief, with no change to their code. One frozen
  acceptance helper had a scroll fault; the record keeps both scores. The authors
  were agents, not human newcomers.
- **Consumer upgrades ([#307](docs/research/issue-307-consumer-upgrade-matrix.md)).**
  Scratchpad, Punks, Acetate, AliKit, Scope, History and Monitor were checked
  against revision `37c625e`. Scratchpad, Punks and AliKit were run again on
  macOS against `548b104`; Scratchpad needs the menu role change in two test
  lookups. Acetate, Scope, History and Monitor were not run again.
- **WebGPU.** Windows D3D12 and Vulkan runs are in the
  [integration record](docs/validation/webgpu-integration-pr282-2026-12-08.md), and
  the [physical macOS retest](docs/validation/webgpu-macos-occlusion-retest-2026-12-09.md)
  covers occlusion, live resize and input on one M1.

### Dependencies and toolchain

- **Toolchain:** Odin [`dev-2026-12`](docs/validation/odin-dev-2026-12.md);
  SDL 3.4.20; vendored Runa 1.5.3; AccessKit C ABI 0.23.1;
  wgpu-native v29.0.1.1 for opt-in WebGPU.
- **AliKit:** pinned at `9ae0359` by
  `examples/08_control_gallery/dependencies.lock.json` (examples only).

### Scope and known limitations

- **WebGPU is not accepted as the default.** Physical mixed-DPI, Linux hardware,
  clean-machine installs, real device loss and sustained application use remain
  open under [#211](https://github.com/Carnival-Science/Alicorn/issues/211).
  Removing SDL_GPU is [#212](https://github.com/Carnival-Science/Alicorn/issues/212).
- **Native WebGPU reports fewer preferences.** It reports light or dark only.
  Contrast, reduced motion, reduced transparency and text size still need the
  SDL_GPU or browser host.
- **Browser evidence is Chromium only.** Firefox, Safari, a physical input method,
  clipboard prompts and a real screen reader remain open under
  [#210](https://github.com/Carnival-Science/Alicorn/issues/210).
- **Native assistive text entry.** On native hosts, an assistive `Set_Value` on a
  built-in text field still goes to the application's request queue.
- **Appearance changes** were observed live on macOS and in Chromium, not on
  Windows or Linux.
- **Nested scrolling.** Scrolling sideways in a nested region can also move the list around it.
  The [#180 record](docs/research/issue-180-native-scroll.md) has the cause; it is
  not fixed.
- **Dependency cache.** It still lives inside the vendored Alicorn folder
  ([#311](https://github.com/Carnival-Science/Alicorn/issues/311)).

### Merged pull requests

- [#282 — Staged SDL_GPU to WebGPU migration](https://github.com/Carnival-Science/Alicorn/pull/282)
- [#285 — Make split dividers themeable](https://github.com/Carnival-Science/Alicorn/pull/285)
- [#288 — Unify Alicorn application workflows](https://github.com/Carnival-Science/Alicorn/pull/288)
- [#289 — Exclude native identity tests from wasm](https://github.com/Carnival-Science/Alicorn/pull/289)
- [#291 — Expose keyboard modifiers to interaction scopes](https://github.com/Carnival-Science/Alicorn/pull/291)
- [#296 — Text_Field editing parity and clipboard](https://github.com/Carnival-Science/Alicorn/pull/296)
- [#298 — Text_Field undo/redo and a default editing menu](https://github.com/Carnival-Science/Alicorn/pull/298)
- [#300 — Caret blink, text cursor, and menu/focus polish](https://github.com/Carnival-Science/Alicorn/pull/300)

Everything else landed directly on `master`.

### Commit ledger

Every commit since v0.2.4, including merges, is in the
[v0.2.5 commit ledger](docs/releases/v0.2.5-commit-ledger.md).

## [0.2.4] - 2026-12-01

Alicorn is an experimental native GUI runtime for Odin. v0.2.4 makes ordinary
authoring go further without new frameworks:
- **Layout:** fit-content layout composes in both axes.
- **Custom controls:** public pointer capture and assistive-technology value
  actions.
- **Styling and paint:** animated button state transitions, passive
  computed-style tooling, and optional color emoji. Multi-stop and radial
  gradients and shader-backed shadows are experimental renderer capabilities,
  private pending a public API.
- **Performance:** repeated measurements are eliminated in unclamped nested
  layouts, and fast paths skip unused adaptive and content-width traversal.
  Recursive signature work is still superlinear in deep trees.
- **Flagship demo:** the Control Gallery is rebuilt as the Signal Workbench,
  using the stable public APIs named in its feature map.

SDL_GPU remains the default native renderer and visual reference; the hosted
WebGPU renderer stays opt-in.

Compare: [v0.2.3...v0.2.4](https://github.com/Carnival-Science/Alicorn/compare/v0.2.3...v0.2.4).
This section covers all 133 non-merge commits from the v0.2.3 tag through
`80beb18`. The
[commit ledger](docs/releases/v0.2.4-commit-ledger.md) lists them all.

### Highlights

- **The Control Gallery is now the Signal Workbench ([#181](https://github.com/Carnival-Science/Alicorn/issues/181), [#270](https://github.com/Carnival-Science/Alicorn/pull/270)).**
  A scrubbable retained waveform, rotary knobs, motion-driven meters, and
  transport, restyled by three complete registered themes (Ember, Paper,
  Hardware) over one shared application state. The Workbench uses stable public
  APIs; its appearance editor is an experimental prototype. It was recorded from
  the native window with a reproducibility manifest, and it exposed a real
  runtime defect, a stale text measurement fixed below.
- **Fit-content layout composes in both axes
  ([#240](https://github.com/Carnival-Science/Alicorn/issues/240), [#263](https://github.com/Carnival-Science/Alicorn/pull/263), [#276](https://github.com/Carnival-Science/Alicorn/issues/276), [#278](https://github.com/Carnival-Science/Alicorn/pull/278)).**
  Nested auto-height Rows and Columns derive natural height inside an explicit
  fit-content boundary, fit-content Rows stretch auto-height children to the
  tallest sibling, and `LAYOUT_SIZE_FIT_CONTENT` now applies to width. These are
  tree-shaped measurement rules, not a constraint solver.
- **Custom controls are first-class.** Scoped pointer capture, display-scale and
  viewport queries, custom notice cards, live-region and clock queries, Menu
  collections, and focusable-descendant enumeration
  ([#220](https://github.com/Carnival-Science/Alicorn/issues/220), [#234](https://github.com/Carnival-Science/Alicorn/issues/234), [#239](https://github.com/Carnival-Science/Alicorn/issues/239), [#241](https://github.com/Carnival-Science/Alicorn/issues/241), [#242](https://github.com/Carnival-Science/Alicorn/issues/242)),
  plus opt-in screen-reader Increment, Decrement, and Set_Value for custom
  Slider-role controls ([#271](https://github.com/Carnival-Science/Alicorn/issues/271), [#277](https://github.com/Carnival-Science/Alicorn/pull/277)).
- **Richer semantics and accessibility checks.** Radio, progress, and table
  roles; reusable Radio_Group, static Table, and interactive Data_Grid pattern
  checks ([#238](https://github.com/Carnival-Science/Alicorn/issues/238)); and back and forward pointer buttons.
- **Styling and paint.** Animated button state transitions ([#249](https://github.com/Carnival-Science/Alicorn/issues/249)),
  passive computed-style snapshots and typed style candidates ([#252](https://github.com/Carnival-Science/Alicorn/issues/252)),
  keyed-region appearance revisions ([#232](https://github.com/Carnival-Science/Alicorn/issues/232)), antialiased retained stroke
  paths, and optional Twemoji color emoji. Multi-stop and radial GPU gradients
  and shader-backed shadows ([#248](https://github.com/Carnival-Science/Alicorn/issues/248), [#255](https://github.com/Carnival-Science/Alicorn/pull/255), [#256](https://github.com/Carnival-Science/Alicorn/pull/256)) are
  experimental renderer capabilities: private, pending a public API.
- **More efficient ordinary layout ([#265](https://github.com/Carnival-Science/Alicorn/issues/265), [#267](https://github.com/Carnival-Science/Alicorn/pull/267)).**
  Initial description of a 67-node, depth-32 alternating fit-content fixture fell
  from **1.926 ms to 0.385 ms (5×)**, because repeated measurements were
  eliminated: executed measurements fell from 594 to 66. This is a matched
  optimized Windows benchmark on a synthetic workload, not a general application
  speedup. Recursive content-signature work remains superlinear in deep trees.
  Fast paths also skip unused adaptive and content-width traversal. See the
  [research and remaining limits](docs/research/issue-265-ordinary-path.md) and
  the [phase 2 scaling report](docs/research/issue-265-phase2-algorithmic-scaling.md).
- **Host robustness ([#264](https://github.com/Carnival-Science/Alicorn/pull/264)).** Native hosts gained a rebind point, so
  remapped shortcuts update Windows menu text and macOS key equivalents. The
  plugin host scopes device-loss callbacks to device generations and hardens
  device setup waits.

### Added

**Layout**

- **Content-sized width ([#276](https://github.com/Carnival-Science/Alicorn/issues/276)).**
  `width=LAYOUT_SIZE_FIT_CONTENT` on a Row or Column Container, or
  `ui.sizing(width=fit_content())` (previously rejected), measures natural width
  from direct flow children:
  - **Natural width:** a Column takes its widest child; a Row takes its children
    plus gaps.
  - **Descendants:** auto-width Row/Column descendants derive natural width
    inside the boundary.
  - **Positioned children:** never contribute.
  - **Clamping:** `min_width`/`max_width` clamp the result.
  - **Parent cap:** a Column parent caps it at its width, while a Row parent
    applies its usual rigid, `compress_weight`, or `grow` policy.
  - **Height:** is then measured at the resolved width.
  - **Retained updates:** the container tracks text changes in both directions.
- **Stretch inside fit-content Rows (#276).** In a fit-content Row with
  `.Stretch` alignment, an auto-height (`-1`) Container child is placed at the
  Row's resolved height, and its `grow` children share the extra space. Explicit
  `LAYOUT_SIZE_FIT_CONTENT` children still hug their content.
- **Nested fit-content heights ([#240](https://github.com/Carnival-Science/Alicorn/issues/240)).**
  Inside an explicit fit-content boundary, ordinary auto-height Row and Column
  Containers derive their height from their own flow children. Row text is
  measured at its allocated width, with its natural height available to the Row.
- **Positioned children can fill their owner's width.**
  `Positioned_Width_Mode.Fill_Available` measures a positioned child against the
  owner's remaining content width.

**Input and interaction**

- **Public interaction primitives
  ([#220](https://github.com/Carnival-Science/Alicorn/issues/220), [#234](https://github.com/Carnival-Science/Alicorn/issues/234), [#239](https://github.com/Carnival-Science/Alicorn/issues/239), [#241](https://github.com/Carnival-Science/Alicorn/issues/241), [#242](https://github.com/Carnival-Science/Alicorn/issues/242)).**
  - **Scoped pointer capture:** an interaction scope can claim the pointer
    sequence it just consumed (`ui.pointer_capture_begin` / `_release`), and
    receive Move/Up/Cancel even outside its bounds.
  - **Display scale and viewport:** `ui` queries for both.
  - **Notice cards:** an optional notice card presentation callback
    (`notice_set_presentation`).
  - **Live regions and clock:** queries for live-region annotation and the
    Runtime clock.
  - **Menus:** Menu semantic collections.
  - **Focus:** a caller-buffer query for focusable descendants.
  - **Scrollbars:** a per-region scrollbar thumb color role.
  - **Grids:** Grid and Grid_Cell semantic projection.
- **Assistive-technology value actions for custom controls ([#271](https://github.com/Carnival-Science/Alicorn/issues/271)).**
  `Interaction_Scope_Options.semantic_actions` opts a scope owner into
  `Increment`, `Decrement`, and numeric `Set_Value`:
  - **Advertising:** registering the scope publishes the actions on the owner's
    semantics, in either call order.
  - **Delivery:** each request arrives through `interaction_semantic_action_next`
    (runtime and `ui.`) beside ordinary scoped input.
  - **Rejection:** a request the scope accepts but cannot receive (no number, a
    non-finite value, a full queue) fails instead of reaching the application
    queue.
  - **Withdrawal:** permission is checked again when the request is consumed.
  - **Opt-in only:** scopes that do not opt in, and built-in sliders, are
    unchanged.
  - **testui:** `testui.Input` gains `semantic_numeric` and
    `semantic_has_numeric`.
- **Pointer buttons.** Pointer back and forward buttons are available as
  `POINTER_BUTTON_BACK` and `POINTER_BUTTON_FORWARD`, mapped from SDL X1/X2 and
  browser button indices 3/4. They reach `on_pointer` without pressing or
  focusing retained controls.
- **`ui` facade additions.** `ui.run` key callback types; theme color
  resolution; and scoped composition helpers.
- **Transient popups.** A shared, allocation-free transient-popup policy for
  enabled-item navigation and Unicode case-insensitive prefix type-ahead. It is
  used by built-in Select and Context Menu and by the copyable `select_parts`
  ([#222/#224 record](docs/research/issue-222-transient-popup-policy.md)).

**Semantics and accessibility testing**

- **New roles.** Radio, progress, and table roles: `Radio_Button`,
  `Radio_Group`, `Progress`, `Table`, `Table_Row`, `Table_Cell`,
  `Table_Column_Header`, `Table_Row_Header`.
  - **Mapping:** they map to AccessKit natives.
  - **Collections:** `Radio_Group`, `Table`, and `Table_Row` own collections.
  - **Values:** `Progress` publishes through `semantic_numeric_range`.
- **Pattern checks ([#238](https://github.com/Carnival-Science/Alicorn/issues/238)).**
  testui pattern kinds `.Radio_Group`, static `.Table`, and interactive
  `.Data_Grid`, with positive fixtures and twelve fault controls, including
  "advertised but not performable" action cases.
- **Geometry and text checks.** testui geometry checks, and visible-text checks
  across retained descendants.

**Styling, paint, and text**

- **Animated Button styling ([#249](https://github.com/Carnival-Science/Alicorn/issues/249)).**
  Opt-in transitions for focused, selected, hovered, pressed, and disabled
  states.
  - **Tracks:** recipes can independently transition compatible surface fills,
    opacity, and decorative translation.
  - **Timing:** each track uses a timed easing or the retained spring response.
  - **Shared machinery:** tracks share the retained motion owner, scheduler, and
    paint-only update path.
  - **Snapping:** incompatible fills and accessibility overrides snap.
  - **Immediate:** an explicit `.Immediate` policy masks lower-precedence
    animation.
  - **Sparse state:** ordinary motion owners gain an 8-byte pointer instead of
    the 584-byte transition payload.
- **Typed style tooling ([#252](https://github.com/Carnival-Science/Alicorn/issues/252)).**
  - **Computed-style snapshots:** passive and inspection-only.
  - **Typed style candidates:** a bounded developer-tooling prototype, exercised
    by the gallery's appearance editor. Candidates adopt the last good result
    and supersede stale requests.
- **Appearance revisions ([#232](https://github.com/Carnival-Science/Alicorn/issues/232)).**
  Keyed regions track an appearance revision, so a cached region body repaints
  after theme, contrast, or transparency changes. The style-composition
  prototype for [#245](https://github.com/Carnival-Science/Alicorn/issues/245)
  ended NO-GO for a public composition API.
- **Experimental renderer effects, private ([#248](https://github.com/Carnival-Science/Alicorn/issues/248)).** Multi-stop and
  radial gradients and bounded, shader-backed shadows exist as renderer
  capabilities, but they are not part of the supported public API. The #248
  closure records a stable public effect API as NO-GO until a consumer adopts
  them ([effects record](docs/research/issue-248-effects.md)). The public
  gradient remains the static two-stop `surface_gradient_to`
  ([typed themes](docs/themes.md#static-two-stop-gradients)).
  - **Gradients:** multi-stop linear and radial shader paths on SDL_GPU (D3D12,
    Vulkan, Metal) and WebGPU, plus a CPU reference oracle, with narrow-stop and
    close-stop validation and preserved radial field coordinates.
  - **Shadows ([#256](https://github.com/Carnival-Science/Alicorn/pull/256)):** bounded inner and outer surface shadows, with
    generated DXIL/SPIR-V artifacts. CPU tessellation is retained only for
    reference validation.
- **Antialiased stroke paths.** Retained GPU geometry surfaces can draw
  antialiased stroke paths. Optional stroke data lives outside retained nodes,
  and tessellation scratch is bounded.
- **Color emoji.** Optional deterministic Twemoji 17.0.3 color emoji through
  `alicorn:emoji`. It adds a pinned COLRv0 face to the Runtime fallback chain
  and RGBA atlas, only for applications that import it. Prepending it
  invalidates resolved runs in the affected font role.

**Gallery and examples**

- **Signal Workbench Control Gallery ([#270](https://github.com/Carnival-Science/Alicorn/pull/270)).**
  - **Shell:** a sidebar, which becomes a top bar below 720 units.
  - **Workbench page:** a retained waveform with a scrubbable playhead, three
    rotary knobs, gradient meters moved by retained motion, and transport.
  - **Treatments:** Ember, Paper, and Hardware are complete registered themes
    with typed specs.
  - **Pages:**
    - Controls: one settings panel.
    - Collections: a 500-take virtual file browser, a sortable preset grid,
      document tabs, drag reorder, and a session log.
    - Surfaces: an XY filter pad, shapes, gradients, a retained spectrum, and a
      split pane.
    - Overlays: a content-sized dialog, a context menu, a tooltip, and custom
      notice cards.
    - Motion & themes: three live treatment cards bound to one state, plus the
      appearance editor behind an Inspector toggle.
    - Components: AliKit.
  - **Shared values:** knobs accept keys, captured drags, and screen-reader
    value actions, and every view of a shared value agrees after input.
  - **Review flags:** `--theme`, `--section`, `--text-scale`, `--reduce-motion`,
    `--dialog`, and `--smoke`.
  - **Recording:** a 60 fps native recording, a README preview, and a
    reproducibility manifest.
- **Live AliKit showcase.** The gallery's Components page renders real AliKit
  components: progress, segmented, radio group, notices, and dialog.
- **Async loading example.** `examples/03_async_list` demonstrates progressive
  asynchronous loading.

**Tooling**

- **AliKit bootstrap.** `tools/bootstrap_alikit.ps1` and
  `tools/bootstrap_alikit.sh` check out the AliKit revision pinned by the
  gallery's `dependencies.lock.json` (see Changed).
- **Benchmark baseline.** `benchmarks/ordinary_path` is a headless baseline: the
  #229 Scratchpad scene, the #190 realized-row root at 1,000 and 3,000 rows, and
  an audio-mixer console. It reports p50/p95/p99 per runtime stage plus
  deterministic work counters.
- **Layout benchmark.** `benchmarks/layout_composition` adds deep and wide
  fit-content workloads.

### Changed

- **Hello example.** The starter now demonstrates only app-owned state, retained
  rendering, and `ui.run`; a stable explicit key preserves the count button's
  identity as its label changes. It no longer registers an optional application
  keyboard callback for ordinary button interaction.
- **AliKit dependency.** The gallery's AliKit dependency is reproducible from
  its lock:
  - **Default checkout:** `.deps/alicorn-kit` must be at the locked revision and
    clean, including untracked files.
  - **Bootstrap:** it never discards local work.
  - **No implicit sibling:** the old `../alicorn-kit` fallback is removed.
  - **Overrides:** `-AliKitRoot`, `--alikit-root`, and `ALIKIT_ROOT` remain
    explicit overrides that only warn.
  - **CI:** both foundation workflows run the bootstrap.
  - **Core independence:** only the gallery imports AliKit; the core runtime
    stays independent.
- **Scope routing.** Focused component interaction scopes now receive keys
  before the default scroll handling.
- **Documentation site.** The site moved to its own repository and is published
  at carnival-science.github.io/alicorn-website. The former Pages URL redirects,
  including deep links. The AliKit component catalog was consolidated into that
  site before the move.
- **Release history.** README and docs index identify v0.2.4 as current.

### Fixed

- Implicit `.Root` containers now paint the active theme's `Window_Background`
  role instead of the legacy light `DEFAULT_COLOR`. Explicit root colors remain
  caller-owned, ordinary layout containers remain transparent, and paint-only
  theme replacement refreshes retained implicit roots without rebuilding the
  description or invalidating layout. Native, hosted, and browser `ui.run`
  paths share this contract.
- **Stale Row text measurement.** Retained dirty measurement replayed a Row text
  leaf's previous-content width, so a wider value wrapped and stayed wrapped. A
  centred caption could break one character per line.
  - **Fix:** an auto-width, non-growing Row text leaf is replayed with the Row's
    unbounded request.
  - **Unchanged:** authored minimum and maximum, explicit, grow, compress, and
    positioned widths are replayed as before.
  - **Found and tested:** the gallery's knob captions exposed it. It is pinned
    by runtime and gallery regressions, and occurred both before and after #267.
- **Natural-width cache equivalence.** A forced natural-width request could be
  served a cached wrapped result, because the measurement mode is not part of
  the cache key. It now reuses a result only when the retained run was shaped
  unbounded. This also covers grid tracks and positioned labels.
- **Scroll regions.** Scroll regions move retained content again.
- **Positioned children.** Positioned child extents refresh when their content
  changes.
- **Controlled text fields.** They refresh their measurement input after edits.
- **Scoped capture and modals.** Scoped pointer capture is cancelled at a modal
  boundary, and capture stays valid across resize.
- **Transient popups.** Type-ahead was hardened (buffering, disabled-item
  filtering, wraparound, prefix restart).
- **Emoji fallback.** Text runs are invalidated when the preferred fallback face
  changes.
- **Gradients.** Multi-stop edge cases, narrow-stop and close-stop WebGPU
  readback, radial pixel-oracle blending, radial sample alignment with
  rounded-mesh bounds, and radial field coordinates.
- **Strokes.** Stroke path tessellation scratch is now bounded.
- **Menus.**
  - **Rebind point:** native hosts gained a rebind point for runtime shortcut
    remaps, so Windows menu text and macOS key equivalents update.
  - **Chords:** pending chords are cancelled synchronously at the rebind
    request.
  - **Refresh:** menu refresh is drained before the host waits for input.
- **Plugin host.**
  - **Setup waits:** device setup no longer reports a completed request as a
    timeout. Each request has its own timeout budget.
  - **Accessibility callbacks:** optional accessibility callbacks are guarded.
  - **Device loss:** callbacks are scoped to the installed device generation. A
    device lost during installation is rejected, and later losses are kept.
- **Gallery.**
  - Restored native interaction and scrolling.
  - Adapted layouts to compact windows.
  - Resolved `theme.json` from the executable location.
  - Superseded stale typed-style candidates.
  - Kept the three treatment previews' shared value in agreement: semantics are
    published after input, and a bounded corrective description runs.
  - Hardware secondary text is larger and has 5.5:1 contrast.
  - Scrubbing no longer stops transport.
- **ordinary_path benchmark.** The Scratchpad typing step no longer wraps its
  edit position to −1.

### Performance and measurement

- **Repeated measurements eliminated in unclamped nested layouts
  ([#265](https://github.com/Carnival-Science/Alicorn/issues/265), [#267](https://github.com/Carnival-Science/Alicorn/pull/267)).** A content child was measured by its parent
  against the outer height maximum and again by layout against the inner space,
  so every level remeasured its subtree (594 measurements for a 67-node,
  depth-32 tree). A result whose retained floor fits the requested maximum is
  now reused, so executed measurements fall to 66 in that fixture and grow
  linearly with realized nodes in the unclamped fixtures. A tree whose content
  is clamped keeps exact matching and does not improve. Adaptive walks are
  skipped when no adaptive owner exists.
- **Signature work remains superlinear in deep trees.** Every measure request
  still computes a recursive content signature, `O(nodes x depth)` in the worst
  case. It was measured and guarded: flat fit-content rows do not recursively
  visit fixed-height children, and stale-descendant floor-hit regressions were
  added. A persistent signature cache is NO-GO without real-consumer evidence
  ([phase 2 report](docs/research/issue-265-phase2-algorithmic-scaling.md)).
- **Trace compatibility.** The #265 trace distinguishes measurement-key reuse
  from a natural-width shaping miss.
- **Content-width cost.** Content-width rules add no work until a description
  declares a content-width container. Measured against master with
  `benchmarks/layout_composition` and `benchmarks/ordinary_path`, depth-32 trees
  are within ±3%, and every work counter is unchanged.
- **Ledger.** The [#265 research record](docs/research/issue-265-ordinary-path.md)
  separates linear executed-measurement counts from total stage complexity, and
  records native SDL_GPU, D3D12, and Vulkan Scratchpad-shaped results.

### Validation

- **Runtime:** `odin test runtime` passes 620/620. The gallery passes 20/20,
  `testui` 58/58, and `ui` 65/65. `tools/test.ps1` (foundation) passes, with the
  AccessKit UIA check skipped locally for environmental reasons; CI runs it.
- **Gallery:** smoke mode reports `gallery_smoke sections 7 modal true ok true`.
  It was checked at the default size, at 836×660 and 436×600, and at 1.5× text,
  in all three treatments.
- **Hosted acceptance:** the #248 gradients and shadows passed hosted acceptance
  on SDL_GPU D3D12, Vulkan, and Metal and on WebGPU. Optional Twemoji color
  emoji passed SDL_GPU GPU readback on Windows D3D12 at 1× scale (1,585
  chromatic pixels) and on macOS Metal at 2× scale (1,585 chromatic pixels).
  These are representative readback checks, not complete sequence coverage or
  source-art pixel comparisons.
- **Browser composition:** headless Chromium's ANGLE/SwiftShader path passes the
  bounded #258 readback contract in [run 46729042847](https://github.com/Carnival-Science/Alicorn/actions/runs/46729042847);
  the focused baseline is also recorded in [run 46728252923](https://github.com/Carnival-Science/Alicorn/actions/runs/46728252923).
  Browser Vulkan/Lavapipe and Vulkan/SwiftShader device-loss recovery remains
  open under [#210](https://github.com/Carnival-Science/Alicorn/issues/210).

### Dependencies and toolchain

- **Toolchain:** Odin `dev-2026-11` in CI, `dev-2026-11-nightly` locally;
  SDL 3.4.20; vendored Runa 1.5.3; AccessKit C ABI 0.23.1.
- **AliKit:** pinned at `58e8e01` by
  `examples/08_control_gallery/dependencies.lock.json` (gallery only).
- **Emoji:** Twemoji 17.0.3 (COLRv0), vendored for the optional `alicorn:emoji`
  package.

### Scope and known limitations

- **Release work:** [#269](https://github.com/Carnival-Science/Alicorn/pull/269)
  (grouped Select and consumer acceptance) and [#270](https://github.com/Carnival-Science/Alicorn/pull/270)
  (the gallery) are merged. The release ledger and freeze remain tracked under
  [#262](https://github.com/Carnival-Science/Alicorn/issues/262).
- **Built-in slider value actions ([#279](https://github.com/Carnival-Science/Alicorn/issues/279)).**
  They remain application domain operations, and `ui.run` applications do not
  apply them yet.
- **Gallery-found gaps:**
  - `split_divider` color ([#272](https://github.com/Carnival-Science/Alicorn/issues/272));
  - paint on curved shapes ([#273](https://github.com/Carnival-Science/Alicorn/issues/273));
  - only two font roles and no italic ([#274](https://github.com/Carnival-Science/Alicorn/issues/274));
  - the activating click on Windows ([#275](https://github.com/Carnival-Science/Alicorn/issues/275)).
- **#248 effects:** multi-stop and radial gradients and shadows are private
  renderer capabilities, not a public API; a stable public effect API is
  NO-GO until a consumer adopts them. Consumer adoption and broader acceptance
  continue under
  [#257](https://github.com/Carnival-Science/Alicorn/issues/257). The bounded
  Chromium ANGLE/SwiftShader composition baseline passed in
  [run 46728252923](https://github.com/Carnival-Science/Alicorn/actions/runs/46728252923);
  browser Vulkan-profile device loss remains under
  [#210](https://github.com/Carnival-Science/Alicorn/issues/210).
- **#245 and #247:** public style composition (#245) and compound shapes (#247)
  are NO-GO; their research records explain why.
- **Physical acceptance:** the release owner reports successful fractional-DPI
  and live screen-reader checks on 2026-12-01. This acceptance was not
  independently repeated for this release record. Native macOS/Linux visual
  inspection of the gallery remains unverified.
- **Optional emoji remains experimental:** D3D12 and Metal readback passed for
  representative sequences. Full Emoji 17 sequence coverage, cold-load and
  memory profiling, native/browser WebGPU rendering, and cross-platform visual
  comparison remain unverified. The host does not load the font unless an
  application imports the optional `alicorn:emoji` package.

### Merged pull requests

- [#254 — Validate retained issue 248 paint effects](https://github.com/Carnival-Science/Alicorn/pull/254)
- [#255 — Integrate bounded radial gradient renderer (#248)](https://github.com/Carnival-Science/Alicorn/pull/255)
- [#256 — Reconcile shader-backed independent shadows (#248)](https://github.com/Carnival-Science/Alicorn/pull/256)
- [#263 — Complete fit-content composition acceptance](https://github.com/Carnival-Science/Alicorn/pull/263)
- [#264 — Menu rebind point for runtime shortcut remaps; harden plugin host device setup](https://github.com/Carnival-Science/Alicorn/pull/264)
- [#266 — Sync release history through v0.2.3](https://github.com/Carnival-Science/Alicorn/pull/266)
- [#267 — Linear ordinary measurement and adaptive walk fast path (#265)](https://github.com/Carnival-Science/Alicorn/pull/267)
- [#268 — Close icon selection and locality research](https://github.com/Carnival-Science/Alicorn/pull/268)
- [#277 — Route semantic Increment/Decrement/Set_Value to opted-in interaction scopes](https://github.com/Carnival-Science/Alicorn/pull/277)
- [#278 — Stretch in fit-content Rows and content-sized width](https://github.com/Carnival-Science/Alicorn/pull/278)
- [#269 — Complete grouped Select and consumer acceptance](https://github.com/Carnival-Science/Alicorn/pull/269)
- [#270 — Signal Workbench showcase with Ember, Paper, and Hardware](https://github.com/Carnival-Science/Alicorn/pull/270)

Direct merges also integrated the v0.3 core semantics (radio, progress, and
table roles; pointer navigation buttons), the #238 Radio_Group, Table, and
Data_Grid pattern kinds, and the earlier gallery refresh.

### Commit ledger

The complete list of the 133 non-merge commits since v0.2.3 is in the
[v0.2.4 commit ledger](docs/releases/v0.2.4-commit-ledger.md).

## [0.2.3] - 2026-11-22

Alicorn is an experimental native GUI runtime for Odin. This release collects
the authoring and runtime maturity work after v0.2.2: the retained motion gate,
a composable authoring surface, measured sparse-update performance, and the
acceptance records that decide what is ready to ship. SDL_GPU remains the
default and visual reference; the hosted WebGPU renderer stays opt-in. Release
date: 2026-11-22.

Compare: [v0.2.2...v0.2.3](https://github.com/Carnival-Science/Alicorn/compare/v0.2.2...v0.2.3)

The behavioral work and its evidence have separate records under
[`docs/validation`](docs/validation/README.md) and
[`docs/research`](docs/research/); this section summarizes them
without turning research pilots into shipping claims. The dated evidence
records were written under the v0.3.0 working name; the released version is
0.2.3.

### Highlights

- **Retained motion passed its core release gate.** The retained motion system
  ([#137](https://github.com/Carnival-Science/Alicorn/issues/137)/[#138](https://github.com/Carnival-Science/Alicorn/issues/138))
  now schedules on the display deadline instead of polling timeouts: one
  deadline per surface, no deadline while hidden or settled, and a due step
  samples only when the deadline has actually passed. A 400 ms hover storm fell
  from 200 to 23 frames with zero descriptor delta, and the
  [issue #146 acceptance matrix](docs/validation/issue-146-motion-acceptance-matrix-2026-11-21.md)
  covers all nine required edge cases at the core-invariant level. The
  [#91](https://github.com/Carnival-Science/Alicorn/issues/91) dogfood closure
  adds a Quick Open Reveal port, real 60/120/144/165 Hz captures, and a 2.34x
  authoring reduction (89 motion-API lines against 208 manual-twin lines).
  Platform and founder-scoped records remain open, and this release does not
  close #146.
- **Composable authoring became the tested path.** Applications can route keys
  through one host-neutral `Key_Event` and application-owned bindings
  ([#197](https://github.com/Carnival-Science/Alicorn/issues/197)), move focus
  with a pure roving model
  ([#225](https://github.com/Carnival-Science/Alicorn/issues/225)), preempt text
  keys by scope ([#226](https://github.com/Carnival-Science/Alicorn/issues/226)),
  name a semantic collection's parent
  ([#223](https://github.com/Carnival-Science/Alicorn/issues/223)), and check
  composed controls with reusable pattern checks
  ([#217](https://github.com/Carnival-Science/Alicorn/issues/217)) and
  invalidation-frontier diagnostics
  ([#193](https://github.com/Carnival-Science/Alicorn/issues/193)). The Control
  Gallery and recipes ([#181](https://github.com/Carnival-Science/Alicorn/issues/181)),
  the component authoring standard
  ([#214](https://github.com/Carnival-Science/Alicorn/issues/214)), the selected
  `icon_button` state ([#199](https://github.com/Carnival-Science/Alicorn/issues/199)),
  grouped Select options ([#198](https://github.com/Carnival-Science/Alicorn/issues/198)),
  and the composable Select parts pilot
  ([#218](https://github.com/Carnival-Science/Alicorn/issues/218)) document and
  exercise that surface; #218 is GO for the copyable recipe and NO-GO for a
  runtime framework change.
- **Sparse-update performance, measured per stage.** Region-key resolution is
  indexed ([#227](https://github.com/Carnival-Science/Alicorn/issues/227)),
  display finalization splices the changed range instead of the whole list
  ([#228](https://github.com/Carnival-Science/Alicorn/issues/228)), a
  single-child `Column` placement change no longer visits every sibling
  ([#230](https://github.com/Carnival-Science/Alicorn/issues/230)), and
  reconcile reuses an exactly matching retained description
  ([#229](https://github.com/Carnival-Science/Alicorn/issues/229)). On the
  synthetic 1,000-row fixture a hover repaint fell from 7,003 to 2 composition
  visits and a one-row width change from 2,013 to 11 layout visits; on real
  Scratchpad a 24-character typing burst builds **10.21%** less cumulative
  application time. The measured wins do **not** extend to Scratchpad's
  open/close/switch command sequence, which does not exercise these paths; the
  [performance ledger](docs/benchmarks/v030-performance-ledger.md) states
  each stage's evidence, limits, and open status.
- **Keyed regions remain research, not a production recommendation.** The
  [#231](https://github.com/Carnival-Science/Alicorn/issues/231) Scratchpad
  pilot measured 13.6% fewer described nodes and six skipped region bodies per
  typed character, with 7.1% off the runtime description stage and 6.24% off
  cumulative application build in a ten-pair typing burst. The command sequence
  and the Quick Open results slot did not benefit. Production adoption is
  **ON HOLD** pending
  [#232](https://github.com/Carnival-Science/Alicorn/issues/232): region
  signatures do not include every resolved appearance input, so a cached body
  can paint stale colors after high-contrast, reduce-transparency,
  differentiate-without-color, or live theme replacement. The two-region review
  branch is not merged into Scratchpad; the research record keeps regions
  opt-in and rejects a broad conversion.
- **Shape and gradient acceptance completed.** The bounded shape primitives
  ([#110](https://github.com/Carnival-Science/Alicorn/issues/110)) and two-stop
  semantic gradients ([#119](https://github.com/Carnival-Science/Alicorn/issues/119))
  that landed before v0.2.2 now have native D3D12 pixel readbacks, CPU-reference
  comparison, hit-testing, and cost measurements. Curved shapes require flat
  paint, and a circular pointer target changes targeting without changing
  layout, focus, semantics, or accessibility bounds.
- **Plugin embedding passed its Windows Phase B gate.** The
  [#121](https://github.com/Carnival-Science/Alicorn/issues/121) external Win32
  host fixture attaches Alicorn scope editors as child windows with no SDL
  window or event loop, runs two instances, isolates input, survives a simulated
  device loss, and tears down cleanly. All 18 checks pass on D3D12 and Vulkan.
  The verdict is **GO** for the Windows Phase B proof of concept, not a
  CLAP/VST3 wrapper or production plugin contract.
- **Investigation closures, including two honest NO-GOs.** The
  [#104](https://github.com/Carnival-Science/Alicorn/issues/104) phase A
  measurement found no dogfood workload with visible relief surfaces to justify
  the instanced-SDF prototype, so phase B is **NO-GO**; the narrower native
  solid-retention follow-up remains justified. The
  [#105](https://github.com/Carnival-Science/Alicorn/issues/105) scene-local
  lighting prototype is deterministic, opt-in, bounded, and affordable on the
  test GPU, but it was not clearly better than the shipped static relief at 1x
  and lacks older/integrated-GPU evidence, so it is **NO-GO** and the static
  relief remains the shipped treatment.
  [#190](https://github.com/Carnival-Science/Alicorn/issues/190) supplied the
  sparse-update benchmark, [#106](https://github.com/Carnival-Science/Alicorn/issues/106)
  closed with the seeded coherence oracle and its #193 extensions, and
  [#120](https://github.com/Carnival-Science/Alicorn/issues/120) closed with the
  connected-tab visual audit (options A and C accepted, no general shoulder
  primitive). [#111](https://github.com/Carnival-Science/Alicorn/issues/111)
  retained effects stay outside this milestone, and the
  [#172](https://github.com/Carnival-Science/Alicorn/issues/172) deferred
  system-fallback prototype was rejected so eager fallbacks remain the shipped
  default.
- **Paint-only theme replacement is correct again.** A color-only
  `style_theme_replace` now recomputes description-resolved text ink in the same
  per-node walk that advances paint, so a live theme edit no longer leaves
  retained text on the previous theme's color
  ([#219](https://github.com/Carnival-Science/Alicorn/issues/219)).

### Added

- Added display-deadline motion scheduling. A host arms one deadline from the
  display interval, samples only when it is due, drops the deadline while a
  window is hidden or settled, and records scheduler lateness p50/p95/p99.
  Motion-only frames now classify hit-maintenance work separately through
  `hit_test_queries`, `hit_test_nodes_examined`, `hit_geometry_updates`, and
  `hit_index_updates` counters, and the acceptance suite covers direct
  manipulation, retarget continuity, three-level composition, scrolled clips,
  tab-close hit geometry, high contrast, 1.25/1.5/1.75 scale, teardown, and
  induced D3D12 removal.
- Added one host-neutral `Key_Event` and an application-owned binding service
  ([#197](https://github.com/Carnival-Science/Alicorn/issues/197)). Native SDL3,
  the browser host, and headless `testui` produce the same event; the resolver
  supports chords, a scheduled-wake timeout, explicit cancellation, and rebinding
  that rebuilds menus and accelerators without arming a wake when idle.
- Added a pure roving focus model
  ([#225](https://github.com/Carnival-Science/Alicorn/issues/225)) over a
  caller-owned item view, with grid/list arithmetic, disabled-item repair,
  Home/End and page moves, and pattern checks. It retains no runtime state and
  does not publish semantics; selection, reveal, activation, and focus
  restoration stay application-owned.
- Added scope-owned text key preemption
  ([#226](https://github.com/Carnival-Science/Alicorn/issues/226)), so focused
  text targets and scoped grids resolve keys before application bindings without
  introducing a second keyboard contract.
- Added an optional parent identity to semantic collections
  ([#223](https://github.com/Carnival-Science/Alicorn/issues/223)) and moved the
  Select parts example onto the public facility.
- Added reusable `testui` pattern checks
  ([#217](https://github.com/Carnival-Science/Alicorn/issues/217)) for
  single-select list/combobox and modal-dialog composition, with positive and
  negative controls. They add no runtime metadata or control registry.
- Added debug invalidation-frontier capture
  ([#193](https://github.com/Carnival-Science/Alicorn/issues/193)):
  `frontier_inspect` names the invalidated region, its subscribers and ancestors,
  and the stage that produced no output, while `frontier_why_touched` answers one
  node's relationship to the declared edge. `testui` exposes matching frontier
  checks, and release builds compile the hooks out.
- Added the component authoring standard and document template
  ([#214](https://github.com/Carnival-Science/Alicorn/issues/214)), copyable
  component recipes, and a broadened Control Gallery
  ([#181](https://github.com/Carnival-Science/Alicorn/issues/181)).
- Added controlled selected state to `icon_button`
  ([#199](https://github.com/Carnival-Science/Alicorn/issues/199)) and
  single-level grouped options to Select
  ([#198](https://github.com/Carnival-Science/Alicorn/issues/198)); the
  composable Select parts example
  ([#218](https://github.com/Carnival-Science/Alicorn/issues/218)) shows the
  public copyable recipe.
- Added the embeddable plugin editor adapter and external Win32 acceptance
  fixture ([#121](https://github.com/Carnival-Science/Alicorn/issues/121)) for
  own-window hosts, including child-surface input isolation, shared-device
  recovery, optional accessibility, and the Wayland floating fallback.
- Added native startup attribution markers and a startup harness
  ([#172](https://github.com/Carnival-Science/Alicorn/issues/172)), plus the
  material-stream fixture and solid-attribution counters that produced the
  [#104](https://github.com/Carnival-Science/Alicorn/issues/104) phase A record.
- Added the source-visible sparse-update benchmark fixture and runner
  (`benchmarks/diagnostics/issue190_sparse_updates.odin`). It measures root,
  keyed-region, and hand-optimized application paths at 100, 1,000, and 3,000
  live controls plus a 100,000-row virtual leg, and compares every update with a
  fresh runtime through public node, semantic, text, and paint queries. The
  capture is [recorded with raw output](docs/benchmarks/issue190-sparse-updates-windows-2026-11-21.md).
- Added per-stage runtime attribution: `Frame_Stats.stage_timings_ns` splits
  description, reconcile hash/copy, structure diff, measure, text shaping,
  layout, semantic sync, paint, composition, and finalize, and `testui` exposes
  the same buckets through `Turn_Work`. The paired overhead check measured
  +0.029 ms on the fixture's 0.475 ms typing p95 (about 0.35% of a 120 Hz
  frame), with no counter or allocation change.
- Added a Scratchpad-shaped workload scene and `tools/bench_scratchpad_workload.ps1`
  for typing, scrolling, selection, resize, tabs, and idle across SDL_GPU,
  hosted D3D12, and hosted Vulkan.
- Added correctness oracles for the sparse paths: sparse-display output is
  compared byte-for-byte with a forced full finalization (including every node's
  `display_index`), and sparse layout is compared with `force_full_layout` for
  geometry, clips, measure constraints, and sidecar consistency. A maintained
  region-key index has a bounded randomized consistency check, and
  `description_hash` now covers region membership, semantic identity, and scroll
  line metrics.

### Fixed

- Fixed paint-only theme replacement leaving description-resolved text ink
  stale. A registered theme replacement recomputes the `Text` role's baked color
  for affected Text, Text_Field, and Text_Composition nodes while keeping
  explicit caller colors caller-owned. The #190 theme probe now reports
  `status=updated` rather than the recorded stale color, and
  `runtime/style_theme_replace_test.odin` pins the behavior.
- Fixed nested percentage widths resolving against an unconstrained parent.
  Width resolution now runs parent-first through the ancestor chain, and the
  production record covers split, grid, and scrolled cases
  ([#158](https://github.com/Carnival-Science/Alicorn/issues/158)).

### Performance and measurement

- **Indexed region lookup ([#227](https://github.com/Carnival-Science/Alicorn/issues/227)).**
  `invalidate_region` resolves keys through a maintained key-to-live-region
  index instead of an all-node scan. At 3,000 rows the timed invalidation block
  fell from 595.2 µs to 3.4 µs for one region label change (175x), from 968.9 µs
  to 5.6 µs for a two-row selection (173x), and from 2,782.4 µs to 7.9 µs for
  the four-key application path (352x). The index adds about 192-237 bytes and
  two allocations per live key (0.36% of tracked live bytes for 3,000 region
  rows). The end-to-end update remains dominated by the O(all live)
  description/reconcile header walk that #227 does not change, and Scratchpad
  declares no regions, so this is not an application-visible win there.
- **Sparse display finalization ([#228](https://github.com/Carnival-Science/Alicorn/issues/228)).**
  Per-subtree display-range splices finalize only the repainted run. At 1,000
  rows a hover went from 7,003 composition visits and multiple full passes to 2
  visits, 4 finalized commands, and no full pass (wall p50 1.73 → 1.03 ms); at
  3,000 rows from 21,003 visits to 2 (8.41 → 3.04 ms). A two-row selection fell
  from 7,004-7,006 visits to 4-8. Count-changing repaints splice while the moved
  tail is at most `max(256, 8 × |delta|)` commands; focusing the last of 400
  buttons costs 10.0 µs instead of a 528.0 µs full rebuild. Structure, overlays,
  motion frames, backdrop boundaries, scrolling regions, clipping nodes,
  inherited-presentation changes, scale changes, and broad repaints over the
  policy still take a full pass by design. On Scratchpad the path engaged at
  most once per process (0.4 µs) and did not reduce full-pass counts.
- **Sparse column placement ([#230](https://github.com/Carnival-Science/Alicorn/issues/230),
  milestone 1).** A single child's changed size in a non-scrolling
  `.Start` Column now places only the affected suffix. The #190 one-row width
  leg fell from 213/2,013/6,013 layout visits at 100/1,000/3,000 rows to 11 at
  every size in all three authoring modes; the layout stage itself fell roughly
  a third to a half. The path is deliberately bounded: grow/compress,
  positioned children, scrolling/virtual parents, alignment, gap, padding,
  root-viewport, grid/split/adaptive, and cross-axis propagation keep the
  reference path, which also remains the test oracle. Scratchpad's command
  sequence never activates it.
- **Exact description reuse ([#229](https://github.com/Carnival-Science/Alicorn/issues/229),
  phases 1 and 2).** Phase 1 added the stage ledger. Phase 2 compares each
  pending description with the retained node and skips the hash, copy, dirty
  marking, measure observation, layout propagation, paint queueing, text-run
  decision, and structure diff when they are exactly equal. On the 156-node
  Scratchpad-shaped fixture, typing description p95 fell 0.504 → 0.401 ms on
  SDL_GPU (-20.3%), 0.519 → 0.363 ms on D3D12 (-30.1%), and 0.500 → 0.380 ms on
  Vulkan (-24.0%); the copy bucket fell 0.122 → 0.009 ms and the structure diff
  0.018 → 0.000 ms. Scroll, selection, tabs, and idle improved by 12-36%; resize,
  which is layout-dominated, improved only 3-9%. A high-churn arm shows no
  regression. On real Scratchpad the 393-node frame sees 82.4% exact matches
  over the command sequence and 99.65% per typing character; the typing burst's
  cumulative application build fell **10.21%** over ten matched pairs
  (76.67 → 66.68 ms), while per-character describe windows were flat. The
  command sequence was +3.28% cumulative build / +8.31% sequence build across
  thirteen pairs with unstable sign; it is not claimed as an improvement. The
  honest scaled expectation for the real frame is 0.25-0.40 ms per description
  pass, about 3-4.5% of the 8.4-9.1 ms step.
- **Description locality and keyed regions ([#231](https://github.com/Carnival-Science/Alicorn/issues/231)).**
  In the Scratchpad pilot, four keyed regions describe 741 instead of 858 nodes
  per typed character (13.6% fewer), skip six bodies per character, and reduce
  the runtime description stage 7.1%; cumulative application build fell 6.24%
  over ten pairs. The two-region review branch reproduces the node reduction
  (-13.6%), the six skips, and a 7.0% reconcile reduction, with 4.41% lower
  cumulative application build on its session. These are **pilot/research
  measurements**, not a shipped adoption: the branch is not merged into
  Scratchpad, and production adoption is on hold pending
  [#232](https://github.com/Carnival-Science/Alicorn/issues/232).
  Phase 2's 10.21% and the pilot's 6.24% were measured on different sessions and
  target different parts of the frame; multiplying the two independent
  reductions gives an indicative ~15.8% combined typing build ceiling, not a
  single measured A/B. Regions remain opt-in: the pilot cost 560 added / 31
  removed lines for four sites, three sticky input classes (polled widget
  results, retained geometry, and realized scroll windows) must be in each
  revision, the command sequence did not improve (+2.66% sequence build), and
  the Quick Open results slot never skipped in 180/180 filter characters.
- **Material-stream attribution and the instanced-SDF NO-GO
  ([#104](https://github.com/Carnival-Science/Alicorn/issues/104), phase A).**
  The 500-card plus 28-row fixture and new solid counters separate visibility and
  clip resolution from vertex expansion, rebuild, upload, and draw submission.
  On the offscreen 1x stream a flat surface emits 6 vertices; a rounded relief
  surface emits 1,404, so the rounded-relief/half-height treatment reaches
  741,312 vertices and 26.7 MB per pass (build p95 6,981.5 µs) against 3,162
  vertices and 113.8 KB for flat (build p95 69.1 µs). Scratchpad's dogfood has
  no visible relief surfaces, so there is no workload on which an instanced-SDF
  prototype can prove the issue's 2x-or-75%-storage gate; phase B is **NO-GO**.
  The record recommends the narrower native solid-retention/transform follow-up
  instead. Counters are measurement-only and do not change the rebuild policy.

### Validation

- The local release-profile pass ran the `tools/test.ps1` stages minus the
  external AccessKit interactive UIA check: 891 tests across 19 packages
  (511 runtime, 57 UI, 37 theme, 172 native SDL/GPU, 6 scroll/capture, and the
  host/contract suites), 37/37 `testui`, the foundation executable, theme CLI
  checks, and the native text-input contract. All 19 examples built, and the
  release-profile native smoke passed. The browser package-boundary build could
  not run on the local nightly compiler, which compiles `*_test.odin` files and
  therefore pulls `core:testing`/`core:os` into the `js_wasm32` target; the CI
  job on the official `dev-2026-11` release covers that step. See the
  [line validation record](docs/archive/validation/release-v0.3.0-validation.md) for
  counts, harness deviations, and stage details.
- The [issue #146 motion matrix](docs/validation/issue-146-motion-acceptance-matrix-2026-11-21.md)
  records core evidence for 9 of 9 required edge cases, with documented
  rejections for predicted-present timestamps, FLIP, and ghost/exit and
  platform follow-ups for GPU loss, macOS/Linux physical motion, physical
  refresh capture, and the Scratchpad #60 capture. Linux/Vulkan sampled motion
  and macOS/Metal host scheduling are complete at CI tier. Physical-Hz and the
  Scratchpad capture are explicitly scoped to founder-run, and #146 stays open.
- The [issue #91 dogfood record](docs/validation/issue-91-motion-dogfood-2026-11-22.md)
  supplies the Reveal port, real 60/120/144/165 Hz captures, motion-only frame
  counters, and the 89-versus-208-line authoring comparison. It is a dogfood
  record, not a substitute for the founder's screen recording or a physical
  macOS/Linux run.
- A clean Scratchpad hosted-WebGPU smoke against this release candidate passed
  both the clean-session and recovery-session relaunches on real D3D12 hardware
  (RTX 2080 SUPER), and the SDL_GPU reference smoke passed the same two legs.
  The [#231](https://github.com/Carnival-Science/Alicorn/issues/231) review's
  20 s startup timeout did not reproduce on current master; the review candidate
  was an earlier commit, and the downstream Scratchpad branch also needed the
  new `Lighting_Group_Paint` union member added to its trace/test switches before
  it would compile. That compatibility gap is recorded here so it is not
  mistaken for the startup timeout.
- Performance claims above come from the dated reports and raw captures linked
  from the [performance ledger](docs/benchmarks/v030-performance-ledger.md); no
  new benchmark run was performed for the documentation pass, and no number is
  a cross-machine promise.
- Release gates are the hosted workflows on the release commit: Windows and
  macOS foundation, the browser/Linux/macOS WebGPU jobs (including the hosted
  D3D12 and Vulkan legs), native packaging, and icon reproducibility.

### Dependencies and toolchain

- Odin baseline: `dev-2026-11` in CI; the local captures used
  `dev-2026-11-nightly:08539cd`. Native WebGPU builds require wgpu-native
  `v29.0.1.1` matching Odin's `vendor:wgpu` bindings.
- The native host uses SDL 3.4.20; text shaping remains on vendored Runa 1.5.3;
  the AccessKit C ABI remains 0.23.1 with the separately pinned Odin binding.
- Linux font fallback continues to use Fontconfig. Linux still has no AccessKit
  adapter.

### Scope and known limitations

- [#227](https://github.com/Carnival-Science/Alicorn/issues/227) is closed.
  [#228](https://github.com/Carnival-Science/Alicorn/issues/228),
  [#229](https://github.com/Carnival-Science/Alicorn/issues/229),
  [#230](https://github.com/Carnival-Science/Alicorn/issues/230), and
  [#231](https://github.com/Carnival-Science/Alicorn/issues/231) remain open.
  Display finalization still takes a full pass for structure and order changes,
  command-count changes outside the tail policy, ancestor presentation changes,
  motion frames, backdrop boundaries, overlays, scroll regions, and broad
  repaints; layout sparsity is milestone 1 and still allocates per-child arrays;
  description reuse cannot help a changed-heavy pass; region adoption has no
  general authoring helper. This release does not claim those issues complete.
- Keyed regions remain an application-declared research contract, and
  **production adoption is on hold** pending
  [#232](https://github.com/Carnival-Science/Alicorn/issues/232). A stale but
  monotonic revision can still produce stale output, and resolved
  appearance/theme inputs are not yet part of one revision counter; the runtime
  cannot observe arbitrary application memory. The #106 oracle and Scratchpad
  stale-output tests detect the failure class in tests, not in production.
- The measured wins are concentrated in typing and other interactive churn. The
  nine-action Scratchpad command sequence showed no reliable improvement in any
  capture (and a small, unstable regression for phase 2). The #229 frame-budget
  target still depends on application-side build work.
- All performance and validation numbers are CPU wall time on one Windows 10
  host (Ryzen 5 7600X, RTX 2080 SUPER), one Odin nightly build, display scale
  1.0, SDL_GPU reference host unless a hosted leg says otherwise. macOS and
  Linux have CI-tier evidence, not physical-hardware acceptance. GPU execution
  timestamps, scanout, input-to-present latency, IME, and non-1.0 DPI were not
  measured in these captures.
- The hosted WebGPU renderer remains opt-in and experimental; SDL_GPU remains
  the default and parity reference. Browser evidence is Chromium-family only;
  Firefox and Safari are untested. Physical macOS/Linux WebGPU sessions,
  genuine OS/driver device loss, and WebGPU application packaging remain open.
- Plugin embedding is a Windows-only Phase B proof of concept. It is not a
  CLAP/VST3 wrapper, does not cover DAW audio processing, signing, or
  distribution, and macOS/Linux currently compile-check the typed refusal path
  only. Wayland is explicitly unsupported; inline IME and assistive-technology
  validation remain open.
- The #104 instanced-SDF and #105 scene-local lighting prototypes are recorded
  as NO-GO research artifacts. The shipped static relief, shape primitives, and
  two-stop gradients are unchanged by those verdicts. #146's physical refresh
  and Scratchpad capture records are founder-run and are not claimed as
  completed by this release.
- Alicorn remains experimental and API-unstable. This release does not promise
  production readiness or long-term API compatibility.

## [0.2.2] - 2026-11-20

Alicorn is an experimental native GUI runtime for Odin. This release collects
the authoring, hosted-runtime, rendering, diagnostics, and validation work after
v0.2.1. The SDL_GPU renderer remains the default and the visual reference; the
new WebGPU renderer is opt-in. Release date: 2026-11-20.

Compare: [v0.2.1...v0.2.2](https://github.com/Carnival-Science/Alicorn/compare/v0.2.1...v0.2.2)

### Highlights

- **Opt-in WebGPU renderer (PR [#209](https://github.com/Carnival-Science/Alicorn/pull/209)).**
  Native SDL3 and browser hosts can present the same retained Runtime through a
  shared WebGPU renderer with its own compositor, text/icon/image/material
  paths, retained caches, and device-loss recovery. It is selected by importing
  `alicorn:ui/webgpu` or by building the browser target; the default `ui.run`,
  the numbered SDL_GPU examples (01-14 and `15_host_owned_sdl_gpu`), and the
  headless checks keep using SDL_GPU and do not require wgpu-native. Windows
  D3D12/Vulkan, macOS Metal CI, Linux lavapipe CI, and headless Chromium
  SwiftShader exercise the shared fixtures. Phase 4 — In progress. Windows
  Scratchpad interactive parity and performance validated; sustained
  dogfooding, Punks, physical macOS/Linux sessions and WebGPU application
  packaging remain outstanding. SDL_GPU removal has not started.
- **Retained positioned text.** `ui.positioned_text` places ordinary Text nodes
  at explicit surface-local coordinates, so rulers, meters, and timelines can
  label retained geometry without spacer cells or a parallel label-row layout.
  Alignment, baseline placement, clipping, and opacity are explicit; shaping is
  retained across moves, and labels stay decorative and out of tab order unless
  the application opts into semantics.
- **Hosted application parity.** The hosted Runtime and `ui/webgpu.run` now
  expose native menus, integrated titlebar chrome, file dialogs, deferred close,
  a per-surface scheduler, synchronous clipboard, file drag-out/drop-in, and one
  secondary window with its own chrome and services. Diagnostics (F10 HUD, F11
  bounds, F12 capture), live resize, high-DPI transitions, motion scheduling,
  theme/font fidelity, tab drag previews, topmost re-entry, and interactive
  Scratchpad runs are validated on Windows against the SDL_GPU reference.
- **Live resize and drag parity.** Both SDL3 renderers share one modal-loop
  dispatch core. The hosted WebGPU path now presents during a resize or move
  drag instead of stretching the last frame, adopts geometry at the window
  message, and suppresses re-entrant presentation while a native drag-out is
  modal.
- **Fit-content authoring diagnostics.** The #206 investigation found no
  panel-specific measurement defect: a padded fit-content container whose scope
  closes early measures its padding only. The runtime now names that condition
  in its measure trace, regression fixtures pin both the correct tree and the
  misuse symptom, and `AGENTS.md` documents the deferred-scope invocation rule.
- **Broader authoring surface.** Per-corner surface radii, two-stop semantic
  gradients, bounded circle/arc/Bezier primitives, complete custom Button
  presentation, retained interaction scopes, and cluster-aware Unicode fallback
  are available to ordinary applications and third-party components.

### Added

- Added `ui.positioned_text` and the lower-level `alicorn.position_child` seam.
  `horizontal` selects `.Start`, `.Center`, or `.End`; `vertical` selects
  `.Top`, `.Middle`, `.Bottom`, or `.Baseline`. A supplied `width` or `height` is
  a hard box, `max_width` bounds wrapping, and `clip` intersects the owner's
  rectangle. Positioned children reuse retained shaping, paint commands,
  clipping, and semantics, and do not contribute to a fit-content owner's
  measured size. `.Grid`, `.Split`, adaptive owners, and context menus keep
  their specialized layout policy and ignore placement.
- Added a fit-content measurement trace and fixtures for issue #206. The trace
  names a padded fit-content scope that realized no children, and the fixtures
  compare `ui.panel` and `ui.column` across first frame, retained frames,
  resize, viewport sweeps, incremental-versus-fresh solves, and fractional DPI.
- Added the opt-in native WebGPU entry `alicorn:ui/webgpu` (`webgpu.run`) and
  the browser `ui.run` path for `js_wasm32`. Both reuse the shared
  `renderer/webgpu` renderer, `host/presentation` surface presenter,
  `host/sdl3` native host, and `host/web` browser host. The example set gains
  host-owned SDL_GPU presentation (`15_host_owned_sdl_gpu`), the WebGPU
  feasibility fixture (`15_webgpu_feasibility`), native WebGPU UI
  (`16_native_webgpu_ui`), and browser WebGPU UI (`17_browser_webgpu_ui`).
- Added a shared WebGPU renderer with solid, text, icon, image, material,
  custom-surface, compositor, cropped-viewport, and bounded backdrop-effect
  paths over retained CPU geometry and shared WGSL sources. Retained caches
  survive surface translation and text revisions without rebuilding meshes.
- Added browser host capabilities: demand-driven frame scheduling, canvas
  sizing/DPR, pointer/wheel/keyboard/textarea input, text composition, focus
  mirroring, bounded DOM/ARIA projection, an asynchronous permission-gated
  clipboard service, bfcache preservation, and bounded adapter/device retry.
- Added native WebGPU device-loss recovery that drains callbacks, preserves the
  Hosted_Runtime and input state, recreates primary and secondary surfaces, and
  reattaches both presenters. A test-only wgpu-native export can induce D3D12
  backend removal for the third loss rung. Opt-in presenter timings and retained
  renderer counters expose CPU stages without changing presentation.
- Added the application callback surface to `Hosted_Runtime_Config`,
  `ui.run`, and `ui/webgpu.run`: `on_after_frame`, `on_close_requested`,
  `on_menu_command`, `on_dialog`, `on_file_drop`, and `on_tick`.
  `ui/webgpu.run` uses application-owned root rendering, matching
  `native/sdl_gpu`; `ui.run` keeps the host-owned-root contract.
- Added `Hosted_Host_Services` with `windows`, `dialogs`, `quit`, `clipboard`,
  `file_drag`, and a per-surface `scheduler`, plus `UI_Host_Services` injection
  into the `ui.run` entry points. The hosted scheduler mirrors the reference's
  replaceable Frequent/Opportunistic deadlines and 150 ms opportunistic
  deferral.
- Added one shared native menu model (`runtime/menus.odin`) and `host/menus`
  adapters, one shared dialog bridge (`host/sdl3/dialogs`), a hosted chrome
  contract and content inset, integrated titlebar chrome for hosted SDL3, and a
  secondary window with independent chrome, menus, dialogs, close policy, and
  input.
- Added the shared `host/sdl3/live_resize` dispatch core: SDL exposure redraws,
  opt-in queued-resize geometry, a Windows modal move/size timer, primary and
  secondary slots, and re-entrancy guards. Both SDL3 renderers plug their frame
  policy into the same mechanism.
- Added renderer-neutral developer diagnostics to the hosted path:
  `host/diagnostics` supplies the F10 runtime HUD, F11 retained bounds, and F12
  capture bundle, including backend identity and capture-on-failure, to every
  `ui/webgpu.run` surface.
- Added `host/fonts` desktop font seeding and the 15th built-in icon,
  `More_Horizontal`. The SDL_GPU reference, `ui.run`'s native path, and hosted
  `ui/webgpu.run` install the same bundled and platform/DirectWrite stack. The
  inspector records each text run's resolved faces, unresolved coverage, and
  fallback glyphs.
- Added bounded per-corner surface radii, opt-in horizontal and vertical
  two-stop semantic gradients, and circle/arc/cubic-Bezier shape primitives.
  Radii and gradients keep the existing vertex, clipping, and material paths.
- Added `Button` custom presentation, third-party component recipes, retained
  interaction scopes, dynamic image byte buffers, and cluster-aware Unicode
  fallback with generation-scoped reshaping.
- Added optional per-output presentation revisions for hosts that render
  disjoint retained subtrees into separate targets, plus retained point markers,
  a bounded rectangle batch, typed semantic-surface color motion, and a
  presenter encode-before-acquire window.
- Added the matched backend capture harness `tools/compare_backends.ps1` with
  `ppm_diff.py`, `theme_contrast.py`, and their tests, plus Windows runners for
  chrome, resize, topmost, DPI, and tab-drag evidence and physical-session
  WebGPU runbooks for macOS, Linux, and Windows high DPI.

### Changed

- Updated Alicorn's pinned native SDL version to 3.4.20 across macOS builds,
  Windows static-link preparation, runtime validation, and package provenance.
- Native WebGPU is strictly opt-in at build time. The entry moved from
  `ui.run_webgpu` to `alicorn:ui/webgpu`, and every native `alicorn:ui`
  consumer no longer compiles the WebGPU host or requires wgpu-native. The
  `WGPU_SHARED` define selects shared rather than static wgpu-native linkage for
  the WebGPU examples and fixtures.
- The hosted SDL3/WebGPU path now keeps SDL display scale separate from the
  drawable-to-logical pixel density. Application descriptions receive display
  scale, while presentation derives independent X/Y scales from the drawable.
- The Win32 topmost-promotion guard that preserves an integrated-frame window's
  rectangle on mouse entry moved into `host/sdl3/window_frame`. The hosted
  chrome had dropped it; the native SDL_GPU host now delegates to the same
  predicate instead of carrying a private copy.
- Repository links in current documentation, the changelog, and the website now
  use the canonical `Carnival-Science/Alicorn` name. Historical CI runs, pinned
  commit links, and dependency provenance keep their original URLs.

### Fixed

- Fixed hosted retained-motion scheduling. `Hosted_Runtime` sampled motion on
  every step, so pointer storms and submission-completion wakes drove an
  animation faster than the display cadence (a 1 ms turn storm presented
  200 frames in 400 ms where the reference presents about 24). Each
  surface now owns one motion deadline; only a due step samples, and a settled
  surface publishes no deadline. A settled window went from 525-1138
  idle loop turns per 1.2 s to 7.
- Fixed hosted font-initialization parity. The hosted path loaded only bundled
  faces, so text outside bundled coverage (for example U+22EF in Scratchpad's
  Pinned "more actions" control) boxed only there. Both desktop hosts now seed
  the same font stack, and the pinned Scratchpad frame is byte-identical.
- Fixed hosted WebGPU output-transfer parity. The reference presents linear-sRGB
  theme channels through a non-sRGB swapchain, while the hosted hosts selected
  an sRGB surface and applied a second transfer function. Backgrounds, surfaces,
  and per-glyph syntax spans were lightened; a light-theme editor read as plain
  text. Hosted SDL3 and browser presentations now select a non-sRGB format
  first, and a settled Scratchpad frame matches the reference byte for byte.
- Fixed hosted pointer dispatch to match `native/sdl_gpu` arbitration. The
  hosted route now applies interaction scopes first, suppresses application
  callbacks while a drag or context menu consumes input, and keeps a captured
  split handle's callback, so editor selection and drag gestures behave like
  the reference.
- Fixed tab drag reorder previews on both hosts. A tab bar that left
  `drag_preview_mode` at its default drew an empty 96x28 card because a tab's
  name lives in a child text node. `Drag_Preview_Mode` now has an `Auto` zero
  value that resolves to `Source_Subtree`, lifting the real tab contour, label,
  and state while hiding the source slot; `.Label` mode borrows the first
  painted descendant text run when the source has no label.
- Fixed syntax highlighting disappearing while typing on the hosted path.
  Hosted descriptions dropped text paint spans across an edit sequence; the
  hosted description path and the retained edit path now preserve spans, and a
  regression pins span presentation across a sequence of edits.
- Fixed hosted WebGPU first-frame rejection for workbench-like scenes. The
  WebGPU solid pass treated a conservative split-quad vertex reservation as an
  exact contract and returned `Render_Failure` before submitting. It now uses
  the emitted count and grows the buffer only when emission exceeds the
  reservation; encode failures log their stage.
- Fixed hosted topmost re-entry. An `ALWAYS_ON_TOP` integrated-chrome child
  moved up and to the left on every mouse entry because the hosted port never
  carried the Win32 rectangle guard. The shared predicate now prevents the
  historical `(-8,-31)` drift in both renderers.
- Fixed hosted high-DPI monitor transitions. Display scale and pixel density
  now follow the SDL_GPU reference through synthetic `WM_DPICHANGED` and
  `WM_DISPLAYCHANGE` sequences, with per-window independence, text
  re-rasterization, chrome re-sync, and hit-test agreement.
- Fixed hosted live resize and window movement. The hosted path previously
  adopted a new size only on mouse release and stretched the old frame during
  the drag. Shared dispatch now presents during the modal loop and adopts
  geometry at the window message; measured latency is recorded below.
- Fixed hosted close, menu, and dialog integration: a deferred close now
  returns `Close_Deferred`, menu commands arrive under the native-command
  cause, and both SDL3 hosts share one dialog implementation. Windows
  `Content_Title_Bar` windows keep their system decorations where required.
- Fixed the hosted opaque `key_code` contract with a typed `Application_Key`
  route, so application key handling sees the same values as the reference.
- Fixed macOS appearance preferences so a change refreshes every open window,
  not only the one that received the notification.
- Fixed browser focus and accessibility lifetime edges: focus is restored after
  semantic node removal, accessibility payloads are released safely, and the
  WebGPU host survives bfcache restoration. Keyboard-focusable controls now
  advertise the AccessKit `Focus` action, so UI Automation reports
  `IsKeyboardFocusable` correctly.
- Fixed the Odin browser binding's eight rejected-Promise callback chains in
  generated build copies; one-shot callbacks can no longer run a success and an
  error handler for the same request. Also restored `js_wasm32` guards, passed
  the Alicorn collection to point-marker validation, and kept CI SDL rpaths out
  of macOS bundles.
- Fixed the browser package-boundary build. The shared presenter called
  wgpu-native's `DevicePoll` even on `js_wasm32`, where Odin's JS bindings
  deliberately do not declare it (`wgpuDevicePoll(mode, timeout)` is a
  native-only API), so `tools/check_web_ui_package.ps1` failed with
  `DevicePoll is not declared by wgpu`. The poll seam now splits by target:
  native keeps the byte-identical `DevicePoll` retirement path used by modal
  move/resize loops, and the browser target defines the same symbol as a
  documented no-op because browser WebGPU delivers queue completion through the
  event loop and the presenter's `QueueOnSubmittedWorkDone` callback.
- Fixed magnetic tab dragging to stay inside the strip and to avoid vertical
  autoscroll during the gesture; disabled buttons no longer emit `Press`
  actions; custom segmented-control labels center correctly; stroked path end
  caps are bounded; and canceled marker mask uploads retry.

### Performance and measurement

- Retained solid meshes are now stored in local coordinates and reused across
  surface translation and text revisions. A settled scene no longer rebuilds
  every solid mesh when the paint stream shifts.
- The hosted live-resize path cut D3D12's message-to-present stretch window
  from 7.3 ms to 2.6 ms at p50 (65%) and 55% at p95, with zero mesh rebuilds
  during the drag. Hosted presented 74-75 frames where the reference
  presented 58 because the reference also redraws exposures that change
  nothing. Vulkan's remaining 4.7 ms is swapchain recreation.
- The matched-description workload matrix ran one scene through both renderers
  with asserted description counts: identical, transform, color, localized
  layout, 1k/10k scroll, multi-window, and settled idle. It records 131
  expectations (129 pass, 2 fail), CPU p50/p95/p99, retained-work counters, and
  the SDL_GPU solid re-upload finding.
- The app-level WebGPU-versus-SDL_GPU comparison uses one executable, one UI
  description, and one event loop; only the renderer differs. These are
  workload- and machine-specific observations, not a general performance claim.
  See the [workload matrix](docs/validation/webgpu-vs-sdlgpu-workload-matrix-windows-2026-11-19.md)
  and [app-level comparison](docs/validation/webgpu-vs-sdlgpu-perf-windows-2026-11-19.md).

### Validation

- Hosted Scratchpad runs on Windows D3D12 and Vulkan match the SDL_GPU
  reference for syntax spans and drag selection, tab drag previews, theme color
  fidelity, motion scheduling, live resize, topmost re-entry, file
  drag-out/drop-in, and font parity. The DPI fixture adds synthetic
  `WM_DPICHANGED`/`WM_DISPLAYCHANGE` transitions for geometry, text, hit
  testing, and chrome. Several settled frames are byte-identical rather than
  merely close. See the [validation index](docs/validation/README.md).
- Native WebGPU interaction was exercised with real `SendInput`/`SendKeys` and
  UIA on D3D12 and Vulkan: ASCII and Unicode text, Tab/Shift+Tab, UIA Invoke,
  wake callbacks, and an auxiliary window's open/resize/close. Screenshot
  evidence, not speech output, remains the accessibility boundary.
- The CI feasibility matrix covers macOS arm64 Metal, Linux x64 lavapipe, and
  headless Chromium SwiftShader. A live Windows Chromium-family run passed the
  core/compositor/effects/material readback matrix on hardware with
  `fallback=false`.
- Headless suites, examples, smokes, and the Scratchpad validator passed for
  the recorded commits. The current record is in
  [`webgpu-migration.md`](docs/webgpu-migration.md) and the dated validation
  reports; no aggregate test count is a compatibility promise.

### Dependencies and toolchain

- Odin baseline: `dev-2026-11`. Native WebGPU builds require the pinned
  wgpu-native `v29.0.1.1` matching Odin's `vendor:wgpu` bindings. Browser builds
  need `wasm-ld` and `-extra-linker-flags:"--export-table"`.
- The native host uses SDL 3.4.20; text shaping and rasterization remain on
  vendored Runa 1.5.3; the AccessKit C ABI remains 0.23.1 with the separately
  pinned Odin binding.
- Linux font fallback continues to use Fontconfig. Linux still has no AccessKit
  adapter, and this release does not claim broad Linux desktop validation.

### Scope and known limitations

- WebGPU is opt-in and experimental. SDL_GPU remains the default, complete
  renderer and the parity reference. Phase 4 — In progress. Windows Scratchpad
  interactive parity and performance validated; sustained dogfooding, Punks,
  physical macOS/Linux sessions and WebGPU application packaging remain
  outstanding. Phase 5 (SDL_GPU removal) has not started, and this release does
  not replace the production renderer.
- Hosted parity evidence is Windows-based. Browser evidence is Chromium-family;
  Firefox and Safari are untested. Browser native menus, dialog/close behavior,
  and drag-out are not implemented, the browser clipboard remains asynchronous,
  and physical browser IME, clipboard permission, and assistive-technology
  behavior are unverified.
- Physical macOS and Linux WebGPU runs are pending; those platforms have CI
  smoke evidence only. Genuine driver/OS device loss has not been triggered;
  the recorded recovery evidence is callback-path and harness-induced.
- The hosted sRGB surface-format correction is reference parity through
  non-sRGB swapchains, not a true sRGB output pipeline. A genuine sRGB
  output-transfer path is a separate tracked change and is not part of v0.2.2.
- One harness caveat remains for the current toolchain: Windows PowerShell 5.1
  can turn the AccessKit binding check's stderr progress into a terminating
  error in `tools/test.ps1`. Run the individual stages directly, or use
  PowerShell 7, when reproducing a local run. The browser package-boundary
  build now compiles on `dev-2026-11-nightly:08539cd`; see the Fixed section.
- Alicorn remains experimental and API-unstable. This release does not promise
  production readiness or long-term API compatibility.

## [0.2.1] — 2026-11-10

Alicorn remains an experimental native GUI runtime for Odin. This release
collects the merged runtime, authoring, native-host, rendering-test, build, and
performance work after v0.2.0.

Compare: [v0.2.0...v0.2.1](https://github.com/Carnival-Science/Alicorn/compare/v0.2.0...v0.2.1)

### Highlights

- **Retained visual effects:** native SDL_GPU surfaces can request bounded
  Gaussian backdrop blur with retained cache reuse and direct fallback; the
  first application consumer is Scratchpad Quick Open.
- **Application-level headless testing:** the public `alicorn:testui` harness
  drives real application build callbacks with synthetic input, virtual time,
  semantic queries, and owned layout snapshots.
- **Live style updates and motion:** non-default themes can be replaced in
  place, and eligible Button hover fills can transition with retained timing.
- **More capable tabs and fonts:** horizontal tab bars support opt-in magnetic
  reorder/tear-off interactions, and the runtime has a bounded font-file/face
  registry with shared backing for identical files.
- Retained motion now has generation-checked targets, intent-based authoring,
  reduced-motion handling, per-window scheduling, replay/causal diagnostics,
  and native Windows move/minimize lifecycle handling.
- Connected document tabs share a consistent curved silhouette, support live
  reorder previews and motion indicators, and use a font-independent close
  affordance while preserving the existing hit targets.
- Layout invalidation traces retain structured causes and format diagnostic
  text only when inspected. This preserves diagnostic output while reducing
  construction work and allocations.
- Alicorn includes a bounded test-only CPU paint reference renderer and a
  Windows/macOS GPU comparison corpus for the supported paint subset.

### Added

- Added lexical UI key scopes, actionable identity diagnostics, explicit
  virtual-list focusability, and a text-buffer update helper.
- Added native lifecycle breadcrumbs as an opt-in diagnostic, a native OS file
  drag service, and content-owned scroll focus visuals.
- Added typed size declarations for the demonstrated fixed/fit/expansion and
  definite-parent percentage-width cases. Percentage widths remain opt-in and
  broader sizing research remains deferred.
- Added analytic residual motion response, generation-safe retained targets,
  per-window presentation scheduling, reduced-motion intent controls, and
  causal diagnostics/replay. Tab bars can expose motion indicator owners and
  render live browser-style reorder previews.
- Added a bounded, headless CPU reference for flat integer-aligned rectangles,
  stationary clipping, integer translation, opacity, and per-pass RGBA8
  source-over quantization. Unsupported operations return typed diagnostics;
  the production renderer and app-facing paint APIs are unchanged.
- Moved the reusable Odin AccessKit binding to the standalone
  [odin-accesskit](https://github.com/samanshaiza004/odin-accesskit) dependency.
- Added bounded retained Gaussian backdrop blur to native SDL_GPU semantic
  surfaces. Alicorn owns prefix capture, filtering, fence-tracked cache slots,
  composition, and direct fallback; no general effects graph was introduced.
- Added `alicorn:testui` with full-application build callbacks, shared logical
  input routing, explicit virtual time, owned semantic/layout snapshots, and
  bounded replay logs. Native GPU pixels and OS input remain outside its
  headless guarantee.
- Added in-place replacement of non-default runtime style themes while
  preserving theme identity and invalidating affected retained dependencies.
  The Control Gallery demonstrates validated, last-good live color editing.
- Added opt-in timed hover-fill transitions for eligible Button recipes, with
  Linear and CSS Ease timing, reversible entry/exit, retained scheduling, and
  reduced-motion fallback.
- Added opt-in magnetic horizontal tab dragging with tear-off and reattachment
  thresholds, constrained reorder hit testing, and preserved raw pointer
  coordinates for host decisions.
- Added a bounded runtime font-file/face registry with stable IDs and shared
  backing storage for identical font files.

### Fixed

- Corrected typed panel sizing precedence and retained definite-parent
  percentage dependencies across cached-region reuse and viewport resizing.
- Fixed motion owner isolation and release, coherent inspector velocity
  samples, and local clips moving with animated subtrees.
- On Windows, avoid tight SDL timeout retries; suspend motion while minimized;
  advance motion during native move loops; stop the move timer after settling;
  and service every window during a move loop. Added secondary-window lifecycle
  regressions for motion.
- Filled editor row-selection backgrounds for hard line-break/control rows.
- Refined connected-tab close painting with a centered font-independent icon,
  contrast-aware ink, and hover treatment kept inside the tab contour; dirty
  markers and close hit targets remain intact.
- Corrected helper-default normalization and cached percentage sizing bugs
  discovered during the #109 Scratchpad/Punks experiment.

- Replaced the sparse stretched binomial backdrop filter with a normalized,
  sampled discrete Gaussian and higher-precision intermediate targets. Added
  retained-effect recovery after temporary GPU-fence deferral, correct cache
  invalidation when GPU-surface content changes, and explicit CPU-reference
  rejection for unsupported backdrop effects.
- Closed native callback and text-input lifetime gaps, preserved headless
  pointer-target reports across corrective descriptions, and bounded magnetic
  tab dragging to the tab strip while preserving free-subtree preview motion.
- Refresh retained motion time before interaction-only paint so newly started
  transitions receive their first scheduled frame without further pointer
  input.
- Restore macOS trackpad momentum scrolling in the SDL host while preserving
  SDL environment overrides.
- Refine connected-tab close painting so its centered, font-independent icon
  stays within the tab contour with contrast-aware ink and hover treatment.
- Use the Odin-supported image pixel representation for current toolchains.

### Performance and measurement

- PR [#159](https://github.com/Carnival-Science/Alicorn/pull/159) replaces five
  eagerly formatted invalidation reasons with structured events and lazy,
  cached formatting. On the Apple M1 comparison, median end-frame CPU fell
  21.5% for 10,000 containers, 15.6% for 10,000 short-text nodes, and 24.6%
  for the 100-panel form; approximately 30,000 persistent allocation calls
  were removed per 10,000-node workload. The exact trace text and event order
  remain covered by regressions.
- PR [#160](https://github.com/Carnival-Science/Alicorn/pull/160) completes
  bounded construction-cost attribution. Remaining retained measurement and
  geometry costs were accepted based on the recorded workload evidence rather
  than prompting a speculative allocator or data-layout rewrite.
- The matched Windows candidate scorecard measured lower construction time
  across four synthetic workloads. Its Scratchpad nine-action workload showed
  a paired median 6.19% reduction in cumulative app-build callback time;
  first submission, process CPU, and peak working set were effectively flat.
  The separate macOS Scratchpad comparison recorded an 8% callback-time
  improvement with process CPU and peak RSS flat.
- These are workload- and machine-specific results, not universal performance
  guarantees. Active native frame p99, continuous resize/input responsiveness,
  DPI/refresh transitions, and a comparable second-GPU-backend performance run
  remain outside the recorded benchmark coverage. See the
  [performance scorecard](docs/benchmarks/performance-scorecard-v0.2.1-windows-2026-11-04.md).

### Validation

- PR [#161](https://github.com/Carnival-Science/Alicorn/pull/161) passed its
  Windows D3D12 and macOS Metal CPU/GPU comparison suites: 156 targeted cases,
  32 generated scenes, and a permanent minimized clip/translation regression
  on each backend, at 2/255 per-channel tolerance. The CPU renderer is test
  support only and intentionally does not model fractional geometry, non-unit
  DPI, antialiasing, rounded surfaces, text, icons, images, or materials.
- The Odin dev-2026-11 migration record reports Windows validation with
  317 runtime, 39 UI, 35 theme, 168 native SDL GPU, 6 scroll/capture, and
  1 accessibility-contract tests passing, along with examples, AccessKit ABI,
  package smoke, and atomic-access checks. The report also marks macOS/Linux
  physical behavior, Intel macOS execution, and local static-SDL packaging
  without CMake as unverified.
- Windows and macOS performance reports are separate experiments. Their
  measurements must not be combined as if they were a single cross-platform
  run. The complete evidence and limits are indexed in
  [validation](docs/validation/README.md) and
  [benchmarks](docs/benchmarks/README.md).
- The public `alicorn:testui` harness was exercised against History's real
  application build and keyboard callbacks. Its negative control detects when
  selection changes without revealing the selected row in the viewport.
- Live-theme editing was validated on Windows and dogfooded in Scratchpad; the
  Button hover-transition implementation is opt-in and its documented property
  scope remains limited to eligible flat fills.
- The v0.2.1 source baseline `974d74cde2c2e38f931c1cfb74280dfc5966f680`
  passed all five hosted checks, including macOS Metal and Windows D3D12 effect
  readback. Release-preparation documentation checks also passed; current
  evidence and limits are in the
  [release validation report](docs/archive/validation/release-v0.2.1.md).
- Local `tools/check.sh` and `tools/test.sh` passed with Odin `dev-2026-11`.
  Local Metal readback could not start because the available SDL environment
  enumerated no displays; the hosted Metal readback passed.

### Dependencies and toolchain

- Odin baseline: dev-2026-11. The checked migration evidence uses the Windows
  archive compiler dev-2026-11-nightly:9a69916.
- The native host remains on SDL 3.4.18; text shaping/rasterization remains
  on vendored Runa 1.5.3; the AccessKit C ABI remains 0.23.1. The Odin
  binding is now pinned separately in dependencies/odin-accesskit.json.
- Linux font fallback continues to use Fontconfig. Linux has no AccessKit
  adapter, and this release does not claim broad Linux desktop validation.

### Scope and known limitations

- v0.2.1 includes the already merged typed fixed/fit-height and
  definite-parent percentage-width behavior. It does not expand layout
  resizing into percentage height, intrinsic fit width, arbitrary relative
  constraints, aspect-ratio solving, or a general constraint solver. Broader
  layout-resizing work is deferred to a future pass; see the v0.3.0
  [#109 research record](docs/research/issue-109-completion-plan.md).
- Alicorn remains experimental and API-unstable; this release does not promise
  production readiness or long-term API compatibility.
- The CPU reference renderer is deliberately bounded test support, not a
  general software renderer.
- Windows and macOS native acceptance is limited to the exact reports and
  commits cited above. This release does not certify every OS version, driver,
  display scale, assistive technology, or GPU.
- macOS development packages are ad-hoc signed, not Developer ID signed or
  notarized. Distribution signing, installers, updates, and notarization remain
  application-release responsibilities.

### Merged pull requests

- [#159 — Defer layout trace formatting until inspection](https://github.com/Carnival-Science/Alicorn/pull/159)
- [#160 — Complete Issue #157 construction attribution](https://github.com/Carnival-Science/Alicorn/pull/160)
- [#161 — Add a bounded CPU paint reference for #90](https://github.com/Carnival-Science/Alicorn/pull/161)
- [#176 — Refine the connected-tab close affordance](https://github.com/Carnival-Science/Alicorn/pull/176)
- [#178 — Retained Gaussian backdrop effects](https://github.com/Carnival-Science/Alicorn/pull/178)
- [#185 — Headless application test harness](https://github.com/Carnival-Science/Alicorn/pull/185)
- [#186 — Full-application test harness callbacks](https://github.com/Carnival-Science/Alicorn/pull/186)
- [#188 — Retained Button hover-fill transitions](https://github.com/Carnival-Science/Alicorn/pull/188)

### Complete commit ledger

All 93 non-merge commits from the v0.2.0 tag through source baseline
`974d74cde2c2e38f931c1cfb74280dfc5966f680` are listed below. Pull-request
merges are represented by the linked PRs; intermediate merge commits are
omitted.
- [6aba0b2](https://github.com/samanshaiza004/alicorn/commit/6aba0b2bdbbc0a02147958a65679191103a8e0ed) — feat(ui): add lexical key scopes and actionable identity diagnostics
- [7980c0d](https://github.com/samanshaiza004/alicorn/commit/7980c0d27fec6ff2aff53e4641b2d90137e5303a) — feat(ui): bridge native lifecycle and scoped virtual lists
- [1d20f30](https://github.com/samanshaiza004/alicorn/commit/1d20f308643d9a2900d0c26a90137b4d8e5850d7) — feat(ui): prototype theme metrics and typed sizing
- [b78d834](https://github.com/samanshaiza004/alicorn/commit/b78d834d698b1b30507523f823317e9972315f17) — feat(ui): prototype definite percentage widths
- [0792ecd](https://github.com/samanshaiza004/alicorn/commit/0792ecda71a5d21013fe90d9bbe658f6fbb1a65e) — feat(ui): support percentage sized panels
- [835b832](https://github.com/samanshaiza004/alicorn/commit/835b8322b128ae4b84090206b96fd224aea7549b) — docs(ui): show percentage overflow with sibling gap
- [046c9cd](https://github.com/samanshaiza004/alicorn/commit/046c9cd2c55f5750dc075b8c1893d129be930cb3) — feat(ui): expose virtual list focusability
- [0f842c7](https://github.com/samanshaiza004/alicorn/commit/0f842c73ed297a6594c0d7389403b6260953b8da) — feat(ui): expose text buffer update helper
- [829e463](https://github.com/samanshaiza004/alicorn/commit/829e463b16fbb8d8a73bc9f186c9f2afaf1696c3) — feat(native): add opt-in persistent lifecycle breadcrumbs
- [006871f](https://github.com/samanshaiza004/alicorn/commit/006871f3f3e7347dc745b964c410dc027ddaffd4) — docs(layout): propose issue 109 completion with app evidence gates
- [21a91a9](https://github.com/samanshaiza004/alicorn/commit/21a91a99569c080abeed85107f51eac7f7063b64) — fix(ui): let typed panel sizing override helper defaults
- [075e517](https://github.com/samanshaiza004/alicorn/commit/075e5176821d2a04e9791eb76107b0c16d2e8981) — fix(layout): retain percentages through cached regions
- [974baf8](https://github.com/samanshaiza004/alicorn/commit/974baf86dffa3b9732fa4a6ee45fb1e97c33a8af) — feat(tabs): unify connected tab silhouettes
- [6d1cdae](https://github.com/samanshaiza004/alicorn/commit/6d1cdaecca09d18c3aa1221d71580b34b8faf1bc) — docs: record issue 109 dogfood results
- [29c5f6b](https://github.com/samanshaiza004/alicorn/commit/29c5f6baeaa93926b533f5cb48a97fca4a5e36db) — docs: record issue 109 sizing dogfood evidence
- [01d9253](https://github.com/samanshaiza004/alicorn/commit/01d925303d8198e6969b64dceeb774261134a2b1) — docs: close issue 109 research decision
- [bd0dd59](https://github.com/samanshaiza004/alicorn/commit/bd0dd594609599a81aa2662759522770d71339d2) — Move AccessKit Odin binding to standalone dependency
- [f49562c](https://github.com/samanshaiza004/alicorn/commit/f49562c442e0140ebdf996d993b510b0a511d089) — feat(motion): add analytic residual response math
- [4c2873f](https://github.com/samanshaiza004/alicorn/commit/4c2873f2b7c29bc58b3f8068b1a8624afe55d78f) — feat(motion): add generation-safe retained targets
- [78295ff](https://github.com/samanshaiza004/alicorn/commit/78295ffe8348d0d63744c20a4330ac9df3fb398f) — fix(motion): isolate runtime handles and release owners
- [84edd5e](https://github.com/samanshaiza004/alicorn/commit/84edd5e3aae071176e115eaf96e11605ea503232) — feat(motion): schedule retained presentation per window
- [7ed32c2](https://github.com/samanshaiza004/alicorn/commit/7ed32c2c98303677e618fb9797a145756c59816b) — test(motion): clarify bounded window fallback
- [9690333](https://github.com/samanshaiza004/alicorn/commit/9690333ea5dbe335737d59a1c0bfb331edd3ee44) — feat(motion): add intent-based authoring and reduced motion
- [82e415d](https://github.com/samanshaiza004/alicorn/commit/82e415d39d1b265024bc366c2df9563a06e70241) — feat(motion): add causal diagnostics and replay
- [e93ac0d](https://github.com/samanshaiza004/alicorn/commit/e93ac0d58ed3ccfbc4617691a8c3bc9b0073279a) — fix(motion): keep inspector velocity sample-coherent
- [92ad5dd](https://github.com/samanshaiza004/alicorn/commit/92ad5dd1e4df471919ec86142d106cfb0f477ebb) — docs(validation): record motion diagnostics overhead
- [d9e3c88](https://github.com/samanshaiza004/alicorn/commit/d9e3c8827c0375ec84c1aa7ae3871c5677fb354c) — docs(validation): note hosted CI status limitation
- [7b637a5](https://github.com/samanshaiza004/alicorn/commit/7b637a5eeb2d0bb8317ccf8e7a64835d6a97417c) — feat(native): add OS file drag service
- [772ac45](https://github.com/samanshaiza004/alicorn/commit/772ac4546ef81d3282969b993e67cc07dd0c390d) — test(motion): cover native interrupted settling
- [01b6b34](https://github.com/samanshaiza004/alicorn/commit/01b6b34ded7a41297eac637f9c1b5b2fb3c517e8) — docs(validation): record Windows motion smoke
- [719029f](https://github.com/samanshaiza004/alicorn/commit/719029f5f9d171879d38475a991ab9e6f09a90d6) — docs(validation): confirm motion CI results
- [5f7913b](https://github.com/samanshaiza004/alicorn/commit/5f7913b15f6ace26917d2b7322db63f16eb6393f) — fix(native): avoid tight SDL timeout retries on Windows
- [45c9f48](https://github.com/samanshaiza004/alicorn/commit/45c9f4846064725582906a8c9cbd71d2ba358e01) — docs(validation): record Windows wait-loop findings
- [cf3f0b4](https://github.com/samanshaiza004/alicorn/commit/cf3f0b4db60bf70b1ac1511c8c0d5871f7f2852f) — docs(validation): record Windows motion lifecycle
- [4e6ac10](https://github.com/samanshaiza004/alicorn/commit/4e6ac10d51e3746b3e84cae30d95a5c71f70666e) — fix(native): suspend motion for minimized Win32 windows
- [ccc9a66](https://github.com/samanshaiza004/alicorn/commit/ccc9a66d95580cae94635d3da7e18b7d17523fa8) — docs(validation): record active motion restore on Windows
- [c01c149](https://github.com/samanshaiza004/alicorn/commit/c01c149070616fa292c131a5f2295d9035ac5d4e) — test(native): validate secondary-window motion lifecycle
- [06e93ea](https://github.com/samanshaiza004/alicorn/commit/06e93ea30c10e175586768bc4ed8523e4201def4) — docs(validation): record secondary window motion results
- [7f697c5](https://github.com/samanshaiza004/alicorn/commit/7f697c5d4761eebfc439da7bbf5f0bc3a1dcdcfb) — fix(native): advance motion during Windows window moves
- [d0595a7](https://github.com/samanshaiza004/alicorn/commit/d0595a7594d73b90002dab7f8797fc36d043625e) — docs(validation): add Windows move-loop acceptance
- [35d3953](https://github.com/samanshaiza004/alicorn/commit/35d395327eceeb6f1fd22c92e8dc66547df02cba) — fix(native): stop move timer at motion settlement
- [08ff726](https://github.com/samanshaiza004/alicorn/commit/08ff726db59bbd0ece247fb2e326aa994a3ecdcd) — docs(validation): record move timer settlement behavior
- [1a1cff7](https://github.com/samanshaiza004/alicorn/commit/1a1cff797c88d0e0cf52eea63834a635d71666ad) — fix(native): service motion in all windows during move loop
- [b257f4f](https://github.com/samanshaiza004/alicorn/commit/b257f4fd714e07858f7260fefbbddd7b16cde3c4) — docs(validation): record dual-window move observation
- [1e207dd](https://github.com/samanshaiza004/alicorn/commit/1e207dd3f533bca79fa099f3dd90b244967e8426) — feat(tabs): expose motion indicator owners
- [54aec2c](https://github.com/samanshaiza004/alicorn/commit/54aec2cf22e1fccf8de2d63cec347b1f57aa02ad) — feat(motion): complete causal inspector replay gaps
- [571db7b](https://github.com/samanshaiza004/alicorn/commit/571db7b3d306eab4cd7753f37324c8271b4e91da) — docs(motion): record issue 144 failure-path audit
- [403e775](https://github.com/samanshaiza004/alicorn/commit/403e7751a0543c43efd3bac0f1ab5e4a932203c6) — test(runtime): add seeded invalidation coherence oracle
- [06daa41](https://github.com/samanshaiza004/alicorn/commit/06daa41350472aba20bd68c6d3cb51e8e30592fa) — feat(runtime): add browser-style live tab reorder previews
- [1fd3779](https://github.com/samanshaiza004/alicorn/commit/1fd3779907b845ff03287e0b7e10418fe3ccedc2) — fix(motion): move local clips with animated subtrees
- [0349be5](https://github.com/samanshaiza004/alicorn/commit/0349be5c0127a1e65d07ff515d8b796f1b0d72e4) — feat: support content-owned scroll focus visuals
- [5930abb](https://github.com/samanshaiza004/alicorn/commit/5930abbe3a4d813ce4fdceccc9882f44b31287a5) — fix(text): fill editor row selection backgrounds
- [1fde82b](https://github.com/samanshaiza004/alicorn/commit/1fde82b324be957ee685a5b7b3ce0fffef19bf3b) — build: adopt Odin dev-2026-11
- [fe8967f](https://github.com/samanshaiza004/alicorn/commit/fe8967f08fed8b29e7cd27d5989f52b7a85f405c) — fix(build): correct Odin macOS archive checksum
- [dfed741](https://github.com/samanshaiza004/alicorn/commit/dfed7411732b704bcfb849b64c6c1f2a449ffff3) — research: prototype bounded retained effects
- [a031daa](https://github.com/samanshaiza004/alicorn/commit/a031daaa3fa35dc269412ef69fd0972111d205da) — feat: dogfood retained effects in application host
- [067ff0c](https://github.com/samanshaiza004/alicorn/commit/067ff0c73551821474c30fc12d0eea2dea4a3009) — perf: defer layout invalidation trace formatting
- [4375e64](https://github.com/samanshaiza004/alicorn/commit/4375e64642570d93c180244fb6c6f665bf8e679f) — fix(gpu): replace sparse backdrop blur with Gaussian
- [736277f](https://github.com/samanshaiza004/alicorn/commit/736277f899b7777d0cf907a1b7c962370d7217b0) — perf: complete Issue #157 construction attribution
- [bafe2fa](https://github.com/samanshaiza004/alicorn/commit/bafe2fa6db6b49c404538d63756b32590566d89a) — docs: record v0.2.1 Windows performance benchmarks
- [c6eb8fe](https://github.com/samanshaiza004/alicorn/commit/c6eb8fe6fd0c6229cafb2f2d2592876ca786a6cc) — docs: record matched Windows Scratchpad benchmarks
- [a2f1be0](https://github.com/samanshaiza004/alicorn/commit/a2f1be071d3856a7c356025f98cc415a6c09c600) — test(renderer): add bounded CPU paint reference for #90
- [7cc8b3b](https://github.com/samanshaiza004/alicorn/commit/7cc8b3b4b84b2c0bac42fb26f729c6293a13e23d) — feat: promote retained Gaussian backdrop effects
- [6a5a104](https://github.com/samanshaiza004/alicorn/commit/6a5a104001dd92b7a7274a8d3b891d202ffcf78e) — style: refine tab close affordance
- [072aaf5](https://github.com/samanshaiza004/alicorn/commit/072aaf5a29e97f5dad6296dff84835f9f707fcbf) — style: refine tab close affordance
- [44a7b84](https://github.com/samanshaiza004/alicorn/commit/44a7b84d3c87a687e718162e7235412782e97c8e) — docs(release): prepare Alicorn v0.2.1
- [eef2468](https://github.com/samanshaiza004/alicorn/commit/eef2468e3faba11a50442fa28a9cbae4dcca10b9) — Remove scroll momentum change from effects PR
- [27056f4](https://github.com/samanshaiza004/alicorn/commit/27056f451af0154c838115aa577aa0c6e5c7dd56) — fix(test): reject backdrop effects in CPU reference
- [74b4f34](https://github.com/samanshaiza004/alicorn/commit/74b4f349ca6be6cef629fab40a0b662c287da19d) — style: remove trailing blank line from effects cache
- [52a9fa9](https://github.com/samanshaiza004/alicorn/commit/52a9fa9a1ad3216eb862d1c1ee31d825adfbf472) — refactor: consolidate duplicate implementations
- [291d1f6](https://github.com/samanshaiza004/alicorn/commit/291d1f68dda2a3a8e92d94af5cf22fa907850b96) — fix(effects): invalidate cached backdrop for GPU surface updates
- [9d3e015](https://github.com/samanshaiza004/alicorn/commit/9d3e0159d6d0339056855b7a4977b4494e80545d) — fix: close native callback and text lifetime gaps
- [328b8d4](https://github.com/samanshaiza004/alicorn/commit/328b8d463d29b97547915a7229333054e1cb44c4) — feat: add headless application test harness
- [29bf6ac](https://github.com/samanshaiza004/alicorn/commit/29bf6acceb4a9955b3f26e4041736d70557c7f8e) — fix: preserve headless test interaction reports
- [e75d4f2](https://github.com/samanshaiza004/alicorn/commit/e75d4f2c38b41f6897eae0b4fbd94d20faffe587) — feat(testui): support full application build callbacks
- [a941240](https://github.com/samanshaiza004/alicorn/commit/a94124062a4c917cd23b5d24acd931dd15dc08ab) — feat(testui): add bounded semantic replay logs
- [9c0931c](https://github.com/samanshaiza004/alicorn/commit/9c0931c405f38e52dee5aca482330996bc9ae29f) — chore: normalize issue 165 follow-up file endings
- [755c1fa](https://github.com/samanshaiza004/alicorn/commit/755c1fa32f4388e2559d59059a282f59effe75a3) — feat: add experimental live color preview
- [d23c20d](https://github.com/samanshaiza004/alicorn/commit/d23c20dc2bd39d2a1d5ee14c295cf6bca6c6af6f) — fix: build live theme gallery with current Odin
- [80c037e](https://github.com/samanshaiza004/alicorn/commit/80c037e2f6e8a72fe1f6ca93aa55bd2d01ba6ede) — feat: add opt-in live theme editing prototype
- [c359610](https://github.com/samanshaiza004/alicorn/commit/c3596108d1003cb24a242ef3d02995ab5d26df21) — fix: validate live theme on pinned Odin
- [de5f45d](https://github.com/samanshaiza004/alicorn/commit/de5f45ddfad10a76ffec2ecce9ff589d07ffa786) — docs: record Windows live theme validation
- [ae43c83](https://github.com/samanshaiza004/alicorn/commit/ae43c830d2e0f86de28ac27ef2d7968302570654) — docs: record interactive live theme validation
- [0fc31ca](https://github.com/samanshaiza004/alicorn/commit/0fc31ca75c0c666a9be4d766fd91a96acbc14c26) — docs: record Scratchpad live theme validation
- [b6b670a](https://github.com/samanshaiza004/alicorn/commit/b6b670a739b63ee9853daa6af093928e331b6015) — docs: propose timed visual state transitions
- [d6f8245](https://github.com/samanshaiza004/alicorn/commit/d6f824592b57bd960b7fc091641b8a75c42f5d6e) — fix(mac): restore trackpad scroll momentum
- [8d9bf17](https://github.com/samanshaiza004/alicorn/commit/8d9bf17fe2fed5b0b55dac97bdaea1475b0a81e7) — Add retained Button hover fill transitions
- [0c8b44b](https://github.com/samanshaiza004/alicorn/commit/0c8b44bc0365803ebb2ccc464a64633ff0dcfe73) — feat: add magnetic horizontal tab dragging
- [ee2ca73](https://github.com/samanshaiza004/alicorn/commit/ee2ca732b9b18b408f3be856369cb9e7893d2599) — fix: refresh motion time before retained paint
- [5e31467](https://github.com/samanshaiza004/alicorn/commit/5e31467d961c22c25c0437df44a001f6a0f0f7b1) — fix(drag): preserve free subtree preview movement
- [38205de](https://github.com/samanshaiza004/alicorn/commit/38205de02fdd2add4b1de02bf9b463bfad9a1080) — fix: bound magnetic tab dragging to strip
- [4339592](https://github.com/samanshaiza004/alicorn/commit/4339592865cd05116d4d1c8aa119ce0c3bb5957e) — feat: add bounded font face registry
- [974d74c](https://github.com/samanshaiza004/alicorn/commit/974d74cde2c2e38f931c1cfb74280dfc5966f680) — fix: use supported Odin image pixel representation


---

## Alicorn v0.2.0

Alicorn is an experimental native GUI runtime for Odin. Applications describe
interfaces with ordinary Odin code; Alicorn retains identity, interaction,
layout, text, semantics, and rendering products between updates. v0.2.0 keeps
that model and adds a simpler authoring surface, more capable layout and
controls, native accessibility on Windows and macOS, and reusable native-app
packaging tools.

This changelog summarizes the changes from [v0.1.0 to v0.2.0](https://github.com/Carnival-Science/Alicorn/compare/v0.1.0...v0.2.0).
It groups related fixes and features instead of repeating merge commits.

### Highlights

- **Direct to write, retained to run.** The new `alicorn:ui` package lets
  applications write controls and interactions procedurally while preserving
  ordinary Odin application state and the retained runtime underneath.
- **A broader native application surface.** Alicorn now has composite tabs,
  adaptive and elastic layout, richer text editing, secondary windows, and
  integrated titlebar/menu options.
- **Accessible GPU-rendered controls.** Windows UI Automation and macOS
  Accessibility receive semantic controls and text interaction through
  AccessKit; the controls remain Alicorn-rendered rather than native text
  widgets.
- **Measured retained work.** The runtime continues to avoid work on idle and
  preserve localized updates. The final Windows benchmark refresh is recorded
  in the [performance report](docs/benchmarks/performance-final-windows-2026-10-28.md).

### Changelog

#### Added

- Added `alicorn:ui`, a concise procedural API for ordinary application
  composition, controlled text fields, pointer-bound checkboxes and sliders,
  icon controls, automatic informational-text semantics, interaction results,
  and common layout helpers. The form example imports only this package;
  repeated data retains stable explicit-key support. The focused form lesson
  uses bare widget calls, with icon examples in a separate Control Gallery.
- Added a composite `Tab_Bar` with selected and dirty states, an integrated
  close action, hover and pressed treatment, shrink-to-fit and overflow
  behavior, active-tab visibility, reorder feedback, and keyboard navigation.
- Added Checkbox and Slider recipes, accessible Select and notice controls,
  delayed tooltips, and opt-in analytic raised/recessed materials and button
  relief.
- Added adaptive regions; elastic Row/Column allocation; bounded retained
  Grid layout; content-sized and fit-content sizing; retained leaf measurement;
  and typed measurement dependencies with inspector explanations.
- Added scoped theme, density, text-scale, and accessibility-appearance
  environments. Added a typed design-token/theme compiler, static Odin theme
  generation, component recipes, retained computed styles, and composable
  visual parts.
- Added renderer-neutral paint commands so component composition and style
  output are separate from native GPU drawing.
- Added secondary native windows on Windows and macOS, durable UI restoration
  hooks, and integrated client-area menus/titlebar controls on Windows. Added
  integrated titlebar tabs on Windows and macOS.
- Added native accessibility appearance detection for increased contrast,
  reduced motion, reduced transparency, and color differentiation where the
  platform reports support. Added Windows system text-scale import.
- Added the bounded semantic accessibility core and an experimental AccessKit
  bridge for Windows UI Automation and macOS Accessibility. The bridge covers
  common controls, tabs, static text, text runs, selection, editing actions,
  keyboard focus, modal boundaries, and bounded virtual collections.
- Extracted a reusable Odin AccessKit package with typed nodes/actions,
  explicit ownership-transfer APIs, platform adapters, and an ABI contract
  probe against AccessKit C 0.23.1.
- Added asynchronous image decoding with runtime-owned adoption, corrected SDR
  image color handling, and added compiled Reicon mask atlases with
  cross-platform generation/reproducibility checks.
- Added Linux per-glyph font fallback through Fontconfig and native acceptance
  tooling for a documented NixOS/Mango environment.
- Expanded diagnostics with nonmodal visual inspection, mutation invalidation
  causes, typed measurement traces, package provenance, and more focused native
  fixtures and regression checks.
- Added native application packaging and dependency-audit tools. These can
  build Windows applications with static SDL linkage and construct/audit
  macOS `.app` bundles.

#### Changed and improved

- Text fields now expose controlled value APIs and interaction state, with
  content geometry and typography, caret/selection support, clipboard
  integration, IME composition, and shared pointer/text-interaction logic.
- Text measurement and layout now track relevant metric dependencies so density,
  text scale, and content-size changes invalidate the affected measurements
  without treating every style change as a full layout change.
- Tab close visibility and dirty markers share a stable trailing slot; hover
  work is scoped to the tab subtree so close-state changes do not reflow the
  bar or traverse unrelated UI.
- Image decoding and runtime adoption have separate ownership/lifecycle paths;
  native diagnostics preserve pixel channel order and SDR color encoding.
- Windows and macOS build/package scripts now report resolved toolchain and
  architecture details, verify native dependency assumptions, and provide
  clearer failure output.
- Moved the interactive macOS package-launch acceptance app and result protocol
  out of `01_hello` into a dedicated fixture, keeping the starter focused on
  ordinary application state and controls.

#### Fixed

- **Windows native chrome and menus:** corrected caption button alignment,
  full-edge close hover and hit testing, hover contrast, popup-cancel state,
  F10 DevTools handling, and redraw wakeups. Kept editor hit-testing separate
  from native frame areas and preserved the window position when pointer
  tracking begins.
- **macOS input and titlebars:** preserved pointer-button identity through
  release, mapped Control-click to context-click, corrected fullscreen/titlebar
  geometry and lifecycle, and kept shortcut key storage alive for native
  callbacks.
- **Multiple windows and text input:** fixed Darwin shared-host inclusion,
  cross-window text-input state/diagnostics, secondary-input backpressure, and
  region identity handling. Added regression coverage for secondary-window
  interaction and close/reopen behavior.
- **Accessibility contracts:** aligned tab collection positions with the
  platform's zero-based set indexing; preserved the first item's position;
  unified action payloads across platforms; corrected Windows AccessKit hash
  setup; and enforced modal/disabled action eligibility for semantic requests.
- **System appearance:** corrected Windows reduced-transparency detection and
  WinRT activation, and made native preference changes update the inherited
  appearance input without overriding application-scoped values.
- **Text and layout correctness:** preserved text-change ownership without a
  runtime, guarded nested adaptive presentation changes, corrected RTL Grid
  end alignment, retained fit-content cross sizing, and fixed split-drag event
  routing and diagnostics.
- **Rendering and assets:** preserved SDR color encoding and diagnostic
  swapchain channel order, validated source-over blending, normalized shader
  hashes across platforms, checked generated icon pixels, and removed an unused
  icon stroke-width API.
- **Packaging:** corrected static SDL link requirements and Windows CRT
  alignment, validated macOS binary architecture and desktop launch, and fixed
  Windows/macOS packaging probes and workflow toolchain selection.
- Closed additional runtime correctness findings in retained layout, input,
  styles, semantics, images, and lifecycle paths; the related checks are part
  of the Windows/macOS foundation and native-packaging workflows.

#### Performance and validation

- Removed redundant semantic-focus node visits when no realized semantic focus
  exists, and skipped virtual-collection pruning scans when no collection was
  touched. The relevant counters and regression tests verify the bounded work.
- Preserved idle behavior: the 10,000-node retained-work fixture completed
  10,000 idle frames with zero allocations or reconciliation/layout/paint/
  composition work and zero GPU submissions.
- In the final matched Windows `-o:speed` rerun, all five retained-work median
  timings were lower than the October 27 post-merge medians. The largest
  reductions were 13.7% for a 10,000-node root invalidation with one changed
  value, 11.9% for reuse of a retained 10,000-node subtree, and 5.1% for a
  changed 100-node region. The one-million-item virtual-list result was
  effectively unchanged. These are same-machine, three-process observations;
  the runtime source did not change between captures, so they are not attributed
  to a new optimization. Text and material timings remain within overlapping
  ranges. See the [full methodology, ranges, and raw capture](docs/benchmarks/performance-final-windows-2026-10-28.md).
- The earlier release-candidate workflows passed Windows foundation, macOS
  foundation, native packaging, and icon reproducibility checks on implementation
  commit `e00b966`: [Windows foundation](https://github.com/samanshaiza004/alicorn/actions/runs/40631856576),
  [macOS foundation](https://github.com/samanshaiza004/alicorn/actions/runs/40631856709),
  [native packaging](https://github.com/samanshaiza004/alicorn/actions/runs/40631856629),
  and [icon reproducibility](https://github.com/samanshaiza004/alicorn/actions/runs/40631856602).
  The later authoring-experience follow-up is covered by the Windows `tools/check.ps1`
  run and the hosted workflows for its exact commit; do not treat the earlier
  candidate runs as validation for this follow-up. The physical acceptance
  details are in the [candidate validation record](docs/validation/issue-103-final.md).

### Dependencies and platform baseline

- Native host and release packaging pin **SDL 3.4.18**.
- Text shaping, segmentation, line breaking, and rasterization use vendored
  **Runa v1.5.3**.
- Windows/macOS accessibility uses **AccessKit C 0.23.1**, with a reusable
  Odin binding in this repository.
- The tested Odin compiler is **`dev-2026-09-nightly:a2fb372`**.
- Linux glyph fallback uses the system **Fontconfig** facilities. Linux native
  support has only a conditional NixOS/Mango validation record and has no
  AccessKit adapter.

### Tested platforms

Physical validation is recorded for **Windows 10 22H2 x64 with Direct3D 12**
and **macOS 27.0 on Apple M1 with Metal**. The final acceptance matrix records
foreground input, IME, mixed-DPI movement, lifecycle, appearance changes, and
real screen-reader checks, including modal boundaries and virtualized content.
Some per-session reader/IME versions, display scales, and action traces were
not supplied; see the [acceptance matrix](docs/validation/issue-103-final.md)
for the exact evidence boundaries. This is focused validation, not a claim of
support for every OS version, device, GPU driver, or assistive technology.

### Experimental status and known limitations

- Alicorn remains **experimental and API-unstable**; this release does not
  promise production readiness or long-term API compatibility.
- Accessibility is not comprehensive WCAG or platform conformance. Linux has
  no screen-reader adapter, and some less common widgets/context menus may have
  incomplete semantics.
- The blend readback suite covers offscreen RGBA8 targets; it does not validate
  every native swapchain format or display color-management path.
- macOS packages are locally ad-hoc signed, not Developer ID signed or
  notarized. Signing, notarization, installers, updates, and distribution are
  the application's release responsibility.
- No process-memory high-water/leak comparison or representative Scratchpad
  stress benchmark was completed for this candidate. Headless timings do not
  measure GPU residency or native startup/interactive latency.

### Release artifacts

v0.2.0 is a **source/toolkit release**. It does not include prebuilt example
applications. Follow [Getting Started](docs/getting-started.md) to build the
examples, and the [packaging guide](docs/packaging.md) to package an application.

---

## Alicorn v0.1.0

Alicorn is an experimental native GUI runtime for Odin. This first release
provides a small retained UI runtime and an SDL3/SDL_GPU native host, with
application state kept in ordinary Odin code.

### What’s included

- Procedural UI descriptions with retained identity, layout, focus, and
  interaction state.
- Common controls and text input, plus native-host keyboard, pointer, window,
  and menu integration.
- Keyed virtual lists, retained regions, and bounded custom GPU surfaces for
  larger collections and visualization workloads.
- An opt-in visual inspector for the retained tree, focus, runtime work, and
  recent causes; the host also provides a runtime HUD and diagnostic captures.
- A five-step example progression from a native window and controls through
  asynchronous virtual lists, custom surfaces, and the inspector.

Start with [Getting Started](docs/getting-started.md), then see the
[application guide](docs/guide.md), [API reference](docs/reference.md),
[examples](examples/README.md), and [native diagnostics guide](docs/development.md#native-diagnostics).

### Platform validation

The native path has been exercised on Windows and macOS. Checked-in validation
records include Windows 10 22H2 and macOS 27.0 on Apple silicon. Linux has a
conditional validation record for one NixOS 26.11/Mango 0.16.2 machine; it is
not broad Linux support or certification across OS versions, hardware, or GPU
drivers. See the [Linux validation record](docs/validation/linux-nixos-mangowc-2026-10-23.md).

### Experimental status and limitations

This release is **not production-ready**. Alicorn is experimental, its public
API is not frozen and may change, and the available widget set is intentionally
small. v0.1.0 does not promise a full-featured toolkit or long-term production
API stability.

Keyboard focus and operation, semantic focus identities, and native text-input
composition are supported. They are not a platform accessibility bridge:
Alicorn does not expose its GPU-rendered controls as Windows UI Automation or
macOS Accessibility/NSAccessibility elements, so screen readers cannot inspect
or operate that control tree.

The native starter scripts are development workflows, not a general app
packager. Windows development currently stages SDL3 beside the executable;
macOS development links the installed SDL3 library. v0.1.0 does not provide a
first-party self-contained app bundle, installer, signing, or notarization
pipeline. Those deployment responsibilities remain with each application for
now; reusable SDL/runtime packaging belongs with Alicorn's native-host tools,
not Caliber's frontend-neutral ABI layer.

### Performance evidence

The published measurements are author-run, workload-specific observations,
not cross-framework comparisons or general performance guarantees. They cover
focused text-layout workloads and retained-work tests on Windows and macOS,
plus bounded native-host samples. See the [performance evidence index](docs/performance.md)
for methodology, platform reports, raw captures, and limitations.
