#!/usr/bin/env python3
"""Platform-independent regression tests for macOS package path auditing."""

import hashlib
import os
import pathlib
import tempfile
import unittest
from types import SimpleNamespace
from unittest.mock import Mock, patch

import package_macos

from package_macos import (
    ACCESSKIT_ARCHIVE_URL,
    ACCESSKIT_VERSION,
    SDL_SOURCE,
    SDL_SOURCE_SHA256,
    SDL_VERSION,
    detect_sdl_runtime_version,
    collect_private_libraries,
    is_sdl_runtime_install_name,
    accesskit_source_provenance,
    accesskit_notice_inputs,
    resolve_sdl_package_inputs,
    resolve_bundle_dependency,
    sdl_source_provenance,
    sign_local_bundle,
    sdl_runtime_provenance,
    validate_bundle_rpath,
    validate_smoke_output,
    validate_webgpu_smoke_output,
    validate_wgpu_linkage_inputs,
    smoke_arguments,
    validate_sdl_runtime_version,
    wgpu_notice_inputs,
)

# These tests describe their own caches.
for variable in ("ALICORN_CACHE_DIR", "ACCESSKIT_CACHE_ROOT"):
    os.environ.pop(variable, None)


class PackageDependencyAuditTests(unittest.TestCase):
    def test_accesskit_notices_include_wrapper_and_all_upstream_texts_with_spaces(self):
        with tempfile.TemporaryDirectory(prefix="Alicorn notices with spaces ") as directory:
            root = pathlib.Path(directory)
            sources = {
                "accesskit_license_apache": "LICENSE-APACHE",
                "accesskit_license_mit": "LICENSE-MIT",
                "accesskit_license_chromium": "LICENSE.chromium",
                "accesskit_authors": "AUTHORS",
                "accesskit_binding_license": "wrapper LICENSE",
            }
            for name in sources.values():
                (root / name).write_text(name, encoding="utf-8")
            inputs = package_macos.accesskit_notice_inputs(SimpleNamespace(**{
                field: root / name for field, name in sources.items()
            }))
            self.assertEqual(list(inputs), [
                "AccessKit-LICENSE-APACHE.txt", "AccessKit-LICENSE-MIT.txt",
                "AccessKit-LICENSE.chromium.txt", "AccessKit-AUTHORS.txt", "odin-accesskit-LICENSE.txt",
            ])
            self.assertEqual(inputs["odin-accesskit-LICENSE.txt"].read_text(), "wrapper LICENSE")
            self.assertTrue(all(source.is_absolute() for source in inputs.values()))
            (root / "AUTHORS").unlink()
            with self.assertRaises(FileNotFoundError):
                package_macos.accesskit_notice_inputs(SimpleNamespace(**{
                    field: root / name for field, name in sources.items()
                }))

    def test_accesskit_notices_default_to_the_build_cache(self):
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            distribution = root / ".deps/accesskit/accesskit-c-0.23.1"
            binding = root / ".deps/odin-accesskit"
            distribution.mkdir(parents=True)
            binding.mkdir(parents=True)
            names = {
                "AccessKit-LICENSE-APACHE.txt": distribution / "LICENSE-APACHE",
                "AccessKit-LICENSE-MIT.txt": distribution / "LICENSE-MIT",
                "AccessKit-LICENSE.chromium.txt": distribution / "LICENSE.chromium",
                "AccessKit-AUTHORS.txt": distribution / "AUTHORS",
                "odin-accesskit-LICENSE.txt": binding / "LICENSE",
            }
            for source in names.values():
                source.write_text("notice", encoding="utf-8")

            inputs = accesskit_notice_inputs(SimpleNamespace(), root)

        self.assertEqual(set(inputs), set(names))
        self.assertTrue(all(path.is_absolute() for path in inputs.values()))

    def test_accesskit_source_provenance_checks_the_retained_archive_and_records_binding_pin(self):
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            cache = root / ".deps/accesskit"
            cache.mkdir(parents=True)
            archive = cache / f"accesskit-c-{ACCESSKIT_VERSION}.zip"
            archive.write_bytes(b"verified archive fixture")
            expected_digest = hashlib.sha256(archive.read_bytes()).hexdigest()
            pin_path = root / "dependencies/odin-accesskit.json"
            pin_path.parent.mkdir(parents=True)
            pin_path.write_text(
                '{"repository":"https://github.com/samanshaiza004/odin-accesskit.git",'
                '"commit":"' + "a" * 40 + '"}\n',
                encoding="utf-8",
            )

            with patch("package_macos.ACCESSKIT_ARCHIVE_SHA256", expected_digest):
                provenance = accesskit_source_provenance(root)

        self.assertEqual(provenance["version"], ACCESSKIT_VERSION)
        self.assertEqual(provenance["archive"]["url"], ACCESSKIT_ARCHIVE_URL)
        self.assertEqual(provenance["archive"]["sha256"], expected_digest)
        self.assertEqual(provenance["binding"]["commit"], "a" * 40)

    def test_homebrew_runtime_and_license_are_derived_for_simple_packaging(self):
        with tempfile.TemporaryDirectory() as directory:
            prefix = pathlib.Path(directory) / "sdl3"
            runtime = prefix / "lib/libSDL3.dylib"
            license_path = prefix / "share/licenses/SDL3/LICENSE.txt"
            runtime.parent.mkdir(parents=True)
            license_path.parent.mkdir(parents=True)
            runtime.write_bytes(b"test SDL dylib")
            license_path.write_text("SDL license", encoding="utf-8")
            args = SimpleNamespace(
                linkage="shared", sdl_runtime=None, sdl_version=None,
                sdl_runtime_provider="auto", sdl_license=None,
            )
            with patch("package_macos.shutil.which", return_value="/usr/bin/brew"), patch(
                "package_macos.subprocess.run",
                return_value=SimpleNamespace(returncode=0, stdout=f"{prefix}\n"),
            ), patch("package_macos.detect_sdl_runtime_version", return_value="3.4.20"):
                resolved_license, resolved_runtime, provider, version = resolve_sdl_package_inputs(args)

        self.assertEqual(resolved_license, license_path.resolve())
        self.assertEqual(resolved_runtime, runtime.resolve())
        self.assertEqual(provider, "homebrew")
        self.assertEqual(version, "3.4.20")

    def test_static_packaging_uses_explicit_license_without_runtime(self):
        with tempfile.TemporaryDirectory() as directory:
            license_path = pathlib.Path(directory) / "SDL-LICENSE.txt"
            license_path.write_text("SDL", encoding="utf-8")
            args = SimpleNamespace(
                linkage="static", sdl_runtime=None, sdl_version=None,
                sdl_runtime_provider="auto", sdl_license=license_path,
            )
            resolved_license, resolved_runtime, provider, version = resolve_sdl_package_inputs(args)

        self.assertEqual(resolved_license, license_path.resolve())
        self.assertIsNone(resolved_runtime)
        self.assertEqual(provider, "unknown")
        self.assertEqual(version, SDL_VERSION)

    def test_partial_accesskit_notice_overrides_require_the_remaining_cache_inputs(self):
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            apache = root / "AccessKit-LICENSE-APACHE.txt"
            apache.write_text("Apache", encoding="utf-8")
            with self.assertRaisesRegex(FileNotFoundError, "AccessKit-LICENSE-MIT.txt"):
                package_macos.accesskit_notice_inputs(SimpleNamespace(
                    accesskit_license_apache=apache,
                    accesskit_license_mit=None,
                    accesskit_license_chromium=None,
                    accesskit_authors=None,
                    accesskit_binding_license=None,
                ), alicorn_root=root)

    def test_webgpu_packages_require_both_pinned_wgpu_native_licenses(self):
        with self.assertRaisesRegex(ValueError, "requires the pinned wgpu-native"):
            wgpu_notice_inputs(SimpleNamespace(wgpu_license_apache=None, wgpu_license_mit=None), True)
        with self.assertRaisesRegex(ValueError, "requires both Apache and MIT"):
            wgpu_notice_inputs(SimpleNamespace(
                wgpu_license_apache=pathlib.Path("LICENSE-APACHE"),
                wgpu_license_mit=None,
            ), True)

    def test_build_config_fills_inputs_that_options_left_out(self):
        config = {
            "schemaVersion": 1,
            "runtimeFiles": [
                {"component": "SDL3", "name": "libSDL3.0.dylib", "source": "/sdl/libSDL3.0.dylib"},
                {"component": "wgpu-native", "name": "libwgpu_native.dylib", "source": "/wgpu/libwgpu_native.dylib"},
            ],
            "licenses": [
                {"name": "SDL-LICENSE.txt", "source": "/sdl/LICENSE.txt"},
                {"name": "Runa-LICENSE.txt", "source": "/alicorn/Runa"},
                {"name": "Reicon-LICENSE.txt", "source": "/alicorn/Reicon"},
            ],
        }
        args = SimpleNamespace(linkage="shared", sdl_runtime=pathlib.Path("/own/libSDL3.dylib"), wgpu_runtime=None, sdl_license=None)
        remaining = package_macos.apply_build_config(args, config)
        self.assertEqual(args.sdl_runtime, pathlib.Path("/own/libSDL3.dylib"))
        self.assertEqual(args.wgpu_runtime, pathlib.Path("/wgpu/libwgpu_native.dylib"))
        self.assertEqual(args.sdl_license, pathlib.Path("/sdl/LICENSE.txt"))
        self.assertEqual([entry["name"] for entry in remaining], ["Runa-LICENSE.txt"])

        config["licenses"][1]["source"] = None
        with self.assertRaisesRegex(ValueError, "Runa-LICENSE.txt"):
            package_macos.apply_build_config(args, config)
        config["schemaVersion"] = 2
        with self.assertRaisesRegex(ValueError, "schemaVersion"):
            package_macos.apply_build_config(args, config)

    def test_only_search_paths_of_bundled_libraries_are_removed(self):
        with tempfile.TemporaryDirectory() as directory:
            library = pathlib.Path(directory) / "libwgpu_native.dylib"
            library.write_bytes(b"")
            with patch.object(package_macos, "otool_rpaths", return_value=[directory, "/elsewhere", "@loader_path"]), \
                    patch.object(package_macos, "run") as run:
                package_macos.remove_bundled_library_rpaths(pathlib.Path("app"), [library])
        run.assert_called_once_with("install_name_tool", "-delete_rpath", directory, "app")

    def test_wgpu_native_notice_inputs_resolve_both_files_and_reject_non_webgpu_use(self):
        with tempfile.TemporaryDirectory(prefix="Alicorn wgpu notices ") as directory:
            root = pathlib.Path(directory)
            apache = root / "LICENSE-APACHE"
            mit = root / "LICENSE-MIT"
            apache.write_text("Apache", encoding="utf-8")
            mit.write_text("MIT", encoding="utf-8")
            notices = wgpu_notice_inputs(SimpleNamespace(
                wgpu_license_apache=apache,
                wgpu_license_mit=mit,
            ), True)
            self.assertEqual(list(notices), [
                "wgpu-native-LICENSE-APACHE.txt", "wgpu-native-LICENSE-MIT.txt",
            ])
            self.assertEqual(notices["wgpu-native-LICENSE-APACHE.txt"].read_text(), "Apache")
            self.assertTrue(all(path.is_absolute() for path in notices.values()))
            with self.assertRaisesRegex(ValueError, "require a WebGPU package"):
                wgpu_notice_inputs(SimpleNamespace(
                    wgpu_license_apache=apache,
                    wgpu_license_mit=mit,
                ), False)

    contents = pathlib.Path("App.app") / "Contents"
    frameworks = contents / "Frameworks"
    macos = contents / "MacOS"
    image = macos / "App"

    def test_local_bundle_signing_covers_nested_images_before_the_bundle(self):
        images = [self.image, self.frameworks / "SDL3.dylib"]
        with patch("package_macos.run") as run:
            sign_local_bundle(self.contents.parent, images)

        self.assertEqual(
            run.call_args_list,
            [
                unittest.mock.call("codesign", "--force", "--sign", "-", "--timestamp=none", str(image))
                for image in images
            ]
            + [
                unittest.mock.call("codesign", "--force", "--sign", "-", "--timestamp=none", str(self.contents.parent)),
                unittest.mock.call("codesign", "--verify", "--strict", "--deep", str(self.contents.parent)),
            ],
        )

    def test_sdl_source_pin_matches_release(self):
        self.assertEqual(SDL_VERSION, "3.4.20")
        self.assertEqual(
            SDL_SOURCE,
            "https://github.com/libsdl-org/SDL/releases/download/release-3.4.20/SDL3-3.4.20.tar.gz",
        )
        self.assertEqual(
            SDL_SOURCE_SHA256,
            "f3bb06f55bed9557227a700af2ea62e49497ebdf58037732a731a5fb3ef8581f",
        )
        self.assertEqual(
            sdl_source_provenance(),
            {
                "sdlSource": SDL_SOURCE,
                "sdlSourceSha256": SDL_SOURCE_SHA256,
            },
        )

    def test_shared_provenance_hashes_the_actual_input_and_does_not_claim_source_archive(self):
        with tempfile.TemporaryDirectory() as directory:
            runtime = pathlib.Path(directory) / "libSDL3.0.dylib"
            runtime.write_bytes(b"test SDL dylib")

            provenance = sdl_runtime_provenance(runtime, "3.4.20", "homebrew")

        self.assertEqual(
            provenance["sdlRuntime"],
            {
                "inputFilename": "libSDL3.0.dylib",
                "inputSha256": "27c0d2d7ee75d88c6fa8beedf05a9d8f3c6bed434d1527f38ad90b186485e942",
                "detectedVersion": "3.4.20",
                "provenance": {"provider": "homebrew", "formula": "sdl3"},
            },
        )
        self.assertNotIn("sdlSource", provenance)

    def test_pinned_shared_provenance_records_source_checksum(self):
        with tempfile.TemporaryDirectory() as directory:
            runtime = pathlib.Path(directory) / "libSDL3.0.dylib"
            runtime.write_bytes(b"test pinned SDL dylib")
            provenance = sdl_runtime_provenance(runtime, SDL_VERSION, "pinned-source")

        self.assertEqual(
            provenance["sdlRuntime"]["provenance"],
            {
                "provider": "pinned-source",
                "source": SDL_SOURCE,
                "sourceSha256": SDL_SOURCE_SHA256,
            },
        )

    def test_shared_version_is_read_from_the_supplied_library(self):
        get_version = Mock(return_value=3_004_020)
        library = SimpleNamespace(SDL_GetVersion=get_version)
        with tempfile.TemporaryDirectory() as directory:
            runtime = pathlib.Path(directory) / "libSDL3.dylib"
            runtime.touch()
            with patch("package_macos.ctypes.CDLL", return_value=library):
                self.assertEqual(detect_sdl_runtime_version(runtime), "3.4.20")
        self.assertEqual(get_version.argtypes, [])
        self.assertEqual(get_version.restype, package_macos.ctypes.c_int)

    def test_shared_runtime_must_match_host_exact_version(self):
        validate_sdl_runtime_version("3.4.20", "3.4.20")
        with self.assertRaisesRegex(RuntimeError, "package expects 3.4.20"):
            validate_sdl_runtime_version("3.4.19", "3.4.20")
        with self.assertRaisesRegex(RuntimeError, "macOS Alicorn requires SDL 3.4.20"):
            validate_sdl_runtime_version("3.4.19", "3.4.19")

    def test_launch_smoke_requires_expected_runtime_and_gpu_submission(self):
        validate_smoke_output(
            "sdl3_version 3 4 20\nSDL application PASS submissions 2 retired 2\n",
            "3.4.20",
        )
        with self.assertRaisesRegex(RuntimeError, "SDL 3.4.19; expected 3.4.20"):
            validate_smoke_output(
                "sdl3_version 3 4 19\nSDL application PASS submissions 2\n",
                "3.4.20",
            )
        with self.assertRaisesRegex(RuntimeError, "GPU frame submission"):
            validate_smoke_output(
                "sdl3_version 3 4 20\nSDL application PASS submissions 0\n",
                "3.4.20",
            )

    def test_webgpu_launch_smoke_requires_adapter_and_a_presented_frame(self):
        validate_webgpu_smoke_output(
            "[alicorn-webgpu] adapter backend=Metal type=IntegratedGPU\n"
            "[alicorn-webgpu-workload] frames_presented=1 wake_events=0\n"
        )
        with self.assertRaisesRegex(RuntimeError, "selected adapter"):
            validate_webgpu_smoke_output(
                "[alicorn-webgpu-workload] frames_presented=1 wake_events=0\n"
            )
        with self.assertRaisesRegex(RuntimeError, "without presenting a frame"):
            validate_webgpu_smoke_output(
                "[alicorn-webgpu] adapter backend=Metal type=IntegratedGPU\n"
                "[alicorn-webgpu-workload] frames_presented=0 wake_events=0\n"
            )

    def test_webgpu_linkage_inputs_accept_either_pinned_library_and_require_one_for_smoke(self):
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            shared = root / "libwgpu_native.dylib"
            static = root / "libwgpu_native.a"
            shared.write_bytes(b"shared")
            static.write_bytes(b"static")

            self.assertEqual(validate_wgpu_linkage_inputs(shared, None, True), (shared.resolve(), None))
            self.assertEqual(validate_wgpu_linkage_inputs(None, static, True), (None, static.resolve()))
            self.assertEqual(validate_wgpu_linkage_inputs(None, None, False), (None, None))
            with self.assertRaisesRegex(ValueError, "Choose either"):
                validate_wgpu_linkage_inputs(shared, static, True)
            with self.assertRaisesRegex(ValueError, "requires a shared runtime or static library"):
                validate_wgpu_linkage_inputs(None, None, True)

    def test_webgpu_linkage_inputs_reject_wrong_library_names(self):
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            wrong_shared = root / "wgpu.dylib"
            wrong_static = root / "wgpu.a"
            wrong_shared.touch()
            wrong_static.touch()
            with self.assertRaisesRegex(ValueError, "libwgpu_native.dylib"):
                validate_wgpu_linkage_inputs(wrong_shared, None, False)
            with self.assertRaisesRegex(ValueError, "libwgpu_native.a"):
                validate_wgpu_linkage_inputs(None, wrong_static, False)

    def test_private_library_collection_includes_explicit_paths_and_rejects_collisions(self):
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            metadata_dir = root / "metadata"
            sdk_dir = root / "sdk"
            metadata_dir.mkdir()
            sdk_dir.mkdir()
            metadata_library = metadata_dir / "libhelper.dylib"
            wgpu_runtime = sdk_dir / "libwgpu_native.dylib"
            metadata_library.write_bytes(b"metadata library")
            wgpu_runtime.write_bytes(b"wgpu runtime")
            libraries = collect_private_libraries(
                metadata_dir,
                ["libhelper.dylib"],
                [],
                wgpu_runtime,
            )
            self.assertEqual(
                libraries,
                {
                    "libhelper.dylib": metadata_library.resolve(),
                    "libwgpu_native.dylib": wgpu_runtime.resolve(),
                },
            )
            duplicate = sdk_dir / "LIBHELPER.dylib"
            duplicate.write_bytes(b"duplicate")
            with self.assertRaisesRegex(ValueError, "Duplicate private library basename"):
                collect_private_libraries(
                    metadata_dir,
                    ["libhelper.dylib"],
                    [duplicate],
                    None,
                )
            wrong_extension = sdk_dir / "not-a-dylib.txt"
            wrong_extension.write_text("not a library", encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "must be .dylib files"):
                collect_private_libraries(metadata_dir, [], [wrong_extension], None)

    def test_package_smoke_arguments_use_override_metadata_then_bounded_default(self):
        self.assertEqual(
            smoke_arguments({"smokeArguments": ["--smoke", "--timings"]}, None),
            ["--smoke", "--timings"],
        )
        self.assertEqual(
            smoke_arguments(
                {"smokeArguments": ["--backend=d3d12"]},
                ["--smoke", "--timings"],
            ),
            ["--smoke", "--timings"],
        )
        self.assertEqual(
            smoke_arguments({"smokeArguments": []}, None),
            ["--idle-validation-seconds=2"],
        )
        self.assertEqual(
            smoke_arguments({"smokeArguments": []}, None, "webgpu-first-present"),
            ["--idle-validation-seconds=2", "--timings"],
        )
        self.assertEqual(
            smoke_arguments(
                {"smokeArguments": ["--smoke"]},
                None,
                "webgpu-first-present",
            ),
            ["--smoke", "--timings"],
        )
        with self.assertRaisesRegex(ValueError, "entries must be strings"):
            smoke_arguments({"smokeArguments": ["--smoke", 7]}, None)

    def test_recognizes_versioned_sdl_dylib_names_only(self):
        self.assertTrue(is_sdl_runtime_install_name("@rpath/libSDL3.0.dylib"))
        self.assertTrue(is_sdl_runtime_install_name("/opt/homebrew/lib/libSDL3.dylib"))
        self.assertFalse(is_sdl_runtime_install_name("@rpath/libSDL3_image.dylib"))

    def test_rejects_homebrew_absolute_dependency(self):
        with self.assertRaisesRegex(RuntimeError, "Developer-machine dependency"):
            resolve_bundle_dependency(
                "/opt/homebrew/opt/sdl3/lib/libSDL3.0.dylib",
                self.image,
                self.contents,
                self.frameworks,
                self.macos,
            )

    def test_accepts_system_dependency(self):
        self.assertIsNone(
            resolve_bundle_dependency(
                "/System/Library/Frameworks/Cocoa.framework/Versions/A/Cocoa",
                self.image,
                self.contents,
                self.frameworks,
                self.macos,
            )
        )

    def test_resolves_only_existing_bundle_relative_dependency(self):
        dependency = (self.frameworks / "SDL3.dylib").resolve()
        with patch.object(pathlib.Path, "exists", return_value=True):
            self.assertEqual(
                resolve_bundle_dependency(
                    "@rpath/SDL3.dylib",
                    self.image,
                    self.contents,
                    self.frameworks,
                    self.macos,
                ),
                dependency,
            )
        with patch.object(pathlib.Path, "exists", return_value=False):
            with self.assertRaisesRegex(RuntimeError, "Unresolved bundled dependency"):
                resolve_bundle_dependency(
                    "@rpath/missing.dylib",
                    self.image,
                    self.contents,
                    self.frameworks,
                    self.macos,
                )

    def test_rejects_bundle_dependency_that_escapes_contents(self):
        with patch.object(pathlib.Path, "exists", return_value=True):
            with self.assertRaisesRegex(RuntimeError, "escapes application bundle"):
                resolve_bundle_dependency(
                    "@rpath/../../../../outside.dylib",
                    self.image,
                    self.contents,
                    self.frameworks,
                    self.macos,
                )

    def test_rpath_must_resolve_inside_bundle_or_to_system(self):
        validate_bundle_rpath(
            "@executable_path/../Frameworks",
            self.image,
            self.contents,
            self.macos,
        )
        validate_bundle_rpath(
            "/usr/lib",
            self.image,
            self.contents,
            self.macos,
        )
        with self.assertRaisesRegex(RuntimeError, "escapes application bundle"):
            validate_bundle_rpath(
                "@executable_path/../../../../opt/homebrew/lib",
                self.image,
                self.contents,
                self.macos,
            )
        with self.assertRaisesRegex(RuntimeError, "Unsupported/developer-machine"):
            validate_bundle_rpath(
                "/opt/homebrew/lib",
                self.image,
                self.contents,
                self.macos,
            )
        with self.assertRaisesRegex(RuntimeError, "Unsupported/developer-machine"):
            validate_bundle_rpath(
                str(self.contents / "Frameworks"),
                self.image,
                self.contents,
                self.macos,
            )


if __name__ == "__main__":
    unittest.main()
