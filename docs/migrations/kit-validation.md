# Kit integration measurements

The integration starts at Alicorn `b39559eb` and imports AliKit
`c73dd495` with history and the original license in `kit/LICENSE`.
The Gallery previously pinned `9ae03590`. The results below use
`a8189bad` on Apple silicon with Odin dev-2026-12. The [migration guide](kit-consolidation.md)
covers the single collection and import changes.

| Measurement | Original | Integrated |
| --- | ---: | ---: |
| Compressed consumer archive, bytes | 4,691,712 | 4,977,074 |
| Extracted files, bytes | 20,541,841 | 21,729,790 |
| Native Hello executable, bytes | 7,848,664 | 7,848,680 |
| Hello build, seconds | 124.70 | 34.09 |

Each Hello build ran once with `./tools/build.sh examples/01_hello -o:speed`.
Concurrent builds competed for CPU during the first run. These samples
establish successful builds only. Binary size differs by 16 bytes. Neither
Hello imports Kit. The earlier distribution omitted the separate Kit checkout.

## Reproduction

Run in a clean checkout with the native prerequisites installed.

```sh
./tools/test.sh
python3 kit/tools/validate_registry.py
sh kit/tools/validate_external_consumer.sh
python3 tools/package_consumer_source.py --output /tmp/alicorn.tar.gz
dest=$(mktemp -d)
tar -xzf /tmp/alicorn.tar.gz -C "$dest"
python3 tools/verify_consumer_archive.py --root "$dest/alicorn"
python3 tools/test_kit_archive.py --root "$dest/alicorn"
```

The full suite exited successfully, including 21 Kit test targets and
31 example builds. The registry covered 14 components and five supporting
packages. Both external consumer fixtures and all 14 isolated copies passed
Odin checks. The extracted archive passed verification of 733 files, 21 test
targets and the independent import fixture. Native dependencies were cached.
The browser showcase passed Odin's js_wasm32 check. A browser link and
physical interaction session remain outstanding.

## Independent authoring

Three fresh agents used the extracted archive and public examples. The sample
browser used Segmented and a canvas waveform. The custom treatment used Radio
Group. The file browser combined Tree View, Table, Menu and Dialog. These
were small static prototypes. Each agent hit the same setup issue because the
trial supplied a manual AccessKit collection mapping with the wrong name.
Use the shipped build helper to obtain the bindings automatically.

```sh
sh /path/to/alicorn/tools/build_consumer.sh --app /path/to/app
```

The sample browser and radio treatment compiled with that helper. The file
browser required fixes to Odin array storage, string assembly, switch syntax
and a layout argument before it compiled. No native accessibility, visual
parity or production readiness conclusions follow from these builds.

## Downstream and interaction audit

The local Punks trial started at `91faacf`. All four vendored Odin files
matched the original `856447e2` sources. The trial switched the Alicorn
submodule to `a8189bad`, removed the second collection and snapshot, and
exercised 108 Rust tests and 11 frontend tests. macOS package verification
passed after selecting static WebGPU linkage to avoid an SDK search path.
The macOS bundle's measured minimum was 27.2. Screenshot parity and a
clean-machine launch remain open. Publish the Alicorn revision before
publishing a downstream pin.

The segmented control, radio group, sidebar, data grid and icon picker now
consume keyboard events with the runtime's automatic interaction update.
Their 49 focused tests passed. Scoped event consumption is recorded by
`interaction_event_next`. Keep explicit update requests for programmatic
changes outside interaction, including asynchronous and after-frame work.
Further focus, program, canvas and multi-window changes require component
interaction evidence.
