#!/usr/bin/env python3
"""Regression tests for the reduced, deterministic consumer archive."""

from __future__ import annotations

import hashlib
import json
import posixpath
import pathlib
import subprocess
import sys
import tarfile
import tempfile
import unittest
from urllib.parse import unquote, urlsplit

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
            "examples/02_form/main.odin",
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
            "docs/getting-started.md",
            "docs/consumer-component-authoring.md",
            "docs/consumer-recipes.md",
            "docs/assets/layout/grow-allocation.svg",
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

    def test_consumer_markdown_keeps_included_links_local_and_pins_omitted_links(self) -> None:
        revision = "a" * 40
        included_paths = {
            "docs/consumer.md",
            "docs/getting-started.md",
            "docs/assets/layout/grow-allocation.svg",
        }
        output_paths = {
            "docs/consumer.md": "README.md",
            "docs/getting-started.md": "docs/getting-started.md",
            "docs/assets/layout/grow-allocation.svg": "docs/assets/layout/grow-allocation.svg",
        }
        markdown = (
            b"[Start](getting-started.md) [Full guide](guide.md) "
            b"![Gallery](../examples/08_control_gallery/preview.png)\n"
        )

        rewritten = distribution.rewrite_consumer_markdown_links(
            "docs/consumer.md",
            "README.md",
            markdown,
            included_paths,
            output_paths,
            revision,
        ).decode()

        self.assertIn("[Start](docs/getting-started.md)", rewritten)
        self.assertIn(
            f"[Full guide](https://github.com/Carnival-Science/Alicorn/blob/{revision}/docs/guide.md)",
            rewritten,
        )
        self.assertIn(
            f"![Gallery](https://raw.githubusercontent.com/Carnival-Science/Alicorn/{revision}/examples/08_control_gallery/preview.png)",
            rewritten,
        )

    def test_retained_authoring_markdown_has_no_broken_local_links(self) -> None:
        root = pathlib.Path(__file__).resolve().parents[1]
        tracked = set(subprocess.run(
            ["git", "-C", str(root), "ls-files"], check=True, text=True, capture_output=True
        ).stdout.splitlines())
        for directory in (
            root / "docs",
            root / ".agents/skills/alicorn-odin-ui",
            root / "examples/01_hello",
            root / "examples/02_form",
            root / "examples/12_custom_segmented_control",
            root / "examples/18_composable_select_parts",
            root / "testui",
        ):
            tracked.update(str(path.relative_to(root)) for path in directory.rglob("*") if path.is_file())
        included = {path for path in tracked if distribution.include_consumer_path(path)}
        output_paths = {path: ("README.md" if path == "docs/consumer.md" else path) for path in included}
        rendered_paths = set(output_paths.values())
        revision = "a" * 40

        for source_path in sorted(included):
            if not source_path.endswith(".md"):
                continue
            data = (root / source_path).read_bytes()
            rendered = distribution.rewrite_consumer_markdown_links(
                source_path,
                output_paths[source_path],
                data,
                included,
                output_paths,
                revision,
            ).decode("utf-8")
            for match in distribution.MARKDOWN_LINK.finditer(rendered):
                target = urlsplit(match.group("target"))
                if target.scheme or target.netloc or not target.path:
                    continue
                resolved = posixpath.normpath(
                    posixpath.join(posixpath.dirname(output_paths[source_path]), unquote(target.path))
                )
                exists = resolved in rendered_paths or any(
                    path.startswith(resolved.rstrip("/") + "/") for path in rendered_paths
                )
                self.assertTrue(
                    exists,
                    f"Broken local consumer link in {source_path}: {match.group('target')} -> {resolved}",
                )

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
            (root / "LICENSE").write_bytes(b"license\n")
            (root / "README.md").write_bytes(b"maintainer readme\n")
            # Keep the archive fixture byte-identical across Windows and Unix;
            # Path.write_text() translates LF to CRLF on Windows by default.
            (root / "docs/consumer.md").write_bytes(b"consumer quick start\n")
            (root / "docs/component-authoring.md").write_bytes(b"component contract\n")
            (root / ".agents/skills/alicorn-odin-ui/SKILL.md").write_bytes(b"versioned skill\n")
            (root / "ui/ui.odin").write_bytes(b"package ui\n")
            (root / "runtime/value.odin").write_bytes(b"package runtime\n")
            (root / "runtime/value_test.odin").write_bytes(b"package runtime\n")
            (root / "testui/testui.odin").write_bytes(b"package testui\n")
            (root / "examples/12_custom_segmented_control/README.md").write_bytes(b"complete example\n")
            (root / "examples/12_custom_segmented_control/main.odin").write_bytes(b"package main\n")
            (root / "examples/12_custom_segmented_control/main_test.odin").write_bytes(b"package main\n")

            subprocess.run(["git", "init", "--quiet", str(root)], check=True)
            subprocess.run(["git", "-C", str(root), "config", "user.email", "test@example.invalid"], check=True)
            subprocess.run(["git", "-C", str(root), "config", "user.name", "Consumer Test"], check=True)
            subprocess.run(["git", "-C", str(root), "config", "core.autocrlf", "false"], check=True)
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
