#!/usr/bin/env python3
"""Create a build-only Odin AccessKit binding that imports the macOS dylib."""

from __future__ import annotations

import argparse
import pathlib
import shutil
import sys
import tempfile


STATIC_IMPORTS = '''when ODIN_OS == .Windows {
	foreign import accesskit "accesskit_c:accesskit.lib"
} else {
	foreign import accesskit "accesskit_c:libaccesskit.a"
}'''

SHARED_MACOS_IMPORTS = '''when ODIN_OS == .Windows {
	foreign import accesskit "accesskit_c:accesskit.lib"
} else {
	when ODIN_OS == .Darwin {
		foreign import accesskit "accesskit_c:libaccesskit.dylib"
	} else {
		foreign import accesskit "accesskit_c:libaccesskit.a"
	}
}'''

MARKER = ".alicorn-generated-odin-accesskit-shared"


def patch_binding(source_root: pathlib.Path, output_root: pathlib.Path) -> pathlib.Path:
    source_root = source_root.resolve(strict=True)
    source_package = source_root / "accesskit"
    source_file = source_package / "accesskit.odin"
    if not source_file.is_file():
        raise ValueError(f"Pinned AccessKit binding is missing: {source_file}")

    repo_root = pathlib.Path(__file__).resolve().parents[1]
    allowed_root = (repo_root / "out").resolve()
    output_root = output_root.resolve()
    try:
        output_root.relative_to(allowed_root)
    except ValueError as error:
        raise ValueError(f"Generated binding output must stay under {allowed_root}") from error
    if output_root == allowed_root or output_root == source_root or source_root in output_root.parents:
        raise ValueError("Generated binding output overlaps a protected source directory")

    if output_root.exists() and not (output_root / MARKER).is_file():
        raise ValueError(f"Refusing to replace an unmarked output directory: {output_root}")

    source = source_file.read_text(encoding="utf-8")
    if source.count(STATIC_IMPORTS) != 1:
        raise ValueError("Pinned AccessKit import block changed; refusing to patch an unknown binding")
    patched = source.replace(STATIC_IMPORTS, SHARED_MACOS_IMPORTS, 1)

    output_root.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=f".{output_root.name}.stage-", dir=output_root.parent) as stage_name:
        stage = pathlib.Path(stage_name)
        shutil.copytree(source_package, stage / "accesskit")
        (stage / "accesskit" / "accesskit.odin").write_text(patched, encoding="utf-8", newline="\n")
        (stage / MARKER).write_text("generated from the pinned odin-accesskit checkout\n", encoding="utf-8")
        if output_root.exists():
            shutil.rmtree(output_root)
        pathlib.Path(stage).replace(output_root)
    return output_root


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-root", type=pathlib.Path, required=True)
    parser.add_argument("--output-root", type=pathlib.Path, required=True)
    args = parser.parse_args()
    print(patch_binding(args.source_root, args.output_root))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError) as error:
        print(f"patch_odin_accesskit_shared: {error}", file=sys.stderr)
        raise SystemExit(1)
