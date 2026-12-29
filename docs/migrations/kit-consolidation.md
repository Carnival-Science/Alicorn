# Move from a separate AliKit checkout

AliKit now ships with Alicorn under `kit/`. Its packages remain optional source
components, but they use the same repository revision and Odin collection as
the UI and runtime. Use this guide when an application currently vendors or
checks out Alicorn and AliKit separately. It covers the repository
consolidation; apply any independent API migration required by the Alicorn
revision you adopt.

## Update imports

The package name stays the same. Change the collection prefix from `alikit:`
to `alicorn:kit/`:

```odin
import tree "alicorn:kit/tree_view"
import palette "alicorn:kit/command_palette"
```

For example, change:

```odin
import tree "alikit:tree_view"
```

to:

```odin
import tree "alicorn:kit/tree_view"
```

Keep the package alias and the rest of the source unchanged unless the adopted
component revision has its own documented API changes. If you copied a
component into application-owned packages and already rewrote its imports to
those local packages, keep that copy and its local edits.

## Use one source root

Keep the Alicorn checkout or source archive under one directory, such as
`vendor/alicorn`. Remove the separate AliKit collection from direct Odin
commands:

```sh
# Before
odin build . \
  -collection:alicorn=vendor/alicorn \
  -collection:alikit=vendor/alicorn-kit

# After
odin build . -collection:alicorn=vendor/alicorn
```

The repository helpers already provide the `alicorn` collection when building
an external application from its directory:

```sh
./vendor/alicorn/tools/check.sh .
./vendor/alicorn/tools/build.sh . --release
./vendor/alicorn/tools/test.sh .
```

On Windows PowerShell, use `check.ps1`, `build.ps1`, and `test.ps1` with the
same application target. If your build system calls Odin directly, pass the
single `alicorn` collection as above or consume Alicorn's
[build contract](../build-contract.md).

## Remove the second dependency pin

Update your application to one Alicorn revision that contains both the core
packages and `kit/`. Remove the AliKit repository checkout, its separate
revision pin, and any AliKit bootstrap or collection arguments after checking
for local patches. Keep a copy of modified vendor files long enough to compare
them with their upstream counterparts; do not replace a customized component
with the integrated package without reviewing that diff.

If the application already uses only copied component source, it does not need
to import `alicorn:kit/...`. Keep it as application code and update it only when
you choose to take changes from the integrated package. The catalog's registry
records package dependencies and complete copy recipes:
[`kit/components.json`](../../kit/components.json).

## Check the result

Search the application build configuration and source for `alikit:`,
`-collection:alikit`, the separate AliKit path, and AliKit bootstrap commands.
For each live package import, confirm it now points to `alicorn:kit/...` and
the build supplies only the `alicorn` collection.

Then run the application's checks and tests. Also verify one application that
imports only `alicorn:ui` still builds without using a Kit package; Kit is
opt-in at the source level. For component-specific setup, examples, behavior,
and copy instructions, use the [AliKit catalog](../../kit/docs/components.md)
and its [registry](../../kit/components.json).
