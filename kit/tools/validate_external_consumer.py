#!/usr/bin/env python3
"""Type-check Kit package and source-copy consumers from outside the checkout."""

from __future__ import annotations

import argparse
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path, PurePosixPath
from typing import Any

from validate_registry import audit_registry


PACKAGE_PREFIX = "alicorn:kit/"


def _resolve_odin(value: str) -> str:
    candidate = Path(value).expanduser()
    if candidate.is_file():
        return str(candidate.resolve())
    found = shutil.which(value)
    if found:
        return found
    raise RuntimeError(f"Odin compiler not found: {value}")


def _collection_args(repo_root: Path, binding_root: Path) -> list[str]:
    # accesskit and accesskit_c are Alicorn's lower-level native dependency.
    # The Kit copy check never supplies a second Alicorn/Kit package collection.
    return [
        f"-collection:alicorn={repo_root}",
        f"-collection:accesskit={binding_root}",
        f"-collection:accesskit_c={binding_root}",
    ]


def _copy_recipe_sources(
    kit_root: Path,
    destination_root: Path,
    recipe: dict[str, Any],
    label: str,
) -> list[Path]:
    vendor_root = destination_root / "vendor"
    copied: list[Path] = []
    for relative in recipe["sources"]:
        source = kit_root / PurePosixPath(relative)
        destination = vendor_root / PurePosixPath(relative)
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, destination)
        copied.append(destination)

    rewrites = recipe.get("importRewrites", {})
    for path in copied:
        contents = path.read_text(encoding="utf-8")
        for imported, local_path in rewrites.items():
            quoted_import = f'"{imported}"'
            if quoted_import in contents:
                contents = contents.replace(quoted_import, f'"{local_path}"')
        if '"alicorn:kit/' in contents or '"alikit:' in contents:
            raise RuntimeError(f"{label}: copied source retains a Kit collection import: {path}")
        path.write_text(contents, encoding="utf-8")
    return copied


def _run_check(
    odin: str,
    package: str,
    working_directory: Path,
    collections: list[str],
    *,
    no_entry_point: bool = False,
    label: str,
) -> None:
    command = [odin, "check", package]
    if no_entry_point:
        command.append("-no-entry-point")
    command.extend(collections)
    print(f"check {label}")
    result = subprocess.run(command, cwd=working_directory, text=True)
    if result.returncode:
        raise RuntimeError(f"Odin check failed for {label} (exit {result.returncode})")


def _stage_combined_copy_consumer(
    kit_root: Path,
    fixture_root: Path,
    consumer_root: Path,
    manifest: dict[str, Any],
) -> Path:
    path2 = consumer_root / "path2_copy"
    shutil.copytree(fixture_root / "path2_copy", path2)

    all_sources: dict[str, Path] = {}
    all_rewrites: dict[str, str] = {}
    for component in manifest["components"]:
        recipe = component["copy"]
        for relative in recipe["sources"]:
            source = kit_root / PurePosixPath(relative)
            previous = all_sources.get(relative)
            if previous is not None and previous.read_bytes() != source.read_bytes():
                raise RuntimeError(f"conflicting source bytes for copy recipe file: {relative}")
            all_sources[relative] = source
        for imported, local_path in recipe.get("importRewrites", {}).items():
            previous = all_rewrites.get(imported)
            if previous is not None and previous != local_path:
                raise RuntimeError(f"conflicting copy rewrites for {imported}")
            all_rewrites[imported] = local_path

    combined_recipe = {
        "sources": sorted(all_sources),
        "importRewrites": all_rewrites,
    }
    _copy_recipe_sources(kit_root, path2, combined_recipe, "combined copy consumer")
    return path2


def _validate_isolated_recipes(
    odin: str,
    repo_root: Path,
    kit_root: Path,
    binding_root: Path,
    staging_root: Path,
    manifest: dict[str, Any],
) -> None:
    collections = _collection_args(repo_root, binding_root)
    components = manifest["components"]
    for component in components:
        package_name = component["package"][len(PACKAGE_PREFIX) :]
        case_root = staging_root / "isolated_recipes" / component["id"]
        case_root.mkdir(parents=True)
        _copy_recipe_sources(kit_root, case_root, component["copy"], component["id"])
        _run_check(
            odin,
            f"vendor/{package_name}",
            case_root,
            collections,
            no_entry_point=True,
            label=f"copy recipe {component['id']}",
        )
        print(f"  {component['id']}: PASS")
    print(f"Isolated copy recipes: {len(components)}/{len(components)} PASS")


def _verify_binding_pin(repo_root: Path) -> Path:
    pin_path = repo_root / "dependencies" / "odin-accesskit.json"
    binding_root = repo_root / ".deps" / "odin-accesskit"
    if not pin_path.is_file() or not (binding_root / "accesskit" / "accesskit.odin").is_file():
        raise RuntimeError(
            "Alicorn's pinned AccessKit binding is missing; prepare it with the repository bootstrap first."
        )
    pin = json.loads(pin_path.read_text(encoding="utf-8"))
    expected = pin.get("commit")
    result = subprocess.run(
        ["git", "-C", str(binding_root), "rev-parse", "HEAD"],
        check=False,
        text=True,
        capture_output=True,
    )
    actual = result.stdout.strip() if result.returncode == 0 else ""
    if not expected or actual != expected:
        raise RuntimeError(
            f"AccessKit binding must match Alicorn's pin ({expected}); found {actual or 'no checkout'}."
        )
    return binding_root


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--odin", default="odin", help="Odin compiler executable or path")
    parser.add_argument("--root", type=Path, help="Alicorn repository root")
    parser.add_argument(
        "--consumer-root",
        type=Path,
        help="Keep generated external consumers here (directory must not already exist)",
    )
    args = parser.parse_args()

    repo_root = (args.root or Path(__file__).resolve().parents[2]).resolve()
    kit_root = repo_root / "kit"
    manifest, errors = audit_registry(repo_root)
    if errors or manifest is None:
        print("Kit registry validation failed:", file=sys.stderr)
        for error in errors:
            print(f"  - {error}", file=sys.stderr)
        return 1

    try:
        odin = _resolve_odin(args.odin)
        binding_root = _verify_binding_pin(repo_root)
        if args.consumer_root:
            staging_root = args.consumer_root.expanduser().resolve()
            if staging_root.exists():
                raise RuntimeError(
                    f"consumer root already exists; choose a new path: {staging_root}"
                )
            staging_root.mkdir(parents=True)
            temporary = None
        else:
            temporary = tempfile.TemporaryDirectory(prefix="alicorn-kit-consumer-")
            staging_root = Path(temporary.name)

        try:
            _validate_isolated_recipes(
                odin,
                repo_root,
                kit_root,
                binding_root,
                staging_root,
                manifest,
            )

            fixtures = kit_root / "tests" / "external_consumer"
            path1 = staging_root / "path1_packages"
            shutil.copytree(fixtures / "path1_packages", path1)
            collections = _collection_args(repo_root, binding_root)
            _run_check(
                odin,
                str(path1),
                staging_root,
                collections,
                label="external consumer using alicorn:kit imports",
            )

            path2 = _stage_combined_copy_consumer(
                kit_root,
                fixtures,
                staging_root,
                manifest,
            )
            _run_check(
                odin,
                str(path2),
                staging_root,
                collections,
                label="external consumer using copied Kit sources",
            )
        finally:
            if temporary is not None:
                temporary.cleanup()

    except (OSError, RuntimeError, json.JSONDecodeError) as exc:
        print(f"External consumer validation failed: {exc}", file=sys.stderr)
        return 1

    print("External consumer validation passed.")
    print(f"  copied component recipes: {len(manifest['components'])}/{len(manifest['components'])}")
    print("  Alicorn package collection: one")
    print("  Kit package collection for copied consumer: none")
    print("  checks ran from a temporary directory outside the checkout")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
