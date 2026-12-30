#!/usr/bin/env python3
"""Build and verify an unsigned Alicorn macOS .app bundle."""

from __future__ import annotations

import argparse
import atexit
import ctypes
import hashlib
import json
import os
import pathlib
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile

SDL_VERSION = "3.4.20"
SDL_SOURCE = "https://github.com/libsdl-org/SDL/releases/download/release-3.4.20/SDL3-3.4.20.tar.gz"
SDL_SOURCE_SHA256 = "f3bb06f55bed9557227a700af2ea62e49497ebdf58037732a731a5fb3ef8581f"
WGPU_NATIVE_VERSION = "29.0.1.1"
WGPU_NATIVE_SOURCE_REVISION = "6aed50955d934ac36049ba8d002034841633ae02"
ACCESSKIT_VERSION = "0.23.1"
ACCESSKIT_ARCHIVE_URL = "https://github.com/AccessKit/accesskit-c/releases/download/0.23.1/accesskit-c-0.23.1.zip"
ACCESSKIT_ARCHIVE_SHA256 = "35b7ca8a6f1e038b5da35e1e9e5a0adaed9bfcf21e1496d29598fbbadcc7043f"


def run(*args: str, capture: bool = False) -> str:
    result = subprocess.run(args, check=True, text=True, capture_output=capture)
    return result.stdout if capture else ""


def sha256(path: pathlib.Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def sdl_source_provenance() -> dict[str, str]:
    # Release builds use the same pinned SDL archive for either linkage mode.
    return {
        "sdlSource": SDL_SOURCE,
        "sdlSourceSha256": SDL_SOURCE_SHA256,
    }


def detect_sdl_runtime_version(path: pathlib.Path) -> str:
    """Read SDL_GetVersion from the exact dynamic library being packaged."""
    library = ctypes.CDLL(str(path.resolve(strict=True)))
    get_version = library.SDL_GetVersion
    get_version.argtypes = []
    get_version.restype = ctypes.c_int
    encoded = get_version()
    if encoded <= 0:
        raise RuntimeError(f"SDL_GetVersion returned an invalid version number: {encoded}")
    major, remainder = divmod(encoded, 1_000_000)
    minor, patch = divmod(remainder, 1_000)
    return f"{major}.{minor}.{patch}"


def validate_sdl_runtime_version(detected: str, declared: str) -> None:
    if detected != declared:
        raise RuntimeError(
            f"SDL runtime version mismatch: package expects {declared}, "
            f"but the supplied library reports {detected}"
        )
    if detected != SDL_VERSION:
        raise RuntimeError(
            f"macOS Alicorn requires SDL {SDL_VERSION}; "
            f"the supplied runtime reports {detected}"
        )


def validate_smoke_output(output: str, expected_version: str) -> None:
    version = re.search(r"\bsdl3_version\s+(\d+)\s+(\d+)\s+(\d+)", output)
    if version is None or ".".join(version.groups()) != expected_version:
        actual = ".".join(version.groups()) if version else "missing"
        raise RuntimeError(f"Launch smoke used SDL {actual}; expected {expected_version}")
    if "SDL application PASS" not in output:
        raise RuntimeError("Launch smoke exited without the host completion summary")
    submissions = re.search(r"\bsubmissions\s+(\d+)", output)
    if submissions is None or int(submissions.group(1)) < 1:
        raise RuntimeError("Launch smoke completed without a GPU frame submission")


def validate_webgpu_smoke_output(output: str) -> None:
    if re.search(r"\[alicorn-webgpu\] adapter backend=", output) is None:
        raise RuntimeError("WebGPU package smoke did not report a selected adapter")
    frames = re.search(r"\[alicorn-webgpu-workload\] frames_presented=(\d+)", output)
    if frames is None or int(frames.group(1)) < 1:
        raise RuntimeError("WebGPU package smoke exited without presenting a frame")


def validate_wgpu_linkage_inputs(
    wgpu_runtime: pathlib.Path | None,
    wgpu_static_library: pathlib.Path | None,
    require_webgpu: bool,
) -> tuple[pathlib.Path | None, pathlib.Path | None]:
    if wgpu_runtime is not None and wgpu_static_library is not None:
        raise ValueError("Choose either --wgpu-runtime or --wgpu-static-library, not both")
    if require_webgpu and wgpu_runtime is None and wgpu_static_library is None:
        raise ValueError("WebGPU first-present validation requires a shared runtime or static library")
    if wgpu_runtime is not None:
        wgpu_runtime = wgpu_runtime.resolve(strict=True)
        if not wgpu_runtime.is_file() or wgpu_runtime.name != "libwgpu_native.dylib":
            raise ValueError("The shared WebGPU runtime must be Odin's libwgpu_native.dylib")
    if wgpu_static_library is not None:
        wgpu_static_library = wgpu_static_library.resolve(strict=True)
        if not wgpu_static_library.is_file() or wgpu_static_library.name != "libwgpu_native.a":
            raise ValueError("The static WebGPU library must be Odin's libwgpu_native.a")
    return wgpu_runtime, wgpu_static_library


def collect_private_libraries(
    source_dir: pathlib.Path,
    metadata_entries: list[str],
    explicit_paths: list[pathlib.Path],
    wgpu_runtime: pathlib.Path | None,
) -> dict[str, pathlib.Path]:
    if not isinstance(metadata_entries, list):
        raise ValueError("privateLibraries must be a JSON array of relative dylib paths")
    sources: dict[str, pathlib.Path] = {}
    candidates = [source_dir / relative for relative in metadata_entries]
    candidates.extend(explicit_paths)
    if wgpu_runtime is not None:
        candidates.append(wgpu_runtime)
    for candidate in candidates:
        source = candidate.resolve(strict=True)
        if source.suffix.casefold() != ".dylib":
            raise ValueError(f"macOS private libraries must be .dylib files: {source}")
        key = source.name.casefold()
        if key in sources:
            raise ValueError(f"Duplicate private library basename: {source.name}")
        sources[key] = source
    if wgpu_runtime is not None and pathlib.Path(wgpu_runtime).name != "libwgpu_native.dylib":
        raise ValueError("The WebGPU runtime must be Odin's libwgpu_native.dylib")
    return sources


def smoke_arguments(
    metadata: dict[str, object],
    overrides: list[str] | None,
    validation: str = "sdl-first-frame",
) -> list[str]:
    values = overrides if overrides is not None else metadata.get("smokeArguments", [])
    if not isinstance(values, list):
        raise ValueError("smokeArguments must be a JSON array of strings")
    if any(not isinstance(value, str) for value in values):
        raise ValueError("smokeArguments entries must be strings")
    result = [value for value in values if isinstance(value, str) and value.strip()]
    if not result:
        result = ["--idle-validation-seconds=2"]
    # WebGPU package validation reads the workload summary, which --timings
    # emits on exit. Keep application-provided --smoke arguments and the bounded
    # idle default, and add only the instrumentation needed to verify a frame.
    if validation == "webgpu-first-present" and "--timings" not in result:
        result.append("--timings")
    return result


def sdl_runtime_provenance(
    path: pathlib.Path,
    version: str,
    provider: str,
) -> dict[str, object]:
    provenance: dict[str, str] = {"provider": provider}
    if provider == "homebrew":
        provenance["formula"] = "sdl3"
    elif provider == "pinned-source":
        provenance["source"] = SDL_SOURCE
        provenance["sourceSha256"] = SDL_SOURCE_SHA256
    return {
        "sdlRuntime": {
            "inputFilename": path.name,
            "inputSha256": sha256(path),
            "detectedVersion": version,
            "provenance": provenance,
        },
    }


def otool_dependencies(path: pathlib.Path) -> list[str]:
    lines = run("otool", "-L", str(path), capture=True).splitlines()[1:]
    return [line.strip().split(" (compatibility version", 1)[0] for line in lines if line.strip()]


def is_sdl_runtime_install_name(dependency: str) -> bool:
    return re.fullmatch(r"(?:lib)?SDL3(?:\.\d+)*\.dylib", pathlib.Path(dependency).name, re.IGNORECASE) is not None


def otool_rpaths(path: pathlib.Path) -> list[str]:
    lines = [line.strip() for line in run("otool", "-l", str(path), capture=True).splitlines()]
    rpaths = []
    for index, line in enumerate(lines):
        if line == "cmd LC_RPATH":
            rpaths.extend(
                following.split(" (offset", 1)[0][5:]
                for following in lines[index + 1 : index + 4]
                if following.startswith("path ")
            )
    return rpaths


def remove_bundled_library_rpaths(image: pathlib.Path, sources: list[pathlib.Path]) -> None:
    """Drop the search paths a development build used for libraries now in the bundle.

    Any other build-machine path stays, and the bundle audit rejects it.
    """
    directories = {str(source.resolve().parent) for source in sources}
    for rpath in otool_rpaths(image):
        if rpath.startswith("/") and str(pathlib.Path(rpath).resolve()) in directories:
            run("install_name_tool", "-delete_rpath", rpath, str(image))


def add_framework_rpath(path: pathlib.Path) -> None:
    load_commands = run("otool", "-l", str(path), capture=True)
    if "@executable_path/../Frameworks" not in load_commands:
        run("install_name_tool", "-add_rpath", "@executable_path/../Frameworks", str(path))


def sign_local_bundle(app: pathlib.Path, images: list[pathlib.Path]) -> None:
    """Re-sign relocated Mach-O images and the enclosing unsigned bundle."""
    for image in images:
        run("codesign", "--force", "--sign", "-", "--timestamp=none", str(image))
    run("codesign", "--force", "--sign", "-", "--timestamp=none", str(app))
    run("codesign", "--verify", "--strict", "--deep", str(app))


def resolve_bundle_dependency(
    dependency: str,
    image: pathlib.Path,
    contents: pathlib.Path,
    frameworks: pathlib.Path,
    macos: pathlib.Path,
) -> pathlib.Path | None:
    if dependency.startswith(("/System/Library/", "/usr/lib/")):
        return None
    if dependency.startswith("@rpath/"):
        resolved = frameworks / dependency.removeprefix("@rpath/")
    elif dependency.startswith("@executable_path/"):
        resolved = macos / dependency.removeprefix("@executable_path/")
    elif dependency.startswith("@loader_path/"):
        resolved = image.parent / dependency.removeprefix("@loader_path/")
    elif dependency.startswith("/"):
        raise RuntimeError(f"Developer-machine dependency leaks from {image}: {dependency}")
    else:
        raise RuntimeError(f"Unsupported Mach-O dependency in {image}: {dependency}")
    bundle_root = contents.resolve()
    resolved = resolved.resolve()
    try:
        resolved.relative_to(bundle_root)
    except ValueError as error:
        raise RuntimeError(
            f"Bundled dependency escapes application bundle in {image}: {dependency}"
        ) from error
    if not resolved.exists():
        raise RuntimeError(f"Unresolved bundled dependency in {image}: {dependency}")
    return resolved


def validate_bundle_rpath(
    rpath: str,
    image: pathlib.Path,
    contents: pathlib.Path,
    macos: pathlib.Path,
) -> None:
    if rpath in ("/System/Library", "/usr/lib") or rpath.startswith(
        ("/System/Library/", "/usr/lib/")
    ):
        return
    if rpath == "@executable_path":
        resolved = macos
    elif rpath.startswith("@executable_path/"):
        resolved = macos / rpath.removeprefix("@executable_path/")
    elif rpath == "@loader_path":
        resolved = image.parent
    elif rpath.startswith("@loader_path/"):
        resolved = image.parent / rpath.removeprefix("@loader_path/")
    else:
        raise RuntimeError(f"Unsupported/developer-machine LC_RPATH in {image}: {rpath}")

    try:
        resolved.resolve().relative_to(contents.resolve())
    except ValueError as error:
        raise RuntimeError(f"LC_RPATH escapes application bundle in {image}: {rpath}") from error



def accesskit_locations(root: pathlib.Path) -> tuple[pathlib.Path, pathlib.Path]:
    """The AccessKit C cache and binding checkout that tools/accesskit.sh prepares."""
    shared = os.environ.get("ALICORN_CACHE_DIR")
    if shared:
        pin = json.loads((root / "dependencies/odin-accesskit.json").read_text(encoding="utf-8"))
        cache, binding = pathlib.Path(shared) / "accesskit", pathlib.Path(shared) / "odin-accesskit" / pin["commit"]
    else:
        cache, binding = root / ".deps/accesskit", root / ".deps/odin-accesskit"
    return pathlib.Path(os.environ.get("ACCESSKIT_CACHE_ROOT", cache)), binding


def accesskit_notice_inputs(
    args: argparse.Namespace,
    alicorn_root: pathlib.Path | None = None,
) -> dict[str, pathlib.Path]:
    """Resolve notices from the verified build cache, with explicit overrides."""
    root = (alicorn_root or getattr(args, "alicorn_root", pathlib.Path(__file__).resolve().parents[1])).resolve()
    cache_root, binding = accesskit_locations(root)
    distribution = cache_root / f"accesskit-c-{ACCESSKIT_VERSION}"
    explicit = {
        "AccessKit-LICENSE-APACHE.txt": getattr(args, "accesskit_license_apache", None),
        "AccessKit-LICENSE-MIT.txt": getattr(args, "accesskit_license_mit", None),
        "AccessKit-LICENSE.chromium.txt": getattr(args, "accesskit_license_chromium", None),
        "AccessKit-AUTHORS.txt": getattr(args, "accesskit_authors", None),
        "odin-accesskit-LICENSE.txt": getattr(args, "accesskit_binding_license", None),
    }
    defaults = {
        "AccessKit-LICENSE-APACHE.txt": distribution / "LICENSE-APACHE",
        "AccessKit-LICENSE-MIT.txt": distribution / "LICENSE-MIT",
        "AccessKit-LICENSE.chromium.txt": distribution / "LICENSE.chromium",
        "AccessKit-AUTHORS.txt": distribution / "AUTHORS",
        "odin-accesskit-LICENSE.txt": binding / "LICENSE",
    }
    any_explicit = any(source is not None for source in explicit.values())
    any_default = any(source.is_file() for source in defaults.values())
    if not any_explicit and not any_default:
        return {}

    resolved: dict[str, pathlib.Path] = {}
    for name, override in explicit.items():
        source = override if override is not None else defaults[name]
        try:
            resolved[name] = source.resolve(strict=True)
        except FileNotFoundError as error:
            raise FileNotFoundError(
                f"Missing AccessKit package notice {name}; build through this Alicorn checkout first "
                "or pass the corresponding --accesskit-* path."
            ) from error
        if not resolved[name].is_file():
            raise ValueError(f"AccessKit package notice is not a file: {resolved[name]}")
    return resolved


def homebrew_sdl_prefix() -> pathlib.Path | None:
    brew = shutil.which("brew")
    if brew is None:
        return None
    result = subprocess.run([brew, "--prefix", "sdl3"], text=True, capture_output=True, check=False)
    if result.returncode != 0 or not result.stdout.strip():
        return None
    return pathlib.Path(result.stdout.strip())


def resolve_sdl_package_inputs(
    args: argparse.Namespace,
    alicorn_root: pathlib.Path | None = None,
) -> tuple[pathlib.Path, pathlib.Path | None, str, str]:
    """Fill common SDL package inputs from the build environment or Homebrew."""
    linkage = args.linkage
    runtime = getattr(args, "sdl_runtime", None)
    provider = getattr(args, "sdl_runtime_provider", "auto")
    prefix: pathlib.Path | None = None

    if runtime is None and linkage == "shared":
        for variable in ("ALICORN_SDL3_RUNTIME", "SDL_RUNTIME"):
            value = os.environ.get(variable)
            if value:
                runtime = pathlib.Path(value)
                provider = os.environ.get("ALICORN_SDL_RUNTIME_PROVIDER", provider)
                break
        if runtime is None:
            prefix = homebrew_sdl_prefix()
            if prefix is not None:
                candidates = (prefix / "lib/libSDL3.dylib", prefix / "lib/libSDL3.0.dylib")
                runtime = next((candidate for candidate in candidates if candidate.exists()), None)
                if runtime is not None and provider == "auto":
                    provider = "homebrew"
        if runtime is None:
            raise ValueError(
                "Could not find shared SDL3. Install the pinned Homebrew sdl3 formula, "
                "set SDL_RUNTIME, or pass --sdl-runtime."
            )

    license_path = getattr(args, "sdl_license", None)
    if license_path is None:
        for variable in ("ALICORN_SDL_LICENSE", "SDL_LICENSE"):
            value = os.environ.get(variable)
            if value:
                license_path = pathlib.Path(value)
                break
    if license_path is None and runtime is not None:
        if prefix is None:
            prefix = homebrew_sdl_prefix()
        if prefix is not None:
            candidates = (
                prefix / "share/licenses/SDL3/LICENSE.txt",
                prefix / "share/licenses/sdl3/LICENSE.txt",
                prefix / "share/licenses/SDL/LICENSE.txt",
                prefix / "LICENSE.txt",
            )
            license_path = next((candidate for candidate in candidates if candidate.is_file()), None)
    if license_path is None:
        raise ValueError(
            "Could not locate SDL's license. Pass --sdl-license or set SDL_LICENSE; "
            "static SDL packaging requires this input explicitly."
        )
    license_path = pathlib.Path(license_path).resolve(strict=True)

    runtime_path = pathlib.Path(runtime).resolve(strict=True) if runtime is not None else None
    if provider == "auto":
        provider = "unknown"
    if linkage == "shared":
        if runtime_path is None:
            raise ValueError("Shared SDL packaging requires a runtime library.")
        detected = detect_sdl_runtime_version(runtime_path)
        version = getattr(args, "sdl_version", None) or detected
        validate_sdl_runtime_version(detected, version)
    else:
        version = getattr(args, "sdl_version", None) or SDL_VERSION
    return license_path, runtime_path, provider, version


def accesskit_source_provenance(alicorn_root: pathlib.Path) -> dict[str, object] | None:
    """Record the retained archive and binding pin when package inputs came from this build."""
    cache_root, _ = accesskit_locations(alicorn_root)
    archive = cache_root / f"accesskit-c-{ACCESSKIT_VERSION}.zip"
    pin_path = alicorn_root / "dependencies/odin-accesskit.json"
    if not archive.is_file() or not pin_path.is_file():
        return None
    archive_sha256 = sha256(archive)
    if archive_sha256 != ACCESSKIT_ARCHIVE_SHA256:
        raise RuntimeError(
            f"Cached AccessKit {ACCESSKIT_VERSION} archive failed its pinned SHA-256 check: "
            f"expected {ACCESSKIT_ARCHIVE_SHA256}, got {archive_sha256}"
        )
    pin = json.loads(pin_path.read_text(encoding="utf-8"))
    return {
        "version": ACCESSKIT_VERSION,
        "archive": {
            "url": ACCESSKIT_ARCHIVE_URL,
            "sha256": archive_sha256,
        },
        "binding": {
            "repository": pin["repository"],
            "commit": pin["commit"],
        },
    }


def wgpu_notice_inputs(args: argparse.Namespace, required: bool) -> dict[str, pathlib.Path]:
    apache = getattr(args, "wgpu_license_apache", None)
    mit = getattr(args, "wgpu_license_mit", None)
    third_party = getattr(args, "wgpu_third_party_notices", None)
    notices_json = getattr(args, "wgpu_notices_json", None)
    if (apache is None) != (mit is None):
        raise ValueError("wgpu-native distribution requires both Apache and MIT license files")
    if required and apache is None:
        raise ValueError("WebGPU packaging requires the pinned wgpu-native Apache and MIT licenses")
    if not required and any(item is not None for item in (apache, mit, third_party, notices_json)):
        raise ValueError("wgpu-native license inputs require a WebGPU package")
    inputs = {
        "wgpu-native-LICENSE-APACHE.txt": apache,
        "wgpu-native-LICENSE-MIT.txt": mit,
        "wgpu-native-THIRD-PARTY-NOTICES.md": third_party,
        "wgpu-native-notices.json": notices_json,
    }
    return {name: source.resolve(strict=True) for name, source in inputs.items() if source is not None}


def apply_build_config(args: argparse.Namespace, config: dict[str, object]) -> list[dict[str, str]]:
    """Fill the inputs a build contract names; explicit options win.

    Returns the notices that have no option of their own, to copy as they are.
    """
    if config.get("schemaVersion") != 1:
        raise ValueError(f"Unsupported build contract schemaVersion: {config.get('schemaVersion')!r}")
    if args.linkage != "shared":
        raise ValueError("--build-config describes shared SDL; use --linkage shared")
    runtime_options = {"SDL3": "sdl_runtime", "wgpu-native": "wgpu_runtime"}
    license_options = {
        "SDL-LICENSE.txt": "sdl_license",
        "AccessKit-LICENSE-APACHE.txt": "accesskit_license_apache",
        "AccessKit-LICENSE-MIT.txt": "accesskit_license_mit",
        "AccessKit-LICENSE.chromium.txt": "accesskit_license_chromium",
        "AccessKit-AUTHORS.txt": "accesskit_authors",
        "odin-accesskit-LICENSE.txt": "accesskit_binding_license",
        "wgpu-native-LICENSE-APACHE.txt": "wgpu_license_apache",
        "wgpu-native-LICENSE-MIT.txt": "wgpu_license_mit",
        "wgpu-native-THIRD-PARTY-NOTICES.md": "wgpu_third_party_notices",
        "wgpu-native-notices.json": "wgpu_notices_json",
    }
    remaining = []
    for option, entry in [
        *((runtime_options[item["component"]], item) for item in config["runtimeFiles"]),
        *((license_options.get(item["name"]), item) for item in config["licenses"]),
    ]:
        if option is not None and getattr(args, option, None) is not None:
            continue
        if entry["source"] is None:
            raise ValueError(f"The build contract has no source for {entry['name']}; find it before packaging.")
        if option is not None:
            setattr(args, option, pathlib.Path(entry["source"]))
        # package() always copies the icon notice itself.
        elif entry["name"] != "Reicon-LICENSE.txt":
            remaining.append(entry)
    provenance = config.get("wgpuNative")
    if isinstance(provenance, dict):
        for attribute, field in (
            ("wgpu_supplier", "supplier"),
            ("wgpu_variant", "variant"),
            ("wgpu_release", "release"),
            ("wgpu_source_revision", "sourceRevision"),
            ("wgpu_binary_sha256", "binarySha256"),
        ):
            if getattr(args, attribute, None) is None and provenance.get(field) is not None:
                setattr(args, attribute, provenance[field])
        if getattr(args, "wgpu_patch", None) is None and isinstance(provenance.get("patches"), list):
            setattr(args, "wgpu_patch", [
                f"{patch['file']}={patch['sha256']}"
                for patch in provenance["patches"]
                if isinstance(patch, dict) and patch.get("file") and patch.get("sha256")
            ])
    return remaining


def package(args: argparse.Namespace) -> None:
    if sys.platform != "darwin":
        raise RuntimeError("macOS app packaging must run on macOS")
    for tool in ("otool", "install_name_tool", "plutil", "lipo"):
        if shutil.which(tool) is None:
            raise RuntimeError(f"Required macOS packaging tool not found: {tool}")

    alicorn_root = pathlib.Path(__file__).resolve().parents[1]
    executable = args.executable.resolve(strict=True)
    metadata_path = args.metadata.resolve(strict=True)
    extra_notices: list[dict[str, str]] = []
    if getattr(args, "build_config", None) is not None:
        extra_notices = apply_build_config(args, json.loads(args.build_config.read_text(encoding="utf-8")))
    license_path, args.sdl_runtime, args.sdl_runtime_provider, sdl_version = resolve_sdl_package_inputs(
        args,
        alicorn_root,
    )
    accesskit_notices = accesskit_notice_inputs(args, alicorn_root)
    metadata = json.loads(metadata_path.read_text(encoding="utf-8"))
    wgpu_runtime_source, wgpu_static_library_source = validate_wgpu_linkage_inputs(
        getattr(args, "wgpu_runtime", None),
        getattr(args, "wgpu_static_library", None),
        getattr(args, "smoke_validation", "sdl-first-frame") == "webgpu-first-present",
    )
    wgpu_notices = wgpu_notice_inputs(
        args,
        wgpu_runtime_source is not None or wgpu_static_library_source is not None,
    )
    for field in ("name", "version", "bundleIdentifier", "executableName"):
        if not metadata.get(field):
            raise ValueError(f"Package metadata is missing {field!r}")
    if any(character in metadata["name"] for character in ("/", "\\", ":", "\0")):
        raise ValueError("name must be a bundle display name, not a path")
    executable_name = metadata["executableName"]
    if any(character in executable_name for character in ("/", "\\", ":", "\0")):
        raise ValueError("executableName must be a filename, not a path")
    if len(sdl_version.split(".")) != 3 or not all(part.isdecimal() for part in sdl_version.split(".")):
        raise ValueError(f"SDL version must use major.minor.patch form: {sdl_version!r}")

    final_output = args.output.absolute()
    if final_output.exists() and any(final_output.iterdir()):
        raise FileExistsError(f"Refusing to overwrite non-empty package path: {final_output}")
    final_output.parent.mkdir(parents=True, exist_ok=True)
    staging = pathlib.Path(tempfile.mkdtemp(prefix=final_output.name + ".staging-", dir=final_output.parent))
    atexit.register(lambda path=staging: shutil.rmtree(path) if path.exists() else None)
    app = staging / f"{metadata['name']}.app"
    contents = app / "Contents"
    macos = contents / "MacOS"
    resources = contents / "Resources"
    frameworks = contents / "Frameworks"
    for directory in (macos, resources, frameworks):
        directory.mkdir(parents=True, exist_ok=True)
    app_executable = macos / executable_name
    shutil.copy2(executable, app_executable)
    shutil.copy2(license_path, resources / "SDL-LICENSE.txt")
    shutil.copy2(pathlib.Path(__file__).resolve().parents[1] / "assets/icons/reicon/LICENSE", resources / "Reicon-LICENSE.txt")
    for name, source in accesskit_notices.items():
        shutil.copy2(source, resources / name)
    for name, source in wgpu_notices.items():
        shutil.copy2(source, resources / name)

    for notice in extra_notices:
        shutil.copy2(notice["source"], resources / notice["name"])

    source_dir = metadata_path.parent
    resource_names: set[str] = {"sdl-license.txt", "reicon-license.txt"}
    resource_names.update(notice["name"].casefold() for notice in extra_notices)
    resource_names.update(name.casefold() for name in accesskit_notices)
    resource_names.update(name.casefold() for name in wgpu_notices)

    def copy_resource(relative: str) -> None:
        source = (source_dir / relative).resolve(strict=True)
        if not source.is_file():
            raise ValueError(f"Resource is not a file: {source}")
        resource_key = source.name.casefold()
        if resource_key in resource_names:
            raise ValueError(f"Duplicate resource basename: {source.name}")
        resource_names.add(resource_key)
        shutil.copy2(source, resources / source.name)

    if metadata.get("icon"):
        copy_resource(metadata["icon"])
    for resource in metadata.get("resources", []):
        copy_resource(resource)

    private_library_sources = collect_private_libraries(
        source_dir,
        metadata.get("privateLibraries", []),
        getattr(args, "private_library", []) or [],
        wgpu_runtime_source,
    )
    private_libraries: dict[str, pathlib.Path] = {}
    for source in private_library_sources.values():
        destination = frameworks / source.name
        shutil.copy2(source, destination)
        private_libraries[destination.name.casefold()] = destination
    if wgpu_runtime_source is not None:
        wgpu_runtime_source = wgpu_runtime_source.resolve(strict=True)

    sdl_runtime_manifest: dict[str, object] = {}
    if args.linkage == "shared":
        if args.sdl_runtime is None:
            raise ValueError("Shared SDL packaging requires --sdl-runtime")
        runtime = args.sdl_runtime.resolve(strict=True)
        if "Mach-O" not in run("file", str(runtime), capture=True):
            raise ValueError(f"SDL runtime is not a Mach-O library: {runtime}")
        detected_version = detect_sdl_runtime_version(runtime)
        validate_sdl_runtime_version(detected_version, sdl_version)
        sdl_runtime_manifest = sdl_runtime_provenance(
            runtime,
            detected_version,
            args.sdl_runtime_provider,
        )
        destination = frameworks / "SDL3.dylib"
        if destination.name.casefold() in private_libraries:
            raise ValueError("privateLibraries must not supply SDL3.dylib when SDL linkage is shared")
        shutil.copy2(runtime, destination)
        run("install_name_tool", "-id", "@rpath/SDL3.dylib", str(destination))
        private_libraries[destination.name.casefold()] = destination

    # Give packaged dylibs stable bundle-relative install names and rewrite
    # build-machine absolute paths only when they refer to a dylib we copied.
    for library in private_libraries.values():
        run("install_name_tool", "-id", f"@rpath/{library.name}", str(library))

    images = [app_executable, *private_libraries.values()]
    for image in images:
        run("lipo", str(image), "-verify_arch", os.uname().machine)
        for dependency in otool_dependencies(image):
            basename = pathlib.Path(dependency).name
            bundled = frameworks / basename
            if bundled.is_file():
                run("install_name_tool", "-change", dependency, f"@rpath/{basename}", str(image))
            elif args.linkage == "shared" and is_sdl_runtime_install_name(dependency):
                run("install_name_tool", "-change", dependency, "@rpath/SDL3.dylib", str(image))
            elif args.linkage == "static" and is_sdl_runtime_install_name(dependency):
                raise RuntimeError(f"Static app still links SDL dynamically: {dependency}")
        remove_bundled_library_rpaths(
            image,
            [source for source in (wgpu_runtime_source, args.sdl_runtime) if source is not None],
        )
        add_framework_rpath(image)

    info = {
        "CFBundleDevelopmentRegion": "en",
        "CFBundleExecutable": executable_name,
        "CFBundleIdentifier": metadata["bundleIdentifier"],
        "CFBundleName": metadata["name"],
        "CFBundleDisplayName": metadata["name"],
        "CFBundleInfoDictionaryVersion": "6.0",
        "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": str(metadata["version"]),
        "CFBundleVersion": str(metadata["version"]),
        "LSMinimumSystemVersion": str(metadata.get("minimumMacOSVersion") or "13.0"),
        "NSHighResolutionCapable": True,
    }
    if metadata.get("icon"):
        info["CFBundleIconFile"] = pathlib.Path(metadata["icon"]).name
    with (contents / "Info.plist").open("wb") as plist:
        plistlib.dump(info, plist, fmt=plistlib.FMT_XML, sort_keys=False)
    run("plutil", "-lint", str(contents / "Info.plist"))

    # install_name_tool invalidates existing Mach-O signatures. These bundles
    # are local development artifacts, so use an ad-hoc signature after all
    # relocation and resource changes, signing nested images before the bundle.
    sign_local_bundle(app, [*private_libraries.values(), app_executable])

    system_dependencies: set[str] = set()
    bundled_dependencies: set[str] = set()

    def resolve(image: pathlib.Path, dependency: str) -> None:
        resolved = resolve_bundle_dependency(dependency, image, contents, frameworks, macos)
        if resolved is None:
            system_dependencies.add(dependency)
            return
        bundled_dependencies.add(dependency)

    for image in images:
        for dependency in otool_dependencies(image):
            if args.linkage == "static" and is_sdl_runtime_install_name(dependency):
                raise RuntimeError(f"Static app unexpectedly depends on SDL: {dependency}")
            if (
                wgpu_static_library_source is not None
                and pathlib.Path(dependency).name.casefold() == "libwgpu_native.dylib"
            ):
                raise RuntimeError(f"Static WebGPU app still depends on shared wgpu-native: {dependency}")
            resolve(image, dependency)
        for rpath in otool_rpaths(image):
            validate_bundle_rpath(rpath, image, contents, macos)

    if args.linkage == "shared" and "@rpath/SDL3.dylib" not in bundled_dependencies:
        raise RuntimeError("Shared SDL package does not resolve its bundled SDL3.dylib")
    if wgpu_runtime_source is not None and "@rpath/libwgpu_native.dylib" not in bundled_dependencies:
        raise RuntimeError("WebGPU package does not resolve its bundled libwgpu_native.dylib")

    parsed_patches = []
    for raw_patch in (getattr(args, "wgpu_patch", None) or []):
        name, _, digest = str(raw_patch).partition("=")
        if not name or not digest:
            raise ValueError(f"wgpu patch pin must use file=sha256 form: {raw_patch!r}")
        parsed_patches.append({"file": name, "sha256": digest.lower()})
    wgpu_provenance = {
        "supplier": getattr(args, "wgpu_supplier", None) or "official",
        "variant": getattr(args, "wgpu_variant", None) or "official",
        "release": getattr(args, "wgpu_release", None),
        "sourceRevision": getattr(args, "wgpu_source_revision", None) or WGPU_NATIVE_SOURCE_REVISION,
        "patches": parsed_patches,
    }
    wgpu_runtime_manifest: dict[str, object] = {}
    if wgpu_runtime_source is not None:
        bundled_wgpu = frameworks / "libwgpu_native.dylib"
        wgpu_runtime_manifest["wgpuNative"] = {
            "version": WGPU_NATIVE_VERSION,
            **wgpu_provenance,
            "linkage": "shared",
            "path": str(bundled_wgpu.relative_to(app)),
            "sha256": sha256(bundled_wgpu),
            "binarySha256": getattr(args, "wgpu_binary_sha256", None) or sha256(bundled_wgpu),
            "licenses": [
                {"path": f"Contents/Resources/{name}", "sha256": sha256(resources / name)}
                for name in wgpu_notices
            ],
        }
    elif wgpu_static_library_source is not None:
        wgpu_runtime_manifest["wgpuNative"] = {
            "version": WGPU_NATIVE_VERSION,
            **wgpu_provenance,
            "linkage": "static",
            "library": wgpu_static_library_source.name,
            "sha256": sha256(wgpu_static_library_source),
            "binarySha256": getattr(args, "wgpu_binary_sha256", None) or sha256(wgpu_static_library_source),
            "licenses": [
                {"path": f"Contents/Resources/{name}", "sha256": sha256(resources / name)}
                for name in wgpu_notices
            ],
        }

    git_result = subprocess.run(
        ["git", "-C", str(pathlib.Path(__file__).resolve().parents[1]), "rev-parse", "HEAD"],
        text=True,
        capture_output=True,
        check=False,
    )
    git_revision = git_result.stdout.strip() if git_result.returncode == 0 else ""
    if not git_revision:
        distribution_manifest = pathlib.Path(__file__).resolve().parents[1] / "CONSUMER-DISTRIBUTION.json"
        if distribution_manifest.is_file():
            try:
                git_revision = json.loads(distribution_manifest.read_text(encoding="utf-8")).get("sourceRevision", "")
            except (OSError, json.JSONDecodeError):
                git_revision = ""
    git_revision = git_revision or "unknown"
    manifest = {
        "schema": 1,
        "application": {
            "name": metadata["name"],
            "version": str(metadata["version"]),
            "bundleIdentifier": metadata["bundleIdentifier"],
            "executable": str(app_executable.relative_to(app)),
            "sha256": sha256(app_executable),
            "resources": [
                {"name": str(path.relative_to(app)), "sha256": sha256(path)}
                for path in sorted(resources.iterdir())
                if path.is_file() and path.name != "SDL-LICENSE.txt"
            ],
        },
        "target": f"macos-{os.uname().machine}",
        "host": {
            "alicornRevision": git_revision,
            "sdlVersion": sdl_version,
            "sdlLinkage": args.linkage,
            **wgpu_runtime_manifest,
            **(
                sdl_source_provenance()
                if args.linkage == "static" or args.sdl_runtime_provider == "pinned-source"
                else {}
            ),
            **sdl_runtime_manifest,
            "license": {
                "path": "Contents/Resources/SDL-LICENSE.txt",
                "sha256": sha256(resources / "SDL-LICENSE.txt"),
            },
            "reiconIcons": {
                "weight": "filled",
                "sourceRevision": json.loads((pathlib.Path(__file__).resolve().parents[1] / "assets/icons/reicon/sources.json").read_text())["revision"],
                "license": {"path": "Contents/Resources/Reicon-LICENSE.txt", "sha256": sha256(resources / "Reicon-LICENSE.txt")},
            },
        "accesskit": (
                {
                **(accesskit_source_provenance(alicorn_root) or {"version": "0.23.1"}),
                    "licenses": [
                        {"path": f"Contents/Resources/{name}", "sha256": sha256(resources / name)}
                        for name in ("AccessKit-LICENSE-APACHE.txt", "AccessKit-LICENSE-MIT.txt")
                    ],
                    "notices": [
                        {"path": f"Contents/Resources/{name}", "sha256": sha256(resources / name)}
                        for name in accesskit_notices
                        if name not in ("AccessKit-LICENSE-APACHE.txt", "AccessKit-LICENSE-MIT.txt")
                    ],
                }
                if accesskit_notices
                else None
            ),
        },
        "dependencies": {
            "system": sorted(system_dependencies),
            "bundled": [
                {"name": str(path.relative_to(app)), "sha256": sha256(path)}
                for path in sorted(private_libraries.values())
            ],
        },
    }
    (staging / "alicorn-package.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    if final_output.exists():
        final_output.rmdir()
    staging.rename(final_output)
    if args.smoke_test:
        published_executable = final_output / app.name / "Contents" / "MacOS" / executable_name
        try:
            smoke_validation = getattr(args, "smoke_validation", "sdl-first-frame")
            with tempfile.TemporaryDirectory(prefix="alicorn-package-smoke-") as empty:
                smoke = subprocess.run(
                    [str(published_executable), *smoke_arguments(
                        metadata,
                        getattr(args, "smoke_argument", None),
                        smoke_validation,
                    )],
                    cwd=empty,
                    check=False,
                    capture_output=True,
                    text=True,
                    timeout=30,
                )
                output = smoke.stdout + smoke.stderr
                if smoke.returncode != 0:
                    raise subprocess.CalledProcessError(
                        smoke.returncode,
                        smoke.args,
                        output=output,
                        stderr=smoke.stderr,
                    )
                if smoke_validation == "webgpu-first-present":
                    validate_webgpu_smoke_output(output)
                else:
                    validate_smoke_output(output, sdl_version)
        except Exception:
            shutil.rmtree(final_output)
            raise
        print("Published-bundle empty-directory launch smoke passed.")
    print(f"Verified app bundle: {final_output / app.name}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--executable", type=pathlib.Path, required=True)
    parser.add_argument("--metadata", type=pathlib.Path, required=True)
    parser.add_argument("--linkage", choices=("static", "shared"), required=True)
    parser.add_argument(
        "--build-config",
        type=pathlib.Path,
        help="Output of tools/build.sh --print-config; supplies the runtime libraries and notices",
    )
    parser.add_argument("--sdl-version", help="SDL major.minor.patch version (detected from shared runtime when omitted)")
    parser.add_argument("--sdl-license", type=pathlib.Path, help="SDL license; defaults to build environment/Homebrew")
    parser.add_argument("--accesskit-license-apache", type=pathlib.Path)
    parser.add_argument("--accesskit-license-mit", type=pathlib.Path)
    parser.add_argument("--accesskit-license-chromium", type=pathlib.Path)
    parser.add_argument("--accesskit-authors", type=pathlib.Path)
    parser.add_argument("--accesskit-binding-license", type=pathlib.Path)
    parser.add_argument("--sdl-runtime", type=pathlib.Path)
    parser.add_argument("--private-library", type=pathlib.Path, action="append", default=[])
    parser.add_argument("--wgpu-runtime", type=pathlib.Path)
    parser.add_argument("--wgpu-static-library", type=pathlib.Path)
    parser.add_argument("--wgpu-license-apache", type=pathlib.Path)
    parser.add_argument("--wgpu-license-mit", type=pathlib.Path)
    parser.add_argument("--wgpu-third-party-notices", type=pathlib.Path)
    parser.add_argument("--wgpu-notices-json", type=pathlib.Path)
    parser.add_argument("--wgpu-supplier")
    parser.add_argument("--wgpu-variant")
    parser.add_argument("--wgpu-release")
    parser.add_argument("--wgpu-source-revision")
    parser.add_argument("--wgpu-patch", action="append")
    parser.add_argument("--wgpu-binary-sha256")
    parser.add_argument(
        "--smoke-validation",
        choices=("sdl-first-frame", "webgpu-first-present"),
        default="sdl-first-frame",
    )
    parser.add_argument("--smoke-argument", action="append")
    parser.add_argument(
        "--sdl-runtime-provider",
        choices=("auto", "unknown", "homebrew", "pinned-source"),
        default="auto",
        help="Declared origin of the shared SDL input; pinned-source also records the verified source archive.",
    )
    parser.add_argument("--output", type=pathlib.Path, required=True)
    parser.add_argument("--smoke-test", action="store_true")
    args = parser.parse_args()
    package(args)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, RuntimeError, subprocess.CalledProcessError) as error:
        print(f"package_app: {error}", file=sys.stderr)
        sys.exit(1)
