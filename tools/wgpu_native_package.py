#!/usr/bin/env python3
"""Write a reproducible manifest and SHA256SUMS for a wgpu-native package."""

import argparse
import hashlib
import json
from pathlib import Path


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--package", required=True)
    parser.add_argument("--upstream-repository", required=True)
    parser.add_argument("--upstream-tag", required=True)
    parser.add_argument("--upstream-commit", required=True)
    parser.add_argument("--patch", action="append", default=[])
    parser.add_argument("--build-flag", action="append", default=[])
    parser.add_argument("--memory-hints", choices=("true", "false"), required=True)
    parser.add_argument("--target", required=True)
    parser.add_argument("--rust-toolchain", required=True)
    parser.add_argument("--rustc-version", required=True)
    parser.add_argument("--libclang-sha256", required=True)
    parser.add_argument("--shared-lib", required=True, help="path relative to package")
    parser.add_argument("--reproducibility", choices=("not-run", "verified"), default="not-run")
    parser.add_argument("--repro-sha256", default="")
    return parser.parse_args()


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main() -> int:
    args = parse_args()
    package = Path(args.package).resolve()
    meta = package / "wgpu-native-meta"
    meta.mkdir(parents=True, exist_ok=True)
    shared = package / args.shared_lib
    if not shared.is_file():
        raise SystemExit(f"shared library missing: {shared}")
    shared_sha = sha256_file(shared)

    patches = []
    for raw in args.patch:
        name, _, digest = raw.partition("=")
        if not digest:
            raise SystemExit(f"patch must be name=sha256: {raw}")
        patches.append({"file": name, "sha256": digest.upper()})

    upstream_md = [
        "# Source and patches",
        "",
        f"- Upstream repository: {args.upstream_repository}",
        f"- Upstream tag: {args.upstream_tag}",
        f"- Upstream commit: {args.upstream_commit}",
        f"- Target: {args.target}",
        f"- Rust toolchain: {args.rust_toolchain} ({args.rustc_version})",
        f"- libclang.dll SHA-256: {args.libclang_sha256.upper()}",
        f"- Memory hints (#619): {'enabled' if args.memory_hints == 'true' else 'disabled'}",
        f"- Build flags: {', '.join(args.build_flag) if args.build_flag else 'none'}",
        f"- Shared library: {args.shared_lib}",
        f"- Shared library SHA-256: {shared_sha}",
        "",
        "Patches applied in order:",
        "",
    ]
    if patches:
        for patch in patches:
            upstream_md.append(f"- `{patch['file']}` SHA-256 `{patch['sha256']}`")
    else:
        upstream_md.append("- none")
    upstream_md.append("")
    (meta / "UPSTREAM.md").write_text("\n".join(upstream_md), encoding="utf-8")

    payload_files = []
    manifest_path = meta / "build-manifest.json"
    sums_path = package / "SHA256SUMS.txt"
    for path in sorted(package.rglob("*")):
        if not path.is_file():
            continue
        if path == manifest_path or path == sums_path:
            continue
        relative = path.relative_to(package).as_posix()
        payload_files.append(
            {
                "path": relative,
                "bytes": path.stat().st_size,
                "sha256": sha256_file(path),
            }
        )

    manifest = {
        "schemaVersion": 1,
        "distribution": "alicorn-wgpu-native",
        "upstream": {
            "repository": args.upstream_repository,
            "tag": args.upstream_tag,
            "commit": args.upstream_commit,
        },
        "patches": patches,
        "buildFlags": args.build_flag,
        "memoryHints": args.memory_hints == "true",
        "target": args.target,
        "rust": {
            "toolchain": args.rust_toolchain,
            "rustc": args.rustc_version,
        },
        "libclang": {"sha256": args.libclang_sha256.upper()},
        "binary": {
            "path": args.shared_lib,
            "bytes": shared.stat().st_size,
            "sha256": shared_sha,
        },
        "reproducibility": {
            "status": args.reproducibility,
            "sha256": args.repro_sha256 if args.repro_sha256 else None,
        },
        "files": payload_files,
    }
    manifest_path.write_text(
        json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )

    sums = []
    for path in sorted(package.rglob("*")):
        if not path.is_file() or path == sums_path:
            continue
        relative = path.relative_to(package).as_posix()
        sums.append(f"{sha256_file(path)}  {relative}")
    sums_path.write_text("\n".join(sums) + "\n", encoding="utf-8")
    print(f"package: {package}")
    print(f"shared library: {args.shared_lib} sha256={shared_sha}")
    print(f"files: {len(sums)} checksummed; manifest wgpu-native-meta/build-manifest.json")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
