# Matched authoring task

## User request given to both conditions

Build a complete, copyable Odin component for an **Event Filter Bar** in an
activity viewer. It has four independently selectable categories: Open (12
events), Warnings (3), Failures (2), and Trace (0, unavailable). Open and
Failures begin checked. Users toggle an enabled category by pointer or Space;
Tab follows the visible option order. Trace is disabled and never changes.

The component owns no hidden application state: the app owns option data,
checked values, and stable `u64` keys. Publish one named Group with a concise
summary and named Checkbox children with Checked/Disabled states and correct
actions. Reordering the source options must preserve their semantic IDs and
retained identities. Do not claim Radio semantics or arrow-key navigation.

Visual acceptance: a compact, warm paper-and-ink filter panel; checked state
must remain visible without color alone; focus and disabled states must be
clear; no horizontal overflow at 320 logical pixels or text scale 1.5. The
component should use typed Checkbox recipe/theme styling. Native review checks
the actual window at desktop and compact sizes. `testui` covers pointer,
keyboard, disabled, semantic state/action parity, reorder, compact layout and
settled idle.

Seed a regression by deriving semantic IDs from the current option index.
Demonstrate that the reorder test fails, then use stable option keys and show
the complete suite passing. Record the exact compiler and Alicorn revision.

## Conditions

- **A — existing documentation:** `docs/recipes.md`,
  `docs/component-authoring.md`, `docs/layout.md`, `docs/reference.md`, the
  Control Gallery, and the complete custom-component examples. No skill file
  is supplied as the entry point.
- **B — improved skill:** the same materials, reached through
  `.agents/skills/alicorn-odin-ui/SKILL.md` and its source map.

Both tasks use the same author, compiler, repository revision, task text,
acceptance checks, and available tools. Report first compile/test outcomes,
behavioral assertions, authored lines, correction cycles, source/document
lookups, tool calls, and wall time. This is a single-author sequential trial,
not an independent or blinded model study; the author knows the codebase and
the conditions cannot be fully isolated. Treat results as diagnostic evidence,
not a population claim.
