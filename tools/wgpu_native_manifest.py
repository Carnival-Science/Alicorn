#!/usr/bin/env python3
"""Create or update the deterministic wgpu-native distribution pin manifest.

The checked-in manifest (dependencies/wgpu-native-dist.json) is the single
source of truth for supplier selection, download URLs and SHA-256 pins. The
release workflow invokes this tool with the freshly built release assets to
fill in the published archive and binary hashes; it never queries upstream
releases at build time.

Usage:
  python tools/wgpu_native_manifest.py --init --output dependencies/wgpu-native-dist.json
  python tools/wgpu_native_manifest.py --manifest dependencies/wgpu-native-dist.json \
      --assets release-output --release-tag wgpu-native-overlay-v2 \
      --output release-output/wgpu-native-dist.json \
      --checksums release-output/SHA256SUMS.txt
"""

from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import sys
import zipfile

UPSTREAM_REPOSITORY = "https://github.com/gfx-rs/wgpu-native"
UPSTREAM_TAG = "v29.0.1.1"
UPSTREAM_REVISION = "6aed50955d934ac36049ba8d002034841633ae02"
RELEASE_TAG = "wgpu-native-overlay-v2"
REPOSITORY = "Carnival-Science/Alicorn"
REPOSITORY_URL = f"https://github.com/{REPOSITORY}"

RUST_TOOLCHAIN = "1.91.1"
RUSTC_VERSION = "rustc 1.91.1 (ed61e7d7e 2025-11-07)"
BUILD_INSTRUCTIONS = "dependencies/webgpu-toolchain.md"

PLATFORMS = {
    "windows-x86_64": {
        "rust_target": "x86_64-pc-windows-msvc",
        "binary": "lib/wgpu_native.dll",
        "official_asset": "wgpu-windows-x86_64-msvc-release.zip",
        "official_archive_sha256": "7e67d7445c42aeb85e30f88930fd8d7d83ee769e3390aeb1ada75ebf3cf78132",
        "official_binary_sha256": "5e26249c40dcdac43f5adca3195fcf40e4ec6c67472b38510165f411fcc198e7",
    },
    "linux-x86_64-gnu": {
        "rust_target": "x86_64-unknown-linux-gnu",
        "binary": "lib/libwgpu_native.so",
        "official_asset": "wgpu-linux-x86_64-release.zip",
        "official_archive_sha256": "95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a",
        "official_binary_sha256": "be0d8270dd9d78e1039eeb413ee21be8a89776a752e56d6b0f57eefbbc2d749c",
    },
    "macos-aarch64": {
        "rust_target": "aarch64-apple-darwin",
        "binary": "lib/libwgpu_native.dylib",
        "official_asset": "wgpu-macos-aarch64-release.zip",
        "official_archive_sha256": "a5797a37b1adf720bcd5dcffb291edbbd5b7b14be0a3874c28e6393a655a7a3e",
        "official_binary_sha256": "e72e8f1777dd0315bfee91c6b7e7b105234d5c1cc1621db4cf92ffee2ac2ae32",
    },
}

PATCH_650 = {
    "file": "wgpu-native-v29.0.1.1-upstream-650.patch",
    "sha256": "f35a15407fb7cbe8aa405e536dae3ae1efe7c0411bc51def742beb76bdf18ca2",
    "upstream": "https://github.com/gfx-rs/wgpu-native/pull/650",
    "commit": "f80985b",
}

PATCH_HINTS = {
    "file": "wgpu-native-v29.0.1.1-memory-hints.patch",
    "sha256": "ee666a1aa04bfc32d9d640a1ecfd95dc06546686df8117f6f78289e4a88ee5f7",
    "upstream": "https://github.com/gfx-rs/wgpu-native/pull/619",
}

VARIANTS = {
    "baseline": {
        "description": "Upstream v29.0.1.1 plus PR #650 device-loss fixes (#650).",
        "patches": [PATCH_650],
        "capabilities": {
            "device-loss-650": True,
            "memory-usage": False,
        },
    },
    "memory-hints": {
        "description": "Upstream v29.0.1.1 plus PR #650 and PR #619 memory hints (WGPUMemoryHints_MemoryUsage).",
        "patches": [PATCH_650, PATCH_HINTS],
        "capabilities": {
            "device-loss-650": True,
            "memory-usage": True,
        },
    },
}

REQUIRED_CAPABILITIES = ["device-loss-650", "memory-usage"]
PREFERRED_VARIANT = "memory-hints"

NOTICE_FILES = [
    "licenses/LICENSE-APACHE.txt",
    "licenses/LICENSE-MIT.txt",
    "licenses/THIRD-PARTY-NOTICES.md",
    "licenses/notices.json",
]

OFFICIAL_LICENSES = [
    "licenses/LICENSE-APACHE.txt",
    "licenses/LICENSE-MIT.txt",
]


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: pathlib.Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def patch_record(patch: dict[str, str]) -> dict[str, str]:
    return {"file": patch["file"], "sha256": patch["sha256"]}


def asset_name(platform: str, variant: str) -> str:
    return f"wgpu-native-alicorn-{UPSTREAM_TAG}-{variant}-{platform}.zip"


def pending_platform_entry(platform: str, variant: str, release_tag: str) -> dict[str, object]:
    asset = asset_name(platform, variant)
    return {
        "status": "pending-independent-verification",
        "asset": asset,
        "url": f"{REPOSITORY_URL}/releases/download/{release_tag}/{asset}",
        "archiveSha256": None,
        "binary": PLATFORMS[platform]["binary"],
        "binarySha256": None,
        "sourceRevision": UPSTREAM_REVISION,
        "patches": [patch_record(patch) for patch in VARIANTS[variant]["patches"]],
        "toolchain": {
            "rust": RUST_TOOLCHAIN,
            "rustc": RUSTC_VERSION,
            "libclangSha256": None,
        },
        "buildFlags": [],
        "reproducibility": {"status": "not-run", "sha256": None},
        "licenses": list(NOTICE_FILES),
    }


def initial_manifest(release_tag: str = RELEASE_TAG) -> dict[str, object]:
    official_platforms = {}
    for platform, info in PLATFORMS.items():
        official_platforms[platform] = {
            "status": "published",
            "asset": info["official_asset"],
            "url": f"{UPSTREAM_REPOSITORY}/releases/download/{UPSTREAM_TAG}/{info['official_asset']}",
            "archiveSha256": info["official_archive_sha256"],
            "binary": info["binary"],
            "binarySha256": info["official_binary_sha256"],
            "sourceRevision": UPSTREAM_REVISION,
            "patches": [],
            "licenses": list(OFFICIAL_LICENSES),
        }
    variants = {}
    for variant, info in VARIANTS.items():
        platforms = {}
        for platform in PLATFORMS:
            platforms[platform] = pending_platform_entry(platform, variant, release_tag)
        variants[variant] = {
            "description": info["description"],
            "capabilities": dict(info["capabilities"]),
            "patches": [patch_record(patch) for patch in info["patches"]],
            "toolchain": {"rust": RUST_TOOLCHAIN, "rustc": RUSTC_VERSION},
            "platforms": platforms,
        }
    return {
        "schemaVersion": 1,
        "repository": REPOSITORY_URL,
        "release": release_tag,
        "upstream": {
            "repository": UPSTREAM_REPOSITORY,
            "tag": UPSTREAM_TAG,
            "revision": UPSTREAM_REVISION,
        },
        "buildInstructions": BUILD_INSTRUCTIONS,
        "resolution": {
            "preference": "official-when-capable",
            "requiredCapabilities": list(REQUIRED_CAPABILITIES),
            "preferredVariant": PREFERRED_VARIANT,
            "manifestOverrideEnv": "ALICORN_WGPU_NATIVE_MANIFEST",
        },
        "official": {
            "tag": UPSTREAM_TAG,
            "capabilities": {
                "device-loss-650": False,
                "memory-usage": False,
            },
            "noticeSource": "dependencies/licenses/wgpu-native-v29.0.1.1",
            "platforms": official_platforms,
        },
        "variants": variants,
    }


def read_package_manifest(archive: pathlib.Path) -> tuple[dict, dict[str, str]]:
    hashes: dict[str, str] = {}
    with zipfile.ZipFile(archive) as bundle:
        names = bundle.namelist()
        candidates = [name for name in names if name.endswith("wgpu-native-meta/build-manifest.json")]
        if len(candidates) != 1:
            raise SystemExit(f"{archive.name}: expected one wgpu-native-meta/build-manifest.json, found {candidates}")
        manifest = json.loads(bundle.read(candidates[0]).decode("utf-8"))
        for name in names:
            if name.endswith("/"):
                continue
            hashes[name] = sha256_bytes(bundle.read(name))
    return manifest, hashes


def update_manifest(manifest: dict, assets: pathlib.Path, release_tag: str) -> dict:
    manifest = json.loads(json.dumps(manifest))
    manifest["release"] = release_tag
    official_platforms = manifest.setdefault("official", {}).setdefault("platforms", {})
    for platform, info in PLATFORMS.items():
        official_platforms.setdefault(platform, initial_manifest(release_tag)["official"]["platforms"][platform])

    found: set[tuple[str, str]] = set()
    for variant in VARIANTS:
        variant_entry = manifest.setdefault("variants", {}).setdefault(
            variant, initial_manifest(release_tag)["variants"][variant]
        )
        platforms = variant_entry.setdefault("platforms", {})
        for platform, platform_info in PLATFORMS.items():
            name = asset_name(platform, variant)
            archive = assets / name
            if not archive.is_file():
                entry = platforms.get(platform)
                if not entry or entry.get("status") != "published" or not entry.get("archiveSha256"):
                    platforms[platform] = pending_platform_entry(platform, variant, release_tag)
                continue
            found.add((variant, platform))
            package, hashes = read_package_manifest(archive)
            upstream = package.get("upstream", {})
            if upstream.get("tag") != UPSTREAM_TAG or upstream.get("commit") != UPSTREAM_REVISION:
                raise SystemExit(f"{name}: unexpected upstream pin {upstream}")
            binary_path = package.get("binary", {}).get("path")
            expected_binary = platform_info["binary"]
            if binary_path != expected_binary:
                raise SystemExit(f"{name}: binary path {binary_path!r} != {expected_binary!r}")
            if package.get("memoryHints") is not (variant == "memory-hints"):
                raise SystemExit(f"{name}: memoryHints flag does not match variant {variant}")
            patches = package.get("patches", [])
            expected_names = [patch["file"] for patch in VARIANTS[variant]["patches"]]
            actual_names = [patch["file"] for patch in patches]
            if actual_names != expected_names:
                raise SystemExit(f"{name}: patch list {actual_names} != {expected_names}")
            for expected, actual in zip(VARIANTS[variant]["patches"], patches):
                if actual.get("sha256", "").lower() != expected["sha256"]:
                    raise SystemExit(f"{name}: patch hash mismatch for {expected['file']}")
            # ZIP entry names may use forward slashes; accept an optional single top folder.
            binary_entries = [entry for entry in hashes if entry == binary_path or entry.endswith("/" + binary_path)]
            if len(binary_entries) != 1:
                raise SystemExit(f"{name}: expected one {binary_path} entry, found {binary_entries}")
            binary_sha = hashes[binary_entries[0]]
            if binary_sha != package["binary"]["sha256"].lower():
                raise SystemExit(f"{name}: binary entry hash {binary_sha} != packaged {package['binary']['sha256']}")
            for notice in NOTICE_FILES:
                if notice not in hashes and not any(entry.endswith("/" + notice) for entry in hashes):
                    raise SystemExit(f"{name}: missing notice {notice}")
            archive_sha = sha256_file(archive)
            rust = package.get("rust", {})
            libclang = package.get("libclang", {}).get("sha256")
            platforms[platform] = {
                "status": "published",
                "asset": name,
                "url": f"{REPOSITORY_URL}/releases/download/{release_tag}/{name}",
                "archiveSha256": archive_sha,
                "binary": expected_binary,
                "binarySha256": binary_sha,
                "sourceRevision": UPSTREAM_REVISION,
                "patches": [patch_record(patch) for patch in VARIANTS[variant]["patches"]],
                "toolchain": {
                    "rust": rust.get("toolchain", RUST_TOOLCHAIN),
                    "rustc": rust.get("rustc", RUSTC_VERSION),
                    "libclangSha256": libclang.lower() if isinstance(libclang, str) else None,
                },
                "buildFlags": list(package.get("buildFlags", [])),
                "reproducibility": package.get("reproducibility", {"status": "not-run", "sha256": None}),
                "licenses": list(NOTICE_FILES),
            }
    return manifest


def write_checksums(directory: pathlib.Path, destination: pathlib.Path) -> None:
    lines = []
    for path in sorted(directory.rglob("*")):
        if not path.is_file() or path.resolve() == destination.resolve():
            continue
        relative = path.relative_to(directory).as_posix()
        lines.append(f"{sha256_file(path)}  {relative}")
    destination.write_text("\n".join(lines) + "\n", encoding="utf-8")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=pathlib.Path, help="checked-in manifest to update")
    parser.add_argument("--output", type=pathlib.Path, required=True)
    parser.add_argument("--assets", type=pathlib.Path, help="directory holding built release archives")
    parser.add_argument("--release-tag", default=RELEASE_TAG)
    parser.add_argument("--init", action="store_true", help="write a scaffold manifest with pending overlay entries")
    parser.add_argument("--checksums", type=pathlib.Path)
    args = parser.parse_args()

    if args.manifest and args.manifest.is_file():
        manifest = json.loads(args.manifest.read_text(encoding="utf-8"))
    elif args.init or not args.manifest:
        manifest = initial_manifest(args.release_tag)
    else:
        raise SystemExit(f"Manifest not found: {args.manifest}")

    if args.assets:
        if not args.assets.is_dir():
            raise SystemExit(f"Assets directory not found: {args.assets}")
        manifest = update_manifest(manifest, args.assets, args.release_tag)

    output_dir = args.output.parent
    output_dir.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    if args.checksums:
        checksum_dir = args.checksums.parent
        checksum_dir.mkdir(parents=True, exist_ok=True)
        write_checksums(args.assets or output_dir, args.checksums)
    published = 0
    pending = []
    for variant, info in manifest.get("variants", {}).items():
        for platform, entry in info.get("platforms", {}).items():
            if entry.get("status") == "published" and entry.get("archiveSha256"):
                published += 1
            else:
                pending.append(f"{variant}/{platform}")
    print(f"manifest: {args.output} ({published} published overlay entries; pending: {', '.join(pending) or 'none'})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
