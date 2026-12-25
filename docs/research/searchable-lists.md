# Searchable lists

Question: Quick Open, Go to Symbol, the command palette and the font picker in
Scratchpad each filter a list from a text field. Is there a behaviour worth
sharing, without a general picker?

**NO-GO for a picker. GO for one property of a list: its current row.** Measured
2026-12-25 against Scratchpad `0f5e9b4` and Alicorn `3469394e`, by driving all
four in the real application through `testui`.

## What each one handles

| | Quick Open | Go to Symbol | Command palette (AliKit) | Font picker |
| --- | --- | --- | --- | --- |
| Rows | Ranked paths, indexed by a worker | One page of a parsed document | Ranked commands | System fonts |
| Highlight kept as | Index | Index | Item identity | Index |
| Arrows | Stop at the ends | Stop at the ends | Wrap | Stop; skip unavailable fonts |
| Page keys | – | Next page from the backend | – | – |
| After typing, highlights | First result | First result | **The old item, if it still matches** | First available |
| After typing, highlight on screen | **No** | Yes | **No** | **No** |
| Enter with a row focused by Tab | That row | That row | That row | That row |
| Closing returns focus | Alicorn | Alicorn | AliKit, by hand | Alicorn |
| Tells assistive technology it is a list | Yes | **No** | **No** | **No** |

Bold cells are defects. Move down 21 rows, type a letter, and the highlight went
to the first result while the list still showed rows 12 to 21. Enter then opened
a file that was not on screen. Typing "fi" in the palette ranked New File first
and ran Open File….

## What is worth sharing

The rows, paging, wrapping, unavailable items and activation differ for reasons.
AliKit's palette is what sharing them looks like: 13 options, one of them a set of 9 appearance
overrides, for one consumer. This agrees with the earlier
[NO-GO decisions](../component-authoring.md).

One responsibility repeats exactly, and beyond these four. Nine Scratchpad lists
(five pickers counting the workspace address, the workspace tree, Git history,
the Git diff and search results) saved the list's node while describing and
called `virtual_list_ensure_visible` after each change. Three of the four pickers
missed a case, and nothing reported it.

So a virtual list takes its current row:

```odin
ui.virtual_list(ctx, len(found), 32, current=ui.current_row(app.current, app.query.text))
```

It scrolls just far enough when the row or the search text changes, when it opens,
and when a row it was told about arrives. A resize keeps the row in view if it was
in view. Otherwise the person may scroll away. The rows of that same description
already include the current one, so there is no second description.

The application no longer keeps the node, makes the call, or remembers the cases.

## Adoption

Quick Open, Go to Symbol, the font picker, the workspace address and AliKit's
palette use it: four node fields and six reveal calls removed. The
[searchable list recipe](../recipes.md#a-searchable-list) is a complete tested
program.

Four lists keep `virtual_list_ensure_visible`:

- Git history, search results and the tree gain rows in the background. The current
  row's *index* then changes though nobody moved, and the list would scroll under
  a person reading it.
- "Next hunk" asks to see a line. It should scroll even when the hunk is the same.

## Limits

- The property follows an index. Following an identity would let the background
  lists use it; no consumer has needed that yet.
- An arrow pressed at the end of a list changes nothing, so after scrolling away
  with the wheel it no longer brings the highlight back.
- Lists of variable-height rows do not take a current row.

## Not solved: hearing the highlighted row

Focus stays in the search field while the arrows move the highlight, and Alicorn
publishes only the focused control. In all four pickers, assistive technology is
not told which row Enter will act on, even where the list is published as one.
The usual answer is an *active descendant*: the field names the row. AccessKit
supports it and Alicorn does not expose it. No recipe can work around this.
