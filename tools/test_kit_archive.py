#!/usr/bin/env python3
"""Run Kit package tests and an external import check from an extracted archive."""

from __future__ import annotations

import argparse
import pathlib
import subprocess
import sys


def run(root: pathlib.Path, odin: str | None) -> int:
    root = root.resolve(strict=True)
    windows = sys.platform == "win32"
    suffix = ".ps1" if windows else ".sh"
    shell = ["pwsh", "-NoProfile", "-File"] if windows else ["bash"]
    odin_option = ["-Odin" if windows else "--odin", odin] if odin else []

    targets: set[pathlib.Path] = set()
    for parent in (root / "kit", root / "kit" / "examples"):
        for test_file in parent.glob("*/*_test.odin"):
            targets.add(test_file.parent)
    if not targets:
        raise ValueError("the archive contains no Kit package or example tests")

    for target in sorted(targets):
        relative = target.relative_to(root).as_posix()
        command = shell + [str(root / "tools" / f"test{suffix}"), str(target)] + odin_option
        print(f"==> testing {relative}", flush=True)
        subprocess.run(command, cwd=root, check=True)

    external_consumer = root / "kit/tests/external_consumer/path1_packages"
    if not (external_consumer / "main.odin").is_file():
        raise ValueError("the public Kit external-consumer fixture is missing")
    command = shell + [str(root / "tools" / f"check{suffix}"), str(external_consumer)] + odin_option
    print("==> checking an external application importing Kit packages", flush=True)
    subprocess.run(command, cwd=root, check=True)
    print(f"PASS: {len(targets)} Kit package/example test targets and one external app", flush=True)
    return len(targets) + 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=pathlib.Path, default=pathlib.Path(__file__).resolve().parents[1])
    parser.add_argument("--odin", help="Odin compiler executable")
    args = parser.parse_args()
    try:
        run(args.root, args.odin)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"test_kit_archive: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
