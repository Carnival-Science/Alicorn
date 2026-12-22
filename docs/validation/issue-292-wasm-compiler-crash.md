# Issue #292: WASM compiler crash

Date: 2026-12-22. Windows 10 (22H2, build 19045.6466), AMD Ryzen 5 7600X,
15,527 MiB RAM. This record covers the P0 WASM compiler crash named in
[issue #292](https://github.com/Carnival-Science/Alicorn/issues/292) and
originally requested by the founder. The in-repository workaround is commit
[`5cbb003`](https://github.com/Carnival-Science/Alicorn/commit/5cbb003eb44cc807d18dc0e5aeabaeea8ec6d4ab).

## Crash

Commit [`67fe72f`](https://github.com/Carnival-Science/Alicorn/commit/67fe72fb1347f3d28165ff5525f51697074c208a)
added `stale_other_differences` to `runtime/stale_description.odin`, which
called `core:reflect.equal` on two `any` values. The Linux CI jobs on the
official Odin `dev-2026-12` compiler (`dev-2026-12-nightly:709b1cf`) then
aborted while compiling the `js_wasm32` target:

| Workflow run | Failed step | Build command |
| --- | --- | --- |
| [WebGPU feasibility (browser) 51168177167](https://github.com/Carnival-Science/Alicorn/actions/runs/51168177167) | `chromium-headless`: Build the browser `js_wasm32` fixture | `sh examples/15_webgpu_feasibility/build.sh --web-only` |
| [WebGPU feasibility (Linux) 51168177414](https://github.com/Carnival-Science/Alicorn/actions/runs/51168177414) | `linux-x64-lavapipe`: Compile the shared Alicorn UI package for browser WASM | `sh tools/check_web_ui_package.sh --odin "$ALICORN_ODIN"` |

Both logs end with:

```text
LLVM ERROR: Do not know how to promote this operator's result!
Aborted (core dumped)
Process completed with exit code 134.
```

The Linux `issue248-webgpu-native` job in the same run passed. The macOS runs
`51168177407` and `51168177259` were cancelled waiting for hosted runners; they
did not report this crash.

## Diagnosis

`core:reflect.equal` pulls all reflection comparison cases into the generated
module. On `js_wasm32`, `reflect::equal` and `reflect::as_f64` emit scalar
half-precision comparisons even though the application only compares ordinary
values:

- `reflect::equal`: 6 scalar `fcmp oeq half` instructions in its `complex32`
  and `quaternion64` cases.
- `reflect::as_f64`: 4 scalar `fcmp oeq half` instructions from its `f16`
  conversion/switch path.

The LLVM WASM backend has no scalar `half` comparison support. SelectionDAG
legalization reaches `llvm_unreachable("Do not know how to promote this
operator's result!")`, aborting the compiler.

I compared the generated LLVM IR with the official Odin `dev-2026-12` Windows
archive using:

```powershell
odin build tests/fixtures/web_ui_package -collection:alicorn=. `
  -target:js_wasm32 -build-mode:llvm-ir -out:<dir>
```

| Revision | `fcmp ... half` instructions | `half` tokens |
| --- | ---: | ---: |
| `67fe72f~1` (last good parent) | 0 | 39 |
| `67fe72f` (before fix) | 10 | 79 |
| `5cbb003` (after fix) | 0 | 53 |

The minimal source reproduction is a call to `reflect.equal`, which emits 11
`fcmp ... half` instructions on both the pinned `dev-2026-12` compiler and the
installed `dev-2026-11-nightly:08539cd` compiler:

```odin
package main

import "core:reflect"

S :: struct { x: f16 }

main :: proc() {
	a, b: S
	_ = reflect.equal(any(&a), any(&b))
}
```

The official Windows `dev-2026-12` archive (`odin report`: Backend
`LLVM 22.1.8`) does not abort on the old or minimal source, but emits the same
unsupported `fcmp ... half` IR; the fatal abort was observed with the official
Linux x64 `dev-2026-12` archive in CI. Direct `f16`, `complex32`, or
`quaternion64` comparison in user code did not emit `fcmp ... half` in the
standalone IR check; the reflection call path did.

Upstream report:
[odin-lang/Odin#8950](https://github.com/odin-lang/Odin/issues/8950).

## Fix / workaround

[`5cbb003`](https://github.com/Carnival-Science/Alicorn/commit/5cbb003eb44cc807d18dc0e5aeabaeea8ec6d4ab)
replaced the `reflect.equal` call in `stale_other_differences` with comparison
of the already rendered `fmt.tprintf("%s = %v", ...)` strings:

```odin
before = fmt.tprintf("%s = %v", field.name, old_value)
after = fmt.tprintf("%s = %v", field.name, new_value)
if before != after { return }
```

That leaves zero `fcmp ... half` instructions in the browser module (the same
as the parent of `67fe72f`) and keeps native behavior unchanged. The change is
diagnostic-only: it compares the values as the stale report prints them.

The post-fix CI runs on `5cbb003` passed the affected workflows:

- [WebGPU feasibility (browser) 51180043133](https://github.com/Carnival-Science/Alicorn/actions/runs/51180043133)
- [WebGPU feasibility (Linux) 51180043400](https://github.com/Carnival-Science/Alicorn/actions/runs/51180043400)
- [Alicorn foundation 51180043030](https://github.com/Carnival-Science/Alicorn/actions/runs/51180043030)
- [Icon asset reproducibility 51180043377](https://github.com/Carnival-Science/Alicorn/actions/runs/51180043377)

The later [browser run 51184762076](https://github.com/Carnival-Science/Alicorn/actions/runs/51184762076)
at `6331857` built the WASM fixture successfully; its failure was later in the
browser runtime (`The browser failed to request a WebGPU adapter`), not a
compiler crash.

## Local validation

Toolchains:

- Official Windows x64 archive
  `odin-windows-amd64-dev-2026-12.zip`, SHA-256
  `d2eb99e47200927217e45a7be8de807178bf635111ff43041795290fa2ddaea8`,
  `odin version` `dev-2026-12-nightly:709b1cf`, LLVM 22.1.8.
- Installed `C:\odin\odin.exe`: `dev-2026-11-nightly:08539cd`.

With the official `dev-2026-12` compiler:

- `tools/check_web_ui_package.ps1 -Odin <dev-2026-12>` — PASS; built
  `web_ui_package.wasm` and the `portable`, `start_init`, and `stack_local`
  lifetime variants.
- `examples/15_webgpu_feasibility` browser build with
  `-define:FEASIBILITY_TEST_WEB_CANVAS_PRESENTER=true` — PASS.
- `examples/17_browser_webgpu_ui/build.ps1` — PASS.
- `examples/19_browser_alikit_showcase/build.ps1` — PASS using the locked
  AliKit source.
- `examples/21_portable_lifetime` browser build — PASS.

With the installed `dev-2026-11` compiler, the same package check, examples
15/17/19/21 browser builds, and the `web_text_editing`, `web_keyboard`,
`web_appearance`, `web_wake_policy`, and `web_lifetime` fixtures passed.

Native suite: `tools/test.ps1 -Odin <dev-2026-12>` — PASS (exit 0; AccessKit
contracts, foundation tests, runtime/UI/example packages, native host tests,
and native restoration/window smokes).

## Limits

- The fatal abort was not reproduced locally on Windows; it was captured from
  the Linux x64 CI compiler logs. Local reproduction is the LLVM IR artifact
  (`fcmp ... half`) and the same pre-fix/fixed IR deltas.
- This investigation validates compilation only. It does not rerun browser
  WebGPU pixel/readback behavior.
- The upstream Odin issue is open; `5cbb003` is the Alicorn-side workaround.
