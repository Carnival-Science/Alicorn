# Issue #307 consumer upgrade matrix

Snapshot captured 2026-12-10 from clean upstream heads. Candidate Alicorn is
`37c625e72c3aa95cce525ab0d4672665453f3259`. This commit adds compatibility
documentation and a compile-time GPU migration fixture; there is no runtime,
renderer, host, UI, or API implementation change from `dc7041f7`.

The probes below use disposable source copies under `/private/tmp/a307-*`.
No live consumer checkout was modified. Compiler and dependency revisions are
recorded per consumer. A check is not described as a full test or native smoke.

## Upstream revisions and declarations

| Consumer | Verified upstream head | Declared Alicorn pin | Declared compiler / adjacent pins |
| --- | --- | --- | --- |
| Scratchpad | `a493aa81b213f06b36cfe9dae0f7cead8ae2fd0f` | `437203a58b93d72dfff832d45e23fbf04a7d01e7` | Current CI/docs: Odin `dev-2026-11:9a6991685`; Caliber `197cd964cc7265bc60df599a6b8562eac7c75f3a`; AliKit source snapshot `856447e2083a2261d8f5b01a8ca436142f597de5` |
| Punks | `4813c1adcfabfa65d68aa3d7954f23c12a891e27` | `3da05915bbdaed2feb1d50720a6dcc01d0405552` | README says Odin `dev-2026-11`; Caliber gitlink `4814a5161809f37d07f8456b81988013f038867a`; its AliKit tree packages are vendored (UPSTREAM revision not captured in this probe) |
| Acetate | `70c6641f58c874cc27594cf43f86cc38154fad29` | Baseline spike: `3d49b8bd8db161a9decf95a8e3e304bd13d46ba3`; candidate: `37c625e...` | Baseline official Odin `dev-2026-11-nightly:9a69916`, AccessKit `e290e5f5`; see root agent’s exact probe evidence below |
| AliKit | `9ae03590d19689406647ed01c984af8dab7732b3` | `062cbd782331280052d19d7c6edcf0e8d0ddef00` | CI uses Odin `dev-2026-11`; AccessKit `51b85cd3337a127eea4bad69522abc880df6b43e` |
| alicorn-scope | `e80d800bf2759dfb93535ec698e45f68613fad7b` | `5147a63b984fd088e238a9a32f59e0648fda2ad7` | Validation record: Odin `dev-2026-09-nightly:a2fb372`; Caliber `197cd964cc7265bc60df599a6b8562eac7c75f3a` |
| alicorn-history | `33669cbd17206ba135f68b9b91e8613770811d52` | Gitlink `1d238edb617b60af4401fa422bd06ba3e7b4cdeb` | Historical validation records mention `dev-2026-09-nightly:a2fb372`; current upstream submodule object is not fetchable from its declared Alicorn remote |
| alicorn-monitor | `f331d2290902c734e095e6a696a21b81c861cfa0` | Gitlink `900b88ed77f6a6eaace0ac01c8e77a42e6d87569` | Validation record: Odin `dev-2026-09-nightly:a2fb372`; SDL3 `3.4.16` |

The verified source heads above were fetched to isolated directories. The pinned
SDK archives used for matching checks came from the official Odin release
assets and reported `dev-2026-11-nightly:9a69916` and
`dev-2026-09-nightly:a2fb372` respectively.

## Results

| Consumer / case | Candidate build/check | Tests | Native executable / smoke | Classification |
| --- | --- | --- | --- | --- |
| Scratchpad current source | `odin check frontends/alicorn` passed against candidate with its vendored AliKit snapshot and generated theme files, Odin 2026-11 | Full `go run ./cmd/alicorn-dev test ...` passed Go packages, 13 bridge tests, and all 262 Odin frontend tests after staging the exact Caliber pin | `go run ./cmd/alicorn-dev build ...` produced a native arm64 `scratchpad-alicorn` executable and both backend libraries. No GUI smoke was attempted in this no-display environment. | Candidate source check, full test suite, and native build pass; an interactive native smoke remains unverified |
| Punks current source | `odin check punks-standalone/odin` passed against candidate using Odin 2026-11 | After building exact pinned Caliber `4814a516...`, `odin test punks-standalone/odin` passed 11/11 | `tools/build.sh` produced the native `target/debug/punks` binary. Its subsequent package staging stopped because the temporary Odin SDK path was rejected as a developer-machine LC_RPATH. Interactive smoke was not attempted. | Candidate source check, tests, and app binary build pass; package staging/GUI smoke remain unverified for stated reasons |
| Acetate host spike | Both SDL_GPU and WebGPU adapter checks passed on baseline; candidate `tools/check.sh` adapter checks passed | Not separately run | `host-spike/ruler_validation` built and printed `all checks passed` with both pin sets; C++ host link, desktop and audio smoke not run | GO for both tested adapter checks; physical/full-host acceptance remains outside this probe |
| AliKit current upstream | Candidate quick-start application type-check passed; native arm64 build produced `/private/tmp/a307-alikit-upgrade-2026-11` | Candidate `odin test command_palette` passed 12/12 using either Odin 2026-11 or 2026-12 | No GUI launch attempted | Clean real consumer upgrade succeeds against candidate without changing application source |
| AliKit current upstream against its declared pin | Same latest AliKit `command_palette_quick_start` with Alicorn `062cbd...` fails package compilation in AliKit test files: `alicorn.description_requested` is not declared (`command_palette/visual_output_test.odin`, `command_palette/pilot_test.odin`, `palette_parts/parts_test.odin`) | `odin test command_palette` also fails at these same references | Not applicable | Internal test dependency / lock drift: latest AliKit main uses a runtime helper absent from its own locked Alicorn revision. Candidate provides it. This does not establish a production app API failure; do not describe it as one. |
| alicorn-scope baseline | Exact pinned Alicorn `5147a63...` + matching official Odin `dev-2026-09-nightly:a2fb372`: `odin check .` passed; native arm64 build passed | `odin test frontend` passed 8/8 | Native build passed; runtime smoke not yet completed | Confirmed baseline works with declared versions |
| alicorn-scope candidate, before migration | Current upstream source against candidate fails `odin check .` at two compile-time GPU API migrations: old `gpu_geometry_surface(..., 0, style)` includes the retired explicit surface revision; old `gpu_surface_update_geometry(rt,id,u64_revision,segments,circles)` has one argument too many | Not run before migration; check is blocking | Not run | Supported public API break, isolated to two call sites |
| alicorn-scope candidate, after migration | In disposable copy only: constructor drops the `0` revision argument; update uses `gpu_surface_update_geometry_versioned` with `GPU_Surface_Update_Revision(app.view.timeline_revision)`. `odin check .` passes with candidate 37c and Odin 2026-12 | `odin test frontend` passes 8/8 | Native arm64 build passes. Full `--smoke` awaits adjacent backend/caliber dylibs; see exact follow-up below | Representative application upgrade is a two-call-site change and preserves the app’s explicit freshness ordering |
| alicorn-history current upstream | `odin check .` passes against candidate 37c with the checked-in source and its submodule path resolving to candidate | Not separately run | Built arm64 app; `--self-test` fails one headless case: `unbalanced container or identity scope at end_frame` | Unresolved consumer acceptance. Exact baseline comparison is unavailable because its gitlink `1d238ed...` is not fetchable from the declared `samanshaiza004/alicorn` remote (`upload-pack: not our ref`). Do not attribute this to the candidate without baseline evidence. |
| alicorn-monitor current upstream | Candidate `odin check .` fails its exhaustive `Application_Key` switch because new `.Tab_Next` and `.Tab_Previous` values are unhandled | In a disposable copy, adding both cases to the existing ignored-key group allowed a native build and `--self-test` printed `Alicorn monitor dogfood tests: PASS` | Candidate build plus app self-test passed after the two new host keys were explicitly ignored | Small host-enum source migration; pinned submodule `900b88e...` was not used in this candidate probe |

## Declared-pin baseline cross-checks

These checks use the consumer’s declared Alicorn revision and its matching
compiler, in a separate disposable copy, to distinguish pre-existing consumer
state from candidate compatibility.

| Consumer | Declared pin + compiler | Baseline check / tests | Native build | Limitation |
| --- | --- | --- | --- | --- |
| Scratchpad | Alicorn `437203a58b93d72dfff832d45e23fbf04a7d01e7`; Odin `dev-2026-11-nightly:9a69916`; AccessKit `e290e5f55da9cfb5e5622e4a9e5be3b691a7b82b` | Public frontend `odin check` passes; full `alicorn-dev test` passes Go packages, bridge tests, and 262 Odin tests | `alicorn-dev build` produces native arm64 app and backend libraries | UI smoke not attempted in this no-display environment |
| Punks | Alicorn `3da05915bbdaed2feb1d50720a6dcc01d0405552`; Odin `dev-2026-11-nightly:9a69916`; AccessKit `e290e5f...`; Caliber `4814a516...` | `odin check punks-standalone/odin` passes; 11/11 Odin tests pass | `tools/build.sh` produces `target/debug/punks` | Packaging refuses the temporary SDK’s `/private/tmp/.../vendor/wgpu/...` LC_RPATH as developer-machine path. Candidate packaging has the same SDK-path limitation. No GUI smoke attempted. |
| Scope | Alicorn `5147a63b984fd088e238a9a32f59e0648fda2ad7`; Odin `dev-2026-09-nightly:a2fb372` | `odin check .` and `odin test frontend` (8/8) pass | Native arm64 build passes | Smoke attempted, but SDL found no video display before app startup |
| Acetate | Baseline spike pin `3d49b8bd8db161a9decf95a8e3e304bd13d46ba3`; Odin `dev-2026-11-nightly:9a69916`; AccessKit `e290e5f...` | SDL_GPU and WebGPU adapter checks pass; `ruler_validation` prints `all checks passed` | Not exercised | Full C++ host link, desktop and audio smoke not run |
| AliKit | Declared Alicorn lock `062cbd782331280052d19d7c6edcf0e8d0ddef00`; Odin dev11 | Latest upstream tests fail because three test files call `alicorn.description_requested`, absent from the locked runtime | Current quick-start against lock not separately built | The latest consumer test source is ahead of its own declared Alicorn lock; candidate supports it and its 12 tests pass |
| History | Gitlink `1d238edb617b60af4401fa422bd06ba3e7b4cdeb` | Not reproducible | Not reproducible | Gitlink object is absent from local Alicorn objects and the declared remote returned `upload-pack: not our ref` |
| Monitor | Gitlink `900b88ed77f6a6eaace0ac01c8e77a42e6d87569`; Odin `dev-2026-09-nightly:a2fb372` | `odin check .` passes; `--self-test` prints `Alicorn monitor dogfood tests: PASS` | `odin build . -out:out/alicorn-monitor` passes | Baseline is good. Candidate source needs two new enum cases for `.Tab_Next` and `.Tab_Previous` in its exhaustive key switch; with both added to the ignored-key group, candidate check/build/self-test pass. |

## Reproduction commands

Commands below ran in isolated copies on macOS arm64. The Odin toolchain
paths are temporary downloaded SDKs; AccessKit collections point at the
matching candidate or pinned checkout `.deps` trees.

### Scope before and after

Baseline (from `/private/tmp/a307-scope`):

```sh
/private/tmp/odin-macos-arm64-nightly+2026-09-01/odin check . \
  -collection:alicorn=/private/tmp/a307-scope-pinned \
  -collection:accesskit=/private/tmp/a307-scope-pinned/.deps/odin-accesskit \
  -collection:accesskit_c=/private/tmp/a307-scope-pinned/.deps/accesskit/accesskit-c-0.23.1/lib/macos/arm64/static

/private/tmp/odin-macos-arm64-nightly+2026-09-01/odin test frontend \
  -collection:alicorn=/private/tmp/a307-scope-pinned \
  -collection:accesskit=/private/tmp/a307-scope-pinned/.deps/odin-accesskit \
  -collection:accesskit_c=/private/tmp/a307-scope-pinned/.deps/accesskit/accesskit-c-0.23.1/lib/macos/arm64/static
```

Candidate probe (from `/private/tmp/a307-scope-upgraded`; the original clone
remains unchanged):

```sh
/private/tmp/alicorn-307-308-sdk/odin check . \
  -collection:alicorn=/private/tmp/alicorn-307-308 \
  -collection:accesskit=/private/tmp/alicorn-307-308/.deps/odin-accesskit \
  -collection:accesskit_c=/private/tmp/alicorn-307-308/.deps/accesskit/accesskit-c-0.23.1/lib/macos/arm64/static

/private/tmp/alicorn-307-308-sdk/odin test frontend \
  -collection:alicorn=/private/tmp/alicorn-307-308 \
  -collection:accesskit=/private/tmp/alicorn-307-308/.deps/odin-accesskit \
  -collection:accesskit_c=/private/tmp/alicorn-307-308/.deps/accesskit/accesskit-c-0.23.1/lib/macos/arm64/static
```

The only `app.odin` updater diff was:

```diff
- alicorn.gpu_surface_update_geometry(rt, id, app.view.timeline_revision, segments[:], circles[:])
+ alicorn.gpu_surface_update_geometry_versioned(rt, id, alicorn.GPU_Surface_Update_Revision(app.view.timeline_revision), segments[:], circles[:])
```

The only `frontend/view.odin` constructor diff was deleting the obsolete
`0,` argument between the key and `layout_style(...)` arguments of
`gpu_geometry_surface`. No application file in the consumer’s upstream
snapshot was changed.

### AliKit and Punks commands

Representative AliKit application check/build/test used:

```sh
odin check examples/command_palette_quick_start \
  -collection:alicorn=/private/tmp/alicorn-307-308 \
  -collection:alikit=/private/tmp/alicorn-307-308-alikit \
  -collection:accesskit=/private/tmp/alicorn-307-308/.deps/odin-accesskit \
  -collection:accesskit_c=/private/tmp/alicorn-307-308/.deps/accesskit/accesskit-c-0.23.1/lib/macos/arm64/static

odin build examples/command_palette_quick_start \
  -collection:alicorn=/private/tmp/alicorn-307-308 \
  -collection:alikit=/private/tmp/alicorn-307-308-alikit \
  -collection:accesskit=/private/tmp/alicorn-307-308/.deps/odin-accesskit \
  -collection:accesskit_c=/private/tmp/alicorn-307-308/.deps/accesskit/accesskit-c-0.23.1/lib/macos/arm64/static \
  -extra-linker-flags:'-framework AppKit -framework Foundation -framework CoreFoundation -lobjc -lc++'

odin test command_palette [same collections as above]
```

The Punks candidate source check used its clean upstream source with `vendor/alicorn`
resolving to candidate 37c, its checked-in `vendor/alicorn-kit` snapshot, and
matching AccessKit collections:

```sh
odin check punks-standalone/odin \
  -collection:alicorn=vendor/alicorn \
  -collection:alikit=vendor/alicorn-kit \
  -collection:accesskit=vendor/alicorn/.deps/odin-accesskit \
  -collection:accesskit_c=vendor/alicorn/.deps/accesskit/accesskit-c-0.23.1/lib/macos/arm64/static
```

### Reproducing the Scratchpad declared-pin baseline

In a clean checkout at Scratchpad head `a493aa81...`, the matching historical
Alicorn checkout was `437203a5...`; the command below was run with the exact
AccessKit pin `e290e5f...`. All check/test/build actions were disposable and
left the consumer source unchanged.

```sh
/private/tmp/odin-macos-arm64-nightly+2026-11-03/odin check frontends/alicorn \
  -collection:alicorn=/private/tmp/a307-scratchpad-baseline-alicorn \
  -collection:alikit=third_party/alicorn-kit \
  -collection:accesskit=/private/tmp/alicorn-308/acetate-alicorn-pin/.deps/odin-accesskit \
  -collection:accesskit_c=/private/tmp/alicorn-308/acetate-alicorn-pin/.deps/accesskit/accesskit-c-0.23.1/lib/macos/arm64/static
```

The full test command is the Scratchpad command above with
`--alicorn-root /private/tmp/a307-scratchpad-baseline-alicorn`; `test` passed
all Go, bridge, and Odin suites. Replacing `test` with `build` produced
`/private/tmp/a307-scratchpad-baseline-test/out/alicorn/scratchpad-alicorn`.

### Scratchpad commands

The Scratchpad run used the exact upstream snapshot in `/private/tmp/a307-scratchpad`, with generated themes and dependency collections staged there. The command that ran its Go, bridge and Odin suites was:

```sh
ALICORN_ODIN=/private/tmp/odin-macos-arm64-nightly+2026-11-03/odin \
GOCACHE=/private/tmp/a307-go-cache \
GOMODCACHE=/private/tmp/a307-go-modcache \
GOTELEMETRY=off \
SCRATCHPAD_GO=/opt/homebrew/bin/go \
/opt/homebrew/bin/go run ./cmd/alicorn-dev test \
  --go /opt/homebrew/bin/go \
  --odin /private/tmp/odin-macos-arm64-nightly+2026-11-03/odin \
  --alicorn-root /private/tmp/alicorn-307-308 \
  --allow-alicorn-revision \
  --caliber-root /private/tmp/a307-caliber \
  --allow-caliber-revision
```

The same environment and flags with `test` replaced by `build` produced the native app and its backend libraries. The public UI package check was `odin check frontends/alicorn` from the Scratchpad root with `-collection:alicorn` pointing at candidate 37c and the staged AccessKit collections described above.

### Punks declared-pin commands

From clean Punks head `4813c1a...`, with `vendor/alicorn` at its exact
`3da0591...` pin, Caliber at `4814a516...`, and official Odin dev11:

```sh
/private/tmp/odin-macos-arm64-nightly+2026-11-03/odin check punks-standalone/odin \
  -collection:alicorn=vendor/alicorn \
  -collection:alikit=vendor/alicorn-kit \
  -collection:accesskit=vendor/alicorn/.deps/odin-accesskit \
  -collection:accesskit_c=vendor/alicorn/.deps/accesskit/accesskit-c-0.23.1/lib/macos/arm64/static

ODIN=/private/tmp/odin-macos-arm64-nightly+2026-11-03/odin sh tools/build.sh
```

The build script creates `target/debug/punks` and builds Caliber. Its final
macOS package step rejects the temporary Odin SDK’s embedded `/private/tmp`
wgpu-library `LC_RPATH`; this happens after the executable was built. For the
11-test suite, with `target/debug/libpunks_caliber.dylib` built and its directory
on the dynamic loader path:

```sh
REPO_ROOT="$PWD/vendor/alicorn"
ODIN=/private/tmp/odin-macos-arm64-nightly+2026-11-03/odin
. "$REPO_ROOT/tools/common.sh"
DYLD_LIBRARY_PATH="$PWD/target/debug" \
  alicorn_odin_with_linker_flags "$ODIN" "-Ltarget/debug" \
  test punks-standalone/odin \
  -collection:alicorn="$REPO_ROOT" \
  -collection:alikit="$PWD/vendor/alicorn-kit"
```

This passed 11/11 tests. The candidate checkout ran the same source check,
test suite, and native executable build against candidate Alicorn 37c.

### Monitor declared-pin commands

From clean Monitor head `f331d229...`, with `vendor/alicorn` at exact gitlink
`900b88ed...` and the official Odin dev09 SDK:

```sh
/private/tmp/odin-macos-arm64-nightly+2026-09-01/odin check . \
  -collection:alicorn=vendor/alicorn
mkdir -p out
/private/tmp/odin-macos-arm64-nightly+2026-09-01/odin build . \
  -out:out/alicorn-monitor \
  -collection:alicorn=vendor/alicorn
./out/alicorn-monitor --self-test
```

All three passed; self-test printed `Alicorn monitor dogfood tests: PASS`.

## Scope smoke follow-up

The candidate Scope app was built at `/private/tmp/a307-scope-out`. Its pinned
Caliber source was fetched at `197cd964...`; `cargo build --release -p caliber-ffi`
passed, and the Go shared backend built after isolating Go caches under
`/private/tmp`. The smoke was then attempted with both dylibs staged beside the executable:
`/private/tmp/a307-scope-app/alicorn-scope --smoke /private/tmp/a307-scope/testdata/smoke-trace.json`.
It did not reach app startup because SDL reported `The video driver did not add
any displays`. This execution environment has no available SDL display; the
smoke is not claimed as passed or as an application defect.

## Conclusions and limitations

- **Alicorn API compatibility is demonstrably testable at consumer call sites.**
  Scope’s GPU producer upgrade required two narrowly scoped edits; freshness
  semantics were retained through the new versioned update API.
- **Latest upstream pins are not always internally aligned.** AliKit main at
  `9ae03590...` has test files that call `description_requested`, while its
  declared Alicorn lock remains `062cbd...`, which lacks that helper. The same
  app/package compiles and the 12 command-palette tests pass against candidate
  37c with the consumer’s `dev-2026-11` compiler.
- **Not every candidate failure is an Alicorn break.** Punks candidate tests
  pass after staging its exact Caliber library; its package script rejects the
  temporary SDK RPATH. History’s `--self-test` fails, but its exact gitlink
  baseline cannot currently be fetched for attribution.
- The matrix is representative, not an exhaustive proof for all public or
  private applications. Acetate host/C++ linking and full desktop/audio smoke,
  Scratchpad and Punks interactive smoke, and History baseline parity remain
  outstanding. Scope’s native smoke was blocked before
  app startup by SDL’s missing-display condition.

## Exact-head hosted acceptance

The complete candidate at `472a3c344cb9f43b93c1c9fc8dc735b685c20c6d` completed all five push-triggered workflows successfully on 2026-12-10:

| Workflow | Result | Run |
| --- | --- | --- |
| Alicorn foundation | Passed | [48675690341](https://github.com/Carnival-Science/Alicorn/actions/runs/48675690341) |
| Alicorn foundation (macOS) | Passed | [48675690358](https://github.com/Carnival-Science/Alicorn/actions/runs/48675690358) |
| Native packaging | Passed | [48675690368](https://github.com/Carnival-Science/Alicorn/actions/runs/48675690368) |
| Consumer source distribution | Passed | [48675690622](https://github.com/Carnival-Science/Alicorn/actions/runs/48675690622) |
| Icon asset reproducibility | Passed | [48675690466](https://github.com/Carnival-Science/Alicorn/actions/runs/48675690466) |

The macOS foundation run includes successful Metal readback and retained-effects checks. The consumer source-distribution workflow passed its Linux, Windows, and macOS external-consumer jobs. These checks establish the release procedure at this exact revision; they do not remove the consumer-specific limitations recorded above, including unavailable History baseline provenance, SDL display absence for some physical smokes, and packaging restrictions caused by the temporary SDK path.

With this hosted acceptance complete, issue #307 is closed as completed. The compatibility policy and reproducible upgrade process remain the supported deliverables; universal compatibility and physical smoke coverage for every listed consumer are not claimed.

## Refresh for v0.2.5 (2026-12-13)

Scratchpad, Punks and AliKit were run again from clean clones on a MacBook Air
M1 (macOS 27.2.1) with Odin `dev-2026-12-nightly:709b1cf`, against Alicorn
`548b10463` with SDL_GPU. Acetate, Scope, History and Monitor were not run again.

| Consumer and head | Build and tests | GUI smoke | Notes |
| --- | --- | --- | --- |
| Scratchpad `a493aa8` | Go suites, bridge tests and native build pass. Frontend tests: 260 of 262 unchanged; 262 of 262 after the edit described below. | Launched on a sample workspace, rendered a file, switched sidebar tabs, moved the caret. Typing was not exercised. | Two pinned-menu tests look up rows by the `Button` role. |
| Punks `4813c1a` | Native build and 11 of 11 tests pass. | Launched and opened a second tab. No folder or audio was opened. | macOS packaging refuses the executable's Odin SDK `LC_RPATH`; it was removed by hand for the smoke. |
| AliKit `9ad5d95` | Every library package's tests pass and four quick starts build. | Command palette quick start launched and opened its palette. | Two frozen trials under `docs/research` do not pass; see below. |

**Scratchpad's two failures** start at `a6812bb0`
([#297](https://github.com/Carnival-Science/Alicorn/issues/297)), found by
bisecting from `37c625e`. Context menu rows now publish `Menu_Item` instead of
`Button`. Accepting both roles in the two lookups in
`frontends/alicorn/pinned_surface_test.odin` passes them. This is a deliberate
change and is listed in the [migration notes](../migrations/v0.2.5.md#menu-roles).

**AliKit trials.** The `command-palette` trial under
`docs/research/authoring-reliability` fails one layout assertion, identically
against `37c625e`. The `data-grid` trial beside it needs its original directory
layout and was not run.

**Packaging `LC_RPATH`.** `tools/common.sh` adds an rpath into the Odin SDK to
every macOS build made through `alicorn_odin_with_linker_flags`, and
`tools/package_macos.py` rejects it. An application that builds with that helper
and then packages, as Punks does, has to remove the rpath first. The helper
predates v0.2.4.

**Quit on `SIGTERM`.** The Scratchpad and Punks smoke builds did not quit promptly on
`SIGTERM`. `examples/01_hello` behaves the same at `v0.2.4`.

## Refresh for v0.2.7 (2026-12-23)

Seven consumers were run from clean clones on macOS 27.2.1 arm64 with Odin
`dev-2026-12`. Scope, History, Monitor, Punks, Acetate and AliKit's menu tests
were run against both `v0.2.6` and `f01e93f7`, so that older breakage is told
apart from new. Scratchpad and the rest of AliKit were run against `38e8b458`,
which differs from `f01e93f7` only in how two compatibility files import the
runtime. Consumers' declared Odin `dev-2026-11` pins were not rerun: that
compiler was not available.

| Consumer and head | Compilation | Tests | Native execution | Physical acceptance |
| --- | --- | --- | --- | --- |
| Scratchpad `f0534fe` | Native build passes | 318 frontend tests, Go and bridge suites pass | Smoke and recovery smoke pass with an isolated profile | Not done |
| AliKit `9ad5d95` | Command palette quick start builds | All 18 packages pass | Not run | Not done |
| Punks `dcf2527` | Source check passes | 11 of 11 pass | Packaging stops on the Homebrew Odin SDK `LC_RPATH`, on both revisions | Not done |
| Acetate `3336833c` | SDL_GPU and WebGPU adapter checks pass | `ruler_validation` passes | Full host not built | Not done |
| alicorn-scope `e80d800` | Fails on both revisions; passes on both after the two GPU surface call changes above | 8 of 8 pass after them | Not run | Not done |
| alicorn-monitor `f331d22` | Fails on both revisions; passes on both after adding `.Tab_Next` and `.Tab_Previous` | `--self-test` passes after them | Self-test only | Not done |
| alicorn-history `33669cb` | Builds | Self-test fails the same headless stabilization case on both revisions | Not run | Not done |

No consumer that was run fails against the candidate in a way it does not fail
against `v0.2.6`. AliKit's menu test uses `style_color_contrast_ratio`, which
compiles through the deprecated forwarder. Scratchpad's checked-in generated
themes were rewritten by its build with different line endings.
