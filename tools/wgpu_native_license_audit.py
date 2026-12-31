#!/usr/bin/env python3
"""Audit a packaged wgpu-native notice inventory against the distribution manifest.

The package manifest records the notices copied into the application. The
distribution manifest declares which notice files the selected supplier,
variant and platform must ship. Official releases and Alicorn overlay builds
have different inventories, so this audit derives the expected packaged notice
names from the selected manifest entry instead of hard-coding one supplier's
file list.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import pathlib
import sys


PACKAGED_PREFIX = "wgpu-native-"


def sha256(path: pathlib.Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def packaged_notice_name(manifest_reference: str) -> str:
    """Map a manifest license path such as ``licenses/LICENSE-MIT.txt`` to its bundle name."""
    leaf = pathlib.Path(manifest_reference).name
    if not leaf or manifest_reference.startswith("/") or ".." in pathlib.Path(manifest_reference).parts:
        raise ValueError(f"Invalid wgpu-native license reference: {manifest_reference!r}")
    return PACKAGED_PREFIX + leaf


def selected_entry(manifest: dict, platform: str) -> tuple[str, str, dict]:
    """Apply the same deterministic supplier gate as the build resolvers."""
    resolution = manifest["resolution"]
    required = resolution["requiredCapabilities"]
    official = manifest["official"]
    official_capable = all(official["capabilities"].get(capability) is True for capability in required)
    if official_capable:
        supplier = "official"
        variant = "official"
        entry = official["platforms"][platform]
    else:
        supplier = "alicorn-overlay"
        variant = resolution["preferredVariant"]
        entry = manifest["variants"][variant]["platforms"][platform]
    if entry.get("status") != "published":
        raise ValueError(f"Selected wgpu-native entry {supplier}/{variant}/{platform} is not published")
    if not entry.get("licenses"):
        raise ValueError(f"Selected wgpu-native entry {supplier}/{variant}/{platform} declares no licenses")
    return supplier, variant, entry


def manifest_path_from_environment(explicit: pathlib.Path | None = None) -> pathlib.Path:
    if explicit is not None:
        return explicit
    override = os.environ.get("ALICORN_WGPU_NATIVE_MANIFEST")
    if override:
        return pathlib.Path(override)
    return pathlib.Path(__file__).resolve().parents[1] / "dependencies" / "wgpu-native-dist.json"


def audit_package(
    package_manifest_path: pathlib.Path,
    base_directory: pathlib.Path,
    platform: str,
    distribution_manifest_path: pathlib.Path | None = None,
) -> dict:
    manifest_path = manifest_path_from_environment(distribution_manifest_path)
    distribution = json.loads(manifest_path.read_text(encoding="utf-8-sig"))
    supplier, variant, entry = selected_entry(distribution, platform)
    expected = {packaged_notice_name(reference) for reference in entry["licenses"]}

    package_manifest_path = package_manifest_path.resolve(strict=True)
    package_manifest = json.loads(package_manifest_path.read_text(encoding="utf-8-sig"))
    wgpu = (package_manifest.get("host") or {}).get("wgpuNative")
    if not isinstance(wgpu, dict):
        raise ValueError("Package manifest has no host.wgpuNative provenance entry")
    if wgpu.get("supplier") != supplier:
        raise ValueError(
            f"Package wgpu-native supplier {wgpu.get('supplier')!r} does not match manifest selection {supplier!r}"
        )
    if wgpu.get("variant") != variant:
        raise ValueError(
            f"Package wgpu-native variant {wgpu.get('variant')!r} does not match manifest selection {variant!r}"
        )
    licenses = wgpu.get("licenses")
    if not isinstance(licenses, list):
        raise ValueError("Package wgpuNative entry has no licenses array")
    actual = [pathlib.Path(item.get("path", "")).name for item in licenses if isinstance(item, dict)]
    if len(actual) != len(licenses) or len(actual) != len(expected) or set(actual) != expected:
        raise ValueError(
            "Package wgpu-native license notices do not match the manifest's declared references: "
            f"expected {sorted(expected)}, found {sorted(actual)}"
        )

    base_root = base_directory.resolve(strict=True)
    if not base_root.is_dir():
        raise ValueError(f"Package base directory is not a directory: {base_root}")
    for item in licenses:
        relative = pathlib.Path(item["path"])
        if relative.is_absolute() or ".." in relative.parts:
            raise ValueError(f"Packaged wgpu-native notice escapes the package: {item['path']}")
        notice = (base_root / relative).resolve()
        try:
            notice.relative_to(base_root)
        except ValueError as error:
            raise ValueError(f"Packaged wgpu-native notice escapes the package: {item['path']}") from error
        if not notice.is_file():
            raise ValueError(f"Missing packaged wgpu-native notice: {item['path']}")
        if sha256(notice) != item.get("sha256"):
            raise ValueError(f"Packaged wgpu-native notice hash mismatch: {item['path']}")
    return {
        "platform": platform,
        "supplier": supplier,
        "variant": variant,
        "licenses": sorted(actual),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--package-manifest", type=pathlib.Path, required=True)
    parser.add_argument("--base-dir", type=pathlib.Path, required=True)
    parser.add_argument("--platform", required=True)
    parser.add_argument("--distribution-manifest", type=pathlib.Path)
    args = parser.parse_args()
    try:
        result = audit_package(
            args.package_manifest,
            args.base_dir,
            args.platform,
            args.distribution_manifest,
        )
    except (OSError, ValueError, KeyError, json.JSONDecodeError) as error:
        print(f"wgpu-native license audit failed: {error}", file=sys.stderr)
        return 1
    print(
        f"wgpu-native license audit: PASS ({result['supplier']} / {result['variant']} / "
        f"{result['platform']}: {', '.join(result['licenses'])})"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
