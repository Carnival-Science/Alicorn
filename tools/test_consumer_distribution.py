#!/usr/bin/env python3
"""Regression tests for the reduced, deterministic consumer archive."""

from __future__ import annotations

import hashlib
import json
import os
import posixpath
import pathlib
import re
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
            "kit/LICENSE",
            "kit/README.md",
            "kit/components.json",
            "kit/command_palette/command_palette.odin",
            "kit/command_palette/command_palette_test.odin",
            "kit/selection/selection.odin",
            "kit/selection/selection_test.odin",
            "kit/docs/components.md",
            "kit/examples/command_palette/main.odin",
            "kit/examples/command_palette_quick_start/main.odin",
            "kit/tests/external_consumer/path1_packages/main.odin",
            "tools/test_kit_archive.py",
            "tools/verify_consumer_archive.py",
            "renderer/webgpu/solid.odin",
            "host/web/application.odin",
            "ui/run_webgpu_browser.odin",
            "examples/16_native_webgpu_ui/main.odin",
            "examples/17_browser_webgpu_ui/build.sh",
            "examples/17_browser_webgpu_ui/README.md",
            "examples/01_hello/main.odin",
            "examples/01_hello/main_test.odin",
            "examples/01_hello/visible_text_test.odin",
            "examples/02_form/main.odin",
            "examples/02_form/main_test.odin",
            "examples/20_responsive_overlays/main.odin",
            "examples/20_responsive_overlays/main_test.odin",
            "examples/21_portable_lifetime/main.odin",
            "examples/21_portable_lifetime/native.odin",
            "examples/21_portable_lifetime/build.sh",
            "examples/21_portable_lifetime/web/index.html",
            "examples/22_state_and_reuse/main.odin",
            "examples/22_state_and_reuse/main_test.odin",
            "examples/04_custom_surface/main.odin",
            "examples/04_custom_surface/upgrade_test.odin",
            "docs/api-compatibility.md",
            "docs/migrations/v0.2.5.md",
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
            "docs/recipes.md",
            "docs/idiomatic-alicorn.md",
            "docs/assets/layout/grow-allocation.svg",
            "assets/fonts/emoji/Twemoji-17.0.3.ttf",
            "native/sdl_gpu/gradient_shaders.odin",
            "third_party/Runa/tools/ucd/UnicodeData.txt",
            "dependencies/notices.tsv",
            "host/sdl3/run_device_removal.odin",
            "dependencies/licenses/wgpu-native-v29.0.1.1/LICENSE-MIT.txt",
            "docs/build-contract.md",
            "tools/build_config.sh",
            "tools/build_config.ps1",
            "tools/test_build_config.py",
            "dependencies/odin-accesskit.json",
            "dependencies/licenses/wgpu-native-v29.0.1.1/LICENSE-APACHE.txt",
            "dependencies/licenses/wgpu-native-v29.0.1.1/LICENSE-MIT.txt",
            "native/sdl_gpu/text_input_test.odin",
            "tests/paint_reference/paint_reference.odin",
            "tools/build_consumer.sh",
            "tools/build_consumer.ps1",
            "tools/test_application_tools.py",
            "tools/app_tools.sh",
            "tools/app_tools.ps1",
            "tools/build.sh",
            "tools/build.ps1",
            "tools/run.sh",
            "tools/run.ps1",
            "tools/test.sh",
            "tools/test.ps1",
            "tools/test_package.sh",
            "tools/test_package.ps1",
            "tools/check.sh",
            "tools/check.ps1",
            "tools/check_package.sh",
            "tools/check_package.ps1",
            "tools/package.sh",
            "tools/package.ps1",
            "tools/build_native_release.sh",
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
            "native/text_specimen_validation_entry/main.odin",
            "native/macos_titlebar_fixture_entry/main.odin",
            "runtime/layout_test.odin",
            "testui/testui_test.odin",
            "kit/AGENTS.md",
            "kit/dependencies.lock.json",
            "kit/benchmarks/data_grid/main.odin",
            "kit/docs/research/issue-003-parts-pilot.md",
            "kit/website/package.json",
            "kit/tools/validate_external_consumer.ps1",
            "kit/tests/external_consumer/path2_copy/main.odin",
            "third_party/Runa/tools/ucd/LineBreakTest.txt",
            "third_party/Runa/tools/generate_tables.py",
            "third_party/Runa/CONTRIBUTING.md",
            "assets/icons/generated/contact_sheet.png",
            "examples/08_control_gallery/main.odin",
            "examples/08_control_gallery/showcase_test.odin",
        ):
            with self.subTest(path=path):
                self.assertFalse(distribution.include_consumer_path(path))

    def test_every_relative_import_is_in_the_archive(self) -> None:
        root = pathlib.Path(__file__).resolve().parents[1]
        tracked = subprocess.run(
            ["git", "-C", str(root), "ls-files", "*.odin"],
            check=True, capture_output=True, text=True,
        ).stdout.splitlines()
        included = [path for path in tracked if distribution.include_consumer_path(path)]
        packages = {posixpath.dirname(path) for path in included}
        missing = []
        stale_imports = []
        for path in included:
            source = (root / path).read_text(encoding="utf-8")
            for target in re.findall(r'^import\s+(?:\w+\s+)?"([^"]+)"', source, re.MULTILINE):
                if target.startswith("alikit:"):
                    stale_imports.append(f"{path} imports {target}")
                elif target.startswith("alicorn:"):
                    package = target.removeprefix("alicorn:")
                    if package not in packages:
                        missing.append(f"{path} imports {package}")
                elif target.startswith("."):
                    package = posixpath.normpath(posixpath.join(posixpath.dirname(path), target))
                    if package not in packages:
                        missing.append(f"{path} imports {package}")
        self.assertEqual(missing, [])
        self.assertEqual(stale_imports, [])

    def test_base_runtime_has_no_kit_imports(self) -> None:
        root = pathlib.Path(__file__).resolve().parents[1]
        tracked = subprocess.run(
            ["git", "-C", str(root), "ls-files", "*.odin"],
            check=True, capture_output=True, text=True,
        ).stdout.splitlines()
        core_roots = ("runtime/", "ui/", "host/", "native/", "renderer/")
        offenders = []
        for path in tracked:
            if not path.startswith(core_roots) or not distribution.include_consumer_path(path):
                continue
            source = (root / path).read_text(encoding="utf-8")
            if re.search(r'^import\s+(?:\w+\s+)?"alicorn:kit/', source, re.MULTILINE):
                offenders.append(path)
        self.assertEqual(offenders, [])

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
            root / "kit/docs",
            root / "kit/examples",
            root / "kit/command_palette",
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

    def test_getting_started_copies_the_complete_starter(self) -> None:
        root = pathlib.Path(__file__).resolve().parents[1]
        readme = (root / "README.md").read_text(encoding="utf-8")
        starter = (root / "examples/01_hello/main.odin").read_text(encoding="utf-8")
        excerpt = readme.split("```odin\n", 1)[1].split("```", 1)[0]
        # The README shows the whole application without the teaching comments.
        self.assertEqual(excerpt.splitlines(), [
            line for line in starter.splitlines() if not line.lstrip().startswith("//")
        ])
        guide = (root / "docs/getting-started.md").read_text(encoding="utf-8")
        for suffix, copy in (("sh", "cp vendor"), ("ps1", "Copy-Item ./vendor")):
            start = guide.index(f"{copy}/alicorn/examples/01_hello/*.odin .")
            run = guide.index(f"./vendor/alicorn/tools/run.{suffix} .")
            test = guide.index(f"./vendor/alicorn/tools/test.{suffix} .")
            self.assertLess(start, run)
            self.assertLess(run, test)

    def test_entry_documents_name_every_archived_authoring_example(self) -> None:
        root = pathlib.Path(__file__).resolve().parents[1]
        components = ("examples/12_custom_segmented_control", "examples/18_composable_select_parts",
                      "examples/20_responsive_overlays", "examples/21_portable_lifetime",
                      "examples/22_state_and_reuse")
        for document, examples in (
            ("docs/getting-started.md", components),
            (distribution.AUTHORING_SKILL, components),
            ("docs/consumer.md", distribution.AUTHORING_EXAMPLE_DIRS),
        ):
            text = (root / document).read_text(encoding="utf-8")
            for example in examples:
                self.assertIn(example, text, f"{document} should route readers to {example}")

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
                "kit/command_palette",
                "kit/docs",
                "kit/examples/command_palette",
                "kit/website",
                "kit/docs/research",
                "kit/benchmarks",
                "kit/tools",
                "kit/tests/external_consumer/path1_packages",
                "kit/tests/external_consumer/path2_copy",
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
            (root / "examples/12_custom_segmented_control/reorder_test.odin").write_bytes(b"package main\n")
            (root / "kit/LICENSE").write_bytes(b"kit license\n")
            (root / "kit/README.md").write_bytes(b"Kit is optional.\n")
            (root / "kit/components.json").write_bytes(b"{}\n")
            (root / "kit/command_palette/command_palette.odin").write_text("package command_palette\n", encoding="utf-8")
            (root / "kit/command_palette/command_palette_test.odin").write_text("package command_palette\n", encoding="utf-8")
            (root / "kit/docs/components.md").write_text("# Components\n", encoding="utf-8")
            (root / "kit/examples/command_palette/main.odin").write_text(
                'package main\nimport palette "alicorn:kit/command_palette"\n', encoding="utf-8"
            )
            (root / "kit/examples/command_palette/theme.json").write_text("{}\n", encoding="utf-8")
            (root / "kit/tests/external_consumer/path1_packages/main.odin").write_text(
                'package main\nimport palette "alicorn:kit/command_palette"\n', encoding="utf-8"
            )
            (root / "kit/tests/external_consumer/path2_copy/main.odin").write_text(
                'package main\nimport command_palette "./vendor/command_palette"\n', encoding="utf-8"
            )
            (root / "kit/website/index.md").write_text("website\n", encoding="utf-8")
            (root / "kit/docs/research/report.md").write_text("research\n", encoding="utf-8")
            (root / "kit/benchmarks/sample.odin").write_text("package main\n", encoding="utf-8")
            (root / "kit/tools/validate_external_consumer.ps1").write_text("maintainer tool\n", encoding="utf-8")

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
                self.assertIn("alicorn/examples/12_custom_segmented_control/reorder_test.odin", names)
                self.assertIn("alicorn/kit/command_palette/command_palette.odin", names)
                self.assertIn("alicorn/kit/command_palette/command_palette_test.odin", names)
                self.assertIn("alicorn/kit/components.json", names)
                self.assertIn("alicorn/kit/examples/command_palette/main.odin", names)
                self.assertIn("alicorn/kit/tests/external_consumer/path1_packages/main.odin", names)
                self.assertNotIn("alicorn/runtime/value_test.odin", names)
                self.assertNotIn("alicorn/kit/website/index.md", names)
                self.assertNotIn("alicorn/kit/docs/research/report.md", names)
                self.assertNotIn("alicorn/kit/benchmarks/sample.odin", names)
                self.assertNotIn("alicorn/kit/tools/validate_external_consumer.ps1", names)
                self.assertNotIn("alicorn/kit/tests/external_consumer/path2_copy/main.odin", names)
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
            self.assertEqual(authoring["testFiles"], ["examples/12_custom_segmented_control/reorder_test.odin"])
            kit = manifest["selection"]["optionalPackages"]["kit"]
            self.assertEqual(kit["included"], True)
            self.assertEqual(kit["applicationOptIn"], True)
            self.assertEqual(kit["collection"], "alicorn")
            self.assertEqual(kit["importPrefix"], "alicorn:kit/")
            self.assertEqual(kit["packageDirectories"], ["kit/command_palette"])
            self.assertEqual(kit["exampleDirectories"], ["kit/examples/command_palette"])
            self.assertEqual(kit["testFiles"], ["kit/command_palette/command_palette_test.odin"])
            license_entry = next(item for item in manifest["files"] if item["path"] == "LICENSE")
            self.assertEqual(license_entry["sha256"], hashlib.sha256(b"license\n").hexdigest())
            self.assertEqual(set(archived_files), {item["path"] for item in manifest["files"]})
            for item in manifest["files"]:
                data = archived_files[item["path"]]
                with self.subTest(path=item["path"]):
                    self.assertEqual(len(data), item["bytes"])
                    self.assertEqual(hashlib.sha256(data).hexdigest(), item["sha256"])

            extracted = pathlib.Path(temp) / "extracted"
            extracted.mkdir()
            with tarfile.open(first, "r:gz") as archive:
                archive.extractall(extracted)
            verifier = pathlib.Path(__file__).with_name("verify_consumer_archive.py")
            subprocess.run(
                [sys.executable, str(verifier), "--root", str(extracted / "alicorn")],
                cwd=root,
                check=True,
                capture_output=True,
                text=True,
            )


class PublicToolingTests(unittest.TestCase):
    def test_macos_consumer_uses_pinned_sdl_pkg_config_metadata(self) -> None:
        root = pathlib.Path(__file__).resolve().parents[1]
        workflow = (root / ".github/workflows/consumer-distribution.yml").read_text(encoding="utf-8")
        self.assertIn(
            'printf \'PKG_CONFIG_PATH=%s/lib/pkgconfig%s\\n\' "$ALICORN_MACOS_SDL_PREFIX"',
            workflow,
        )

    def test_shared_webgpu_runtime_pin_matches_the_migration_record(self) -> None:
        root = pathlib.Path(__file__).resolve().parents[1]
        record = (root / "dependencies/webgpu-toolchain.md").read_text(encoding="utf-8")
        match = re.search(r"\| `wgpu_native\.dll` \| `([A-F0-9]{64})` \|", record)
        self.assertIsNotNone(match)
        expected = match.group(1).lower()
        manifest = json.loads((root / "dependencies/wgpu-native-dist.json").read_text(encoding="utf-8"))
        self.assertEqual(manifest["official"]["platforms"]["windows-x86_64"]["binarySha256"], expected)
        for helper in (root / "tools/common.ps1", root / "tools/wgpu_native.sh"):
            with self.subTest(helper=helper.name):
                self.assertIn("wgpu-native-dist.json", helper.read_text(encoding="utf-8"))
        self.assertIn('"$ALICORN_APP_TOOLS_DIR/common.sh"', (root / "tools/app_tools.sh").read_text(encoding="utf-8"))

    def test_explicit_shell_wgpu_linkage_overrides_the_renderer_switch(self) -> None:
        root = pathlib.Path(__file__).resolve().parents[1]
        source = r'''
source tools/app_tools.sh
unset ALICORN_DARWIN_STATIC_WGPU
alicorn_app_parse_args app --webgpu -define:WGPU_SHARED=false
[[ "$ALICORN_APP_WEBGPU" == 0 ]]
[[ "$ALICORN_DARWIN_STATIC_WGPU" == 1 ]]
[[ "${#ALICORN_APP_ODIN_ARGS[@]}" -eq 1 ]]
[[ "${ALICORN_APP_ODIN_ARGS[0]}" == '-define:WGPU_SHARED=false' ]]
unset ALICORN_DARWIN_STATIC_WGPU
alicorn_app_parse_args app -define:WGPU_SHARED=true
[[ "$ALICORN_APP_WEBGPU" == 1 ]]
[[ -z "${ALICORN_DARWIN_STATIC_WGPU:-}" ]]
'''
        subprocess.run(["bash", "-c", source], cwd=root, check=True)

    def test_file_mode_preserves_paths_and_both_argument_lists(self) -> None:
        root = pathlib.Path(__file__).resolve().parents[1]
        with tempfile.TemporaryDirectory(prefix="alicorn app with spaces ") as temp:
            app = pathlib.Path(temp) / "my app"
            source = app / "src" / "main.odin"
            source.parent.mkdir(parents=True)
            source.write_text("package main\n", encoding="utf-8")
            output = pathlib.Path(temp) / "build output" / "my app"
            script = r'''
source tools/app_tools.sh
alicorn_app_parse_args "$@"
alicorn_app_resolve_target
[[ "$ALICORN_APP_PACKAGE_ROOT" == "$EXPECTED_ROOT" ]]
[[ "${#ALICORN_APP_ODIN_TARGET[@]}" -eq 2 ]]
[[ "${ALICORN_APP_ODIN_TARGET[0]}" == "$EXPECTED_SOURCE" ]]
[[ "${ALICORN_APP_ODIN_TARGET[1]}" == '-file' ]]
[[ "$ALICORN_APP_OUTPUT" == "$EXPECTED_OUTPUT" ]]
[[ "$ALICORN_APP_TEST_OUTPUT" == "$EXPECTED_OUTPUT-tests" ]]
[[ "$ALICORN_APP_ODIN_ARG" == "$EXPECTED_ODIN" ]]
[[ "${#ALICORN_APP_ODIN_ARGS[@]}" -eq 2 ]]
[[ "${ALICORN_APP_ODIN_ARGS[0]}" == '-define:TRACE_UI=true' ]]
[[ "${#ALICORN_APP_ARGS[@]}" -eq 2 ]]
[[ "${ALICORN_APP_ARGS[0]}" == '--debug' ]]
[[ "${ALICORN_APP_ARGS[1]}" == 'two words' ]]
[[ "${ALICORN_APP_ODIN_ARGS[1]}" == '-define:WGPU_SHARED=true' ]]
'''
            environment = os.environ.copy()
            environment.update({
                "EXPECTED_ROOT": str(source.parent),
                "EXPECTED_SOURCE": str(source),
                "EXPECTED_OUTPUT": str(output),
                "EXPECTED_ODIN": str(pathlib.Path(temp) / "Odin SDK" / "odin"),
            })
            subprocess.run(
                [
                    "bash", "-c", script, "test-app-tools", str(source), "--file",
                    "--output", str(output), "--odin", environment["EXPECTED_ODIN"], "--webgpu",
                    "-define:TRACE_UI=true", "--", "--debug", "two words",
                ],
                cwd=root,
                env=environment,
                check=True,
            )

    def test_missing_sdl_has_platform_install_guidance(self) -> None:
        root = pathlib.Path(__file__).resolve().parents[1]
        with tempfile.TemporaryDirectory(prefix="alicorn missing sdl ") as temp:
            fake_bin = pathlib.Path(temp) / "bin"
            fake_bin.mkdir()
            fake_pkg_config = fake_bin / "pkg-config"
            fake_pkg_config.write_text("#!/bin/sh\nexit 1\n", encoding="utf-8")
            fake_pkg_config.chmod(0o755)
            fake_uname = fake_bin / "uname"
            fake_uname.write_text("#!/bin/sh\nprintf '%s\\n' \"$ALICORN_TEST_UNAME\"\n", encoding="utf-8")
            fake_uname.chmod(0o755)
            environment = os.environ.copy()
            environment["PATH"] = f"{fake_bin}:{environment['PATH']}"
            for platform, expected in (
                ("Darwin", "brew install sdl3"),
                ("Linux", "libsdl3-dev pkg-config"),
            ):
                with self.subTest(platform=platform):
                    environment["ALICORN_TEST_UNAME"] = platform
                    result = subprocess.run(
                        ["bash", "-c", "source tools/app_tools.sh; alicorn_app_require_sdl"],
                        cwd=root,
                        env=environment,
                        text=True,
                        capture_output=True,
                    )
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn(expected, result.stderr)

    def test_public_shell_entrypoints_have_dependency_free_help(self) -> None:
        root = pathlib.Path(__file__).resolve().parents[1]
        for name in ("build.sh", "run.sh", "check.sh", "test.sh"):
            with self.subTest(script=name):
                result = subprocess.run(
                    ["bash", str(root / "tools" / name), "--help"],
                    cwd=root,
                    text=True,
                    capture_output=True,
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn("TARGET", result.stderr)


if __name__ == "__main__":
    unittest.main()
