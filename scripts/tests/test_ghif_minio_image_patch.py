from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

from scripts.ios import patch_ghif_minio_image as patch


class GhifMinioImagePatchTests(unittest.TestCase):
    def test_new_image_reference_is_an_immutable_amd64_digest(self) -> None:
        self.assertRegex(patch.NEW_MINIO_IMAGE, patch._IMAGE_REFERENCE)
        self.assertNotIn(":latest", patch.NEW_MINIO_IMAGE)

    def _checkout(self, compose_image: str | None = None, product_image: str | None = None) -> Path:
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        scripts = root / "scripts"
        scripts.mkdir()
        (root / "compose.yaml").write_text(
            "services:\n  minio:\n    image: "
            + (compose_image or patch.OLD_MINIO_IMAGE)
            + "\n",
            encoding="utf-8",
        )
        (scripts / "product_dev.py").write_text(
            'MINIO_IMAGE = "'
            + (product_image or patch.OLD_MINIO_IMAGE)
            + '"\n',
            encoding="utf-8",
        )
        return root

    def test_patches_compose_and_product_dev_with_exact_digest(self) -> None:
        root = self._checkout()
        changed = patch.patch_checkout(
            root,
            patch.EXPECTED_GHIF_SOURCE_SHA,
            "X64",
        )
        self.assertTrue(changed)
        self.assertIn(patch.NEW_MINIO_IMAGE, (root / "compose.yaml").read_text(encoding="utf-8"))
        self.assertIn(
            patch.NEW_MINIO_IMAGE,
            (root / "scripts" / "product_dev.py").read_text(encoding="utf-8"),
        )
        self.assertNotIn(patch.OLD_MINIO_IMAGE, (root / "compose.yaml").read_text(encoding="utf-8"))
        self.assertNotIn(
            patch.OLD_MINIO_IMAGE,
            (root / "scripts" / "product_dev.py").read_text(encoding="utf-8"),
        )

    def test_patch_is_idempotent(self) -> None:
        root = self._checkout()
        self.assertTrue(
            patch.patch_checkout(root, patch.EXPECTED_GHIF_SOURCE_SHA, "X64")
        )
        self.assertFalse(
            patch.patch_checkout(root, patch.EXPECTED_GHIF_SOURCE_SHA, "X64")
        )

    def test_patch_fails_closed_for_unexpected_source_or_architecture(self) -> None:
        root = self._checkout()
        with self.assertRaises(SystemExit):
            patch.patch_checkout(root, "0" * 40, "X64")
        with self.assertRaises(SystemExit):
            patch.patch_checkout(root, patch.EXPECTED_GHIF_SOURCE_SHA, "ARM64")

    def test_patch_fails_closed_when_source_reference_is_unexpected(self) -> None:
        root = self._checkout(compose_image="ghcr.io/coollabsio/minio:latest")
        with self.assertRaises(SystemExit):
            patch.patch_checkout(root, patch.EXPECTED_GHIF_SOURCE_SHA, "X64")
        self.assertIn(
            "ghcr.io/coollabsio/minio:latest",
            (root / "compose.yaml").read_text(encoding="utf-8"),
        )
        self.assertIn(
            patch.OLD_MINIO_IMAGE,
            (root / "scripts" / "product_dev.py").read_text(encoding="utf-8"),
        )


if __name__ == "__main__":
    unittest.main()
