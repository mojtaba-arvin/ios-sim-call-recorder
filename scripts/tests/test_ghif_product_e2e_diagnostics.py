import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from scripts.ios.capture_ghif_product_e2e_diagnostics import run_bounded


class GhifProductE2EDiagnosticsTests(unittest.TestCase):
    @patch("scripts.ios.capture_ghif_product_e2e_diagnostics.subprocess.run")
    def test_command_timeout_is_reported_with_partial_output(self, run):
        run.side_effect = subprocess.TimeoutExpired(
            cmd=["docker", "compose", "logs"],
            timeout=3,
            output=b"partial database log",
        )

        with tempfile.TemporaryDirectory() as directory:
            result = run_bounded(
                "database logs",
                ["docker", "compose", "logs"],
                cwd=Path(directory),
                timeout=3,
            )

        self.assertIn("command timed out after 3 seconds", result)
        self.assertIn("partial database log", result)
        self.assertEqual(run.call_args.kwargs["timeout"], 3)
        self.assertTrue(run.call_args.kwargs["capture_output"])


if __name__ == "__main__":
    unittest.main()
