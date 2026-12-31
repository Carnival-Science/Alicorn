#!/usr/bin/env python3
"""Create a deterministic, reduced Alicorn source archive for consumers."""

from __future__ import annotations

import argparse
import gzip
import hashlib
import io
import json
import pathlib
import posixpath
import re
import subprocess
import sys
import tarfile
from urllib.parse import quote, unquote, urlsplit


AUTHORING_EXAMPLE_DIRS = (
    "examples/01_hello",
    "examples/02_form",
    "examples/04_custom_surface",
    "examples/12_custom_segmented_control",
    "examples/16_native_webgpu_ui",
    "examples/17_browser_webgpu_ui",
    "examples/18_composable_select_parts",
    "examples/20_responsive_overlays",
    "examples/21_portable_lifetime",
    "examples/22_state_and_reuse",
)
AUTHORING_SKILL = ".agents/skills/alicorn-odin-ui/SKILL.md"
COMPONENT_AUTHORING_GUIDE = "docs/component-authoring.md"

CONSUMER_PREFIXES = (
    "assets/fonts/",
    "assets/icons/generated/",
    "docs/assets/layout/",
    "emoji/",
    *(f"{example}/" for example in AUTHORING_EXAMPLE_DIRS),
    "host/",
    "kit/",
    "native/",
    "renderer/",
    "runtime/",
    "testui/",
    "text_interaction/",
    "theme/",
    "third_party/Runa/",
    "ui/",
)

KIT_EXCLUDED_PREFIXES = (
    "kit/.github/",
    "kit/benchmarks/",
    "kit/docs/research/",
    "kit/tools/",
    "kit/website/",
)

KIT_ROOT_FILES = {
    "kit/LICENSE",
    "kit/README.md",
    "kit/components.json",
}

KIT_EXAMPLE_SUFFIXES = {".css", ".html", ".js", ".json", ".md", ".odin", ".svg"}

CONSUMER_FILES = {
    AUTHORING_SKILL,
    "CHANGELOG.md",
    "LICENSE",
    "assets/icons/reicon/LICENSE",
    "assets/icons/reicon/sources.json",
    "dependencies/README.md",
    "dependencies/licenses/wgpu-native-v29.0.1.1/LICENSE-APACHE.txt",
    "dependencies/licenses/wgpu-native-v29.0.1.1/LICENSE-MIT.txt",
    "dependencies/notices.tsv",
    "dependencies/odin-accesskit.json",
    "dependencies/licenses/wgpu-native-v29.0.1.1/LICENSE-APACHE.txt",
    "dependencies/licenses/wgpu-native-v29.0.1.1/LICENSE-MIT.txt",
    "dependencies/patches/wgpu-native-v29.0.1.1-device-loss-routing.patch",
    "dependencies/patches/wgpu-native-v29.0.1.1-device-lost-callback.patch",
    "dependencies/patches/wgpu-native-v29.0.1.1-test-remove-d3d12-device.patch",
    "dependencies/patches/wgpu-native-v29.0.1.1-upstream-650.patch",
    "dependencies/patches/wgpu-native-v29.0.1.1-memory-hints.patch",
    "dependencies/webgpu-toolchain.md",
    "dependencies/wgpu-native-dist.json",
    "docs/api-compatibility.md",
    "docs/build-contract.md",
    "docs/choosing-alicorn.md",
    COMPONENT_AUTHORING_GUIDE,
    "docs/consumer.md",
    "docs/guide.md",
    "docs/idiomatic-alicorn.md",
    "docs/application-mutation-diagnostics.md",
    "docs/getting-started.md",
    "docs/layout.md",
    "docs/migrations/v0.2.5.md",
    "docs/migrations/v0.2.7.md",
    "docs/icon-assets.md",
    "docs/recipes.md",
    "docs/reference.md",
    "docs/themes.md",
    "docs/unicode-font-fallback.md",
    "docs/webgpu-migration.md",
    "native/sdl_gpu/text_input_test.odin",
    "tests/paint_reference/paint_reference.odin",
    # The native renderer's compiled validation entry imports these shared scenes.
    "tests/fixtures/color_reference/scene.odin",
    "tests/fixtures/rounded_clip_scene/scene.odin",
    "tests/fixtures/text_specimen/scene.odin",
    "third_party/windows_caption/LICENSE",
    "tools/accesskit.sh",
    "tools/app_tools.ps1",
    "tools/app_tools.sh",
    "tools/build.ps1",
    "tools/build.sh",
    "tools/build_config.ps1",
    "tools/build_config.sh",
    "tools/build_consumer.ps1",
    "tools/build_consumer.sh",
    "tools/build_native_release.sh",
    "tools/check.ps1",
    "tools/check.sh",
    "tools/check_package.ps1",
    "tools/check_package.sh",
    "tools/common.ps1",
    "tools/common.sh",
    "tools/macos_sdl.sh",
    "tools/package_app.ps1",
    "tools/package_macos.py",
    "tools/package.ps1",
    "tools/package.sh",
    "tools/patch_odin_wgpu_js.js",
    "tools/run.ps1",
    "tools/run.sh",
    "tools/setup_linux_wgpu_native.sh",
    "tools/setup_macos_wgpu_native.sh",
    "tools/wgpu_native.sh",
    "tools/wgpu_native_macos.sh",
    "tools/wgpu_native_manifest.awk",
    "tools/test.ps1",
    "tools/test.sh",
    "tools/test_application_tools.py",
    "tools/test_build_config.py",
    "tools/test_package.ps1",
    "tools/test_package.sh",
    "tools/test_kit_archive.py",
    "tools/verify_consumer_archive.py",
}

RUNA_PRODUCTION_DATA = {
    "third_party/Runa/tools/ucd/ArabicShaping.txt",
    "third_party/Runa/tools/ucd/DerivedBidiClass.txt",
    "third_party/Runa/tools/ucd/DerivedCoreProperties.txt",
    "third_party/Runa/tools/ucd/DerivedNormalizationProps.txt",
    "third_party/Runa/tools/ucd/GraphemeBreakProperty.txt",
    "third_party/Runa/tools/ucd/IndicPositionalCategory.txt",
    "third_party/Runa/tools/ucd/IndicSyllabicCategory.txt",
    "third_party/Runa/tools/ucd/LineBreak.txt",
    "third_party/Runa/tools/ucd/Scripts.txt",
    "third_party/Runa/tools/ucd/SentenceBreakProperty.txt",
    "third_party/Runa/tools/ucd/UnicodeData.txt",
    "third_party/Runa/tools/ucd/WordBreakProperty.txt",
    "third_party/Runa/tools/ucd/emoji-data.txt",
    "third_party/Runa/tools/ucd/thai_words.txt",
}

RUNA_PROVENANCE_FILES = {
    "third_party/Runa/API.md",
    "third_party/Runa/CHANGELOG.md",
    "third_party/Runa/LICENSE",
    "third_party/Runa/README.md",
    "third_party/Runa/SECURITY.md",
}

def include_consumer_path(path: str) -> bool:
    """Return whether a tracked path belongs in the consumer source archive."""
    if path.startswith("kit/"):
        return include_kit_path(path)
    parts = path.split("/")
    if len(parts) > 1 and parts[0] == "native" and (
        parts[1].endswith("_validation_entry") or parts[1].endswith("_fixture_entry")
    ):
        return False
    if path in CONSUMER_FILES or path in RUNA_PRODUCTION_DATA or path in RUNA_PROVENANCE_FILES:
        return True
    if path.startswith(CONSUMER_PREFIXES):
        if path.endswith("_test.odin"):
            return path.startswith("examples/")
        if path == "assets/icons/generated/contact_sheet.png":
            return False
        if path.startswith("assets/icons/reicon/"):
            return path in {"assets/icons/reicon/LICENSE", "assets/icons/reicon/sources.json"}
        if path.startswith("third_party/Runa/tools/"):
            return path in RUNA_PRODUCTION_DATA
        if path.startswith("third_party/Runa/"):
            return path in RUNA_PROVENANCE_FILES or (path.endswith(".odin") and not path.endswith("_test.odin"))
        return True
    return False


def include_kit_path(path: str) -> bool:
    """Keep public Kit packages, examples, registry and docs, not maintainer trees."""
    if path in KIT_ROOT_FILES:
        return True
    if path.startswith(KIT_EXCLUDED_PREFIXES):
        return False

    parts = path.split("/")
    if len(parts) >= 3 and parts[:2] == ["kit", "docs"]:
        return path.endswith(".md")
    if len(parts) >= 3 and parts[:2] == ["kit", "examples"]:
        return pathlib.PurePosixPath(path).suffix.lower() in KIT_EXAMPLE_SUFFIXES
    if len(parts) >= 5 and parts[:4] == ["kit", "tests", "external_consumer", "path1_packages"]:
        return path.endswith(".odin")
    if len(parts) == 3 and parts[0] == "kit":
        return path.endswith(".odin")
    return False


def kit_distribution_selection(files: dict[str, object]) -> dict[str, object]:
    """Describe the optional Kit package family present in a selected archive."""
    package_directories = sorted({
        "/".join(path.split("/", 2)[:2])
        for path in files
        if path.startswith("kit/")
        and len(path.split("/")) == 3
        and path.endswith(".odin")
    })
    examples = sorted({
        "/".join(path.split("/", 3)[:3])
        for path in files
        if path.startswith("kit/examples/") and len(path.split("/")) >= 4
    })
    tests = sorted(
        path for path in files
        if path.startswith("kit/") and path.endswith("_test.odin")
    )
    return {
        "included": bool(package_directories),
        "applicationOptIn": True,
        "collection": "alicorn",
        "importPrefix": "alicorn:kit/",
        "packageDirectories": package_directories,
        "registry": "kit/components.json" if "kit/components.json" in files else None,
        "license": "kit/LICENSE" if "kit/LICENSE" in files else None,
        "documentation": "kit/README.md" if "kit/README.md" in files else None,
        "exampleDirectories": examples,
        "testFiles": tests,
    }


MARKDOWN_LINK = re.compile(
    r"(?P<image>!)?\[(?P<label>[^\]]*)\]\((?P<target>[^)\s]+)(?P<suffix>\s+[^)]*)?\)"
)


def rewrite_consumer_markdown_links(
    source_path: str,
    output_path: str,
    data: bytes,
    included_paths: set[str],
    output_paths: dict[str, str],
    revision: str,
) -> bytes:
    """Keep selected links local and pin omitted documentation links to source."""
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError:
        return data

    def replace(match: re.Match[str]) -> str:
        target = match.group("target")
        parsed = urlsplit(target)
        if parsed.scheme or parsed.netloc or not parsed.path:
            return match.group(0)

        source_target = posixpath.normpath(
            posixpath.join(posixpath.dirname(source_path), unquote(parsed.path))
        )
        if source_target == ".":
            return match.group(0)
        included = source_target in included_paths or any(
            path.startswith(source_target.rstrip("/") + "/") for path in included_paths
        )
        if included:
            mapped_target = output_paths.get(source_target, source_target)
            relative = posixpath.relpath(mapped_target, posixpath.dirname(output_path) or ".")
            if parsed.path.endswith("/") and not relative.endswith("/"):
                relative += "/"
            replacement_target = quote(relative, safe="/@:+-._~")
        else:
            normalized = source_target
            if normalized.startswith("../") or normalized == "..":
                return match.group(0)
            is_image = match.group("image") == "!"
            is_directory = parsed.path.endswith("/") or any(
                path.startswith(source_target.rstrip("/") + "/") for path in included_paths
            )
            route = "raw.githubusercontent.com" if is_image else "github.com"
            view = "" if is_image else ("tree" if is_directory else "blob") + "/"
            quoted = quote(normalized, safe="/@:+-._~")
            replacement_target = (
                f"https://{route}/Carnival-Science/Alicorn/{view}{revision}/"
                f"{quoted}"
            )
        if parsed.query:
            replacement_target += "?" + parsed.query
        if parsed.fragment:
            replacement_target += "#" + parsed.fragment
        return (
            (match.group("image") or "")
            + "["
            + match.group("label")
            + "](" + replacement_target + (match.group("suffix") or "") + ")"
        )

    return MARKDOWN_LINK.sub(replace, text).encode("utf-8")


def git_text(root: pathlib.Path, *args: str) -> str:
    return subprocess.run(
        ["git", "-C", str(root), *args],
        check=True,
        text=True,
        capture_output=True,
    ).stdout.strip()


def source_files(root: pathlib.Path, revision: str) -> dict[str, tuple[bytes, int]]:
    archive = subprocess.Popen(
        ["git", "-C", str(root), "archive", "--format=tar", revision],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    assert archive.stdout is not None
    assert archive.stderr is not None
    selected: dict[str, tuple[bytes, int]] = {}
    try:
        with tarfile.open(fileobj=archive.stdout, mode="r|") as source_tar:
            for member in source_tar:
                if not member.isfile():
                    continue
                path = member.name
                if not include_consumer_path(path):
                    continue
                stream = source_tar.extractfile(member)
                if stream is None:
                    raise RuntimeError(f"Could not read tracked source file: {path}")
                selected[path] = (stream.read(), member.mode & 0o777)
    finally:
        archive.stdout.close()
    stderr = archive.stderr.read().decode("utf-8", errors="replace")
    archive.stderr.close()
    result = archive.wait()
    if result != 0:
        raise RuntimeError(f"git archive failed with exit code {result}: {stderr.strip()}")
    return selected


def consumer_payload(
    files: dict[str, tuple[bytes, int]],
    revision: str,
) -> dict[str, tuple[str, bytes, int]]:
    """Map archive path to source path, data and mode; make consumer README root-level."""
    if "docs/consumer.md" not in files:
        raise RuntimeError("Consumer docs are missing from the source revision: docs/consumer.md")
    if "LICENSE" not in files:
        raise RuntimeError("Root LICENSE is missing from the source revision.")
    included_paths = set(files)
    output_paths = {path: ("README.md" if path == "docs/consumer.md" else path) for path in files}
    payload: dict[str, tuple[str, bytes, int]] = {}
    for source_path, (data, mode) in files.items():
        output_path = output_paths[source_path]
        if source_path.endswith(".md"):
            data = rewrite_consumer_markdown_links(
                source_path,
                output_path,
                data,
                included_paths,
                output_paths,
                revision,
            )
        payload[output_path] = (source_path, data, mode)
    return payload


def add_file(archive: tarfile.TarFile, path: str, data: bytes, mode: int, mtime: int) -> None:
    info = tarfile.TarInfo(path)
    info.size = len(data)
    info.mode = mode
    info.mtime = mtime
    info.uid = 0
    info.gid = 0
    info.uname = ""
    info.gname = ""
    archive.addfile(info, io.BytesIO(data))


def build_consumer_archive(root: pathlib.Path, revision: str, output: pathlib.Path) -> dict[str, object]:
    root = root.resolve(strict=True)
    resolved_revision = git_text(root, "rev-parse", "--verify", f"{revision}^{{commit}}")
    changes = git_text(root, "status", "--porcelain=v1", "--untracked-files=all")
    if changes:
        raise RuntimeError("Refusing to package a dirty source checkout; commit the intended revision first.")

    commit_time = int(git_text(root, "show", "-s", "--format=%ct", resolved_revision))
    files = source_files(root, resolved_revision)
    payload = consumer_payload(files, resolved_revision)
    included_authoring_examples = [
        example
        for example in AUTHORING_EXAMPLE_DIRS
        if any(path.startswith(f"{example}/") for path in files)
    ]
    included_authoring_tests = sorted(
        path for path in files if path.startswith("examples/") and path.endswith("_test.odin")
    )
    kit_selection = kit_distribution_selection(files)
    manifest = {
        "schema": 1,
        "distribution": "alicorn-consumer-source",
        "sourceRevision": resolved_revision,
        "files": [
            {
                "path": path,
                "sourcePath": payload[path][0],
                "bytes": len(payload[path][1]),
                "sha256": hashlib.sha256(payload[path][1]).hexdigest(),
            }
            for path in sorted(payload)
        ],
        "selection": {
            "retainedTestPackage": "testui",
            "excludedTestSources": {
                "pattern": "*_test.odin",
                "requiredCompilerSupport": ["native/sdl_gpu/text_input_test.odin", "tests/paint_reference/paint_reference.odin", "tests/fixtures/color_reference/scene.odin", "tests/fixtures/rounded_clip_scene/scene.odin", "tests/fixtures/text_specimen/scene.odin"],
                "includedAuthoringExampleTests": included_authoring_tests,
            },
            "unicodeCompileData": "Only files loaded by production Runa sources",
            "includedAuthoringExamples": {
                "directories": included_authoring_examples,
                "testFiles": included_authoring_tests,
                "skill": AUTHORING_SKILL if AUTHORING_SKILL in files else None,
                "componentGuide": COMPONENT_AUTHORING_GUIDE if COMPONENT_AUTHORING_GUIDE in files else None,
            },
            "optionalPackages": {"kit": kit_selection},
            "excludedMaintainerTrees": [
                "benchmarks",
                "docs/benchmarks",
                "docs/research",
                "docs/validation",
                "kit/benchmarks",
                "kit/docs/research",
                "kit/website",
                "tests except requiredCompilerSupport",
            ],
            "omittedDocumentationLinks": "Links to source not included in this archive are rewritten to the exact source revision on GitHub",
        },
    }
    manifest_data = (json.dumps(manifest, indent=2, sort_keys=True) + "\n").encode("utf-8")

    output = output.absolute()
    if output.exists():
        raise FileExistsError(f"Refusing to overwrite existing output: {output}")
    output.parent.mkdir(parents=True, exist_ok=True)
    with output.open("wb") as raw_output:
        with gzip.GzipFile(filename="", fileobj=raw_output, mode="wb", compresslevel=9, mtime=0) as compressed:
            with tarfile.open(fileobj=compressed, mode="w", format=tarfile.PAX_FORMAT) as result_tar:
                for path in sorted(payload):
                    _, data, mode = payload[path]
                    add_file(result_tar, f"alicorn/{path}", data, mode, commit_time)
                add_file(result_tar, "alicorn/CONSUMER-DISTRIBUTION.json", manifest_data, 0o644, commit_time)

    return {
        "output": str(output),
        "sourceRevision": resolved_revision,
        "files": len(payload),
        "uncompressedBytes": sum(len(entry[1]) for entry in payload.values()) + len(manifest_data),
        "archiveBytes": output.stat().st_size,
        "sha256": hashlib.sha256(output.read_bytes()).hexdigest(),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--revision", default="HEAD", help="Committed Git revision to package (default: HEAD)")
    parser.add_argument("--output", type=pathlib.Path, required=True)
    args = parser.parse_args()
    root = pathlib.Path(__file__).resolve().parents[1]
    print(json.dumps(build_consumer_archive(root, args.revision, args.output), sort_keys=True))


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, subprocess.CalledProcessError) as error:
        print(f"package_consumer_source: {error}", file=sys.stderr)
        sys.exit(1)
