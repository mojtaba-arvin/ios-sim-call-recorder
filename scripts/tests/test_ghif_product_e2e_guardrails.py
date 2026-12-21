from __future__ import annotations

import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = (ROOT / ".github/workflows/ghif-product-e2e.yml").read_text(encoding="utf-8")
PREPARE = (ROOT / "scripts/ios/prepare_ghif_product_backend.py").read_text(encoding="utf-8")
OTP = (ROOT / "scripts/ios/prepare_ghif_local_otp_fixture.py").read_text(encoding="utf-8")
DIAGNOSTICS = (ROOT / "scripts/ios/capture_ghif_product_e2e_diagnostics.py").read_text(encoding="utf-8")


class GhifProductE2EGuardrailTests(unittest.TestCase):
    def test_prebuilt_voxpipe_images_are_built_on_linux_and_attested(self) -> None:
        self.assertIn("build-voxpipe-images:", WORKFLOW)
        self.assertIn("runs-on: ubuntu-latest", WORKFLOW)
        self.assertIn("docker/build-push-action@", WORKFLOW)
        self.assertIn("actions/attest-build-provenance@", WORKFLOW)
        self.assertIn("actions/upload-artifact@", WORKFLOW)
        self.assertIn("needs: build-voxpipe-images", WORKFLOW)

    def test_intel_product_job_verifies_attestation_before_image_load(self) -> None:
        self.assertIn("runs-on: macos-15", WORKFLOW)
        self.assertIn("gh attestation verify", WORKFLOW)
        self.assertIn("shasum -a 256 -c SHA256SUMS", WORKFLOW)
        self.assertIn("manifest.get(\"source_sha\") != source_sha", WORKFLOW)
        self.assertIn('labels.get("org.opencontainers.image.revision") != source_sha', WORKFLOW)

    def test_ghif_and_voxpipe_sources_are_immutable_and_current(self) -> None:
        self.assertIn("GHIF_SOURCE_SHA: e51dcce7bc2ecca837ee46630c2369e952e59877", WORKFLOW)
        self.assertIn("GHIF_MAIN_SHA: 1555db2c6f7b5f84bbbe47e81e5cd4491aba202f", WORKFLOW)
        self.assertIn("GHIF_API_IMAGE: ghcr.io/mojtaba-arvin/ghif-api@sha256:5dbd4419c1d0b9985d9a06de73dde8d0ea012977c2fe7914eedaf9afffd992b2", WORKFLOW)
        self.assertIn("GHIF_WORKER_IMAGE: ghcr.io/mojtaba-arvin/ghif-worker@sha256:440d2858d40d4a3301d42ebd64095af0930f600404165fe051dd4423b9a5e281", WORKFLOW)
        self.assertRegex(WORKFLOW, r"VOXPIPE_SOURCE_SHA: [0-9a-f]{40}")

    def test_prebuilt_image_mode_skips_intel_compose_builds(self) -> None:
        self.assertIn("product_dev.pinned_ghif_images_enabled()", PREPARE)
        self.assertIn("product_dev.VOXPIPE_BUILD_SERVICES", PREPARE)
        self.assertIn("VOXPIPE_IMAGES_PREBUILT", PREPARE)
        self.assertIn("compose.product.published-ghif-images.yaml", WORKFLOW)

    def test_attestation_and_docker_image_operations_are_bounded(self) -> None:
        self.assertIn("timeout-minutes: 30", WORKFLOW)
        self.assertIn("run_bounded 900 gh attestation verify", WORKFLOW)
        self.assertIn("run_bounded 300 tar -xzf", WORKFLOW)
        self.assertIn("run_bounded 900 docker load", WORKFLOW)
        self.assertIn("trap cleanup EXIT", WORKFLOW)

    def test_otp_post_is_single_attempt_and_docker_read_retries_are_bounded(self) -> None:
        self.assertIn("client.open(request, timeout=timeout_seconds)", OTP)
        self.assertIn("runner(", OTP)
        self.assertIn("except subprocess.TimeoutExpired:", OTP)
        self.assertIn("attempt == attempts", OTP)
        self.assertIn("attempts > 5", OTP)
        self.assertIn("path.chmod(0o600)", OTP)

    def test_product_e2e_runs_backend_and_native_simulator_assertions(self) -> None:
        self.assertIn("run_ghif_product_backend.py prepare", WORKFLOW)
        self.assertIn("run_ghif_product_backend.py start", WORKFLOW)
        self.assertIn("Run native iOS Simulator product E2E", WORKFLOW)
        self.assertIn("Create a disposable real GHif OTP challenge", WORKFLOW)

    def test_failure_diagnostics_are_bounded_and_sanitized(self) -> None:
        self.assertIn("capture_ghif_product_e2e_diagnostics.py", WORKFLOW)
        self.assertIn("sanitize_ghif_product_e2e_log.py", WORKFLOW)
        self.assertIn("timeout=", DIAGNOSTICS)
        self.assertIn("redact", DIAGNOSTICS.lower())


if __name__ == "__main__":
    unittest.main()
