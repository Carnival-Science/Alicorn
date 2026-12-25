# Changing data while it is being described

Investigated 2026-12-24 against `ef0eda26`. **Detach** has since shipped
([#323](https://github.com/Carnival-Science/Alicorn/issues/323), [result
below](#detach-as-shipped)). **Discard** is a prototype
([#324](https://github.com/Carnival-Science/Alicorn/issues/324)), since
[rebuilt and tested further](#discard-second-prototype). "Today" in this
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

Rebuilt on `7a6bd12e`, after the program API. The
[patch](mutation-while-describing/discard.patch) is about 100 lines and the
[hazard tests](mutation-while-describing/discard_hazards_test.odin) ran with it
on and off. It is not merged.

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

**The limit.** Several inputs can wait, and each description may read one and
return. A turn still has at most four descriptions. The table is for an
interaction scope with that many events queued.

| Queued | Today | Discard at most 3 in a row | Discard at most 8 in a row |
| --- | --- | --- | --- |
| 1 to 3 | scroll position lost | kept | kept |
| 4 to 6 | lost; partial output on screen for a frame | the same as today | kept; the last complete frame stays for one more |

Eight is better. It lets a turn end without committing anything. The host is
already told to continue on the next frame, so events are neither lost nor
repeated. The bound remains, so that an application which reads input in every
description still reaches the screen.

**Cost.** @@BENCH@@

A queued command that runs from `ui.after_frame` takes one more description than
today (4, not 3, for the click), because it waits for the one that is laid out.

**Suites.** `ui`, `testui`, the Gallery, the four tested examples, the ten ideal
programs, the js_wasm32 check and the AliKit packages whose tests build pass.
`runtime` passes except one wall-clock test, which failed while suites shared the
machine and passed alone. The tests of AliKit's `command_palette`, `icon_picker`,
`palette_parts` and `table_core` do not build or run against the program API,
with or without this change. @@SP@@

**Implementation notes.**

- `end_frame` returns whether it laid out. Hosts use that to skip
  `on_after_frame`.
- The Runtime has to know the policy. The native host, the hosted runtime and
  `testui` each repeat the corrective step today; it could move into `end_frame`.
- `.Explicit` hosts see no change.

## The documentation (#325)

The short program #325 asks for is
[written and tested](mutation-while-describing/notes/main.odin): a form that
clears itself and a list whose row helper reports that it deleted. Without discard
its test fails, because the list below loses its scroll position (72 to 0). With
it, the test passes. So the issues must land in this order.

The guide should teach one rule: **after you destroy something, do not read it
again; if the caller would, return.** The queue becomes the answer to a narrower
question.

| Where | Now | Change to |
| --- | --- | --- |
| [Guide](../guide.md#keep-borrowed-data-alive-until-the-description-ends) | Never delete in a handler; 35 lines of queue | Delete directly, with the example. Then "Replace a whole model", which keeps the queue |
| Guide, "Make describing safe to repeat" | Do not start work while describing | Add: a description can be thrown away, so do not clear a flag there. Clear it from `ui.after_frame` |
| [Idiomatic Alicorn](../idiomatic-alicorn.md), Ownership | Stage deletions until after the frame | The rule above |
| [Reference](../reference.md#how-long-arguments-must-live) | Links to the queue for deletion | Link to the rule |
| Reference and [hosted runtime](../hosted-runtime.md), `on_after_frame` | Runs on every description | Runs on every description that is laid out |
| `testui`, description counts | One corrective description | The first of the pair is discarded |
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

1. **Detach, as a bug fix.** It removes the invalid read under every policy and
   changes no behaviour. Add the form and list cases as `testui` regressions.
2. **Discard, under `.Correct_After_Interaction`,** as in the
   [second prototype](#discard-second-prototype): discard at most eight in a
   row, carry `after_frame` and motion requests, fix the tab bar. Before it
   ships, turn the hazard tests into regressions and run the native smokes.
3. **Then shorten the guide.** "Keep borrowed data alive until the description ends"
   becomes the rule at the top of this page, with `after_frame` for the whole-model
   case. Until then the current guidance is right and should stay.

**What would change this:** an application that depends on output from the
description that delivered its input, or a consumer whose handlers often run more
than two deep in one turn.

## Limits of this investigation

Everything ran headless on one Mac. No timing was measured, only work counts.
AddressSanitizer did not flag Alicorn's own reads; overwriting freed bytes did.
Detach copies the string fields of a description and its semantics. Other borrowed
arguments were not audited one by one.
