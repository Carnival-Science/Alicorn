# Telling other build systems what Alicorn needs

Run 2026-12-28 on macOS arm64, with Windows and Linux in CI. Alicorn `23e9f9d9`
with the change described here, Punks `ada6010`, Scratchpad `5438b83`, AliKit
`c73dd49`, [`ob`](https://github.com/y9san9/ob) `ba99913`.

## Question

An application should be able to use Alicorn from any build system. What must
Alicorn tell that build system, and does telling it let applications delete code?

## Decisions

| | Decision |
| --- | --- |
| Build contract: `tools/build --print-config` | **GO.** Shipped for macOS, Linux and Windows. |
| Shared AccessKit cache: `ALICORN_CACHE_DIR` | **GO**, opt-in. |
| Shared wgpu-native cache | **NO-GO** for now; [design below](#wgpu-native). |
| `ob` integration example in this repository | **NO-GO.** It works, but teaches nothing the contract page does not. |

## What applications do today

Each application rebuilt what Alicorn's scripts already knew.

| Knowledge | Punks | Scratchpad (`cmd/alicorn-dev`) | AliKit |
| --- | --- | --- | --- |
| AccessKit download, collections, linker flags | `build.sh` 13–37, `build.ps1` 13–21 | `accesskit.go` | `test.ps1` 14–23, 36–40 |
| `WGPU_SHARED` and why | `build.sh` 37, `build.ps1` 74–76 | `main.go` 758–763 | |
| Where wgpu-native is, and its name | `build.sh` 63–65 | `main.go` 765–820 | |
| `SDL3.dll` | `build.ps1` 46–53 | `main.go` 249–253, 685–693 | `test.ps1` 25–34 |
| `vcruntime140.dll` | missing | `windows_runtime.go` 13–61 | |
| Notices | macOS: seven options; Windows: none | `package.go` 535–600 | |

Punks sourced Alicorn's internal shell functions because there was no other way:
it needs `-extra-linker-flags` for its own library, Odin accepts that flag once,
and `tools/build.sh` failed with "Previous flag set".

Two premises were checked:

- **The Rust conflict is real.** Example 16 with `-define:WGPU_SHARED=false` fails
  to link: `duplicate symbol '_rust_eh_personality'`. The shared library avoids it.
- **#308 is not about builds.** It is the authoring trial.

## What shipped

`--print-config` prints compiler arguments, libraries with hashes, notices and
versions as JSON ([contract](../build-contract.md)). One procedure composes Odin's
arguments. It either runs Odin or prints them, so the two cannot drift, and
`tools/test_build_config.py` records what `build`, `test` and `check` pass and
compares. The same test builds and starts an application in each renderer from the
JSON alone.

It also merges an application's linker flags with Alicorn's.

## What applications can delete

Measured by changing copies. None of these changes was pushed.

| | Deleted | Added | Evidence |
| --- | ---: | ---: | --- |
| Punks `build.sh` | 44 | 17 | Built, packaged, rebuilt offline. |
| Punks `build.ps1` | 61 | 19 | Not run: no Windows machine. |
| Scratchpad, code | 482 | 129 | Built on macOS, where its whole test command passes; type-checks for all three. `package` not run. |
| Scratchpad, tests | 240 | 1 | Remaining tests pass. |
| AliKit, two scripts | about 55 | about 16 | Counted, not changed. |

The deletion fixed defects too. On this Mac, Punks could not build a package
before: it looked for wgpu-native under `/opt/homebrew/bin`, and with that worked
around, the packager rejected the development search path. Its Windows folder ships
neither `vcruntime140.dll` nor any notice; the contract lists both.

The contract test also found that no WebGPU application compiled from the consumer
archive: it left out `host/sdl3/run_device_removal_test.odin`, which `run.odin` calls.
The WebGPU default later renamed the file, and the archive has it.

Scratchpad keeps its pinned SDL build, its Rust crate notices and its Linux package.
Alicorn supplies none of those.

## Three ways to build

macOS arm64, SDL and Odin installed, one run each. Times include reading the
contract, which takes 1.8 s.

| | `tools/build` | Contract + 5 lines of Python | `ob` |
| --- | ---: | ---: | ---: |
| Hello | 5.0 s | 4.8 s | 5.4 s (6.7 s first) |
| AliKit `dialog_quick_start` | 7.0 s | 5.8 s | 6.3 s |
| Punks frontend alone | | | 7.1 s |
| Punks, with Cargo and packaging | | 13.0 s; 10.2 s offline | |
| Commands from a clean checkout | 1 | 1 | 1 |
| Tools beyond Odin and SDL | none | Python here | none |
| Lines about Alicorn | 0 | 5 | 45, once |
| Lines for one platform | 0 | the script's name | 3 |
| Own compiler arguments | yes | yes | yes |
| Missing compiler | names it and the option | same message | same message |

- **First preparation** downloads 67 MB; it took 6 s here. No later build downloads.
- **`ob` is a template, not a package manager.** It is an Odin program copied into
  the application. As published, `./ob build` exits 0 when Odin fails; the prototype
  corrects that. Passing arguments as one string splits paths at spaces.
- **Pinning is the same for all three.** Alicorn's checkout pins the rest. To upgrade,
  change the checkout.

For Punks the contract suits a Cargo `xtask` as well as a script. `punks-cli`
checks with no Odin on `PATH`.

## Cache

This Mac held 13 `.deps` directories, about 3.4 GB; each current one is about
75 MB, of which 67 MB is the archive. With `ALICORN_CACHE_DIR`:

| Check | Result |
| --- | --- |
| Two checkouts prepared at once, empty cache | both succeed; one 74 MB copy |
| Build with no network | succeeds |
| Library damaged by one byte | repaired from the verified archive |
| Relative path | refused |

It stays opt-in: a default outside the checkout would leave files that deleting the
checkout does not remove. Two checkouts that both start empty may each download.

### wgpu-native

`vendor:wgpu` finds the library relative to its own source, inside the Odin
installation. That is already one copy per compiler. Sharing it further means giving
Alicorn an Odin collection that shadows `vendor:wgpu`, or an overlay of the SDK, and
either would have to follow Odin's binding.

If it becomes necessary: key the entry by version, platform and patch set; publish it
by rename as AccessKit is; and print the overlay through `odin.root` and
`compilerArguments`, which every reader already uses. **Reopen** when Odin's bundled
version and Alicorn's differ on a supported platform, or if #619 in wgpu-native ships.

## The v0.3.0 guarantees

| Guarantee | Status |
| --- | --- |
| Hello runs through one command after documented prerequisites | Met. |
| Applications do not manage AccessKit or WebGPU linker conflicts | Met. |
| Native dependencies are pinned and verified | **Partly.** AccessKit is checked at every use. wgpu-native is checked at every use on Windows, but only when installed on macOS and Linux. SDL's version is checked, not its hash. |
| Prepared builds work offline | Met; checked on macOS. |
| Applications supply their own collections, arguments and build systems | Met. Linker flags were the gap. |
| Consumers can reuse cached dependencies | Met for AccessKit. |
| Integrations do not depend on undocumented scripts | Met by Alicorn. Punks, Scratchpad and AliKit still do until they adopt the contract. |
| Packages contain every required dependency and notice | **Partly.** `--build-config` adds every file the contract lists. `tools/package` alone still omits the Odin, Runa and font notices. No package gets the Rust crates' notices from Alicorn, and Linux has no package format. |
| No additional project-management tool is mandatory | Met. |

## Where it ran

| | Evidence |
| --- | --- |
| macOS arm64 | Everything above. |
| Linux x86_64 (CI) | Contract test with SDL_GPU; archive consumer; offline rebuild. WebGPU was skipped: that machine has no shared wgpu-native. |
| Windows x86_64 (CI) | Contract test in both renderers. |
| macOS x86_64 | Not run. |

## Not tested

Whether a fresh coding agent can integrate Alicorn from the public pages alone. The
[earlier experiment](headless-agent-evaluation.md) is the method to repeat: give
three agents an application with its own build system and only the consumer archive,
and classify each difficulty before adding anything for it.
