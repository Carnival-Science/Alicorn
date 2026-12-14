# Issue #308, trial 3, attempt 1 (interrupted)

> Superseded by [attempt 2](../README.md). Kept unchanged apart from its links.

**Date:** 2026-12-13. **Status: interrupted, no verdict.** Both authors were cut
off by an account usage limit after about 11 minutes. Neither finished the
first version and neither received the maintenance request. #308 and #261 stay
open.

This trial asks whether the onboarding and remediation work teaches patterns that
transfer. The product, **Kiln Desk**, is new, and it needs the same abilities as
the Cueboard trials in different shapes: a menu on every row instead of one, undo
after removal, and explicit native and browser targets.

## Protocol

- Candidate: the reduced consumer archive built from
  `0df715135f60a4c79778289415ced8bbbb431517`, SHA-256
  `5a342b7bec1d502f1f6090cd3fb417fbd2c764b6a97c170f2afc1bf6d4acf549`. Rebuild it
  with `python3 tools/package_consumer_source.py --revision 0df71513 --output FILE`.
- Odin `dev-2026-12` (`709b1cf`), Apple Silicon, macOS 27.2.
- Two fresh Codex processes (`gpt-6.2-sol`, medium effort) with identical prompts,
  no user configuration, no repository history and no shared session. Each could
  write only in its own folder, which held the archive, [the brief](task.md),
  [the environment notes](../environment.md) and [a starter component](../starter/kiln_status.odin).
- The sandbox cannot open windows, so [a small service](../checks/service.py) ran each
  author's finished build in a real Cocoa window or in Chrome with WebGPU and
  returned logs and captures. It never built, edited or advised.
- [The acceptance tests](../evaluation/acceptance_test.odin) were written, shown to
  fail an empty app on all seven tests, and [checksummed](frozen.sha256) before
  either author started. They target the maintained brief.
- The evaluator is a coding agent that also wrote this round of documentation
  changes. The authors are agents, not human newcomers.

Their transcripts show no read outside the trial folder, and every vendored file
still matched its manifest hash.

## What the interrupted work shows

| | Author A | Author B |
| --- | --- | --- |
| Own tests | 4/4 | 5/5 |
| Native window ran | Yes | Yes |
| Chromium ran, with no exceptions | Yes | Yes |
| Composed text input | Passed | Passed |
| Per-row menu, dismissal, focus return | Passed | Passed |
| Late, bounded archive; no idle work | Passed | Passed |
| `NOTES.md` | Not written | Not written |

The last three behaviors are frozen tests that the first brief already required.
The other four frozen tests failed for both, and **those failures are not scored**:
they depend on the maintenance request, which neither author saw, or on the
evaluator problem below. Full output is in [`attempt-1/logs`](logs/).

Compared with trial 2, whose two submissions failed on menu placement or roles,
clipped text and browser lifetime, neither author here opened a menu inside the
ordinary root, both kept `App` in package storage with paired start and stop, and
both asserted visible glyphs in their own tests. Neither hit an Alicorn hard
error. Their failed commands were ordinary Odin compile errors, their own edit
scripts, and the sandbox. That is encouraging and incomplete: two partial runs
are not acceptance.

### Problems to look at

1. **Following the browser's appearance takes hand-written JavaScript.** Both
   authors independently exported a procedure from Wasm and wrote page script to
   read `prefers-color-scheme` and text size. `host/web` has no handling for
   either, and the guide does not say so. Decide whether the browser host should
   observe them, as the native host does, or whether the docs should show the
   bridge.
2. **Wrapped button text went unnoticed.** Author B's "Up" button draws a second,
   truncated line ([capture](captures/b-chromium.png)). The author's
   tests passed and the capture was available.

## Protocol faults

- The brief allowed any control for Cone. Both authors reasonably used a Select,
  which publishes no options while closed, but the frozen test and the Home/End
  request assume the options are on screen.
- A login shell put a Node.js wrapper first on `PATH`, and it tried to install a
  runtime from inside the sandbox.
- Two long agent runs shared one account's usage window.

## Before the next attempt

Start again from empty folders with fresh authors; do not finish these. Append
this sentence to the Cone item in `task.md`, leave the acceptance tests as they
are, and record new checksums: *"All three options stay on screen."* Put a plain
Node.js first on `PATH`, and run the authors one at a time with enough allowance
for both stages.

## Captures

- [Author A, native SDL_GPU/Metal](captures/a-native.png)
- [Author A, Chromium WebGPU](captures/a-chromium-light.png)
- [Author B, Chromium WebGPU](captures/b-chromium.png)
