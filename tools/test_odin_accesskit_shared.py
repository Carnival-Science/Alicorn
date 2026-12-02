"""Tests for the generated macOS shared-AccessKit binding overlay."""

from __future__ import annotations

import pathlib
import tempfile
import unittest

from patch_odin_accesskit_shared import (
    MARKER,
    SHARED_MACOS_IMPORTS,
    STATIC_IMPORTS,
    patch_binding,
)


class SharedAccessKitBindingTests(unittest.TestCase):
    def setUp(self) -> None:
        out = pathlib.Path(__file__).resolve().parents[1] / "out"
        out.mkdir(parents=True, exist_ok=True)
        self.temp = tempfile.TemporaryDirectory(dir=out)
        self.root = pathlib.Path(self.temp.name)
        self.source = self.root / "source"
        (self.source / "accesskit").mkdir(parents=True)
        (self.source / "accesskit" / "accesskit.odin").write_text(
            "package accesskit\n\n" + STATIC_IMPORTS + "\n\nforeign accesskit {}\n",
            encoding="utf-8",
        )
        (self.source / "accesskit" / "constants_generated.odin").write_text(
            "package accesskit\n", encoding="utf-8"
        )
        self.output = self.root / "generated"

    def tearDown(self) -> None:
        self.temp.cleanup()

    def test_patches_copy_and_repeat_from_the_immutable_source(self) -> None:
        result = patch_binding(self.source, self.output)
        patched = (result / "accesskit" / "accesskit.odin").read_text(encoding="utf-8")
        self.assertIn(SHARED_MACOS_IMPORTS, patched)
        self.assertTrue((result / "accesskit" / "constants_generated.odin").is_file())
        self.assertTrue((result / MARKER).is_file())
        self.assertEqual((self.source / "accesskit" / "accesskit.odin").read_text(encoding="utf-8").count(STATIC_IMPORTS), 1)

        patch_binding(self.source, self.output)
        self.assertIn(SHARED_MACOS_IMPORTS, (self.output / "accesskit" / "accesskit.odin").read_text(encoding="utf-8"))

    def test_rejects_unknown_binding_shape(self) -> None:
        source_file = self.source / "accesskit" / "accesskit.odin"
        source_file.write_text("package accesskit\nforeign import changed\n", encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "import block changed"):
            patch_binding(self.source, self.output)

    def test_refuses_to_replace_unmarked_output(self) -> None:
        self.output.mkdir()
        (self.output / "keep.txt").write_text("do not remove", encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "unmarked output"):
            patch_binding(self.source, self.output)
        self.assertTrue((self.output / "keep.txt").is_file())


if __name__ == "__main__":
    unittest.main()
