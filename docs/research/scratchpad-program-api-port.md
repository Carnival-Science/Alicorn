# Porting Scratchpad to the program API

Date: 2026-12-24. Status: port complete on a branch, with native checks done.
A session with VoiceOver itself is outstanding.

[Scratchpad](https://github.com/samanshaiza004/scratchpad) is a text editor of
about 31,000 lines of Odin. We ported it to the API described in
[breaking-defaults.md](breaking-defaults.md) to learn whether that API makes a
real application simpler, before designing more of it.

## Result

The port works, with no measurable cost at run time. It simplifies how an application
is started and tested. It does **not** make features easier to write: fresh
coding agents built the same seven features on both versions with the same
success, about the same effort and nearly the same code.

- **Keep the API.** One value now registers the window's callbacks for the
  native host and the tests. The application stores no host services.
- **Do not break it further to reduce runtime use.** 83% of application files
  imported `alicorn:runtime` before and 82% do now. Re-exporting names would not
  change that much; see [Runtime imports](#a-simplicity).
- **Work on behaviour next.** The recurring costs are focus, list pickers,
  updating another window, and callbacks `testui` cannot deliver. The
  [ledger](#friction-ledger) lists them.

| Build | Scratchpad | Alicorn |
| --- | --- | --- |
| A | `f0534fe` | `fd3b76d3`, the version it was pinned to |
| B | `f0534fe` | `5034f09f`, the last compatible commit |
| C | `experiment/program-api` | `de0c27e3` |

The branch has two steps: M1 (`30892da`) is the mechanical migration and M2
(`3535c92`) uses the API as intended.

## A. Simplicity

Application code only, without generated files or comments.

| Measure | A | M1 | M2 |
| --- | ---: | ---: | ---: |
| Code lines | 30,699 | 30,708 | 30,707 |
| Files importing the runtime, of 90 | 75 | 75 | 74 |
| Procedures taking a `^Runtime` | 410 | 390 | 280 |
| Uses of a stored host service record | 28 | 0 | 0 |
| Host service types named | 5 | 0 | 0 |
| Calls to `runtime_of` | 0 | 22 | 61 |
| Calls to runtime procedures | 628 | 634 | 634 |
| `invalidate_root` calls | 30 | 30 | 30 |
| Compatibility wrappers owned by the application | 0 | 0 | 0 |

**Fewer runtime parameters, mostly not because of the API.** The
port removed 130, 110 of them in M2. Of those, 108 were unused, or sat beside a
`^ui.UI` that already led to the runtime. The old API allowed that cleanup too. In 22 callbacks the parameter
only moved: they take a context and immediately ask it for the runtime, because
they work on retained nodes.

**Why files import the runtime.** 65 of the 74 call runtime procedures. We
counted how many would still import it if `alicorn:ui` also exported:

| Added to `alicorn:ui` | Files still importing |
| --- | ---: |
| Names it exports today | 68 |
| Common types | 67 |
| Focus queries | 65 |
| Scrolling and list positions | 61 |
| Theme colours, scratch memory, menus, invalidation | 56 |

The rest is an editor, a Git graph and text geometry: valid advanced use. The
import count is a poor target for the framework.

**The 30 manual invalidations are not leftovers.** None corrects ordinary
input. About nine update *another* window, five follow drag, wheel or pointer
movement, and the rest follow measuring or loading done during or after a
description. One in the workspace tree may be redundant.

## B. Local reasoning

Counts are A → C, for procedures and files that name the feature's state.

| Feature | Files | Procedures taking a runtime | Framework names used |
| --- | --- | --- | --- |
| Quick Open | 17 → 17 | 15 → 9 | 36 → 37 |
| Settings | 15 → 15 | 7 → 3 | 54 → 55 |
| Save As | 7 → 7 | 3 → 3 | 1 → 1 |
| Go to Symbol | 8 → 8 | 7 → 5 | 36 → 37 |
| Unsaved changes | 13 → 13 | 19 → 13 | 20 → 22 |
| Floating editor | 22 → 22 | 16 → 6 | 48 → 49 |
| Workspace tree | 17 → 17 | 11 → 11 | 25 → 25 |
| Editor | 59 → 59 | 59 → 53 | 108 → 110 |
| Background analysis | 25 → 25 | 18 → 15 | 32 → 34 |

A feature is spread over as many files, and needs as many framework concepts, as
before. The remaining questions have the same answer for most features:

- **State kept only for the framework.** About 97 of the 345 fields of `App`
  look like this by name: node identities, `*_focus_pending`,
  `*_previous_focus`, `*_restore_*`, theme and material handles. The port
  removed one, the service record. Quick Open, Go to Symbol, Find, Go to Line
  and the command palette each keep their own set for focus.
- **Can it be extracted?** Settings mostly can. The pickers cannot without
  `App`, because keys reach them through both an interaction scope and the
  application's key handler.
- **Does it depend on when a description runs?** Every action that changes
  backend state does. It must wait until the description ends, through one of two
  application queues. All four agents who added a window command named the
  two queues as confusing.
- **Is ownership clear?** Yes for windows and services. Not for text borrowed
  from backend state, which any backend command replaces.
- **Can it be tested with the same program?** Now yes, for the main window.

**Clearest gain: starting the application.** The test harness used to repeat the
native registration, with adapters:

```odin
h.ui, status = testui.open(app, app_harness_render, width=1200, height=760,
	render_overlays=scratchpad_render_overlays, initialize=screens_test_initialize,
	on_key=proc(state: rawptr, rt: ^alicorn.Runtime, key: alicorn.Application_Key) -> bool {
		return application_key(cast(^App)state, rt, key)
	},
	// ... seven more callbacks, most with an adapter, and two update policies
```

It now opens the application's own program:

```odin
program := scratchpad_program(app)
program.render = app_harness_render
program.on_start = app_harness_start
program.bindings = {bindings=h.bindings[:]}
program.on_command = application_menu_command
h.ui, status = testui.open(app, program, width=1200, height=760, check_stale=check_stale)
```

**Typical feature: barely changed.** The same command written by two agents:

```odin
// A
if !alicorn.ClipboardSetText(app.services.clipboard_text, document_title(document.path)) {
// C
if !gui.clipboard_set(host, document_title(document.path)) {
```

## C. Tests and stale screens

- A passes all 318 frontend tests with the custom title bar. With the system
  title bar one timing-dependent test failed once and never again. B, M1 and M2
  pass all 318 in both configurations.
- The boundary check, the native smoke test, a clean restart and an
  unsaved-recovery restart pass on C.
- Harness registrations kept separately: one before, none now, apart from the
  four overrides above.

**How many passing tests reveal genuine bugs when stale checking is automatic?
None.** The check now covers every test that opens the application through the
harness, plus the start screen, Settings and history toolbar tests. One opts
out, because it counts descriptions. The answer does not cover tests that build
a runtime directly, which 31 test files still mention; the checker cannot see
those.

Alicorn's own `testui` suite ran with the check off throughout. It is now on for
160 of 171 tests, and found nothing. The other 11 opt out where they open their
handle:

| Reason | Tests |
| --- | --- |
| Counts descriptions or stage work | button hover transition, full application build, set appearance, Scratchpad scene, focus read that changes focus, focus read in a menu |
| Stale on purpose | explicit interaction policy, explicit wake policy, focus read in a region, caret geometry, text freed by a handler (explicit policy only) |

`tools/check.sh` never had the check off, so those 11 had been failing there.

## D. Performance

Release settings on an 8 GB M1, headless, with builds interleaved and their
order rotated. Values are the median of paired differences from A. The first
table row is 12 rounds of 1,200 edits; the others are 10 rounds.

| Scenario | A p50 | B p50 | C p50 | C p95 |
| --- | ---: | ---: | ---: | ---: |
| Typing, large file | 3,529 µs | −1.6% | +0.3% | −0.2% |
| Typing, small file | 831 µs | +0.7% | +0.5% | +1.8% |
| Typing, 2,700-character line | 5,148 µs | +3.3% | −1.4% | −1.7% |
| Scrolling a large file | 1,148 µs | +8.4% | −0.7% | +0.4% |
| Opening Settings | 1,813 µs | +11.3% | −1.1% | −0.4% |
| Opening Quick Open | 1,497 µs | +14.5% | −0.5% | +0.3% |
| Opening the command palette | 1,939 µs | +9.7% | −0.5% | −1.9% |

- **C is within the 5% gate at p50 and p95.** Two earlier large-file runs were
  worse for C (p50 +17% in one, p95 +5% in the other) while the machine was
  busy. The quiet run above did not reproduce it: C's p95 was slower in 5 of 12
  pairs. P99 differences go both ways, within
  their spread.
- **B is 8 to 14% slower in four scenarios**, consistently. We did not find out
  why. B does the same counted work, and C does not have the slowdown.
- Descriptions, layout, painting, shaping and presentations per turn are the
  same in all three, except that Quick Open varies slightly with background
  timing. Allocations agree within 1%.
- Release binary: 12.27, 12.29 and 12.28 MB. Type check: 0.98, 0.85 and 0.86 s.
  Debug build: 6.1, 5.8 and 5.9 s. Odin builds the whole program each time, so
  there is no separate incremental figure.

### Native application

Release builds on the same Mac, one running at a time, with fresh profiles and
the order alternated. Startup, idle and memory are medians of six runs with an
empty workspace view; the range is in brackets.

| Measure | A | C |
| --- | ---: | ---: |
| Launch to window on screen | 2.05 s (1.64–2.45) | 1.92 s (0.70–2.10) |
| CPU used until 5 s after the window appears | 1.06 s | 0.99 s |
| Idle CPU, share of one core | 0.24% | 0.24% |
| Idle wakeups per second | 4.8 | 4.8 |
| Memory footprint | 54.5 MiB | 54.0 MiB |

Typing used real keystrokes: 60 letters in a small file, then 60 in a 1.5 MB
file, three runs each. Latency runs from the key reaching the application to the
frame being submitted. macOS supplies no display time here.

| Typing, 180 keys each | A p50 | C p50 | A p95 | C p95 |
| --- | ---: | ---: | ---: | ---: |
| Small file | 7.8 ms | 7.9 ms | 10.6 ms | 10.2 ms |
| 1.5 MB file | 3.2 ms | 3.2 ms | 5.6 ms | 4.6 ms |

- These include waiting for the display, so they are longer than the headless
  figures and the two files cannot be compared with each other.
- The first key typed after launch is slow in both versions: it took 85 to 98 ms in A and 99 to
  111 ms in C. C was slower in all three pairs, by 1 to 25 ms. Three pairs are
  too few to call it a regression, and the small-file p99 is made of these keys.
- Every saved file held exactly what was typed.
- All 11 native scenes were captured from A and C. Ten are identical. Git
  history differs in one line of text, as it does between two runs of the same
  version, because each run makes new commits.
- The accessibility tree lists the same controls in both versions for the start
  screen, Quick Open, Settings and the floating window. Opening Quick Open,
  opening a file and returning a floating document to its tabs work
  through accessibility presses.

**Not covered.** No one has listened to the port with VoiceOver, only compared
what the application reports to it. GPU time was not measured.

## Authoring trials

Fresh agents each built one feature in an isolated copy of A or C, with the same
model, instructions, tools and matching documentation. They were not told which
version they had. Acceptance tests they could not see then ran
unchanged on both, through a small shim. The
[tasks and tests](https://github.com/samanshaiza004/scratchpad/tree/experiment/program-api/docs/research/program-api-port)
are in Scratchpad.

Tasks 2 and 5 ran twice, so each side has nine runs. Task 3 includes the
follow-up.

| Total of nine runs | A | C |
| --- | ---: | ---: |
| Acceptance checks passed | 10 of 10 | 10 of 10 |
| First type check passed | 7 | 7 |
| Output tokens | 154,830 | 161,098 |
| Elapsed time | 73 min | 72 min |
| Application lines added | 675 | 658 |
| Manual invalidations added | 0 | 0 |

| Task | Output tokens A | C | Lines A | C |
| --- | ---: | ---: | ---: | ---: |
| 1. Settings checkbox | 12,042 | 13,481 | 12 | 13 |
| 2. Command with a shortcut | 9,984 / 9,359 | 11,422 / 10,146 | 19 / 18 | 18 / 20 |
| 3. Confirmation dialog, then reuse in both windows | 27,263 | 29,357 | 69 | 92 |
| 4. Searchable workspace picker | 17,802 | 20,097 | 130 | 105 |
| 5. Open a file in its own window | 18,229 / 15,729 | 16,659 / 15,181 | 51 / 57 | 57 / 64 |
| 6. Live file count from a worker | 18,269 | 22,347 | 196 | 184 |
| 7. Reusable stepper with tests | 26,153 | 22,408 | 123 | 105 |

- **Every task succeeded on both versions, so the trial cannot rank them by
  success.** One or two runs per task is too few to read anything into the small
  differences in tokens or time. Agents also ran several at a time.
- Agents copied nearby application code more than they used the documentation.
  Features on C therefore inherit the application's old patterns.
- Most framework source they opened was `testui`, for the names of test helpers.
  Wrong guesses were small: `.Check_Box` for `.Checkbox`, `.Enter` for
  `.Return`, a `label` on `Node_Info`.
- The first four copies (tasks 1 and 3) had a test script that lacked two environment settings,
  which caused 12 unrelated failures. It affected both versions alike, and those
  agents spent extra test runs ruling it out.
- Our own acceptance tests needed two corrections: one read the wrong focus
  state, and one did not scroll to a control below the fold. No agent's code was
  changed.

## Friction ledger

"Trials" counts agents who met the problem, out of 18.

| Feature | Friction | Current workaround | Trials | Class |
| --- | --- | --- | ---: | --- |
| Any overlay | A press from assistive technology does not move focus, so closing the overlay returns focus to whatever had it before, not to the opener. Reproduced with `ui.dialog` alone. | Fixed: a press now focuses the control | 1 | Framework defect |
| Stepper | Disabling the focused control sends focus elsewhere, and arrow keys then scroll the page. The rule is not documented. | Fixed: focus moves to the control beside it, and the rule is documented | 2 of 2 | Framework defect; documentation deficiency |
| Quick Open, Go to Symbol, workspace address, font picker | A searchable list needs about 100 lines: scope, selection, reveal, collection semantics. | Copy Quick Open | 2 of 2 | Unnecessary authoring complexity |
| Commands | `testui` has no menu shortcuts. A `testui` program also does not deliver menu commands, dialogs, timers or close requests, and its waker does nothing. | Match the shortcut by hand and call the callback | 4 of 4 | Missing public capability |
| Floating editor, themes, zoom | Changing what another window shows needs its runtime and `invalidate_root`, in about nine places. | Store `primary_runtime` and `window.runtime` | – | Missing public capability |
| Dragging, editor selection, zoom gesture | No update policy covers drag, captured wheel or pointer movement. | `invalidate_root`, five places | – | Missing public capability |
| Paste, Copy, file drag | An application cannot ask whether the window offers a service. | Read `alicorn.application_services` | – | Missing public capability |
| All seven dialogs | `ui.dialog` fixes the fill, material and backdrop, needs a `^bool`, and Escape only clears it. | `modal_begin` and a surface; no dialog moved over | – | Missing public capability |
| Text sizes | `alicorn:ui` cannot tell the text scale. | Read the runtime's accessibility observation | – | Missing public capability |
| Key handling | The order of interaction scopes and `on_key` had to be read from source. | Read the source | 1 | Documentation deficiency |
| Floating editor | `ui.close_window` was documented as closing "this" window. It closes the secondary window from either window. One agent reported a bug that does not exist. | Fixed in the reference | 1 | Documentation deficiency |
| Commands | One command is registered in about seven places. | – | 4 of 4 | Application-specific complexity |
| Worker results | Each worker repeats about 100 lines of thread code. | – | 2 of 2 | Application-specific complexity |
| Backend commands | Paths and identities must be cloned before a command that replaces their owner. | `strings.clone` | 2 | Legitimate Odin ownership requirement |
| Editor, Git graph, scrolling | Text geometry, list heights and scroll offsets use the runtime. | – | – | Deliberate advanced functionality |

## What to change next

In this order, none of it an API break:

1. Done: focus after an assistive press, and
   [what happens to focus](../reference.md#when-a-focused-control-goes-away) when
   the focused control is disabled or removed.
2. Let `testui` deliver what the program registers: menu shortcuts and commands,
   dialogs, timers, close requests and wakes.
3. Give windows a supported way to ask another window to describe itself again.
4. Design a searchable list from the ones Scratchpad has. It meets the
   [two-consumer rule](../component-authoring.md); start with a documented
   pattern, not a component framework.
5. Add the small queries: which services exist, and the text scale.

Not warranted: re-exporting runtime names to lower the import count, or another
round of renaming.

## Did it fail by its own test?

The port was to be called unsuccessful if it mostly renamed things, moved
complexity into a large program initializer, or needed a compatibility layer. It
needed no layer, and the initializer is about 40 lines that replaced two
registrations. The first point is closer. Startup, services and tests improved;
inside features, most changes were new names for the same work.
