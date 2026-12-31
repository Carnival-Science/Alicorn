#!/usr/bin/env python3
"""Check the build contract by using it as another build system would.

An application outside this repository is checked, built and started with only
the arguments and files that --print-config names, never through tools/build.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import hashlib
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
WINDOWS = os.name == "nt"

# Links the whole native host, and returns before it opens a window.
APPLICATION = """\
package main

import "core:os"
import ui "alicorn:ui"
{imports}
OWN :: #config(OWN_SETTING, 0)

App :: struct {{}}

render :: proc(app: ^App, ctx: ^ui.UI) {{
    ui.text(ctx, "Linked")
}}

main :: proc() {{
    if len(os.args) > 1 {{ os.exit(OWN) }}
    app: App
    {run}(&app, render)
}}
"""


def expect(condition: bool, message: str) -> None:
    if not condition:
        raise RuntimeError(message)


def execute(command: list[str], cwd: pathlib.Path, env: dict[str, str] | None = None) -> subprocess.CompletedProcess:
    return subprocess.run(command, cwd=cwd, env=env, text=True, encoding="utf-8", capture_output=True, check=False)


def powershell_literal(value: str) -> str:
    return "'" + value.replace("'", "''") + "'"


class Contract:
    def __init__(self, odin: str, directory: pathlib.Path) -> None:
        self.odin = odin
        self.directory = directory

    def request(self, *, webgpu: bool = False, release: bool = False, arguments: tuple[str, ...] = (),
                env: dict[str, str] | None = None, odin: str | None = None) -> subprocess.CompletedProcess:
        odin = odin or self.odin
        if WINDOWS:
            shell = shutil.which("pwsh") or shutil.which("powershell")
            expect(shell is not None, "PowerShell was not found on PATH.")
            body = f"& {powershell_literal(str(ROOT / 'tools/build.ps1'))} -PrintConfig -Odin {powershell_literal(odin)}"
            if not webgpu:
                body += " -Renderer SDL_GPU"
            if release:
                body += " -Release"
            if arguments:
                body += f" -OdinArgs @({', '.join(powershell_literal(a) for a in arguments)})"
            handle, script = tempfile.mkstemp(suffix=".ps1", dir=self.directory)
            with os.fdopen(handle, "w", encoding="utf-8") as stream:
                stream.write(body + "\nexit $LASTEXITCODE\n")
            command = [shell, "-NoLogo", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(script)]
        else:
            command = ["bash", str(ROOT / "tools/build.sh"), "--print-config", "--odin", odin]
            command += [] if webgpu else ["--sdl-gpu"]
            command += ["--release"] if release else []
            command += arguments
        return execute(command, self.directory, env)

    def read(self, **options) -> dict:
        result = self.request(**options)
        expect(result.returncode == 0, f"--print-config failed:\n{result.stderr}")
        # json.loads rejects anything printed before or after the document.
        return json.loads(result.stdout.removeprefix("\ufeff"))


def check_document(config: dict, webgpu: bool) -> None:
    expect(config["schemaVersion"] == 1, "unexpected schemaVersion")
    expect(config["renderer"] == ("webgpu" if webgpu else "sdl_gpu"), "wrong renderer")
    odin = config["odin"]
    expect({"alicorn", "accesskit", "accesskit_c"} <= set(odin["collections"]), "a required collection is missing")
    for name, path in odin["collections"].items():
        expect(pathlib.Path(path).is_absolute() and pathlib.Path(path).is_dir(), f"collection {name} is not a directory: {path}")
        expect(f"-collection:{name}={path}" in odin["checkArguments"], f"checkArguments omits collection {name}")
    expect((odin["defines"].get("WGPU_SHARED") == "true") == webgpu, "WebGPU alone must select the shared library")
    linker = [a for a in odin["compilerArguments"] if a.startswith("-extra-linker-flags:")]
    expect(linker == [f"-extra-linker-flags:{odin['linkerFlags']}"], "Odin accepts exactly one linker flag argument")
    expect(not any(a.startswith("-extra-linker-flags:") for a in odin["checkArguments"]), "odin check rejects linker flags")
    names = [item["name"].lower() for item in config["runtimeFiles"]]
    expect(any("sdl3" in name for name in names), "SDL3 is not listed")
    expect(any("wgpu" in name for name in names) == webgpu, "wgpu-native must be listed for WebGPU alone")
    for item in config["runtimeFiles"]:
        if item["source"] is None:
            print(f"note: this machine has no {item['name']}")
            continue
        data = pathlib.Path(item["source"]).read_bytes()
        expect(hashlib.sha256(data).hexdigest() == item["sha256"], f"wrong hash for {item['name']}")
    notices = [item["name"] for item in config["licenses"]]
    expect(len(notices) == len(set(notices)), "two notices share a file name")
    expect(("wgpu-native-LICENSE-MIT.txt" in notices) == webgpu, "wgpu-native notices must follow the renderer")
    expect(("wgpu-native-THIRD-PARTY-NOTICES.md" in notices) == webgpu, "complete wgpu-native notices must follow the renderer")
    provenance = config.get("wgpuNative")
    if webgpu:
        expect(isinstance(provenance, dict), "webgpu config needs wgpuNative provenance")
        expect(provenance["supplier"] in ("official", "alicorn-overlay"), "unexpected wgpu-native supplier")
        expect(re.fullmatch(r"[0-9a-f]{40}", provenance["sourceRevision"]) is not None, "wgpu-native source revision must be a commit SHA")
        expect(isinstance(provenance["patches"], list), "wgpu-native patches must be a list")
        for patch in provenance["patches"]:
            expect(set(patch) == {"file", "sha256"}, "unexpected patch provenance shape")
            expect(re.fullmatch(r"[0-9a-f]{64}", patch["sha256"]) is not None, "patch hash must be pinned")
        wgpu_runtime = next(item for item in config["runtimeFiles"] if "wgpu" in item["name"].lower())
        expect(provenance["binarySha256"] == wgpu_runtime["sha256"], "provenance binary hash must match runtime file")
        expected_binary = (
            "lib/wgpu_native.dll" if sys.platform == "win32"
            else "lib/libwgpu_native.dylib" if sys.platform == "darwin"
            else "lib/libwgpu_native.so"
        )
        expect(provenance["binary"] == expected_binary, "unexpected wgpu-native binary path")
        expect(provenance["archive"]["url"].startswith(("https://", "file://")), "unexpected wgpu-native archive URL")
        expect(re.fullmatch(r"[0-9a-f]{64}", provenance["archive"]["sha256"]) is not None, "archive hash must be pinned")
        if provenance["supplier"] == "official":
            expect(provenance["patches"] == [], "official release must record no Alicorn patches")
        else:
            expect(len(provenance["patches"]) >= 1, "overlay must record its applied patches")
    else:
        expect(provenance is None, "sdl_gpu config must not report wgpuNative provenance")
    for item in config["licenses"]:
        if item["source"] is None:
            print(f"note: this machine has no {item['name']}")
        else:
            expect(pathlib.Path(item["source"]).stat().st_size > 0, f"empty notice {item['name']}")


def build_from_document(contract: Contract, webgpu: bool) -> None:
    label = "webgpu" if webgpu else "sdl_gpu"
    own_libraries = contract.directory / "own_libraries"
    own_libraries.mkdir(exist_ok=True)
    # Odin passes these through a shell, so the application quotes its own paths.
    own_flag = f'/LIBPATH:"{own_libraries}"' if WINDOWS else f'-L"{own_libraries}"'
    config = contract.read(webgpu=webgpu, arguments=("-define:OWN_SETTING=23", f"-extra-linker-flags:{own_flag}"))
    check_document(config, webgpu)
    odin = config["odin"]
    expect(odin["linkerFlags"].startswith(own_flag + " "), "the application's linker flags must come first")
    expect(odin["defines"]["OWN_SETTING"] == "23", "the application's define was lost")

    app = contract.directory / f"{label} app"
    app.mkdir()
    imports = 'import webgpu "alicorn:ui/webgpu"\n' if webgpu else ""
    (app / "main.odin").write_text(
        APPLICATION.format(imports=imports, run="webgpu.run" if webgpu else "ui.run"), encoding="utf-8")
    checked = execute([odin["executable"], "check", str(app), *odin["checkArguments"]], contract.directory)
    expect(checked.returncode == 0, f"odin check with checkArguments failed:\n{checked.stderr}")
    # The output name matches the directory, as tools/build would choose it.
    executable = app / ("probe.exe" if WINDOWS else "probe")
    built = execute([odin["executable"], "build", str(app), *odin["compilerArguments"], f"-out:{executable}"], contract.directory)
    expect(built.returncode == 0, f"odin build with compilerArguments failed:\n{built.stdout}\n{built.stderr}")
    if WINDOWS:
        for item in config["runtimeFiles"]:
            if item["source"] is not None:
                shutil.copy2(item["source"], app / item["name"])
    started = execute([str(executable), "--exit"], app)
    expect(started.returncode == 23, f"the application did not start: {started.returncode}\n{started.stderr}")
    print(f"PASS {label}: checked, built and started from the contract alone")


def check_webgpu(contract: Contract) -> None:
    available = contract.request(webgpu=True)
    if available.returncode == 0:
        build_from_document(contract, webgpu=True)
        return
    expect("wgpu-native" in available.stderr and available.stdout.strip() == "",
           f"a missing wgpu-native must be named:\n{available.stderr}")
    print("SKIP webgpu: this Odin distribution has no shared wgpu-native library")


def check_renderer_define(contract: Contract) -> None:
    """The application's own define selects the renderer without another option."""
    config = contract.read(webgpu=True, arguments=("-define:ALICORN_RENDERER=sdl_gpu",))
    check_document(config, webgpu=False)
    print("PASS the contract follows an ALICORN_RENDERER define")


def compare_with_scripts(contract: Contract) -> None:
    """Record what build.sh, test.sh and check.sh pass to Odin and compare it."""
    app = contract.directory / "recorded app"
    app.mkdir()
    (app / "main.odin").write_text("package main\nmain :: proc() {}\n", encoding="utf-8")
    log = contract.directory / "arguments"
    recorder = contract.directory / "recording odin"
    recorder.write_text(
        "#!/bin/sh\n"
        'case "$1" in\n'
        f"\tbuild|test|check) printf '%s\\n' \"$@\" > '{log}' ;;\n"
        f"\t*) exec '{contract.odin}' \"$@\" ;;\n"
        "esac\n",
        encoding="utf-8",
    )
    recorder.chmod(0o755)
    own = ("-define:OWN=1", "-extra-linker-flags:-L/own one", "-collection:own=/own", "-extra-linker-flags:-lm")
    for webgpu in (False, True):
        if webgpu and contract.request(webgpu=True).returncode != 0:
            continue
        config = contract.read(webgpu=webgpu, release=True, arguments=own, odin=str(recorder))
        expect("-extra-linker-flags:-L/own one -lm " in " ".join(config["odin"]["compilerArguments"]), "linker flags were not merged")
        options = ["--odin", str(recorder), "--release", *([] if webgpu else ["--sdl-gpu"])]
        for script in ("build", "test"):
            ran = execute(["bash", str(ROOT / f"tools/{script}.sh"), str(app), *options, *own], contract.directory)
            expect(ran.returncode == 0, f"{script}.sh failed:\n{ran.stderr}")
            passed = log.read_text(encoding="utf-8").splitlines()
            passed = [a for a in passed[2:] if not a.startswith("-out:")]
            expected = config["odin"]["compilerArguments"]
            expect(passed == expected, f"{script}.sh and the contract differ:\n{passed}\n{expected}")
        ran = execute(["bash", str(ROOT / "tools/check.sh"), str(app), *options[:2], *([] if webgpu else ["--sdl-gpu"])], contract.directory)
        expect(ran.returncode == 0, f"check.sh failed:\n{ran.stderr}")
        collections = {a for a in log.read_text(encoding="utf-8").splitlines() if a.startswith("-collection:")}
        expect(collections == {a for a in config["odin"]["checkArguments"] if a.startswith("-collection:")} - {"-collection:own=/own"},
               "check.sh and the contract use different collections")
    print("PASS build.sh, test.sh and check.sh pass what the contract prints")


def check_powershell_assignment(contract: Contract) -> None:
    """A PowerShell script calls build.ps1 itself instead of starting a process."""
    script = contract.directory / "assign.ps1"
    script.write_text(
        f"$Json = & {powershell_literal(str(ROOT / 'tools/build.ps1'))} -PrintConfig -Odin {powershell_literal(contract.odin)}\n"
        "$Config = $Json | Out-String | ConvertFrom-Json\n"
        "Write-Output \"schema=$($Config.schemaVersion)\"\n", encoding="utf-8")
    shell = shutil.which("pwsh") or shutil.which("powershell")
    result = execute([shell, "-NoLogo", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(script)], contract.directory)
    expect(result.stdout.strip() == "schema=1", f"the result cannot be assigned in PowerShell:\n{result.stdout}\n{result.stderr}")
    print("PASS a PowerShell script can assign the result")


def check_failures(contract: Contract) -> None:
    missing = contract.request(odin=str(contract.directory / "no odin here"))
    expect(missing.returncode != 0 and missing.stdout.strip() == "", "a failure must print no JSON")
    # PowerShell colors an error and wraps it to the width of the console.
    message = re.sub(r"\x1b\[[0-9;]*m|[\s|]", "", missing.stderr)
    expect("noodinhere" in message, f"the missing compiler is not named:\n{missing.stderr}")
    relative = contract.request(env={**os.environ, "ALICORN_CACHE_DIR": "relative"})
    expect(relative.returncode != 0 and "ALICORN_CACHE_DIR" in relative.stderr, "a relative cache directory must be refused")
    print("PASS failures print no JSON and name what is wrong")


def check_constants(config: dict) -> None:
    sys.path.insert(0, str(ROOT / "tools"))
    import package_macos

    for path in ("build_config.sh", "build_config.ps1"):
        text = (ROOT / "tools" / path).read_text(encoding="utf-8")
        versions = re.findall(r"(?i)WGPU_?NATIVE_?VERSION\s*=\s*'?([0-9.]+)", text)
        expect(versions == [package_macos.WGPU_NATIVE_VERSION], f"{path} names another wgpu-native version: {versions}")
    accesskit = next(item for item in config["dependencies"] if item["name"] == "AccessKit")
    expect(accesskit["version"] == package_macos.ACCESSKIT_VERSION, f"unexpected AccessKit version: {accesskit}")
    for line in (ROOT / "dependencies/notices.tsv").read_text(encoding="utf-8").splitlines():
        if line.startswith("#"):
            continue
        fields = line.split("\t")
        expect(len(fields) == 5, f"malformed notice: {line!r}")
        expect(fields[3] != "alicorn" or (ROOT / fields[4]).is_file(), f"missing notice: {fields[4]}")
    manifest = json.loads((ROOT / "dependencies/wgpu-native-dist.json").read_text(encoding="utf-8"))
    expect(manifest["upstream"]["tag"] == "v" + package_macos.WGPU_NATIVE_VERSION, "manifest upstream tag disagrees with packager")
    expect(manifest["upstream"]["revision"] == package_macos.WGPU_NATIVE_SOURCE_REVISION, "manifest revision disagrees with packager")
    for variant in ("baseline", "memory-hints"):
        for patch in manifest["variants"][variant]["patches"]:
            source = ROOT / "dependencies/patches" / patch["file"]
            expect(source.is_file(), f"missing patch fixture {patch['file']}")
            expect(hashlib.sha256(source.read_bytes()).hexdigest() == patch["sha256"], f"patch hash disagrees for {patch['file']}")
    print("PASS versions and notices agree with the packagers")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--odin", help="Odin compiler executable; defaults to ALICORN_ODIN, then PATH")
    args = parser.parse_args()
    odin = args.odin or os.environ.get("ALICORN_ODIN") or "odin"
    odin = shutil.which(odin)
    if not odin:
        parser.error("Odin was not found; pass --odin PATH")
    with tempfile.TemporaryDirectory(prefix="alicorn build contract ") as directory:
        contract = Contract(str(pathlib.Path(odin).absolute()), pathlib.Path(directory).resolve())
        check_constants(contract.read(webgpu=False))
        # Independent of each other, and each mostly waits for the compiler.
        steps = [check_failures, check_renderer_define, lambda c: build_from_document(c, webgpu=False), check_webgpu]
        steps.append(check_powershell_assignment if WINDOWS else compare_with_scripts)
        with concurrent.futures.ThreadPoolExecutor() as pool:
            for step in [pool.submit(step, contract) for step in steps]:
                step.result()
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except RuntimeError as error:
        print(f"FAIL {error}", file=sys.stderr)
        raise SystemExit(1)
