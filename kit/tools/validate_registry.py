#!/usr/bin/env python3
"""Validate Kit's package registry and the repository dependency boundary."""

from __future__ import annotations

import argparse
import json
import posixpath
import re
import sys
from pathlib import Path, PurePosixPath
from typing import Any


EXPECTED_COMPONENT_COUNT = 16
PACKAGE_PREFIX = "alicorn:kit/"
IMPORT_RE = re.compile(
    r'^\s*import\s+(?:(?:[A-Za-z_][A-Za-z0-9_]*)\s+)?"([^"]+)"'
)


def source_imports(path: Path) -> list[tuple[int, str]]:
    imports: list[tuple[int, str]] = []
    for line_number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        match = IMPORT_RE.match(line)
        if match:
            imports.append((line_number, match.group(1)))
    return imports


def _as_paths(value: Any) -> list[str]:
    if value is None:
        return []
    if isinstance(value, str):
        return [value]
    if isinstance(value, list) and all(isinstance(item, str) for item in value):
        return value
    return []


def _safe_manifest_path(value: str) -> bool:
    path = PurePosixPath(value)
    return bool(value) and not path.is_absolute() and ".." not in path.parts


def _package_name(package: str) -> str | None:
    if not package.startswith(PACKAGE_PREFIX):
        return None
    name = package[len(PACKAGE_PREFIX) :]
    if not re.fullmatch(r"[a-z][a-z0-9_]*", name):
        return None
    return name


def audit_registry(repo_root: Path) -> tuple[dict[str, Any] | None, list[str]]:
    repo_root = repo_root.resolve()
    kit_root = repo_root / "kit"
    manifest_path = kit_root / "components.json"
    errors: list[str] = []
    try:
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        return None, [f"cannot read {manifest_path}: {exc}"]

    if manifest.get("schema") != 1:
        errors.append("schema must be 1")
    if "alicorn" in manifest or "accesskit_binding" in manifest:
        errors.append("registry must not pin Alicorn or its own AccessKit dependency")

    components = manifest.get("components")
    supporting = manifest.get("supportingPackages")
    if not isinstance(components, list) or not isinstance(supporting, list):
        return manifest, errors + ["components and supportingPackages must be arrays"]
    if len(components) != EXPECTED_COMPONENT_COUNT:
        errors.append(
            f"expected {EXPECTED_COMPONENT_COUNT} catalog components, found {len(components)}"
        )

    policy = manifest.get("dependencyPolicy")
    if not isinstance(policy, dict):
        errors.append("dependencyPolicy must define the checked dependency layers")
        policy = {}
    allowed_alicorn = set(_as_paths(policy.get("allowedAlicornImports")))
    if allowed_alicorn != {"alicorn:runtime", "alicorn:ui"}:
        errors.append(
            "dependencyPolicy.allowedAlicornImports must be exactly alicorn:runtime and alicorn:ui"
        )

    entries = components + supporting
    entry_by_package: dict[str, dict[str, Any]] = {}
    ids: set[str] = set()
    package_names: set[str] = set()
    source_by_entry: dict[str, list[str]] = {}

    for entry in entries:
        if not isinstance(entry, dict):
            errors.append("every registry entry must be an object")
            continue
        entry_id = entry.get("id")
        if not isinstance(entry_id, str) or not entry_id:
            errors.append("every registry entry needs a non-empty id")
            entry_id = "<unknown>"
        elif entry_id in ids:
            errors.append(f"duplicate registry id: {entry_id}")
        ids.add(entry_id)

        package = entry.get("package")
        package_name = _package_name(package) if isinstance(package, str) else None
        if package_name is None:
            errors.append(f"{entry_id}: package must use {PACKAGE_PREFIX}<package_name>")
            continue
        if package in entry_by_package:
            errors.append(f"duplicate package entry: {package}")
        entry_by_package[package] = entry
        package_names.add(package_name)

        source_paths = _as_paths(entry.get("source"))
        if not source_paths:
            errors.append(f"{entry_id}: source must list at least one Odin file")
        source_by_entry[package] = source_paths

        referenced: list[str] = []
        for field in ("source", "tests", "partExamples"):
            referenced.extend(_as_paths(entry.get(field)))
        for field in ("example", "capture"):
            referenced.extend(_as_paths(entry.get(field)))
        for relative in referenced:
            if not _safe_manifest_path(relative):
                errors.append(f"{entry_id}: unsafe registry path: {relative}")
                continue
            target = kit_root / PurePosixPath(relative)
            if not target.is_file():
                errors.append(f"{entry_id}: declared file is missing: {relative}")

        package_dir = kit_root / package_name
        if not package_dir.is_dir():
            errors.append(f"{entry_id}: package directory is missing: {package_name}")

    # Inspect every production file in each catalogued package, not only the
    # paths currently listed in the manifest. That way a new file cannot
    # bypass the dependency contract by being omitted from `source`.
    registered_sources_by_package: dict[str, set[str]] = {
        package_name: set() for package_name in package_names
    }
    for source_paths in source_by_entry.values():
        for relative in source_paths:
            parts = PurePosixPath(relative).parts
            if parts and parts[0] in registered_sources_by_package:
                registered_sources_by_package[parts[0]].add(relative)

    for package, entry in entry_by_package.items():
        package_name = _package_name(package)
        assert package_name is not None
        package_dir = kit_root / package_name
        production_files = sorted(
            path
            for path in package_dir.rglob("*.odin")
            if not path.name.endswith("_test.odin")
        )
        listed_sources = registered_sources_by_package.get(package_name, set())
        actual_source_paths = {path.relative_to(kit_root).as_posix() for path in production_files}
        for relative in sorted(actual_source_paths - listed_sources):
            errors.append(f"{package_name}: production source is absent from registry source: {relative}")
        for relative in sorted(listed_sources - actual_source_paths):
            if (kit_root / PurePosixPath(relative)).is_file():
                errors.append(f"{package_name}: registry source is outside its package: {relative}")

        actual_dependencies: set[str] = set()
        for path in production_files:
            relative = path.relative_to(kit_root).as_posix()
            source_text = path.read_text(encoding="utf-8")
            for line_number, imported in source_imports(path):
                if imported.startswith("alikit:"):
                    errors.append(
                        f"{relative}:{line_number}: obsolete import collection '{imported}'"
                    )
                elif imported.startswith("alicorn:"):
                    actual_dependencies.add(imported)
                    if imported.startswith(PACKAGE_PREFIX):
                        if _package_name(imported) is None:
                            errors.append(
                                f"{relative}:{line_number}: invalid Kit package import '{imported}'"
                            )
                        elif imported not in entry_by_package:
                            errors.append(
                                f"{relative}:{line_number}: unknown Kit dependency '{imported}'"
                            )
                    elif imported not in allowed_alicorn:
                        errors.append(
                            f"{relative}:{line_number}: unsupported Alicorn import '{imported}'"
                        )
                elif imported.startswith("core:"):
                    pass
                else:
                    errors.append(
                        f"{relative}:{line_number}: unsupported import bypasses the public dependency boundary: '{imported}'"
                    )
            if re.search(r"^\s*foreign\s+import\b", source_text, re.M):
                errors.append(f"{relative}: Kit packages may not link native libraries directly")
            if re.search(r"^\s*#load(?:_directory)?\b", source_text, re.M):
                errors.append(f"{relative}: Kit packages may not load source outside their public imports")

        declared = entry.get("dependencies", [])
        if not isinstance(declared, list) or not all(isinstance(item, str) for item in declared):
            errors.append(f"{entry.get('id', package_name)}: dependencies must be an array of import paths")
            declared = []
        declared_set = set(declared)
        if len(declared_set) != len(declared):
            errors.append(f"{entry.get('id', package_name)}: dependencies contains duplicates")
        for imported in sorted(actual_dependencies - declared_set):
            errors.append(f"{entry.get('id', package_name)}: source imports undeclared dependency '{imported}'")
        for imported in sorted(declared_set - actual_dependencies):
            errors.append(f"{entry.get('id', package_name)}: declares unused direct dependency '{imported}'")

    # The packages that contain only reusable behavior must stay graphics-free.
    pure_packages = _as_paths(policy.get("pureBehaviorPackages"))
    if not pure_packages:
        errors.append("dependencyPolicy.pureBehaviorPackages must not be empty")
    for package in pure_packages:
        entry = entry_by_package.get(package)
        if entry is None:
            errors.append(f"pure behavior package is not registered: {package}")
            continue
        for relative in source_by_entry.get(package, []):
            path = kit_root / PurePosixPath(relative)
            if not path.is_file():
                continue
            for line_number, imported in source_imports(path):
                if imported.startswith("alicorn:") or imported.startswith("alikit:"):
                    errors.append(
                        f"{relative}:{line_number}: pure behavior package imports '{imported}'"
                    )
            if re.search(r"^\s*foreign\s+import\b", path.read_text(encoding="utf-8"), re.M):
                errors.append(f"{relative}: pure behavior package declares a foreign library")

    # Copy recipes must represent the complete transitive source closure and
    # rewrite every imported Kit package to a local sibling package.
    component_packages = {entry.get("package") for entry in components if isinstance(entry, dict)}
    for entry in components:
        if not isinstance(entry, dict):
            continue
        entry_id = entry.get("id", "<unknown>")
        package = entry.get("package")
        # The website's build needs a page and a picture for each component.
        slug = str(entry.get("page", "")).strip("/")
        for needed in (
            f"kit/website/src/content/docs/{slug}.mdx",
            f"kit/docs/research/authoring-reliability/references/{entry_id}.svg",
        ):
            if not (repo_root / needed).is_file():
                errors.append(f"{entry_id}: the website needs {needed}")
        recipe = entry.get("copy")
        if not isinstance(recipe, dict):
            errors.append(f"{entry_id}: every component needs a copy recipe")
            continue
        if recipe.get("collectionRequired") is not False:
            errors.append(f"{entry_id}: copied sources must not require an Alicorn Kit collection")

        recipe_sources = _as_paths(recipe.get("sources"))
        if not recipe_sources:
            errors.append(f"{entry_id}: copy.sources must not be empty")
        if len(set(recipe_sources)) != len(recipe_sources):
            errors.append(f"{entry_id}: copy.sources contains duplicate files")
        for relative in recipe_sources:
            if not _safe_manifest_path(relative):
                errors.append(f"{entry_id}: unsafe copy source path: {relative}")
            elif not (kit_root / PurePosixPath(relative)).is_file():
                errors.append(f"{entry_id}: copy source is missing: {relative}")

        expected_sources: set[str] = set()
        pending = [package]
        visited: set[str] = set()
        while pending:
            current = pending.pop()
            if current in visited:
                continue
            visited.add(current)
            dependency_entry = entry_by_package.get(current)
            if dependency_entry is None:
                errors.append(f"{entry_id}: copy closure reaches unregistered package '{current}'")
                continue
            current_sources = source_by_entry.get(current, [])
            expected_sources.update(current_sources)
            for relative in current_sources:
                path = kit_root / PurePosixPath(relative)
                if not path.is_file():
                    continue
                for _, imported in source_imports(path):
                    if imported.startswith(PACKAGE_PREFIX):
                        pending.append(imported)

        actual_source_set = set(recipe_sources)
        for relative in sorted(expected_sources - actual_source_set):
            errors.append(f"{entry_id}: copy recipe omits transitive source '{relative}'")
        for relative in sorted(actual_source_set - expected_sources):
            errors.append(f"{entry_id}: copy recipe includes unrelated source '{relative}'")

        rewrites = recipe.get("importRewrites", {})
        if not isinstance(rewrites, dict) or not all(
            isinstance(key, str) and isinstance(value, str)
            for key, value in rewrites.items()
        ):
            errors.append(f"{entry_id}: copy.importRewrites must be an object of strings")
            rewrites = {}

        actual_rewrites: dict[str, str] = {}
        for relative in recipe_sources:
            path = kit_root / PurePosixPath(relative)
            if not path.is_file():
                continue
            source_package = PurePosixPath(relative).parts[0]
            for _, imported in source_imports(path):
                if not imported.startswith(PACKAGE_PREFIX):
                    continue
                dependency_name = _package_name(imported)
                if dependency_name is None:
                    continue
                expected_rewrite = posixpath.relpath(dependency_name, source_package)
                if expected_rewrite == ".":
                    expected_rewrite = "./"
                actual_rewrites[imported] = expected_rewrite

        if set(rewrites) != set(actual_rewrites):
            for imported in sorted(set(actual_rewrites) - set(rewrites)):
                errors.append(f"{entry_id}: copy recipe does not rewrite '{imported}'")
            for imported in sorted(set(rewrites) - set(actual_rewrites)):
                errors.append(f"{entry_id}: copy recipe declares unused rewrite '{imported}'")
        for imported, expected_rewrite in actual_rewrites.items():
            if rewrites.get(imported) != expected_rewrite:
                errors.append(
                    f"{entry_id}: rewrite for '{imported}' must be '{expected_rewrite}'"
                )

    # The unified repository must preserve the old package boundary in code:
    # framework implementation packages may not acquire Kit imports.
    forbidden_roots = _as_paths(policy.get("forbiddenKitDependents"))
    if not forbidden_roots:
        errors.append("dependencyPolicy.forbiddenKitDependents must not be empty")
    for relative_root in forbidden_roots:
        if not _safe_manifest_path(relative_root):
            errors.append(f"unsafe forbidden dependency root: {relative_root}")
            continue
        source_root = repo_root / PurePosixPath(relative_root)
        if not source_root.is_dir():
            errors.append(f"forbidden dependency root is missing: {relative_root}")
            continue
        for path in sorted(source_root.rglob("*.odin")):
            relative = path.relative_to(repo_root).as_posix()
            for line_number, imported in source_imports(path):
                if imported.startswith(PACKAGE_PREFIX) or imported.startswith("alikit:"):
                    errors.append(
                        f"{relative}:{line_number}: {relative_root} must not depend on Kit ('{imported}')"
                    )

    # Catch a newly added public package that has not been registered.
    catalogued_directories = package_names
    for directory in sorted(kit_root.iterdir()):
        if not directory.is_dir() or directory.name.startswith("."):
            continue
        if directory.name in catalogued_directories:
            continue
        if any(directory.glob("*.odin")):
            errors.append(f"unregistered Kit package directory contains Odin source: {directory.name}")

    return manifest, errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--root",
        type=Path,
        help="Alicorn repository root (defaults to the checkout containing this script)",
    )
    args = parser.parse_args()
    repo_root = args.root or Path(__file__).resolve().parents[2]
    manifest, errors = audit_registry(repo_root)
    if errors:
        print("Kit registry validation failed:", file=sys.stderr)
        for error in errors:
            print(f"  - {error}", file=sys.stderr)
        return 1
    assert manifest is not None
    print(
        f"Kit registry: {len(manifest['components'])}/{EXPECTED_COMPONENT_COUNT} components, "
        f"{len(manifest['supportingPackages'])} supporting packages"
    )
    print("Dependency layering: PASS")
    print(f"Copy recipes: {EXPECTED_COMPONENT_COUNT}/{EXPECTED_COMPONENT_COUNT} complete")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
