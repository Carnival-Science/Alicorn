# External consumer fixture

Templates for `kit/tools/validate_external_consumer.ps1`, which verifies that
Kit packages work from an application outside the Alicorn source tree.

The harness copies these templates into a generated directory under the system
temporary directory, performs the source copy, builds both applications, and
runs their native smokes. The templates themselves use only public Odin
packages.

## Path 1: `path1_packages`

Imports complete packages through the same `alicorn` collection as Alicorn UI:

- `alicorn:kit/dialog`
- `alicorn:kit/menu`
- `alicorn:kit/radio_group`
- `alicorn:kit/progress`
- `alicorn:kit/notices`
- `alicorn:kit/selection`

`main.odin` composes a dialog containing a parts-composed radio group and an
anchored Menu popup, plus a progress part, a runtime toast, and an author-owned
selection strip built directly on `alicorn:kit/selection`.

Build:

```powershell
odin build path1_packages `
    -collection:alicorn=<alicorn-checkout> `
    -out:bin/external_consumer_path1.exe
```

The harness adds Alicorn's AccessKit compiler arguments for the native host.

## Path 2: `path2_copy`

Consumes the source closures for all 14 catalog components. The harness copies
the `sources` listed by each component's `copy` recipe in `components.json`
into sibling packages under `path2_copy/vendor/`, then applies the declared
`importRewrites`. `Copy_Package_Proof` references public component types so
Odin compiles every copied package. The app also composes copied Radio Group
parts and a copied Menu popup. The app maps only the `alicorn` collection for
its UI and runtime, and receives the AccessKit compiler arguments described above:

```powershell
odin build path2_copy -collection:alicorn=<alicorn> -out:bin/external_consumer_path2.exe
```

The manifest recipe includes every Kit dependency needed by the copied
source. Copying a component file alone may not compile; keep its full declared
source closure together.

## Smoke assertions

Both applications run with `--smoke`. The harness asserts:

- exit code 0;
- the application's `idle true` line;
- the native host's `SDL application PASS`;
- no stabilization-limit hits and no repeated rebuild loop (one first-frame
  rebuild is allowed when a runtime toast is posted after the first frame).
