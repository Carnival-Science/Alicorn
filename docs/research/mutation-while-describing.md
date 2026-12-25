# Changing data while it is being described

Investigated 2026-12-24 against `ef0eda26`. **Detach** has since shipped
([#323](https://github.com/Carnival-Science/Alicorn/issues/323), [result
below](#detach-as-shipped)). **Discard** has shipped too
([#324](https://github.com/Carnival-Science/Alicorn/issues/324), [result
below](#discard-as-shipped)), after a [second
prototype](#discard-second-prototype). "Today" in this
record means before either. The
[prototype patch](mutation-while-describing/prototype.patch) and the
[hazard program](mutation-while-describing/hazards_test.odin) are kept beside
this record.

## Question

Can ordinary code keep this shape, even when the item belongs to the list being
described?

```odin
if ui.button(ctx, "Delete") {
	delete_item(app, item.id)
}
```

And what can Alicorn promise without owning application data?

## Answer

Yes, with one rule left for the author, and that rule is about their own
variables, not about passes:

> After you destroy something, do not read it again. If the rest of the procedure
> would, `return`.

Today even that is not enough, and the cause is in Alicorn. **The recommendation
is to throw away the output of a description that delivered input.** Alicorn
already describes again after one, so the first output is never needed. Applications
gain no API and no concept.

## What goes wrong today

A click is delivered in the middle of a description. Three separate things then
read data the handler may have destroyed:

1. **Alicorn.** It holds the labels, text and keys it was given as pointers into
   application memory until the description ends. It reads them after the handler
   has run.
2. **The rest of the description.** Its output is reconciled, although a second
   description is about to replace it.
3. **The application's own remaining code**, such as `item.title` on the next line.

Only the third belongs to the application. Each row below is one way to write the
delete, with a scrolled log under the list. Freed bytes were overwritten so that a
later read shows.

| How the list is written | Today | Prototype |
| --- | --- | --- |
| `for d in app.docs`, delete last in the row | Alicorn reads freed text | correct |
| The same, then `return` | Alicorn reads freed text; the log loses its scroll position | correct |
| `return` from inside a column and a virtual list | Alicorn reads freed text | correct |
| `for d in app.docs[:]` | Alicorn reads freed text; hard error for a repeated key | correct |
| `d.title` read again after the delete | Alicorn and the application read freed text | the application still does |
| `for i in 0..<n` with an old `n`, no `return` | bounds check stops the program | the same |
| A form clears its text field on submit | Alicorn reads freed text | correct |

Two of these deserve attention. `return` is what a careful author would write, and
it is punished: everything not described that time is destroyed and made
again. And the form row has no list and no delete. This is ordinary code:

```odin
if field.submitted {
	add_item(app)
	ui.text_buffer_set(&app.field, "") // frees the text the field was described from
}
```

The Control Gallery's **Revert** button has the same shape
(`examples/08_control_gallery/controls.odin`). A test has since confirmed it.

That is a defect in Alicorn whatever is decided about the rest. In these runs the
stale bytes were replaced by the second description, so nothing wrong was
presented. The read itself is still undefined behaviour.

The loops differ because of Odin. `for d in app.docs` reads the array's length and
pointer again on every step, so a removal is seen. `app.docs[:]` and a saved count
are not updated.

## The prototype

**Discard.** When a description has delivered input under
`.Correct_After_Interaction`, `end_frame` drops it before reconciliation and asks
for another. Nothing it emitted is compared, laid out or read. Hard authoring errors
are not recorded for the remainder, because the next description reports real ones.
`ui.after_frame` callbacks registered in it wait for the description that is laid
out, and a callback registered again there runs once.

**Detach.** When input is delivered, the strings already described are copied into
the frame arena before the handler runs. This costs one copy, only in a description
that delivered input. It covers what discard cannot: `.Explicit` hosts, and the
last description of a turn that reached its limit.

Results with discard:

- The `runtime`, `ui`, `testui`, Control Gallery and example 02, 18, 20 and 22
  suites pass. `testui` also passes with both.
- The first version failed one `testui` test: a one-shot `ui.after_frame` ran
  before the new nodes existed. Carrying callbacks over fixed it. It also means a
  callback registered in a button handler now sees the new layout. Today it sees
  the old one: 0 instead of the new panel's height of 77.
- Work does not grow. Submitting the form reconciles 24 nodes instead of 48, with
  two descriptions either way. Deleting with a plain loop takes one more
  description (4, not 3) and lays out less (49 nodes, not 58).

egui has the same mechanism.
[`Context::request_discard`](https://docs.rs/egui/latest/egui/struct.Context.html#method.request_discard)
drops a pass and runs another, up to a limit. It is used there for layout that
settles on the second pass, and must be requested. Alicorn can do it unasked,
because it already knows when the second description is coming.

## Detach as shipped

`runtime/described_text.odin` copies when a control is about to return input, and
copies strings described later in the same pass as they arrive. The prototype
missed those: `clicked := ui.button(...)` can be acted on after more rows have
been described. Adopting typed text also frees the previous text inside Alicorn,
so it copies first too.

`testui/described_text_lifetime_test.odin` covers a delete in a loop, a delete
then `return`, a result used later, submit-and-clear, and a field whose text is
also shown elsewhere, each under `.Explicit` and `.Correct_After_Interaction`.
All ten fail without the change. `runtime/described_text_test.odin` finds string
fields by reflection, so a new one that is not copied fails.

Describing 1,000 rows (3,002 nodes with text; `-o:speed`, Apple silicon, median
of 200, typical run):

| Description | Strings copied | Bytes | Time to describe |
| --- | --- | --- | --- |
| Before the change, no input | - | - | 0.39 ms |
| No input | 0 | 0 | 0.40 ms |
| Click on the first row | 3,002 | 35,016 | 0.45 ms |
| Click on the last row | 3,002 | 35,016 | 0.46 ms |

The difference without input is within the noise between runs. The
[program](mutation-while-describing/detach_bench/main.odin) is kept with this record.

Detach does not change what the rest of the description does. A `return` still
loses the scroll position, and a removal from `app.docs[:]` still repeats a key.
Those need discard.

## Discard, second prototype

Built on `7a6bd12e` and rebased onto `79b185b5`, after the program API. It added
about 100 lines. The shipped version replaced the patch and its hazard tests; both
are in the history at `ec37dacd`.

**It fixes #324.** A `return` from nested helpers keeps scroll position, focus
and typed text. Forgetting `ui.row_end` on that path is no longer an error,
because that output is never used. `on_after_frame` runs only for a description
that was laid out.

**What a discarded description must not lose.** Each kind of request was traced:

| Made in a handler | Without help | What to do |
| --- | --- | --- |
| Focus, `scroll_region_set_offset`, `virtual_list_ensure_visible` | kept; they change retained state | nothing |
| `ui.after_frame` | runs before the layout exists | carry it; registering it again runs it once |
| `ui.motion` | lost | carry it, unless its node is gone or has a newer request |
| Input for a control that was not reached | kept for the next description | nothing |
| `ui.tab_bar` scroll buttons | **stop working** | store the offset in retained state (two lines) |
| A value the application sets, passes once and clears | lost | the author's job; see below |

The tab bar is a regression no suite found: its button wrote the new offset into
the output being thrown away. Any component that does this breaks the same way.
Reading AliKit, Scratchpad and the examples found many flags cleared while
describing. The one-shot ones we read act on retained state or use `ui.motion`,
so they survive.

**Errors.** Suppress only repeated-key and unbalanced-scope errors, after the
input. They describe the discarded output. An error from the handler itself may
never happen again, so it must still be reported.

**Two rules that only Scratchpad revealed.** Two of its tests pass on
`master` and failed every time with plain discard. Each rule below fixed one of
them.

- *A discarded description does not count toward the host's limit of four.*
  Opening a file from the sidebar already used all four.
- *If `ui.after_frame` work ran after the description that followed a discard,
  describe once more.* Scratchpad closes a view there without asking for an
  update, and the corrective description has always hidden that. The guide says to
  ask, but without this rule such an application would silently keep old content on
  screen. `on_after_frame` needs the same rule; the patch covers only
  `ui.after_frame`.

**The limit.** Several inputs can wait, and each description may read one and
return. With the first rule, discards need a bound of their own: eight in a row.
Then one is kept, so that an application which reads input in every description
still reaches the screen. For an interaction scope with one to six events queued:

| | Today | Prototype |
| --- | --- | --- |
| Scroll position | lost | kept |
| Settles in one turn | up to 2 events | all 6 |
| Partial output left on screen after the turn | from 4 events | never |

Discarding at most two or three in a row was also tried. Both lose the scroll
position again from the next event on.

**Cost.** Clicking one of 1,000 rows, with two text nodes each (`-o:speed`, Apple
silicon, median of 150, four runs):

| | `7a6bd12e` | Prototype |
| --- | --- | --- |
| Descriptions | 3 | 3 |
| Nodes reconciled | 6,004 | 3,002 |
| Nodes laid out | 2,007 | 2,007 |
| Time for the click | 18.8 to 20.9 ms | 18.2 to 18.4 ms |

Reconciling is a small part of this click, so expect no visible speedup. A click
in an application that uses `ui.after_frame` in every description takes one more
description than today (4, not 3).

**Suites.** All pass with the final prototype: `runtime`, `ui`, `testui`, the
Gallery, the four tested examples, the ten ideal programs, the js_wasm32 check, and
Scratchpad's `experiment/program-api` branch (318 tests, in both title bar
layouts). One timing-dependent Scratchpad test failed once while other suites were
running, then passed alone and in a full run. The AliKit packages whose tests build pass.
The tests of `command_palette`, `icon_picker`, `palette_parts` and `table_core` do
not run against the program API, with or without this change.

**Implementation notes.**

- `end_frame` returns whether it laid out. Hosts use that to skip
  `on_after_frame`.
- The Runtime has to know the policy. The native host, the hosted runtime and
  `testui` each repeat the corrective step today; it could move into `end_frame`.
- `.Explicit` hosts see no change.

## Discard, as shipped

Built on `87eabe51`. [Architecture](../architecture.md#a-description-that-delivered-input-is-discarded)
describes the behaviour. This section records what changed from the prototype and
what was checked.

**One-shot values.** The prototype left `if app.focus_search {
ui.initial_focus(ctx); app.focus_search = false }` as the author's problem. It is
ordinary code, so the question became which requests can be lost at all. On
`master` a description that consumed input was always followed by another before
anything was presented, so output described once never reached the screen there
either. Only a request that `end_frame` acts on can be lost: `after_frame`,
`motion` and `initial_focus`. All three are now carried.

**The limit no longer keeps a partial description.** The prototype gave up after
eight discards and laid out the ninth, partial or not. Now input waits for that one
description, so it is complete, and then delivery continues. With 1, 3, 7, 8, 9, 20
and 70 queued events, every event arrives once and in order, no partial tree is
laid out, and the scroll position holds. Up to 20 settle in one turn.

**`on_after_frame` follows the same rule as `ui.after_frame`:** one more
description if it ran after a discard.

**One loop.** The native host, the hosted runtime and `testui` had three copies of
the turn. They share `runtime/description_turn.odin`, which also writes the report
for an interface that never settles.

**Another tab bar bug.** A scroll button that was disabled and became enabled in
the same description stayed unfocusable. The corrective description used to hide
it.

**Tests.** `testui/discard_test.odin` has seven tests, on the hosted runtime.
Removing any one of ten parts of the implementation fails at least one of them:
carrying focus, callbacks or motion; running a carried callback once; confirming
after either kind of deferred work; keeping an activation that waits; discarding at
all; delivery order; and withholding input.

**Real windows.** [One program](mutation-while-describing/live_window/main.odin)
opened a window and fed itself SDL events. It typed, scrolled by wheel, deleted a
row and returned, opened a dialog with one-shot focus, closed it, scrolled the tab
strip and switched documents with an early return. Every check passes on the
SDL_GPU and the SDL3/WebGPU hosts on macOS. On `master` two fail: both early
returns laid out a partial frame, and switching documents lost the scroll position
(48 to 0).

**Three versions.** [The same source](mutation-while-describing/version_bench/main.odin)
built against v0.2.7, `87eabe51` and this change, using only calls that all three
have. A list of 1,000 rows, `-o:speed`, Apple silicon, 200 inputs, three
interleaved runs; the range is of the three medians:

| Input | | v0.2.7 | `87eabe51` | #324 |
| --- | --- | --- | --- | --- |
| Click in a row | descriptions | 3 | 3 | 3 |
| | nodes reconciled | 9,006 | 9,006 | 6,004 |
| | time | 17.9 ms | 17.8 to 18.3 ms | 17.6 to 17.8 ms |
| Type in a field | descriptions | 2 | 2 | 2 |
| | nodes reconciled | 6,008 | 6,008 | 3,004 |
| | time | 2.2 to 2.5 ms | 2.2 ms | 1.8 to 2.1 ms |
| Move a slider | descriptions | 2 | 2 | 2 |
| | nodes reconciled | 6,006 | 6,006 | 3,003 |
| | time | 2.0 ms | 2.0 to 2.1 ms | 1.7 to 1.9 ms |
| Delete, then return | scroll position | 72 to 0 | 72 to 0 | 72 to 72 |
| 100 idle ticks | descriptions | 0 | 0 | 0 |

**Scratchpad**, the largest application, calls `ui.after_frame` in every
description, so it pays for the confirming one. Per interaction, in descriptions,
of which discarded:

| Interaction | Before | After |
| --- | --- | --- |
| Type in the editor; type in Quick Open | 1 | 1 |
| Open Quick Open; open or close Settings | 2 | 2 |
| Open a document from Quick Open | 4 | 4 to 5, 1 discarded |
| Close a document | 3 | 4, 1 discarded |
| Next tab, by command | 3 | 3 |
| Click a tab | 2 | 2.5, 0.5 discarded |
| Change Settings page | 1.5 | 2.25, 0.75 discarded |
| Open, use and close a second window | 3 | 3 |

It settles to idle afterwards. Opening a document used to run into the limit of
four every time in one title bar layout (6 of 6); now it never does. Its suite
passes in both layouts.

**Not covered.** Nothing ran on Windows or Linux before
the push. The window program feeds SDL
events to itself; nobody used a mouse. No assistive technology was tried.

## The documentation (#325)

This shipped after discard, with one change to the plan below: the guide does not
warn about flags cleared while describing, because those requests are now kept.
Discarded descriptions are explained in the architecture page only.

The short program #325 asks for is
[written and tested](../../tests/ideal/notes/main.odin): a form that
clears itself and a list whose row helper reports that it deleted. Without discard
its test fails, because the list below loses its scroll position (72 to 0). With
it, the test passes. So the issues must land in this order.

The guide should teach one rule: **after you destroy something, do not read it
again; if the caller would, return.** The queue becomes the answer to a narrower
question.

| Where | Now | Change to |
| --- | --- | --- |
| [Guide](../guide.md#delete-what-you-are-describing) | Never delete in a handler; 35 lines of queue | Delete directly, with the example. Then "Replace a whole model", which keeps the queue |
| Guide, "Make describing safe to repeat" | Do not start work while describing | Add: a description can be thrown away, so do not clear a flag there. Clear it from `ui.after_frame` |
| [Idiomatic Alicorn](../idiomatic-alicorn.md), Ownership | Stage deletions until after the frame | The rule above |
| [Reference](../reference.md#how-long-arguments-must-live) | Links to the queue for deletion | Link to the rule |
| Reference and [hosted runtime](../hosted-runtime.md), `on_after_frame` | Runs on every description | Runs on every description that is laid out |
| Reference, `testui` turn limits | Four descriptions | Four that are laid out, and at most eight discarded in a row |
| [v0.3.0 migration](../migrations/v0.3.0.md) | - | Flags cleared while describing; the count of `on_after_frame` calls |

Three limits to state plainly:

- A `return` does not undo what the handler did.
- A saved count, index, pointer or slice is stale after the delete. A helper has
  to tell its caller, for example with a `bool`.
- With `explicit_interaction_updates`, a `return` still loses scroll position.
  Those applications keep the queue.

The example should live with the tested programs, not only in the guide, so that
it cannot stop compiling unnoticed.

## The other models

| Model | Verdict |
| --- | --- |
| Immediate mutation, as now | Keep the syntax. Fix points 1 and 2 above. |
| Deferred destructive operations | Keep as a tool, not as the rule. It suits a command that replaces a whole model from deep inside helpers. |
| Snapshot of application data | No. Alicorn would have to copy types it does not know, on every description, to protect the rare one with a click. |
| Batched delivery | No. A control has to answer where it is called, so any delivery is in the middle of some description. Delivering afterwards means callbacks, and loses the `if`. |
| Frame-scoped ownership of application data | Not in Alicorn. See below. |

Two more were considered:

- **Skipping the rest automatically**, by having `ui.column` and `ui.key_scope`
  return false after input. It hides output that is discarded anyway, and cannot
  stop a loop from indexing past the end.
- **An allocator that delays frees** until the description ends. In the test it
  made every read of freed text safe, including the application's own. It did
  nothing for the bounds failure, the repeated key or the lost scroll position. It
  needs only `alicorn.description_is_open`, so an application can have one today.
  It should stay application code until two applications want it.

## What Alicorn could guarantee

With both parts in place, once a control has returned a result:

- Alicorn does not read application memory it was given earlier in that
  description.
- What the rest of that description emits has no effect: not on the screen, on
  retained state, or on reported errors.
- `return` and `break` are safe at any depth. Layout scopes close, and focus,
  scroll position and carets survive.

It cannot guarantee, in a language with manual memory:

- That the application's own pointers, slices, indexes and saved counts are still
  valid after it changed the data behind them.
- That a caller knows a helper destroyed something. The helper has to say so, for
  example by returning a `bool`.
- Anything about a pointer handed over for longer than one description, such as
  the state of an interaction scope.

So authors would still meet the fact that a handler runs in the middle of their own
procedure. That is how `if ui.button(...)` reads anyway. What disappears is the part
nobody can see in the source: that Alicorn is still holding their strings, and
that leaving early costs them their scroll position.

**Scratchpad keeps its queue.** Its commands replace the whole backend state from
deep inside helpers, which is the case `return` does not reach. Its alternative is
still to keep the old state alive until the next description.

## Proposal

All three are done.

1. **Detach, as a bug fix.** It removes the invalid read under every policy and
   changes no behaviour. Add the form and list cases as `testui` regressions.
2. **Discard, under `.Correct_After_Interaction`,** as in the
   [second prototype](#discard-second-prototype): discard at most eight in a
   row, outside the host's limit; carry `after_frame` and motion requests;
   describe once more after `after_frame` work; fix the tab bar. Before it ships,
   turn the hazard tests into regressions and run the native smokes.
3. **Then shorten the guide.** "Keep borrowed data alive until the description ends"
   becomes the rule at the top of this page, with `after_frame` for the whole-model
   case. Until then the current guidance is right and should stay.

**What would change this:** an application that depends on output from the
description that delivered its input, in a way the rules above do not cover.

## Limits of this investigation

These are the limits of the prototypes; [as shipped](#discard-as-shipped) lists
its own. Everything ran headless on one Mac. No test covers a horizontal
visibility request made in a handler; only the tab bar makes them, and it asks again.
AddressSanitizer did not flag Alicorn's own reads; overwriting freed bytes did.
Detach copies the string fields of a description and its semantics. Other borrowed
arguments were not audited one by one.
