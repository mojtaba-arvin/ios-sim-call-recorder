from __future__ import annotations

import hashlib
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))

import verify_bootstrap_manifest as validator


class BootstrapManifestObservationTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary = tempfile.TemporaryDirectory()
        self.root = Path(self.temporary.name)
        self.payload = b"managed content\n"
        (self.root / "managed.txt").write_bytes(self.payload)
        self.digest = hashlib.sha256(self.payload).hexdigest()
        self.paths = {"managed.txt": self.digest}
        self.manifest = {
            "desired_state": {
                "managed_paths": {
                    "managed.txt": {"owner": "bootstrap-managed", "sha256": self.digest}
                }
            },
            "verification": {"state": "AVAILABLE_VERIFIED"},
        }

    def tearDown(self) -> None:
        self.temporary.cleanup()

    def test_partial_schema_observation_verifies_each_managed_path(self) -> None:
        observed = {
            "status": "PARTIAL",
            "managed_paths": {
                "managed.txt": {
                    "exists": True,
                    "readable": True,
                    "sha256": self.digest,
                }
            },
        }
        with patch.object(validator, "ROOT", self.root):
            self.assertEqual(validator.verify_schema_observation(observed, self.paths, self.manifest), 1)

    def test_schema_observation_rejects_missing_or_mismatched_paths(self) -> None:
        with patch.object(validator, "ROOT", self.root):
            with self.assertRaises(SystemExit):
                validator.verify_schema_observation({"managed_paths": {}}, self.paths, self.manifest)

            bad = {
                "managed_paths": {
                    "managed.txt": {
                        "exists": True,
                        "readable": True,
                        "sha256": "0" * 64,
                    }
                }
            }
            with self.assertRaises(SystemExit):
                validator.verify_schema_observation(bad, self.paths, self.manifest)

    def test_legacy_aggregate_observation_remains_supported(self) -> None:
        observed = {
            "managed_paths": {
                "bootstrap_managed": {
                    "expected_count": 1,
                    "sha256_verified_count": 1,
                    "hash_mismatches": [],
                    "hashes": self.paths,
                }
            }
        }
        with patch.object(validator, "ROOT", self.root):
            self.assertEqual(validator.verify_legacy_observation(observed, self.paths), 1)

    def test_bootstrap_managed_paths_reject_unsafe_paths(self) -> None:
        manifest = {
            "desired_state": {
                "managed_paths": {
                    "../outside.txt": {"owner": "bootstrap-managed", "sha256": self.digest}
                }
            }
        }
        with self.assertRaises(SystemExit):
            validator.bootstrap_managed_paths(manifest)


if __name__ == "__main__":
    unittest.main()
