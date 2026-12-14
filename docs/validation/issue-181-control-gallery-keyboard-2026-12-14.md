# Issue #181 — Control Gallery keyboard review

Date: 2026-12-14. Revision: `f293066ab88780a34c089dc8a3f9f96dc44f0577`.

This is a maintainer verification on the current master revision. It adds
native-window keyboard evidence to the Windows and macOS capture records. It
does not count as the independent first-time-user run or a screen-reader review.

## Repository checks

The repository test runner used the documented Odin `dev-2026-12` compiler
(`709b1cf`) and AliKit `9ae03590d19689406647ed01c984af8dab7732b3`, the revision
pinned by the Control Gallery. The Gallery package completed all 23 tests
successfully, including keyboard focus, dialog Escape dismissal and focus
restoration, semantic roles, keyboard interactions, and settled-work checks.

The full `tools/test.sh` run passed its headless and package checks, including
the Gallery tests. It then stopped at the Darwin native menu-rebind smoke
because this shell had no SDL display. This is an environment limitation of
the full runner, not a Gallery test failure. The same native executable was
opened in the desktop session for the interaction check below.

## Native-window keyboard check

The Gallery was opened on macOS with its SDL_GPU/Metal renderer. Desktop input
injection produced these observed results:

| Input | Result |
| --- | --- |
| Tab | Focus moved to Gain, then Frequency, then Phase |
| Right while Gain was focused | Value changed from `0.85` to `0.86` |
| Focus appearance | The focused control changed its visual treatment, and the native accessibility tree named the focused slider |

This verifies the application event path and rendered focus treatment in a
native window. The key events were injected by the desktop automation tool; no
person typed on the physical keyboard. The run did not exercise VoiceOver.

## Disposition

The Gallery implementation, source map, reproducible capture records,
interaction tests, and native-window keyboard behavior are present. Keep #181
open for the still-missing independent setup/copy/screenshot/keyboard task and
physical keyboard and screen-reader review. Do not expand the control catalog
to close those evidence gaps.
