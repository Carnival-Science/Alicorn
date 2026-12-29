#!/usr/bin/env python3
"""Verify an extracted Alicorn consumer archive using only its own files."""

from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import re
import sys


IMPORT = re.compile(r'^import\s+(?:[A-Za-z_][A-Za-z0-9_]*\s+)?"([^"]+)"', re.MULTILINE)
SHA256 = re.compile(r"^[0-9a-f]{64}$")
MANIFEST_NAME = "CONSUMER-DISTRIBUTION.json"


def verify(root: pathlib.Path) -> int:
    root = root.resolve(strict=True)
    manifest_path = root / MANIFEST_NAME
    if not manifest_path.is_file():
        raise ValueError(f"missing {MANIFEST_NAME} in {root}")
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    if manifest.get("schema") != 1 or manifest.get("distribution") != "alicorn-consumer-source":
        raise ValueError("unsupported consumer distribution manifest")

    entries: dict[str, dict[str, object]] = {}
    for entry in manifest.get("files", []):
        path = entry.get("path")
        if not isinstance(path, str) or not path or pathlib.PurePosixPath(path).is_absolute():
            raise ValueError(f"invalid manifest path: {path!r}")
        if ".." in pathlib.PurePosixPath(path).parts:
            raise ValueError(f"manifest path escapes the archive: {path}")
        if path == MANIFEST_NAME or path in entries:
            raise ValueError(f"duplicate or reserved manifest path: {path}")
        if not isinstance(entry.get("bytes"), int) or not SHA256.fullmatch(str(entry.get("sha256", ""))):
            raise ValueError(f"invalid size or SHA-256 for {path}")
        entries[path] = entry

    actual_paths = {
        path.relative_to(root).as_posix()
        for path in root.rglob("*")
        if path.is_file() and path != manifest_path
    }
    if actual_paths != set(entries):
        missing = sorted(set(entries) - actual_paths)
        unlisted = sorted(actual_paths - set(entries))
        raise ValueError(f"manifest file set mismatch; missing={missing}, unlisted={unlisted}")

    for relative, entry in entries.items():
        data = (root / pathlib.PurePosixPath(relative)).read_bytes()
        if len(data) != entry["bytes"]:
            raise ValueError(f"size mismatch for {relative}")
        if hashlib.sha256(data).hexdigest() != entry["sha256"]:
            raise ValueError(f"SHA-256 mismatch for {relative}")

    kit = manifest.get("selection", {}).get("optionalPackages", {}).get("kit")
    if not isinstance(kit, dict) or kit.get("included") is not True:
        raise ValueError("manifest does not declare the optional Kit packages")
    if kit.get("applicationOptIn") is not True or kit.get("collection") != "alicorn":
        raise ValueError("Kit must be opt-in through the single alicorn collection")
    if kit.get("importPrefix") != "alicorn:kit/":
        raise ValueError("manifest has an unexpected Kit import prefix")
    for key in ("registry", "license", "documentation"):
        relative = kit.get(key)
        if not isinstance(relative, str) or relative not in entries:
            raise ValueError(f"Kit manifest entry {key!r} is missing from the archive")
    packages = kit.get("packageDirectories")
    if not isinstance(packages, list) or not packages:
        raise ValueError("Kit manifest has no package directories")
    for package in packages:
        if not isinstance(package, str) or not package.startswith("kit/"):
            raise ValueError(f"invalid Kit package path: {package!r}")
        if not any(path.startswith(package + "/") and path.endswith(".odin") for path in entries):
            raise ValueError(f"Kit package source is missing: {package}")

    excluded = ("kit/benchmarks/", "kit/docs/research/", "kit/website/")
    unexpected = [path for path in entries if path.startswith(excluded)]
    if unexpected:
        raise ValueError(f"maintainer-only Kit content is present: {unexpected}")

    packages_in_archive = {
        pathlib.PurePosixPath(path).parent.as_posix()
        for path in entries
        if path.endswith(".odin")
    }
    missing_imports: list[str] = []
    stale_imports: list[str] = []
    for relative in sorted(path for path in entries if path.endswith(".odin")):
        source = (root / pathlib.PurePosixPath(relative)).read_text(encoding="utf-8")
        for imported in IMPORT.findall(source):
            if imported.startswith("alikit:"):
                stale_imports.append(f"{relative}: {imported}")
            elif imported.startswith("alicorn:"):
                target = imported.removeprefix("alicorn:")
                if target not in packages_in_archive:
                    missing_imports.append(f"{relative}: {imported}")
    if stale_imports:
        raise ValueError("separate AliKit imports remain: " + "; ".join(stale_imports))
    if missing_imports:
        raise ValueError("public imports have no archived package: " + "; ".join(missing_imports))

    print(
        f"PASS: verified {len(entries)} files at revision "
        f"{manifest.get('sourceRevision', 'unknown')}; "
        f"{len(packages)} optional Kit packages are available through alicorn:"
    )
    return len(entries)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=pathlib.Path, default=pathlib.Path(__file__).resolve().parents[1])
    args = parser.parse_args()
    try:
        verify(args.root)
    except (OSError, ValueError, json.JSONDecodeError) as error:
        print(f"verify_consumer_archive: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
