#!/usr/bin/env python3
"""Collect complete license notices for an Alicorn-built wgpu-native binary.

Reads `cargo metadata --locked` for the pinned source checkout, copies every
license/notice file shipped inside the resolved crates into
`<out>/crates/<name>-<version>/`, and writes `THIRD-PARTY-NOTICES.md` with the
SPDX expression for every crate, including crates whose archives carry no
standalone license file (their SPDX identifier is still recorded).

The root wgpu-native LICENSE files are copied separately by the build scripts.
"""

import argparse
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path

LICENSE_PREFIXES = (
    "license",
    "licence",
    "copying",
    "notice",
    "unlicense",
    "copyright",
)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", required=True, help="wgpu-native checkout")
    parser.add_argument("--out", required=True, help="notices output directory")
    parser.add_argument("--cargo", default="cargo", help="cargo executable")
    parser.add_argument("--toolchain", default="", help="rustup toolchain override")
    parser.add_argument("--upstream-commit", default="")
    parser.add_argument("--patches", action="append", default=[])
    parser.add_argument(
        "--spdx-dir",
        default=str(Path(__file__).resolve().parent.parent / "dependencies" / "licenses" / "spdx"),
        help="canonical SPDX license texts for crates whose archive omits them",
    )
    return parser.parse_args()


def run_metadata(source: Path, cargo: str, toolchain: str) -> dict:
    command = [cargo]
    if toolchain:
        command.append(f"+{toolchain}")
    command += [
        "metadata",
        "--locked",
        "--format-version",
        "1",
        "--manifest-path",
        str(source / "Cargo.toml"),
    ]
    result = subprocess.run(
        command, cwd=source, capture_output=True, text=True, encoding="utf-8"
    )
    if result.returncode != 0:
        sys.stderr.write(result.stderr)
        raise SystemExit("cargo metadata failed")
    return json.loads(result.stdout)


def is_license_file(name: str) -> bool:
    lowered = name.lower()
    return lowered.startswith(LICENSE_PREFIXES)


def copy_license_files(package: dict, destination: Path) -> list[str]:
    manifest_dir = Path(package["manifest_path"]).parent
    copied: list[str] = []
    for path in sorted(manifest_dir.iterdir()):
        if not path.is_file() or not is_license_file(path.name):
            continue
        target_dir = destination / f"{package['name']}-{package['version']}"
        target_dir.mkdir(parents=True, exist_ok=True)
        target = target_dir / path.name
        shutil.copyfile(path, target)
        copied.append(target.name)
    return copied


def spdx_identifiers(expression: str) -> list[str]:
    cleaned = expression.replace("(", " ").replace(")", " ")
    cleaned = cleaned.replace("/", " OR ")
    tokens = re.split(r"\s+(?:OR|AND)\s+", cleaned.strip())
    identifiers = []
    for token in tokens:
        token = token.strip()
        if not token or token in {"OR", "AND"}:
            continue
        if token not in identifiers:
            identifiers.append(token)
    return identifiers


def copy_spdx_fallbacks(package: dict, destination: Path, spdx_dir: Path) -> list[str]:
    target_dir = destination / f"{package['name']}-{package['version']}"
    target_dir.mkdir(parents=True, exist_ok=True)
    copied: list[str] = []
    for identifier in spdx_identifiers(package.get("license") or ""):
        source = spdx_dir / f"{identifier}.txt"
        if not source.is_file():
            continue
        target = target_dir / f"SPDX-{identifier}.txt"
        shutil.copyfile(source, target)
        copied.append(target.name)
    return copied


def main() -> int:
    args = parse_args()
    source = Path(args.source).resolve()
    out = Path(args.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    crates_dir = out / "crates"
    if crates_dir.exists():
        shutil.rmtree(crates_dir)
    crates_dir.mkdir()

    metadata = run_metadata(source, args.cargo, args.toolchain)
    root_id = metadata["resolve"]["root"]
    packages = {package["id"]: package for package in metadata["packages"]}
    # Include every crate reachable from the workspace root, including build
    # dependencies: their code runs during the build and their notices belong
    # with a complete distribution notice bundle.
    reachable = set()
    stack = [root_id]
    nodes = {node["id"]: node for node in metadata["resolve"]["nodes"]}
    while stack:
        package_id = stack.pop()
        if package_id in reachable:
            continue
        reachable.add(package_id)
        for dep_id in nodes.get(package_id, {}).get("dependencies", []):
            if dep_id not in reachable:
                stack.append(dep_id)

    rows = []
    missing = []
    fallback_crates = []
    license_texts = []
    spdx_dir = Path(args.spdx_dir)
    total_files = 0
    for package_id in sorted(
        reachable, key=lambda item: (packages[item]["name"], packages[item]["version"])
    ):
        package = packages[package_id]
        is_root = package_id == root_id
        license_id = package.get("license") or "UNSPECIFIED"
        if is_root:
            # The root crate's license texts are copied to licenses/ by the
            # build scripts, matching upstream's LICENSE.APACHE/LICENSE.MIT.
            files = ["LICENSE-APACHE.txt", "LICENSE-MIT.txt"]
            copy_destination = out
            file_directory = out
        else:
            copy_destination = crates_dir
            file_directory = crates_dir / f"{package['name']}-{package['version']}"
            files = copy_license_files(package, copy_destination)
            if not files:
                fallback = copy_spdx_fallbacks(package, copy_destination, spdx_dir)
                if fallback:
                    fallback_crates.append((package["name"], package["version"], license_id))
                    files = [f"{name} (canonical SPDX text)" for name in fallback]
                else:
                    missing.append((package["name"], package["version"], license_id))
            total_files += len(files)
        for display_name in files:
            actual_name = display_name.removesuffix(" (canonical SPDX text)")
            source = file_directory / actual_name
            if source.is_file():
                license_texts.append(
                    (
                        package["name"],
                        package["version"],
                        license_id,
                        actual_name,
                        source.read_text(encoding="utf-8", errors="replace"),
                    )
                )
        display = (
            "; ".join(f"crates/{package['name']}-{package['version']}/{name}" for name in files)
            if not is_root
            else "; ".join(files)
        )
        rows.append(
            {
                "name": package["name"],
                "version": package["version"],
                "license": license_id,
                "files": display if files else "none in crate archive",
            }
        )

    lines = [
        "# Third-party notices: Alicorn-built wgpu-native",
        "",
        "This binary is built from pinned upstream wgpu-native v29.0.1.1 source",
        "plus the minimal patches recorded in `wgpu-native-meta/build-manifest.json`.",
        "",
        "wgpu-native itself is licensed MIT OR Apache-2.0; both root license texts",
        "are beside this file (`LICENSE-APACHE.txt`, `LICENSE-MIT.txt`).",
        "Every Rust crate linked into the binary is listed below with its SPDX",
        "identifier and the license files copied from its published crate archive",
        "under `crates/<name>-<version>/`.",
        "",
    ]
    if args.upstream_commit:
        lines.append(f"- Upstream commit: `{args.upstream_commit}`")
    for patch in args.patches:
        lines.append(f"- Patch: `{patch}`")
    lines += [
        "",
        f"Crates in the dependency graph: {len(rows)}",
        f"License files copied: {total_files}",
        "",
        "| Crate | Version | SPDX license | License files |",
        "| --- | --- | --- | --- |",
    ]
    for row in rows:
        lines.append(
            f"| {row['name']} | {row['version']} | {row['license']} | {row['files']} |"
        )
    if fallback_crates:
        lines += [
            "",
            "## Canonical SPDX texts",
            "",
            "These crate archives omit a standalone license file; their directory",
            "contains the canonical SPDX text for each license in their declared",
            "expression, named `SPDX-<identifier>.txt`.",
            "",
        ]
        for name, version, license_id in fallback_crates:
            lines.append(f"- `{name}` {version}: {license_id}")
    if missing:
        lines += [
            "",
            "## Crates whose published archive carries no standalone license file",
            "",
            "Their SPDX license identifier above applies; no license text was present",
            "in the crate archive to copy. Investigate before shipping if any of these",
            "is not covered by another listed license.",
            "",
        ]
        for name, version, license_id in missing:
            lines.append(f"- `{name}` {version}: {license_id}")
    lines += [
        "",
        "## Complete license texts",
        "",
        "Every license text listed above is reproduced below, so this file is a",
        "self-contained notice bundle for the distributed binary. The same texts are",
        "also kept under `licenses/crates/<name>-<version>/` beside it.",
        "",
    ]
    for name, version, license_id, filename, text in license_texts:
        lines += [
            f"### {name} {version} - {filename}",
            "",
            f"SPDX: {license_id}",
            "",
            "````text",
            text.rstrip("\n"),
            "````",
            "",
        ]
    lines.append("")
    (out / "THIRD-PARTY-NOTICES.md").write_text("\n".join(lines), encoding="utf-8")

    manifest = {
        "schemaVersion": 1,
        "upstreamCommit": args.upstream_commit,
        "patches": args.patches,
        "crateCount": len(rows),
        "licenseFileCount": total_files,
        "canonicalSpdxFallback": [
            {"name": name, "version": version, "license": license_id}
            for name, version, license_id in fallback_crates
        ],
        "missingLicenseFiles": [
            {"name": name, "version": version, "license": license_id}
            for name, version, license_id in missing
        ],
        "crates": rows,
    }
    (out / "notices.json").write_text(
        json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    print(
        f"notices: {len(rows)} crates, {total_files} license files, "
        f"{len(fallback_crates)} canonical SPDX fallbacks, "
        f"{len(missing)} without license text"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
