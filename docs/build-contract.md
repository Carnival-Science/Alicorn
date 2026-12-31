# Build Alicorn from another build system

Your application chooses its own build system. Alicorn tells it what an Alicorn
program needs: compiler arguments, the libraries to ship and the notices to ship
with them. Print it as JSON:

```sh
./vendor/alicorn/tools/build.sh --print-config
```

```powershell
./vendor/alicorn/tools/build.ps1 -PrintConfig
```

The answer is for WebGPU, the default renderer. Add `--sdl-gpu` (`-Renderer SDL_GPU`)
for an SDL_GPU application, or pass `-define:ALICORN_RENDERER=sdl_gpu` with your own
arguments. The command prepares pinned
dependencies exactly as a build does, and does not compile your application.
Standard output carries only the JSON. Messages go to standard error; if anything
is missing the command fails and prints no JSON.

If you do not have a build system of your own, you do not need this. Use
[`tools/build`](consumer.md#build-an-external-application), which passes the same
arguments.

## Use it

Pass each entry of `odin.compilerArguments` as one argument, then add your package
and `-out`. Do not join them into a command line: paths may contain spaces.

```text
odin build PACKAGE <compilerArguments...> -out:FILE
odin test  PACKAGE <compilerArguments...> -out:FILE
odin check PACKAGE <checkArguments...>
```

Before you start or ship the program on Windows, copy every `runtimeFiles` entry
beside the executable under its `name`. On macOS and Linux a development build
finds the libraries where they are installed. Ship every `licenses` entry.

An SDL3 you built yourself on macOS usually names itself through `@rpath`. Set
`PKG_CONFIG_PATH` to its `lib/pkgconfig` directory, and set
`ALICORN_SDL_LINK_FLAGS` to `-L<prefix>/lib -Wl,-rpath,<prefix>/lib` so that a
development build finds it.

**Your own arguments** go in the request, after the options:

```sh
./vendor/alicorn/tools/build.sh --print-config --release \
  -collection:mylib=/src/mylib -define:FEATURE=true \
  "-extra-linker-flags:-L/src/target/release"
```

Odin accepts `-extra-linker-flags` once, so Alicorn merges yours with its own and
puts yours first. `tools/build`, `run` and `test` do the same. Odin passes these
flags through a shell: quote a path of yours that contains a space.

A Rust `xtask`:

```rust
use std::process::Command;

let output = Command::new("vendor/alicorn/tools/build.sh")
    .args(["--print-config", "--release"])
    .stderr(std::process::Stdio::inherit())
    .output()?;
anyhow::ensure!(output.status.success(), "Alicorn's build requirements are not met");
let config: serde_json::Value = serde_json::from_slice(&output.stdout)?;
let arguments = config["odin"]["compilerArguments"].as_array().unwrap();
let status = Command::new(config["odin"]["executable"].as_str().unwrap())
    .args(["build", "frontend", "-out:target/release/app"])
    .args(arguments.iter().map(|argument| argument.as_str().unwrap()))
    .status()?;
```

The crate that does this is the only one that needs Odin. The rest of a Cargo
workspace still builds without it.

## Fields

| Field | Meaning |
| --- | --- |
| `schemaVersion` | `1`. A change that could break a reader raises it; new fields do not. |
| `target`, `renderer` | `macos-arm64`, `macos-x86_64`, `linux-x86_64` or `windows-x86_64`; `sdl_gpu` or `webgpu`. |
| `alicorn.root`, `alicorn.revision` | This checkout, and its commit. The revision is null for source copied without its `.git`. |
| `odin.executable`, `odin.root`, `odin.version` | The compiler to run, its SDK, and what it reports. |
| `odin.compilerArguments` | Everything for `odin build`, `run` and `test`. |
| `odin.checkArguments` | The subset `odin check` accepts: collections and defines. |
| `odin.collections`, `odin.defines`, `odin.linkerFlags` | The same values by name, for an editor or a tool that assembles its own command. |
| `runtimeFiles[]` | `component`, `name` beside the executable, `source`, `sha256`. |
| `licenses[]` | `component`, a file `name` unique in the list, `source`. |
| `dependencies[]` | `name`, `version`, `linkage`; WebGPU builds also record wgpu-native `supplier` and `sourceRevision`. |
| `wgpuNative` | WebGPU builds: `supplier` (`official` or `alicorn-overlay`), `variant`, `release`, `upstreamTag`, `sourceRevision`, applied `patches[]` (`file`, `sha256`), `binary`, `binarySha256`, `archive` (`url`, `sha256`), and `licenses[]`. `null` for SDL_GPU builds. |

Paths are absolute and belong to this machine: request the document in each build
and do not commit it. A null `source` means that the file is required and was not
found here; a warning says where Alicorn looked. Stop a release build on it.

The notices cover what every Alicorn application links, embeds or ships. Add
these yourself:

- the Rust crates inside AccessKit, which its release does not list
  (Alicorn's wgpu-native package carries its complete crate notices in
  `wgpu-native-THIRD-PARTY-NOTICES.md` and `wgpu-native-notices.json`);
- Twemoji, if you import `alicorn:emoji`: ship `LICENSE-GRAPHICS` and
  `LICENSE-BUILD` from `assets/fonts/emoji`;
- your application's own dependencies.

## Package a macOS application

Give the document to the packager in place of the individual library and license
options:

```sh
./vendor/alicorn/tools/build.sh --print-config > build/alicorn.json
python3 vendor/alicorn/tools/package_macos.py --build-config build/alicorn.json \
  --linkage shared --executable build/app --metadata package.json --output dist/app
```

It copies the libraries and notices, and replaces the development search paths.
Options that you also pass take precedence.

A Windows application that links SDL3 statically uses the
[native-link recipe](native-link-recipe.md) instead.

## Share downloads between checkouts

Alicorn keeps AccessKit in its own `.deps`, about 74 MiB for each checkout. Set
`ALICORN_CACHE_DIR` to an absolute directory to keep one copy for all of them:

```sh
export ALICORN_CACHE_DIR="$HOME/Library/Caches/alicorn"   # or any directory
```

Every use verifies the pinned checksums. Entries are named by version or commit,
so checkouts at different Alicorn revisions can build at the same time, and none
changes what another uses. Once an entry exists, builds that need it work offline.
Alicorn deletes nothing from it; remove the directory to start again.

WebGPU builds resolve wgpu-native from the checked-in
`dependencies/wgpu-native-dist.json` manifest and cache the verified archive and
package under `.deps/wgpu-native` (or `ALICORN_CACHE_DIR/wgpu-native`), staging
it into Odin's `vendor/wgpu/lib` path. Selection is deterministic: the official
release is used when the manifest capability gate says it contains the required
fixes, otherwise the pinned Alicorn overlay archive is downloaded and verified
by archive and binary SHA-256. No Rust, Cargo or LLVM is needed. With a
populated cache or installed vendor library, rebuilds work offline; set
`ALICORN_OFFLINE=1` to make network access fail explicitly. `--print-config`
reports the selected supplier, source revision, applied patches, binary SHA-256
and complete notice list under `wgpuNative`.
