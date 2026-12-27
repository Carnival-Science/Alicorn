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

## Hearing the highlighted row

**GO for one argument. VoiceOver has not been heard; acceptance is outstanding.**
Added 2026-12-26.

Focus stays in the search field while the arrows move the highlight, and Alicorn
published only the focused control. In all four pickers, assistive technology was
not told which row Enter would act on. The usual answer is an *active descendant*:
the field names the row.

```odin
current=ui.current_row(app.current, app.query.text, field=field.node)
```

The list already knows the row, whether it is described, and when it stops being
so. The application no longer finds the row's accessibility identity, or clears it
when the row is filtered out, scrolled away or the list closes. A separate call per
row would have left the clearing to the application.

### What each platform does with it

Read from the sources AccessKit C 0.23.1 is built from (`accesskit_consumer`
0.39.1, `accesskit_macos` 0.27.1, `accesskit_windows` 0.35.1,
`accesskit_atspi_common` 0.21.0).

The shared consumer handles the property, not the adapters. While the field has
focus, `focus()` returns the named row, the row's `is_focused()` is true and **the
field's is false**. An ID that is not in the tree is ignored and the field is focused
again. The row need not be inside the field.

| Host | When the row changes | Checked |
| --- | --- | --- |
| macOS | Posts `AXFocusedUIElementChanged` for the row; the view's focused element is the row | Source, and the real adapter (below) |
| Windows | Raises the UI Automation focus event for the row; `GetFocus` returns it | Source only |
| Linux | AT-SPI would move the `focused` state to the row, but Alicorn has no Linux adapter | Source only |
| Browser | `aria-activedescendant` on the mirrored field; DOM focus stays there | Chrome 159's accessibility tree has the field focused with the row as its active descendant |

`tests/ideal/search` was driven through `testui` with Alicorn's macOS host attached to
a hidden window, asking the view for `accessibilityFocusedUIElement` after each step:

| Step | macOS is told the focus is on |
| --- | --- |
| Click the field | Button "item 00" |
| Down | Button "item 01" |
| Down, 39 times | Button "item 40" |
| Type "1" | Button "item 01" |
| Type "zz", nothing matches | Text field "Search" |
| Clear the field | Button "item 00" |
| Scroll the row out of view | Text field "Search" |

### Listen for these

The table shows a cost. A picker always has a highlighted row, so on macOS and
Windows the field is reported as focused only when nothing matches. With VoiceOver,
and then with NVDA or Narrator, check:

1. Entering the field: is "Search, edit text" ever spoken, or only the first row?
2. Typing: are characters still echoed? Does dictation still reach the field?
3. Arrows: is each row spoken once, and does Alicorn's focus stay in the field?
4. Typing when the first match stays the same: is anything spoken?

If 1 or 2 fails, the next step is to name the row only after an arrow key, inside the
list, with no change to the application.

### Limits

- Lists of variable-height rows and lists that are not virtual take no current row,
  so they cannot name one.
- ARIA expects the row to be in a list box, tree or grid the field controls. Alicorn
  does not publish `aria-controls`, and the recipe's rows are buttons. Chrome accepts
  this; other browsers were not checked.
- A focused *collection* with a current item is published as an active descendant in
  the browser but not natively. That was so before this change.
