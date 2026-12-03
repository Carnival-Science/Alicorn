#!/usr/bin/env python3
"""Regression tests for the reduced, deterministic consumer archive."""

from __future__ import annotations

import hashlib
import json
import pathlib
import subprocess
import sys
import tarfile
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import package_consumer_source as distribution


class ConsumerSelectionTests(unittest.TestCase):
    def test_public_packages_and_optional_capabilities_are_kept(self) -> None:
        for path in (
            "ui/ui.odin",
            "runtime/runtime.odin",
            "testui/testui.odin",
            "emoji/emoji.odin",
            "renderer/webgpu/solid.odin",
            "host/web/application.odin",
            "ui/run_webgpu_browser.odin",
            "examples/16_native_webgpu_ui/main.odin",
            "examples/17_browser_webgpu_ui/build.sh",
            "examples/17_browser_webgpu_ui/README.md",
            "examples/12_custom_segmented_control/README.md",
            "examples/12_custom_segmented_control/main.odin",
            "examples/12_custom_segmented_control/main_test.odin",
            "examples/18_composable_select_parts/README.md",
            "examples/18_composable_select_parts/main.odin",
            "examples/18_composable_select_parts/main_test.odin",
            "examples/18_composable_select_parts/pilot_test.odin",
            "examples/18_composable_select_parts/roving_pattern_test.odin",
            "examples/18_composable_select_parts/select_parts/select_parts_test.odin",
            ".agents/skills/alicorn-odin-ui/SKILL.md",
            "docs/component-authoring.md",
            "docs/application-mutation-diagnostics.md",
            "assets/fonts/emoji/Twemoji-17.0.3.ttf",
            "native/sdl_gpu/gradient_shaders.odin",
            "third_party/Runa/tools/ucd/UnicodeData.txt",
            "dependencies/odin-accesskit.json",
            "native/sdl_gpu/text_input_test.odin",
            "tests/paint_reference/paint_reference.odin",
            "tools/build_consumer.sh",
            "tools/build_consumer.ps1",
            "tools/macos_sdl.sh",
            "tools/patch_odin_wgpu_js.js",
            "assets/fonts/README.md",
            "assets/fonts/emoji/LICENSE-GRAPHICS",
            "assets/icons/generated/manifest.json",
        ):
            with self.subTest(path=path):
                self.assertTrue(distribution.include_consumer_path(path))

    def test_maintainer_and_test_only_material_is_omitted(self) -> None:
        for path in (
            "benchmarks/retained.odin",
            "docs/benchmarks/index.md",
            "docs/research/issue-265.md",
            "docs/validation/windows.md",
            "tests/native_test.odin",
            "native/blend_validation_entry/main.odin",
            "native/macos_titlebar_fixture_entry/main.odin",
            "runtime/layout_test.odin",
            "testui/testui_test.odin",
            "third_party/Runa/tools/ucd/LineBreakTest.txt",
            "third_party/Runa/tools/generate_tables.py",
            "third_party/Runa/CONTRIBUTING.md",
            "assets/icons/generated/contact_sheet.png",
            "examples/08_control_gallery/main.odin",
            "examples/08_control_gallery/showcase_test.odin",
        ):
            with self.subTest(path=path):
                self.assertFalse(distribution.include_consumer_path(path))

    def test_archive_is_reproducible_and_records_source_revision(self) -> None:
        with tempfile.TemporaryDirectory(prefix="alicorn-consumer-test-") as temp:
            root = pathlib.Path(temp) / "source"
            for directory in (
                ".agents/skills/alicorn-odin-ui",
                "docs",
                "ui",
                "runtime",
                "testui",
                "examples/12_custom_segmented_control",
            ):
                (root / directory).mkdir(parents=True, exist_ok=True)
            (root / "LICENSE").write_text("license\n", encoding="utf-8")
            (root / "README.md").write_text("maintainer readme\n", encoding="utf-8")
            (root / "docs/consumer.md").write_text("consumer quick start\n", encoding="utf-8")
            (root / "docs/component-authoring.md").write_text("component contract\n", encoding="utf-8")
            (root / ".agents/skills/alicorn-odin-ui/SKILL.md").write_text("versioned skill\n", encoding="utf-8")
            (root / "ui/ui.odin").write_text("package ui\n", encoding="utf-8")
            (root / "runtime/value.odin").write_text("package runtime\n", encoding="utf-8")
            (root / "runtime/value_test.odin").write_text("package runtime\n", encoding="utf-8")
            (root / "testui/testui.odin").write_text("package testui\n", encoding="utf-8")
            (root / "examples/12_custom_segmented_control/README.md").write_text("complete example\n", encoding="utf-8")
            (root / "examples/12_custom_segmented_control/main.odin").write_text("package main\n", encoding="utf-8")
            (root / "examples/12_custom_segmented_control/main_test.odin").write_text("package main\n", encoding="utf-8")

            subprocess.run(["git", "init", "--quiet", str(root)], check=True)
            subprocess.run(["git", "-C", str(root), "config", "user.email", "test@example.invalid"], check=True)
            subprocess.run(["git", "-C", str(root), "config", "user.name", "Consumer Test"], check=True)
            subprocess.run(["git", "-C", str(root), "add", "."], check=True)
            subprocess.run(["git", "-C", str(root), "commit", "--quiet", "-m", "fixture"], check=True)
            revision = subprocess.run(
                ["git", "-C", str(root), "rev-parse", "HEAD"],
                check=True,
                text=True,
                capture_output=True,
            ).stdout.strip()

            first = pathlib.Path(temp) / "one.tar.gz"
            second = pathlib.Path(temp) / "two.tar.gz"
            distribution.build_consumer_archive(root, revision, first)
            distribution.build_consumer_archive(root, revision, second)
            self.assertEqual(hashlib.sha256(first.read_bytes()).digest(), hashlib.sha256(second.read_bytes()).digest())

            with tarfile.open(first, "r:gz") as archive:
                names = set(archive.getnames())
                self.assertIn("alicorn/README.md", names)
                self.assertIn("alicorn/testui/testui.odin", names)
                self.assertIn("alicorn/ui/ui.odin", names)
                self.assertIn("alicorn/.agents/skills/alicorn-odin-ui/SKILL.md", names)
                self.assertIn("alicorn/docs/component-authoring.md", names)
                self.assertIn("alicorn/examples/12_custom_segmented_control/main_test.odin", names)
                self.assertNotIn("alicorn/runtime/value_test.odin", names)
                manifest_stream = archive.extractfile("alicorn/CONSUMER-DISTRIBUTION.json")
                self.assertIsNotNone(manifest_stream)
                manifest = json.load(manifest_stream)
                readme_stream = archive.extractfile("alicorn/README.md")
                self.assertIsNotNone(readme_stream)
                readme = readme_stream.read().decode("utf-8")
                archived_files = {
                    name.removeprefix("alicorn/"): archive.extractfile(name).read()
                    for name in names
                    if name.startswith("alicorn/") and name != "alicorn/CONSUMER-DISTRIBUTION.json"
                }
            self.assertEqual(readme, "consumer quick start\n")
            self.assertEqual(manifest["sourceRevision"], revision)
            authoring = manifest["selection"]["includedAuthoringExamples"]
            self.assertEqual(authoring["skill"], ".agents/skills/alicorn-odin-ui/SKILL.md")
            self.assertEqual(authoring["componentGuide"], "docs/component-authoring.md")
            self.assertEqual(authoring["directories"], ["examples/12_custom_segmented_control"])
            self.assertEqual(authoring["testFiles"], ["examples/12_custom_segmented_control/main_test.odin"])
            license_entry = next(item for item in manifest["files"] if item["path"] == "LICENSE")
            self.assertEqual(license_entry["sha256"], hashlib.sha256(b"license\n").hexdigest())
            self.assertEqual(set(archived_files), {item["path"] for item in manifest["files"]})
            for item in manifest["files"]:
                data = archived_files[item["path"]]
                with self.subTest(path=item["path"]):
                    self.assertEqual(len(data), item["bytes"])
                    self.assertEqual(hashlib.sha256(data).hexdigest(), item["sha256"])


if __name__ == "__main__":
    unittest.main()
