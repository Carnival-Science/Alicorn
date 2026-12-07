#!/usr/bin/env python3
"""Exercise the public package scripts from a clean external app directory."""

from __future__ import annotations

import argparse
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import textwrap


RUN_PROBE_SOURCE = """\
package main

import "core:os"

TOOLING_PROBE_COMPILER_ARGUMENT :: #config(TOOLING_PROBE_COMPILER_ARGUMENT, false)

main :: proc() {
    if !TOOLING_PROBE_COMPILER_ARGUMENT { os.exit(40) }
    received_probe_argument := false
    for argument in os.args[1:] {
        if argument == "--tooling-probe=one argument with spaces" {
            received_probe_argument = true
        }
    }
    if !received_probe_argument { os.exit(41) }
    if err := os.write_entire_file_from_string("run-working-directory.txt", "package-root"); err != nil {
        os.exit(42)
    }
    os.exit(23)
}
"""

RUN_PROBE_TEST = """\
package main

import "core:testing"

@(test)
test_external_package_target_runs :: proc(t: ^testing.T) {
    testing.expect(t, true)
}
"""


def powershell_literal(value: str) -> str:
    return "'" + value.replace("'", "''") + "'"


def run_step(name: str, command: list[str], cwd: pathlib.Path, expected: int | None = 0) -> None:
    result = subprocess.run(command, cwd=cwd, text=True, capture_output=True, check=False)
    failed = result.returncode == 0 if expected is None else result.returncode != expected
    if failed:
        raise RuntimeError(
            f"{name} exited {result.returncode}, expected "
            f"{'a nonzero status' if expected is None else expected}\n"
            f"command: {command!r}\nstdout:\n{result.stdout}\nstderr:\n{result.stderr}"
        )
    print(f"PASS {name} exit={result.returncode}")


def powershell_script(
    powershell: str,
    wrapper: pathlib.Path,
    body: str,
    cwd: pathlib.Path,
    expected: int | None = 0,
) -> None:
    # A script's final native-command status is not automatically the pwsh
    # process exit status. Make the wrapper's result explicit so this probes
    # the public script's status all the way back to the parent process.
    wrapper.write_text(
        body.rstrip() + "\nif ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }\n",
        encoding="utf-8",
    )
    run_step(
        wrapper.stem,
        [powershell, "-NoLogo", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(wrapper)],
        cwd,
        expected,
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--odin", help="Odin compiler executable; defaults to PATH")
    args = parser.parse_args()

    root = pathlib.Path(__file__).resolve().parents[1]
    odin = args.odin or shutil.which("odin")
    if not odin:
        parser.error("Odin was not found; pass --odin PATH")
    odin_requested_path = str(pathlib.Path(odin).absolute())
    odin = str(pathlib.Path(odin).resolve())

    if sys.platform == "darwin":
        # Homebrew commonly exposes Odin as a symlink from bin/ while the
        # compiler's vendored dylibs live under Cellar/libexec/. The WebGPU
        # RPATH must be based on Odin's reported root, not the symlink parent.
        common = root / "tools" / "common.sh"
        rpath_script = (
            f'. "{common}"; '
            'alicorn_macos_shared_wgpu_flags "$1"'
        )
        rpath = subprocess.run(
            ["bash", "-c", rpath_script, "alicorn-wgpu-rpath-test", odin_requested_path],
            text=True,
            capture_output=True,
            check=False,
        )
        if rpath.returncode != 0:
            raise RuntimeError(f"Could not resolve Odin's WebGPU RPATH:\n{rpath.stderr}")
        expected_wgpu_root = pathlib.Path(
            subprocess.run([odin_requested_path, "root"], text=True, capture_output=True, check=True).stdout.strip()
        ) / "vendor" / "wgpu" / "lib"
        if str(expected_wgpu_root) not in rpath.stdout:
            raise RuntimeError(
                f"Odin's WebGPU RPATH does not use its distribution root: {rpath.stdout.strip()}"
            )

    is_windows = os.name == "nt"
    if is_windows:
        powershell = shutil.which("pwsh") or shutil.which("powershell")
        if not powershell:
            raise RuntimeError("PowerShell was not found on PATH.")
        script_suffix = ".ps1"
    else:
        powershell = ""
        if not shutil.which("bash"):
            raise RuntimeError("bash was not found on PATH.")
        script_suffix = ".sh"

    with tempfile.TemporaryDirectory(prefix="alicorn tooling acceptance ") as temporary:
        temp = pathlib.Path(temporary)
        app = temp / "external app with spaces"
        unrelated = temp / "unrelated working directory"
        output_directory = pathlib.Path("custom output with spaces")
        app.mkdir()
        unrelated.mkdir()
        (app / "main.odin").write_text(textwrap.dedent(RUN_PROBE_SOURCE), encoding="utf-8")
        (app / "main_test.odin").write_text(textwrap.dedent(RUN_PROBE_TEST), encoding="utf-8")
        if (app / "build").exists():
            raise RuntimeError("The fresh application unexpectedly has a build directory.")

        test_script = root / "tools" / f"test{script_suffix}"
        check_script = root / "tools" / f"check{script_suffix}"
        build_consumer_script = root / "tools" / f"build_consumer{script_suffix}"
        run_script = root / "tools" / f"run{script_suffix}"
        source = app / "main.odin"

        if is_windows:
            app_tools = root / "tools" / "app_tools.ps1"
            renderer_selection_command = (
                f". {powershell_literal(str(app_tools))}\n"
                "if (-not (Test-AlicornWgpuShared -WebGPU)) { exit 51 }\n"
                "if (Test-AlicornWgpuShared -Arguments @('-define:WGPU_SHARED=false') -WebGPU) { exit 52 }\n"
                "if (-not (Test-AlicornWgpuShared -Arguments @('-define:WGPU_SHARED=true'))) { exit 53 }\n"
            )
            test_command = (
                f"& {powershell_literal(str(test_script))} {powershell_literal(str(source))} "
                f"-Odin {powershell_literal(odin)} "
                "-OdinArgs @('-o:speed', '-define:TOOLING_PROBE_COMPILER_ARGUMENT=true')"
            )
            check_command = (
                f"& {powershell_literal(str(check_script))} {powershell_literal(str(app))} "
                f"-Odin {powershell_literal(odin)} "
                "-OdinArgs @('-define:TOOLING_PROBE_COMPILER_ARGUMENT=true')"
            )
            legacy_output = temp / "compatibility output with spaces" / "probe.exe"
            legacy_command = (
                f"& {powershell_literal(str(build_consumer_script))} -App {powershell_literal(str(app))} "
                f"-Odin {powershell_literal(odin)} -Output {powershell_literal(str(legacy_output))}"
            )
            output_argument = output_directory / "run probe.exe"
            output = unrelated / output_argument
            run_command = (
                f"& {powershell_literal(str(run_script))} {powershell_literal(str(source))} "
                f"-Odin {powershell_literal(odin)} -Output {powershell_literal(str(output_argument))} "
                "-OdinArgs @('-o:speed', '-define:TOOLING_PROBE_COMPILER_ARGUMENT=true') "
                "-AppArgs @('--tooling-probe=one argument with spaces')"
            )
            invalid_compiler_argument = (
                f"& {powershell_literal(str(run_script))} {powershell_literal(str(source))} "
                f"-Odin {powershell_literal(odin)} "
                "-OdinArgs @('-this-is-not-an-odin-compiler-argument')"
            )
            powershell_script(
                powershell,
                temp / "renderer selection.ps1",
                renderer_selection_command,
                unrelated,
            )
            powershell_script(powershell, temp / "test target.ps1", test_command, unrelated)
            if not (app / "build").is_dir():
                raise RuntimeError("Targeted test did not create its fresh build directory.")
            if not (app / "build" / "SDL3.dll").is_file():
                raise RuntimeError("Targeted Windows test did not stage SDL3.dll into its fresh output directory.")
            powershell_script(powershell, temp / "check target.ps1", check_command, unrelated)
            powershell_script(powershell, temp / "compatibility build.ps1", legacy_command, unrelated)
            if not legacy_output.is_file():
                raise RuntimeError("The build_consumer compatibility wrapper did not create its output.")
            release_output = temp / "release output with spaces" / "probe.exe"
            release_command = (
                f"& {powershell_literal(str(root / 'tools' / 'build.ps1'))} {powershell_literal(str(source))} "
                f"-Odin {powershell_literal(odin)} -Release -Output {powershell_literal(str(release_output))} "
                "-OdinArgs @('-o:speed', '-define:TOOLING_PROBE_COMPILER_ARGUMENT=true')"
            )
            powershell_script(powershell, temp / "release build.ps1", release_command, unrelated)
            if not release_output.is_file():
                raise RuntimeError("The release build did not create its output with an explicit optimization argument.")
            powershell_script(powershell, temp / "run target.ps1", run_command, unrelated, expected=23)
            powershell_script(
                powershell,
                temp / "invalid compiler argument.ps1",
                invalid_compiler_argument,
                unrelated,
                expected=None,
            )
        else:
            compiler_args = ["-o:speed", "-define:TOOLING_PROBE_COMPILER_ARGUMENT=true"]
            test_command = ["bash", str(test_script), str(source), "--odin", odin, *compiler_args]
            check_command = [
                "bash", str(check_script), str(app), "--odin", odin,
                "-define:TOOLING_PROBE_COMPILER_ARGUMENT=true",
            ]
            legacy_output = temp / "compatibility output with spaces" / "probe"
            legacy_command = [
                "bash", str(build_consumer_script), "--app", str(app), "--odin", odin,
                "--output", str(legacy_output),
            ]
            output_argument = output_directory / "run probe"
            output = unrelated / output_argument
            run_command = [
                "bash", str(run_script), str(source), "--odin", odin, "--output", str(output_argument),
                *compiler_args, "--", "--tooling-probe=one argument with spaces",
            ]
            invalid_compiler_argument = [
                "bash", str(run_script), str(source), "--odin", odin,
                "-this-is-not-an-odin-compiler-argument",
            ]
            run_step("test target", test_command, unrelated)
            if not (app / "build").is_dir():
                raise RuntimeError("Targeted test did not create its fresh build directory.")
            run_step("check target", check_command, unrelated)
            run_step("build_consumer compatibility", legacy_command, unrelated)
            if not legacy_output.is_file():
                raise RuntimeError("The build_consumer compatibility wrapper did not create its output.")
            release_output = temp / "release output with spaces" / "probe"
            release_command = [
                str(root / "tools" / "build.sh"), str(source), "--odin", odin, "--release",
                "--output", str(release_output), "-o:speed", "-define:TOOLING_PROBE_COMPILER_ARGUMENT=true",
            ]
            run_step("release build with explicit optimization", release_command, unrelated)
            if not release_output.is_file():
                raise RuntimeError("The release build did not create its output with an explicit optimization argument.")
            run_step("run target", run_command, unrelated, expected=23)
            run_step("invalid compiler argument propagation", invalid_compiler_argument, unrelated, expected=None)

        marker = app / "run-working-directory.txt"
        if not marker.is_file() or marker.read_text(encoding="utf-8") != "package-root":
            raise RuntimeError("run did not launch from the application package directory.")
        if (unrelated / marker.name).exists():
            raise RuntimeError("run wrote its relative output into the caller's working directory.")
        if not output.is_file():
            raise RuntimeError(f"run did not build the requested output path: {output}")

    print("PASS paths with spaces, Odin args, app args, relative output, package working directory, fresh test directory, exit propagation")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"FAIL {exc}", file=sys.stderr)
        raise SystemExit(1)
