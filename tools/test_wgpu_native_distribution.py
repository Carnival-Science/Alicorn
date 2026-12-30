#!/usr/bin/env python3
"""Regression tests for the deterministic wgpu-native distribution contract."""

from __future__ import annotations

import hashlib
import json
import pathlib
import sys
import tempfile
import unittest
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import wgpu_native_manifest as manifest_tool
import wgpu_native_license_audit as audit_tool


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def write_synthetic_archive(directory: pathlib.Path, variant: str, platform: str, binary_bytes: bytes) -> pathlib.Path:
    name = manifest_tool.asset_name(platform, variant)
    archive = directory / name
    binary_path = manifest_tool.PLATFORMS[platform]["binary"]
    patches = manifest_tool.VARIANTS[variant]["patches"]
    package_manifest = {
        "schemaVersion": 1,
        "upstream": {
            "tag": manifest_tool.UPSTREAM_TAG,
            "commit": manifest_tool.UPSTREAM_REVISION,
        },
        "patches": [{"file": patch["file"], "sha256": patch["sha256"].upper()} for patch in patches],
        "memoryHints": variant == "memory-hints",
        "target": manifest_tool.PLATFORMS[platform]["rust_target"],
        "rust": {"toolchain": manifest_tool.RUST_TOOLCHAIN, "rustc": manifest_tool.RUSTC_VERSION},
        "libclang": {"sha256": "A" * 64},
        "buildFlags": [],
        "binary": {"path": binary_path, "bytes": len(binary_bytes), "sha256": sha256_bytes(binary_bytes)},
        "reproducibility": {"status": "not-run", "sha256": None},
    }
    with zipfile.ZipFile(archive, "w") as bundle:
        bundle.writestr(binary_path, binary_bytes)
        bundle.writestr("licenses/LICENSE-APACHE.txt", "Apache")
        bundle.writestr("licenses/LICENSE-MIT.txt", "MIT")
        bundle.writestr("licenses/THIRD-PARTY-NOTICES.md", "Complete notices")
        bundle.writestr("licenses/notices.json", "{}")
        bundle.writestr("wgpu-native-meta/build-manifest.json", json.dumps(package_manifest))
    return archive


def select_supplier(manifest: dict, platform: str) -> tuple[str, dict]:
    """Reference implementation of the documented deterministic selection rule."""
    required = manifest["resolution"]["requiredCapabilities"]
    official_caps = manifest["official"]["capabilities"]
    if all(official_caps.get(capability) is True for capability in required):
        entry = manifest["official"]["platforms"][platform]
        if entry["status"] != "published":
            raise RuntimeError("selected official platform is not published")
        return "official", entry
    variant = manifest["resolution"]["preferredVariant"]
    info = manifest["variants"][variant]
    if not all(info["capabilities"].get(capability) is True for capability in required):
        raise RuntimeError("preferred overlay variant lacks a required capability")
    entry = info["platforms"][platform]
    if entry["status"] != "published":
        raise RuntimeError("selected overlay platform is pending")
    return "alicorn-overlay", entry


class DistributionManifestTests(unittest.TestCase):
    def setUp(self) -> None:
        self.manifest = json.loads((ROOT / "dependencies/wgpu-native-dist.json").read_text(encoding="utf-8"))

    def test_manifest_pins_static_contract(self) -> None:
        manifest = self.manifest
        self.assertEqual(manifest["schemaVersion"], 1)
        self.assertEqual(manifest["upstream"]["tag"], manifest_tool.UPSTREAM_TAG)
        self.assertEqual(manifest["upstream"]["revision"], manifest_tool.UPSTREAM_REVISION)
        self.assertEqual(manifest["release"], manifest_tool.RELEASE_TAG)
        self.assertEqual(manifest["resolution"]["preference"], "official-when-capable")
        self.assertEqual(manifest["resolution"]["requiredCapabilities"], manifest_tool.REQUIRED_CAPABILITIES)
        self.assertEqual(manifest["resolution"]["preferredVariant"], manifest_tool.PREFERRED_VARIANT)
        self.assertEqual(set(manifest["variants"]), {"baseline", "memory-hints"})
        self.assertTrue(manifest["variants"]["memory-hints"]["capabilities"]["memory-usage"])
        self.assertFalse(manifest["variants"]["baseline"]["capabilities"]["memory-usage"])
        self.assertTrue(manifest["variants"]["memory-hints"]["capabilities"]["device-loss-650"])
        self.assertTrue(manifest["variants"]["baseline"]["capabilities"]["device-loss-650"])
        self.assertFalse(manifest["official"]["capabilities"]["device-loss-650"])
        self.assertFalse(manifest["official"]["capabilities"]["memory-usage"])
        self.assertEqual(set(manifest["official"]["platforms"]), set(manifest_tool.PLATFORMS))
        for platform, info in manifest_tool.PLATFORMS.items():
            for scope in ("official", "variants"):
                if scope == "official":
                    entries = [(None, manifest["official"]["platforms"][platform])]
                else:
                    entries = [
                        (variant, manifest["variants"][variant]["platforms"][platform])
                        for variant in manifest["variants"]
                    ]
                for variant, entry in entries:
                    self.assertEqual(entry["binary"], info["binary"])
                    self.assertTrue(entry["url"].startswith("https://") or entry["url"].startswith("file://"))
                    self.assertEqual(entry["sourceRevision"], manifest_tool.UPSTREAM_REVISION)
                    if entry["status"] == "published":
                        for field in ("archiveSha256", "binarySha256"):
                            pin = entry[field]
                            self.assertRegex(pin, r"^[0-9a-f]{64}$")
                    else:
                        self.assertEqual(entry["status"], "pending-independent-verification")
                        if variant == "memory-hints":
                            self.assertTrue(entry["licenses"] == manifest_tool.NOTICE_FILES)

    def test_patch_pins_match_checked_in_patch_files_and_builders(self) -> None:
        for patch in manifest_tool.VARIANTS["memory-hints"]["patches"]:
            source = ROOT / "dependencies/patches" / patch["file"]
            self.assertEqual(sha256_bytes(source.read_bytes()), patch["sha256"])
        for script_name in ("tools/build_wgpu_native.ps1", "tools/build_wgpu_native.sh"):
            text = (ROOT / script_name).read_text(encoding="utf-8")
            for patch in manifest_tool.VARIANTS["memory-hints"]["patches"]:
                self.assertIn(patch["sha256"], text.lower(), f"{script_name} does not pin {patch['file']}")

    def test_generator_updates_only_built_platforms_and_computes_pins(self) -> None:
        manifest = json.loads(json.dumps(self.manifest))
        # Start from a clean scaffold so the test is independent of publication state.
        for variant_info in manifest["variants"].values():
            for platform, info in manifest_tool.PLATFORMS.items():
                variant_name = next(name for name, value in manifest["variants"].items() if value is variant_info)
                variant_info["platforms"][platform] = manifest_tool.pending_platform_entry(
                    platform, variant_name, manifest_tool.RELEASE_TAG
                )
        with tempfile.TemporaryDirectory() as directory:
            assets = pathlib.Path(directory)
            windows = write_synthetic_archive(assets, "baseline", "windows-x86_64", b"baseline-windows")
            updated = manifest_tool.update_manifest(manifest, assets, manifest_tool.RELEASE_TAG)
            entry = updated["variants"]["baseline"]["platforms"]["windows-x86_64"]
            self.assertEqual(entry["status"], "published")
            self.assertEqual(entry["archiveSha256"], sha256_bytes(windows.read_bytes()))
            self.assertEqual(entry["binarySha256"], sha256_bytes(b"baseline-windows"))
            self.assertEqual(entry["url"], f"{manifest_tool.REPOSITORY_URL}/releases/download/{manifest_tool.RELEASE_TAG}/{windows.name}")
            self.assertEqual(
                updated["variants"]["baseline"]["platforms"]["macos-aarch64"]["status"],
                "pending-independent-verification",
            )
            self.assertEqual(
                updated["variants"]["memory-hints"]["platforms"]["windows-x86_64"]["status"],
                "pending-independent-verification",
            )
            hints = write_synthetic_archive(assets, "memory-hints", "linux-x86_64-gnu", b"hints-linux")
            updated = manifest_tool.update_manifest(updated, assets, manifest_tool.RELEASE_TAG)
            hints_entry = updated["variants"]["memory-hints"]["platforms"]["linux-x86_64-gnu"]
            self.assertEqual(hints_entry["archiveSha256"], sha256_bytes(hints.read_bytes()))
            self.assertEqual(hints_entry["binarySha256"], sha256_bytes(b"hints-linux"))
            self.assertEqual([patch["file"] for patch in hints_entry["patches"]], [
                "wgpu-native-v29.0.1.1-upstream-650.patch",
                "wgpu-native-v29.0.1.1-memory-hints.patch",
            ])
            # A subsequent run without that archive must keep the published pin.
            empty = assets / "empty"
            empty.mkdir()
            kept = manifest_tool.update_manifest(updated, empty, manifest_tool.RELEASE_TAG)
            self.assertEqual(
                kept["variants"]["memory-hints"]["platforms"]["linux-x86_64-gnu"]["archiveSha256"],
                hints_entry["archiveSha256"],
            )

    def test_generator_rejects_wrong_binary_or_patch(self) -> None:
        manifest = manifest_tool.initial_manifest(manifest_tool.RELEASE_TAG)
        with tempfile.TemporaryDirectory() as directory:
            assets = pathlib.Path(directory)
            archive = write_synthetic_archive(assets, "memory-hints", "windows-x86_64", b"good")
            # Corrupt the binary entry after the package manifest recorded a different hash.
            rewritten = assets / "rewritten.zip"
            with zipfile.ZipFile(archive) as source, zipfile.ZipFile(rewritten, "w") as target:
                for item in source.infolist():
                    data = source.read(item.filename)
                    if item.filename == "lib/wgpu_native.dll":
                        data = b"tampered"
                    target.writestr(item, data)
            rewritten.replace(archive)
            with self.assertRaises(SystemExit):
                manifest_tool.update_manifest(manifest, assets, manifest_tool.RELEASE_TAG)

    def test_capability_gate_prefers_official_and_rehearses_migration_without_discovery(self) -> None:
        manifest = manifest_tool.initial_manifest(manifest_tool.RELEASE_TAG)
        for variant in manifest["variants"].values():
            for platform in manifest_tool.PLATFORMS:
                variant["platforms"][platform]["status"] = "published"
                variant["platforms"][platform]["archiveSha256"] = "a" * 64
                variant["platforms"][platform]["binarySha256"] = "b" * 64
        supplier, entry = select_supplier(manifest, "windows-x86_64")
        self.assertEqual(supplier, "alicorn-overlay")
        self.assertEqual(entry["url"], manifest["variants"]["memory-hints"]["platforms"]["windows-x86_64"]["url"])
        # Hypothetical official release with both capabilities: selection flips
        # to the official pin, with no application-level change.
        migrated = json.loads(json.dumps(manifest))
        migrated["official"]["capabilities"]["device-loss-650"] = True
        migrated["official"]["capabilities"]["memory-usage"] = True
        supplier, entry = select_supplier(migrated, "windows-x86_64")
        self.assertEqual(supplier, "official")
        self.assertEqual(entry["url"], manifest["official"]["platforms"]["windows-x86_64"]["url"])
        self.assertEqual(entry["patches"], [])
        self.assertEqual(entry["sourceRevision"], manifest_tool.UPSTREAM_REVISION)

    def test_license_audit_follows_manifest_inventory_and_preserves_official_gate(self) -> None:
        def write_package(root: pathlib.Path, supplier: str, variant: str, names: list[str]) -> tuple[pathlib.Path, pathlib.Path]:
            package = root / "package"
            package.mkdir(parents=True, exist_ok=True)
            licenses = []
            for name in names:
                data = f"notice {name}".encode("utf-8")
                (package / name).write_bytes(data)
                licenses.append({"path": name, "sha256": sha256_bytes(data)})
            package_manifest = package / "alicorn-package.json"
            package_manifest.write_text(json.dumps({
                "host": {"wgpuNative": {
                    "supplier": supplier,
                    "variant": variant,
                    "licenses": licenses,
                }}
            }), encoding="utf-8-sig")
            return package_manifest, package

        all_overlay_names = [
            "wgpu-native-LICENSE-APACHE.txt",
            "wgpu-native-LICENSE-MIT.txt",
            "wgpu-native-THIRD-PARTY-NOTICES.md",
            "wgpu-native-notices.json",
        ]
        official_names = all_overlay_names[:2]
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            overlay_manifest = root / "overlay.json"
            overlay_manifest.write_text(json.dumps(self.manifest), encoding="utf-8")
            package_manifest, package = write_package(
                root, "alicorn-overlay", "memory-hints", all_overlay_names
            )
            result = audit_tool.audit_package(package_manifest, package, "windows-x86_64", overlay_manifest)
            self.assertEqual(result["supplier"], "alicorn-overlay")
            self.assertEqual(result["licenses"], all_overlay_names)

            # An overlay package missing its declared complete notices fails.
            short_manifest, short_package = write_package(root / "short", "alicorn-overlay", "memory-hints", official_names)
            with self.assertRaisesRegex(ValueError, "do not match the manifest's declared references"):
                audit_tool.audit_package(short_manifest, short_package, "windows-x86_64", overlay_manifest)

            # Flip the capability gate: the official inventory is two notices,
            # four overlay notices fail, and two official notices pass.
            official = json.loads(json.dumps(self.manifest))
            official["official"]["capabilities"] = {
                capability: True for capability in official["resolution"]["requiredCapabilities"]
            }
            official_manifest = root / "official.json"
            official_manifest.write_text(json.dumps(official), encoding="utf-8")
            official_package_manifest, official_package = write_package(
                root / "official", "official", "official", official_names
            )
            result = audit_tool.audit_package(
                official_package_manifest, official_package, "windows-x86_64", official_manifest
            )
            self.assertEqual(result["supplier"], "official")
            self.assertEqual(result["licenses"], official_names)

            overlay_name_at_official_gate, overlay_package_at_official_gate = write_package(
                root / "overlay-official", "official", "official", all_overlay_names
            )
            with self.assertRaisesRegex(ValueError, "do not match the manifest's declared references"):
                audit_tool.audit_package(
                    overlay_name_at_official_gate,
                    overlay_package_at_official_gate,
                    "windows-x86_64",
                    official_manifest,
                )

            # A notice whose packaged hash differs from the package manifest fails.
            tampered_manifest, tampered_package = write_package(
                root / "tampered", "official", "official", official_names
            )
            (tampered_package / official_names[0]).write_text("tampered", encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "notice hash mismatch"):
                audit_tool.audit_package(tampered_manifest, tampered_package, "windows-x86_64", official_manifest)

    def test_macos_dylib_relocatability_is_normalized_and_audited(self) -> None:
        helper = (ROOT / "tools/wgpu_native_macos.sh").read_text(encoding="utf-8")
        builder = (ROOT / "tools/build_wgpu_native.sh").read_text(encoding="utf-8")
        setup = (ROOT / "tools/setup_macos_wgpu_native.sh").read_text(encoding="utf-8")
        workflow = (ROOT / ".github/workflows/wgpu-native-distribution.yml").read_text(encoding="utf-8")
        self.assertIn("@rpath/libwgpu_native.dylib", helper)
        self.assertIn("LC_ID_DYLIB", helper)
        self.assertIn("LC_RPATH", helper)
        self.assertIn("codesign --force --sign - --timestamp=none", helper)
        self.assertIn("alicorn_wgpu_macos_dylib_normalize", builder)
        self.assertIn("alicorn_wgpu_macos_dylib_audit", builder)
        self.assertIn("alicorn_wgpu_macos_dylib_audit", setup)
        self.assertIn("Verify macOS dylib relocatability", workflow)

    def test_notice_generator_emits_self_contained_bundle(self) -> None:
        source = (ROOT / "tools/wgpu_native_notices.py").read_text(encoding="utf-8")
        self.assertIn("Complete license texts", source)
        self.assertIn("THIRD-PARTY-NOTICES.md", source)
        for notice in manifest_tool.NOTICE_FILES:
            self.assertTrue(notice.startswith("licenses/"))


if __name__ == "__main__":
    unittest.main()
