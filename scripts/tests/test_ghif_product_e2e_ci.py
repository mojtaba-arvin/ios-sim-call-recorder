from __future__ import annotations

import json
import os
import re
import runpy
import subprocess
import sys
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from pathlib import Path
from unittest.mock import MagicMock, Mock, patch

from scripts.ios import prepare_ghif_product_backend as prepare
from scripts.ios import run_ghif_product_backend as backend
from scripts.ios import start_ghif_product_backend as starter
from scripts.ios import prepare_ghif_local_otp_fixture as otp
from scripts.ios import ghif_local_otp_bridge as bridge


ROOT = Path(__file__).resolve().parents[2]


class GhifProductE2ECIGuardrailTests(unittest.TestCase):
    def test_workflow_limits_pr_events_and_serializes_same_pr_runs(self) -> None:
        workflow = (ROOT / ".github/workflows/ghif-product-e2e.yml").read_text(encoding="utf-8")
        self.assertIn("types: [opened, synchronize, reopened, ready_for_review]", workflow)
        self.assertIn(
            "group: ghif-local-product-ios-e2e-${{ github.event.pull_request.number || github.ref }}\n  cancel-in-progress: true",
            workflow,
        )
        self.assertIn("cancel-in-progress: true", workflow)
        self.assertIn("timeout-minutes: 60", workflow)
        self.assertIn("timeout-minutes: 12", workflow)
        self.assertIn("timeout-minutes: 8", workflow)
        self.assertIn('GHIF_PRODUCT_BUILD_TIMEOUT_SECONDS: "600"', workflow)
        self.assertIn("GHIF_SOURCE_SHA: ca3bac746fd28566b8c4ec94a9407994fe6f8423", workflow)
        self.assertIn("GHIF_MAIN_SHA: ca3bac746fd28566b8c4ec94a9407994fe6f8423", workflow)
        self.assertIn("Verify exact GHif runtime source checkout", workflow)
        self.assertIn("Verify successful E2E source manifest matches exact pins", workflow)
        self.assertIn("GHIF_PUBLISH_RUN_ID: 51936963810", workflow)
        self.assertIn('"ghif_api_image": sys.argv[5]', workflow)
        self.assertIn('"ghif_worker_image": sys.argv[6]', workflow)
        self.assertIn('"ghif_publish_run_id": sys.argv[7]', workflow)
        self.assertIn('GHIF_PRODUCT_MINIO_IMAGE: ${{ env.GHIF_PRODUCT_MINIO_IMAGE }}', workflow)
        self.assertIn('"minio_image": sys.argv[8]', workflow)
        self.assertIn("Pin GHif MinIO image to published Linux/amd64 manifest", workflow)
        self.assertLess(workflow.index("python3 scripts/ios/patch_ghif_minio_image.py"), workflow.index("run_ghif_product_backend.py prepare"))
        self.assertIn("Provenance and SBOM: GHif publish run #51936963810", workflow)
        self.assertIn("GHIF_MAIN_SHA: ca3bac746fd28566b8c4ec94a9407994fe6f8423", workflow)
        self.assertIn("ghcr.io/mojtaba-arvin/ghif-api@sha256:da1457d6de044ed457279a40997b77db1864dc07364ffdf592e2d9d5aa16d906", workflow)
        self.assertIn("ghcr.io/mojtaba-arvin/ghif-worker@sha256:bb6e8472fd51e30ff37ecf267bb935ce8768634dc0a5366cfe4f0b4a12f0bea7", workflow)
        self.assertIn('docker pull "$GHIF_API_IMAGE"', workflow)
        self.assertIn('docker pull "$GHIF_WORKER_IMAGE"', workflow)
        self.assertIn('test "$image_revision" = "$GHIF_SOURCE_SHA"', workflow)
        self.assertIn("ref: ${{ env.GHIF_SOURCE_SHA }}", workflow)
        source_pin = next(line.split(":", 1)[1].strip() for line in workflow.splitlines() if line.strip().startswith("VOXPIPE_SOURCE_SHA:"))
        self.assertRegex(source_pin, r"^[0-9a-f]{40}$")
        self.assertNotEqual(source_pin, "c270a71cde5d30244af0e0b09ee2bda34d98392f")
        self.assertIn("ref: ${{ env.VOXPIPE_SOURCE_SHA }}", workflow)
        self.assertIn('GHIF_PRODUCT_START_TIMEOUT_SECONDS: "900"', workflow)
        self.assertIn("docker/setup-buildx-action@", workflow)
        self.assertIn("build-voxpipe-images:", workflow)
        self.assertIn("needs: build-voxpipe-images", workflow)
        self.assertIn("runs-on: ubuntu-latest", workflow)
        self.assertIn("Dockerfile.api", workflow)
        self.assertIn("Dockerfile.worker", workflow)
        self.assertIn("Dockerfile.postgres", workflow)
        self.assertIn("Dockerfile.workflow-worker", workflow)
        self.assertIn("docker/build-push-action@", workflow)
        self.assertIn("actions/attest-build-provenance@", workflow)
        self.assertIn("actions/download-artifact@", workflow)
        self.assertIn("gh attestation verify", workflow)
        self.assertIn('--source-digest "$GITHUB_SHA"', workflow)
        self.assertIn("signer-workflow", workflow)
        self.assertIn("-f compose.product.e2e.yaml -f compose.product.published-ghif-images.yaml run", workflow)
        self.assertIn("run_bounded 2100 docker load", workflow)
        self.assertIn("images.tar", workflow)
        self.assertIn('VOXPIPE_IMAGES_PREBUILT: "1"', workflow)
        self.assertIn("ref: ${{ env.VOXPIPE_SOURCE_SHA }}", workflow)
        prepare = (ROOT / "scripts/ios/prepare_ghif_product_backend.py").read_text(encoding="utf-8")
        self.assertIn('product_dev.compose("build", *services)', prepare)
        self.assertIn('product_dev.compose("build", "--parallel")', prepare)
        self.assertIn("product_dev.pinned_ghif_images_enabled()", prepare)
        self.assertIn("product_dev.VOXPIPE_BUILD_SERVICES", prepare)
        self.assertNotIn('product_dev.compose("build", "--parallel", "2")', prepare)
        self.assertIn("run_ghif_product_backend.py prepare", workflow)
        self.assertIn("run_ghif_product_backend.py start", workflow)
        upload_start = workflow.index("- name: Upload sanitized iOS E2E evidence")
        upload_end = workflow.index("\n      - name:", upload_start + 1)
        upload_step = workflow[upload_start:upload_end]
        self.assertIn("id: upload_evidence", upload_step)
        self.assertIn("continue-on-error: true", upload_step)
        retry_start = workflow.index("- name: Retry sanitized iOS E2E evidence upload")
        retry_end = workflow.index("\n      - name:", retry_start + 1)
        retry_step = workflow[retry_start:retry_end]
        self.assertIn("steps.upload_evidence.outcome == 'failure'", retry_step)
        self.assertIn("overwrite: true", retry_step)
        start_step_start = workflow.index("- name: Start integrated backend and verify readiness")
        start_step_end = workflow.index("\n      - name:", start_step_start + 1)
        start_step = workflow[start_step_start:start_step_end]
        self.assertIn("timeout-minutes: 18", start_step)
        self.assertIn('GHIF_PRODUCT_START_TIMEOUT_SECONDS: "900"', start_step)
        self.assertIn("capture_ghif_product_e2e_diagnostics.py", workflow)
        run_script = (ROOT / "scripts/ios/run_ghif_product_e2e.sh").read_text(encoding="utf-8")
        self.assertIn('"ghif_api_image": os.environ.get("GHIF_API_IMAGE")', run_script)
        self.assertIn('"ghif_worker_image": os.environ.get("GHIF_WORKER_IMAGE")', run_script)
        self.assertIn('"ghif_publish_run_id": os.environ.get("GHIF_PUBLISH_RUN_ID")', run_script)
        self.assertIn('"minio_image": os.environ.get("GHIF_PRODUCT_MINIO_IMAGE")', run_script)
        bridge_script = (ROOT / "scripts/ios/ghif_local_otp_bridge.py").read_text(encoding="utf-8")
        self.assertIn("ghif_local_otp_bridge.py", run_script)
        self.assertIn("GHIF_LOCAL_OTP_BRIDGE_TOKEN", run_script)
        self.assertIn("ghif-local-otp-bridge.json", run_script)
        self.assertIn("GHIF_LOCAL_PHONE", run_script)
        self.assertIn("127.0.0.1", bridge_script)
        self.assertIn("hmac.compare_digest", bridge_script)
        self.assertIn("request_challenge", bridge_script)
        self.assertIn("read_local_otp", bridge_script)
        self.assertIn("write_fixture", bridge_script)
        self.assertNotIn("Create a disposable real GHif OTP challenge", workflow)
        self.assertNotIn("Stage fresh OTP fixture in the built UI-test bundle", workflow)
        self.assertIn("Capture Docker Desktop state after OTP-backed E2E", workflow)
        self.assertIn("ghif-local-otp-bridge.log", workflow)

    def test_attested_voxpipe_image_loading_is_bounded_and_preserves_verification(self) -> None:
        workflow = (ROOT / ".github/workflows/ghif-product-e2e.yml").read_text(encoding="utf-8")
        step_start = workflow.index("- name: Verify attestation, source revision and load VoxPipe images")
        step_end = workflow.index("\n      - name:", step_start + 1)
        step = workflow[step_start:step_end]
        self.assertIn("timeout-minutes: 45", step)
        self.assertIn("run_bounded 900 gh attestation verify", step)
        self.assertIn("run_bounded 300 tar -xzf", step)
        self.assertIn("run_bounded 120 sh -c", step)
        self.assertIn("run_bounded 2100 docker load", step)
        self.assertIn("timeout-minutes: 90", workflow)
        self.assertLess(2100, 45 * 60)
        self.assertLess(45, 90)
        self.assertIn("timeout=60", step)
        self.assertIn("timeout=30", step)
        self.assertIn("::notice::", step)
        self.assertIn("--source-digest \"$GITHUB_SHA\"", step)
        self.assertIn("signer-workflow", step)
        self.assertIn("shasum -a 256 -c SHA256SUMS", step)
        self.assertIn("manifest.get(\"source_sha\") != source_sha", step)
        self.assertIn('inspected.get("Id") != item.get("image_id")', step)
        self.assertIn('labels.get("org.opencontainers.image.revision") != source_sha', step)
        self.assertIn('["docker", "image", "rm", *images]', step)
        self.assertIn('trap cleanup EXIT', step)

    def test_published_ghif_images_build_only_the_exact_voxpipe_services(self) -> None:
        product_dev = Mock()
        product_dev.pinned_ghif_images_enabled.return_value = True
        product_dev.VOXPIPE_BUILD_SERVICES = (
            "voxpipe-postgres",
            "voxpipe-bootstrap",
            "voxpipe-api",
            "voxpipe-worker",
            "voxpipe-model-init",
            "voxpipe-workflow-worker",
        )
        prepare.build_services(product_dev)
        product_dev.compose.assert_called_once_with("build", *product_dev.VOXPIPE_BUILD_SERVICES)

    def test_prebuilt_voxpipe_images_skip_intel_compose_builds(self) -> None:
        product_dev = Mock()
        product_dev.pinned_ghif_images_enabled.return_value = True
        product_dev.VOXPIPE_BUILD_SERVICES = (
            "voxpipe-postgres",
            "voxpipe-bootstrap",
            "voxpipe-api",
            "voxpipe-worker",
            "voxpipe-model-init",
            "voxpipe-workflow-worker",
        )
        source_sha = "a" * 40
        expected = prepare.expected_prebuilt_voxpipe_images(source_sha)
        environment = {
            "VOXPIPE_IMAGES_PREBUILT": "1",
            "VOXPIPE_SOURCE_SHA": source_sha,
            **expected,
        }
        with patch.dict(os.environ, environment, clear=False):
            with patch.object(prepare, "verify_prebuilt_voxpipe_images") as verify:
                prepare.build_services(product_dev)
        verify.assert_called_once_with(source_sha, expected)
        product_dev.compose.assert_not_called()

    def test_prebuilt_voxpipe_compose_override_is_exact_and_idempotent(self) -> None:
        source_sha = "b" * 40
        expected = prepare.expected_prebuilt_voxpipe_images(source_sha)
        environment = {"VOXPIPE_SOURCE_SHA": source_sha, **expected}
        with tempfile.TemporaryDirectory() as temporary:
            ghif = Path(temporary)
            compose = ghif / "compose.product.e2e.yaml"
            compose.write_text(
                """services:
  voxpipe-api:
  voxpipe-workflow-worker:
    environment:
      VOXPIPE_WORKFLOW_LEASE_SECONDS: "60"
      VOXPIPE_WORKFLOW_POLL_INTERVAL_SECONDS: "1"
  voxpipe-fault-proxy:
    image: python:3.13-alpine
    command: ["python3", "-u", "/app/voxpipe_fault_proxy.py"]
    volumes:
      - ./scripts/voxpipe_fault_proxy.py:/app/voxpipe_fault_proxy.py:ro
    healthcheck:
      test: ["CMD", "python3", "-c", "pass"]
      interval: 2s
      timeout: 3s
      retries: 30
    restart: unless-stopped
  ghif-worker:
    environment:
      GHIF_PROCESSING_POLL_INTERVAL: 1s
      GHIF_PROCESSING_RETRY_BASE_DELAY: 1s
      GHIF_PROCESSING_RETRY_MAX_DELAY: 5s
""",
                encoding="utf-8",
            )
            with patch.dict(os.environ, environment, clear=False):
                self.assertEqual(prepare.configure_prebuilt_voxpipe_images(ghif), expected)
                first = compose.read_text(encoding="utf-8")
                self.assertEqual(prepare.configure_prebuilt_voxpipe_images(ghif), expected)
                second = compose.read_text(encoding="utf-8")
            self.assertEqual(first, second)
            self.assertIn("image: ${VOXPIPE_API_IMAGE:?}", second)
            self.assertIn("image: ${VOXPIPE_POSTGRES_IMAGE:?}", second)
            self.assertIn("image: ${VOXPIPE_WORKFLOW_WORKER_IMAGE:?}", second)
            self.assertIn('entrypoint: ["python", "-u", "/app/voxpipe_fault_proxy.py"]', second)
            self.assertIn("command: !reset null", second)
            self.assertNotIn("python:3.13-alpine", second)
            self.assertEqual(second.count("build: !reset null"), 7)
            self.assertIn('VOXPIPE_WORKFLOW_LEASE_SECONDS: "60"', second)
            self.assertIn('VOXPIPE_WORKFLOW_SCHEDULER_INTERVAL_SECONDS: "5"', second)
            self.assertIn('VOXPIPE_WORKFLOW_POLL_INTERVAL_SECONDS: "5"', second)
            self.assertIn("GHIF_PROCESSING_POLL_INTERVAL: 5s", second)
            self.assertIn("GHIF_PROCESSING_RETRY_BASE_DELAY: 5s", second)
            self.assertIn("GHIF_PROCESSING_RETRY_MAX_DELAY: 15s", second)
            self.assertIn("interval: 10s", second)

    def test_resource_aware_e2e_polling_patch_is_idempotent(self) -> None:
        source = """services:
  voxpipe-workflow-worker:
    environment:
      VOXPIPE_WORKFLOW_LEASE_SECONDS: "60"
      VOXPIPE_WORKFLOW_POLL_INTERVAL_SECONDS: "1"
  ghif-worker:
    environment:
      GHIF_PROCESSING_POLL_INTERVAL: 1s
      GHIF_PROCESSING_RETRY_BASE_DELAY: 1s
      GHIF_PROCESSING_RETRY_MAX_DELAY: 5s
  voxpipe-fault-proxy:
    healthcheck:
      interval: 2s
      timeout: 3s
      retries: 30
    restart: unless-stopped
"""
        first = prepare.configure_resource_aware_e2e_polling(source)
        second = prepare.configure_resource_aware_e2e_polling(first)
        self.assertEqual(first, second)
        self.assertIn('VOXPIPE_WORKFLOW_POLL_INTERVAL_SECONDS: "5"', first)
        self.assertIn("GHIF_PROCESSING_POLL_INTERVAL: 5s", first)
        self.assertIn("GHIF_PROCESSING_RETRY_BASE_DELAY: 5s", first)
        self.assertIn("GHIF_PROCESSING_RETRY_MAX_DELAY: 15s", first)
        self.assertIn("interval: 10s", first)

    def test_prebuilt_voxpipe_mode_fails_closed_without_fault_proxy_service(self) -> None:
        source_sha = "d" * 40
        expected = prepare.expected_prebuilt_voxpipe_images(source_sha)
        with tempfile.TemporaryDirectory() as temporary:
            ghif = Path(temporary)
            (ghif / "compose.product.e2e.yaml").write_text(
                """services:
  voxpipe-api:
  voxpipe-workflow-worker:
""",
                encoding="utf-8",
            )
            with patch.dict(os.environ, {"VOXPIPE_SOURCE_SHA": source_sha, **expected}, clear=False):
                with self.assertRaisesRegex(SystemExit, "voxpipe-fault-proxy"):
                    prepare.configure_prebuilt_voxpipe_images(ghif)

    def test_prebuilt_voxpipe_image_labels_must_match_exact_source(self) -> None:
        source_sha = "c" * 40
        images = {"VOXPIPE_API_IMAGE": f"voxpipe-api:ci-{source_sha}"}
        expected = f"https://github.com/mojtaba-arvin/voxpipe|{source_sha}"
        result = subprocess.CompletedProcess(["docker", "image", "inspect"], 0, stdout=expected + "\n", stderr="")
        with patch.object(prepare.subprocess, "run", return_value=result) as inspect:
            prepare.verify_prebuilt_voxpipe_images(source_sha, images)
        inspect.assert_called_once()
        bad = subprocess.CompletedProcess(["docker", "image", "inspect"], 0, stdout="wrong|revision\n", stderr="")
        with patch.object(prepare.subprocess, "run", return_value=bad):
            with self.assertRaises(SystemExit):
                prepare.verify_prebuilt_voxpipe_images(source_sha, images)

    def test_source_mode_keeps_the_full_product_build(self) -> None:
        product_dev = Mock()
        product_dev.pinned_ghif_images_enabled.return_value = False
        prepare.build_services(product_dev)
        product_dev.compose.assert_called_once_with("build", "--parallel")

    def test_pinned_ghif_dockerfile_keeps_upstream_compiler_settings_unchanged(self) -> None:
        dockerfile_source = (
            "RUN mkdir -p /out/tmp /out/independent && chown 65532:65532 /out/tmp && \\n"
            "    GOGC=off GOMAXPROCS=1 GOARCH=${TARGETARCH} go build -trimpath -o /out/ghif ./cmd/ghif && \\n"
            "    GOARCH=${TARGETARCH} go build -trimpath -o /out/ghif-worker ./cmd/ghif-worker && \\n"
            "    GOARCH=${TARGETARCH} go build -trimpath -o /out/ghif-healthcheck ./cmd/ghif-healthcheck && \\n"
            "    GOARCH=${TARGETARCH} go build -trimpath -o /out/ghif-tombstones ./cmd/ghif-tombstones\n"
        )
        with tempfile.TemporaryDirectory() as temporary:
            dockerfile = Path(temporary) / "Dockerfile"
            dockerfile.write_text(dockerfile_source, encoding="utf-8")
            prepare.verify_ghif_dockerfile(dockerfile)
            verified = dockerfile.read_text(encoding="utf-8")
            self.assertEqual(verified, dockerfile_source)
            self.assertIn("GOGC=off GOMAXPROCS=1", verified)
            self.assertNotIn("GOMAXPROCS=2", verified)
            self.assertNotIn("go build -p 2", verified)
            dockerfile.write_text(dockerfile_source.replace("GOGC=off GOMAXPROCS=1", "GOGC=100 GOMAXPROCS=2"), encoding="utf-8")
            with self.assertRaises(SystemExit):
                prepare.verify_ghif_dockerfile(dockerfile)

    def test_build_runner_accepts_the_extended_bounded_deadline(self) -> None:
        process = Mock()
        process.wait.return_value = 0
        with patch.dict(os.environ, {"GHIF_PRODUCT_BUILD_TIMEOUT_SECONDS": "3600"}):
            with patch.object(sys, "argv", ["run_ghif_product_backend.py", "prepare"]):
                with patch.object(backend.subprocess, "Popen", return_value=process):
                    self.assertEqual(backend.main(), 0)
        process.wait.assert_called_once_with(timeout=3600)

    def test_build_runner_rejects_deadlines_above_the_hard_bound(self) -> None:
        with patch.dict(os.environ, {"GHIF_PRODUCT_BUILD_TIMEOUT_SECONDS": "3601"}):
            with patch.object(sys, "argv", ["run_ghif_product_backend.py", "prepare"]):
                with self.assertRaises(SystemExit):
                    backend.main()

    def test_startup_runner_terminates_process_group_at_inner_deadline(self) -> None:
        process = Mock()
        process.pid = 1234
        process.wait.side_effect = [
            subprocess.TimeoutExpired(["python3", "prepare_ghif_product_backend.py"], 60),
            0,
        ]
        with patch.dict(os.environ, {"GHIF_PRODUCT_BUILD_TIMEOUT_SECONDS": "60"}):
            with patch.object(sys, "argv", ["run_ghif_product_backend.py", "prepare"]):
                with patch.object(backend.subprocess, "Popen", return_value=process) as popen:
                    with patch.object(backend.os, "killpg") as killpg:
                        self.assertEqual(backend.main(), 124)
        popen.assert_called_once()
        self.assertTrue(popen.call_args.kwargs["start_new_session"])
        killpg.assert_called_once_with(1234, backend.signal.SIGTERM)

    def test_startup_runner_accepts_extended_bounded_deadline(self) -> None:
        process = Mock()
        process.wait.return_value = 0
        with patch.dict(os.environ, {"GHIF_PRODUCT_START_TIMEOUT_SECONDS": "900"}):
            with patch.object(sys, "argv", ["run_ghif_product_backend.py", "start"]):
                with patch.object(backend.subprocess, "Popen", return_value=process):
                    self.assertEqual(backend.main(), 0)
        process.wait.assert_called_once_with(timeout=900)

    def test_startup_runner_rejects_deadlines_above_the_hard_bound(self) -> None:
        with patch.dict(os.environ, {"GHIF_PRODUCT_START_TIMEOUT_SECONDS": "901"}):
            with patch.object(sys, "argv", ["run_ghif_product_backend.py", "start"]):
                with self.assertRaises(SystemExit):
                    backend.main()

    def test_startup_runner_returns_real_exit_status(self) -> None:
        process = Mock()
        process.wait.return_value = 7
        with patch.dict(os.environ, {"GHIF_PRODUCT_START_TIMEOUT_SECONDS": "60"}):
            with patch.object(sys, "argv", ["run_ghif_product_backend.py", "start"]):
                with patch.object(backend.subprocess, "Popen", return_value=process):
                    self.assertEqual(backend.main(), 7)

    def test_startup_batches_compose_inventory_and_inspects_all_required_services(self) -> None:
        product_dev = Mock()
        product_dev.compose.return_value.stdout = "postgres-id\napi-id\nminio-id"
        result = subprocess.CompletedProcess(
            ["docker", "inspect"],
            0,
            stdout=(
                "ghif-postgres running healthy\n"
                "ghif-api running healthy\n"
                "ghif-minio-ready exited 0\n"
            ),
            stderr="",
        )
        with patch.object(starter.subprocess, "run", return_value=result) as inspect_mock:
            starter.wait_for_compose_health(product_dev, timeout_seconds=30)
        product_dev.compose.assert_called_once()
        compose_call = product_dev.compose.call_args
        self.assertEqual(compose_call.args, ("ps", "-a", "-q"))
        self.assertFalse(compose_call.kwargs["check"])
        self.assertTrue(compose_call.kwargs["capture_output"])
        self.assertGreaterEqual(compose_call.kwargs["timeout_seconds"], 1)
        self.assertLessEqual(compose_call.kwargs["timeout_seconds"], 30)
        inspect_mock.assert_called_once()
        self.assertEqual(inspect_mock.call_args.args[0][-3:], ["postgres-id", "api-id", "minio-id"])

    def test_startup_retries_a_bounded_compose_inventory_timeout(self) -> None:
        product_dev = Mock()
        product_dev.compose.side_effect = [
            subprocess.TimeoutExpired("docker compose ps", 30),
            subprocess.CompletedProcess(["docker", "compose", "ps"], 0, stdout="postgres-id\napi-id\nminio-id", stderr=""),
        ]
        result = subprocess.CompletedProcess(
            ["docker", "inspect"],
            0,
            stdout=(
                "ghif-postgres running healthy\n"
                "ghif-api running healthy\n"
                "ghif-minio-ready exited 0\n"
            ),
            stderr="",
        )
        with patch.object(starter.subprocess, "run", return_value=result), patch.object(starter.time, "sleep"):
            starter.wait_for_compose_health(product_dev, timeout_seconds=30)
        self.assertEqual(product_dev.compose.call_count, 2)

    def test_core_backend_starts_only_api_database_and_minio(self) -> None:
        product_dev = Mock()
        product_dev.read_environment_file.return_value = {"VOXPIPE_TENANT_ID": "voxpipe-tenant"}
        product_dev.provision_test_identity.return_value = ("ghif-account", "device", "token")
        with patch.object(starter, "wait_for_compose_health") as wait:
            starter.start_core_services(product_dev)
        product_dev.compose.assert_called_once_with(
            "up", "--detach", "--no-build",
            "ghif-api", "ghif-postgres", "ghif-minio-ready",
            timeout_seconds=600,
        )
        wait.assert_called_once_with(
            product_dev,
            timeout_seconds=240,
            healthy_services=starter._CORE_HEALTHY_SERVICES,
            completed_services=starter._CORE_COMPLETED_SERVICES,
        )
        product_dev.wait_for_api.assert_called_once_with(timeout_seconds=30)
        product_dev.provision_test_identity.assert_called_once_with()

    def test_processing_backend_starts_only_the_ghif_worker_dependency_graph(self) -> None:
        product_dev = Mock()
        with patch.object(starter, "wait_for_compose_health") as wait:
            starter.start_processing_services(product_dev, timeout_seconds=600)
        product_dev.compose.assert_called_once_with(
            "up", "--detach", "--no-build", "ghif-worker",
            timeout_seconds=405,
        )
        wait.assert_called_once_with(
            product_dev,
            timeout_seconds=135,
            healthy_services=starter._PROCESSING_HEALTHY_SERVICES,
            completed_services=starter._PROCESSING_COMPLETED_SERVICES,
        )

    def test_pinned_compose_overlay_gets_idempotent_per_service_gha_caches(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            ghif = root / "ghif"
            ghif.mkdir()
            (ghif / "compose.yaml").write_text(
                '    command: ["until wget -q -O /dev/null http://minio:9000/minio/health/live; do sleep 2; done"]\n',
                encoding="utf-8",
            )
            e2e = ghif / "compose.product.e2e.yaml"
            e2e.write_text(
                "services:\n"
                "  voxpipe-api:\n"
                "  voxpipe-workflow-worker:\n"
                "    environment:\n"
                "      VOXPIPE_WORKFLOW_LEASE_SECONDS: \"60\"\n"
                "  ghif-worker:\n"
                "    environment:\n"
                "      GHIF_PRODUCT_E2E: \"1\"\n",
                encoding="utf-8",
            )
            old = Path.cwd()
            os.chdir(root)
            try:
                runpy.run_path(str(ROOT / "scripts/ios/patch_ghif_minio_readiness.py"))
                first = e2e.read_text(encoding="utf-8")
                runpy.run_path(str(ROOT / "scripts/ios/patch_ghif_minio_readiness.py"))
                second = e2e.read_text(encoding="utf-8")
            finally:
                os.chdir(old)

            self.assertEqual(first, second)
            patched_compose = (ghif / "compose.yaml").read_text(encoding="utf-8")
            self.assertIn("180 seconds", patched_compose)
            dollar_escape = chr(36) * 2
            self.assertIn(dollar_escape + "attempt", patched_compose)
            self.assertIn(dollar_escape + "((" + dollar_escape + "attempt + 1))", patched_compose)
            for service in (
                "ghif-api", "ghif-worker", "voxpipe-postgres", "voxpipe-bootstrap",
                "voxpipe-api", "voxpipe-worker", "voxpipe-model-init", "voxpipe-workflow-worker",
            ):
                self.assertIn(f"  {service}:\n    build:\n", second)
            self.assertEqual(second.count("type=gha,scope="), 16)
            self.assertIn("timeout=3m", second)
            self.assertIn("timeout=5m,ignore-error=true", second)

    def test_prebuilt_image_mode_skips_buildkit_cache_injection(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            ghif = root / "ghif"
            ghif.mkdir()
            (ghif / "compose.yaml").write_text(
                """    command: ["until wget -q -O /dev/null http://minio:9000/minio/health/live; do sleep 2; done"]
""",
                encoding="utf-8",
            )
            e2e = ghif / "compose.product.e2e.yaml"
            e2e.write_text(
                """services:
  voxpipe-api:
  voxpipe-workflow-worker:
  ghif-worker:
""",
                encoding="utf-8",
            )
            old = Path.cwd()
            os.chdir(root)
            try:
                with patch.dict(os.environ, {
                    "VOXPIPE_IMAGES_PREBUILT": "1",
                    "GHIF_API_IMAGE": "ghcr.io/example/api@sha256:" + "a" * 64,
                    "GHIF_WORKER_IMAGE": "ghcr.io/example/worker@sha256:" + "b" * 64,
                }, clear=False):
                    runpy.run_path(str(ROOT / "scripts/ios/patch_ghif_minio_readiness.py"))
            finally:
                os.chdir(old)
            self.assertNotIn("# CI BuildKit cache configuration", e2e.read_text(encoding="utf-8"))
            self.assertIn("180 seconds", (ghif / "compose.yaml").read_text(encoding="utf-8"))




    def test_ui_test_target_allows_only_local_networking_for_the_otp_bridge(self) -> None:
        project = (ROOT / "project.yml").read_text(encoding="utf-8")
        target = project.split("  CallRecorderAppUITests:", 1)[1].split("\nschemes:", 1)[0]
        self.assertIn("NSAllowsLocalNetworking: true", target)
        self.assertNotIn("NSAllowsArbitraryLoads: true", target)

    def test_native_product_e2e_readiness_and_xcresult_metadata_are_reported(self) -> None:
        script = (ROOT / "scripts/ios/run_ghif_product_e2e.sh").read_text(encoding="utf-8")
        self.assertIn('GHIF_API_READINESS_TIMEOUT_SECONDS:-300', script)
        self.assertIn('READINESS_TIMEOUT_SECONDS < 30 || READINESS_TIMEOUT_SECONDS > 900', script)
        self.assertIn('while (( SECONDS - READINESS_STARTED < READINESS_TIMEOUT_SECONDS )); do', script)
        self.assertIn('--connect-timeout 2 --max-time 5', script)
        self.assertIn('--connect-timeout 2 --max-time 18', script)
        self.assertIn('attempt=$READINESS_ATTEMPT, elapsed_seconds=$READINESS_ELAPSED', script)
        self.assertIn('if [[ "$READINESS_STATUS" != "200" ]]; then', script)
        self.assertIn('after ', script)
        self.assertIn('if [[ -d "$RESULT_BUNDLE" ]]; then', script)
        self.assertIn('ls -ld "$RESULT_BUNDLE"', script)
        self.assertIn("xcrun xcresulttool version || true", script)
        self.assertIn('xcodebuild_status=$?', script)
        self.assertIn('if [[ "$xcodebuild_status" -ne 0 ]]; then', script)


class LocalOTPFixtureTests(unittest.TestCase):
    def test_challenge_request_returns_id_without_retrying_non_idempotent_post(self) -> None:
        response = MagicMock()
        response.__enter__.return_value = response
        response.read.return_value = json.dumps({"challenge_id": "challenge-123"}).encode("utf-8")
        opener = Mock()
        opener.open.return_value = response
        self.assertEqual(otp.request_challenge("+12025550123", opener=opener), "challenge-123")
        opener.open.assert_called_once()

    def test_challenge_timeout_is_not_retried(self) -> None:
        opener = Mock()
        opener.open.side_effect = TimeoutError()
        with self.assertRaises(SystemExit):
            otp.request_challenge("+12025550123", opener=opener)
        opener.open.assert_called_once()

    def test_local_otp_reader_retries_only_bounded_docker_timeouts(self) -> None:
        runner = Mock(side_effect=[
            subprocess.TimeoutExpired(otp.OTP_READER_COMMAND, 60),
            subprocess.CompletedProcess(otp.OTP_READER_COMMAND, 0, stdout="123456\n", stderr=""),
        ])
        sleep = Mock()
        self.assertEqual(
            otp.read_local_otp(Path("/tmp/ghif"), run=runner, sleep=sleep),
            "123456",
        )
        self.assertEqual(runner.call_count, 2)
        self.assertEqual(runner.call_args.kwargs["timeout"], 60)
        sleep.assert_called_once_with(5)

    def test_local_otp_reader_stops_after_maximum_attempts(self) -> None:
        runner = Mock(side_effect=subprocess.TimeoutExpired(otp.OTP_READER_COMMAND, 60))
        sleep = Mock()
        with self.assertRaises(SystemExit):
            otp.read_local_otp(Path("/tmp/ghif"), run=runner, sleep=sleep)
        self.assertEqual(runner.call_count, 3)
        self.assertEqual(sleep.call_count, 2)

    def test_local_otp_reader_does_not_retry_command_failures(self) -> None:
        runner = Mock(side_effect=subprocess.CalledProcessError(1, otp.OTP_READER_COMMAND))
        with self.assertRaises(SystemExit):
            otp.read_local_otp(Path("/tmp/ghif"), run=runner, sleep=Mock())
        runner.assert_called_once()

    def test_bridge_rejects_non_loopback_bind_addresses(self) -> None:
        self.assertEqual(bridge.validate_host("127.0.0.1"), "127.0.0.1")
        with self.assertRaises(SystemExit):
            bridge.validate_host("0.0.0.0")
        with self.assertRaises(SystemExit):
            bridge.validate_host("::")

    def test_bridge_issues_fixture_on_demand_and_persists_it_privately(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            ghif_dir = root / "ghif"
            ghif_dir.mkdir()
            fixture_path = root / "fixture.json"
            with patch.object(bridge, "request_challenge", return_value="challenge-123") as request:
                with patch.object(bridge, "read_local_otp", return_value="123456") as read:
                    with patch.object(bridge, "write_fixture") as write:
                        fixture = bridge.issue_fixture(
                            "+12025550123",
                            ghif_dir,
                            fixture_path,
                        )
            self.assertEqual(fixture, {
                "challenge_id": "challenge-123",
                "otp": "123456",
                "phone": "+12025550123",
            })
            request.assert_called_once_with("+12025550123", timeout_seconds=90)
            read.assert_called_once_with(
                cwd=ghif_dir,
                timeout_seconds=60,
                attempts=2,
                retry_delay_seconds=2,
            )
            write.assert_called_once_with(
                fixture_path,
                "challenge-123",
                "123456",
                "+12025550123",
            )

    def test_processing_start_bridge_requires_fixture_auth_and_is_idempotent(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            ghif_dir = Path(temporary) / "ghif"
            ghif_dir.mkdir()
            start_processing = Mock()
            server = bridge.OTPBridgeServer(
                ("127.0.0.1", 0),
                bridge_token="a" * 48,
                phone="+12025550123",
                ghif_dir=ghif_dir,
                fixture_path=Path(temporary) / "fixture.json",
                http_timeout_seconds=90,
                docker_timeout_seconds=60,
                docker_attempts=2,
                retry_delay_seconds=2,
                processing_timeout_seconds=600,
                start_processing_fn=start_processing,
            )
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            base_url = f"http://127.0.0.1:{server.server_address[1]}/start-processing"

            def request(token: str):
                req = urllib.request.Request(
                    base_url,
                    data=b"",
                    headers={"Authorization": f"Bearer {token}"},
                    method="POST",
                )
                return urllib.request.urlopen(req, timeout=3)

            try:
                with self.assertRaises(urllib.error.HTTPError) as missing_fixture:
                    request("a" * 48)
                self.assertEqual(missing_fixture.exception.code, 409)
                server.fixture = {
                    "challenge_id": "challenge-123",
                    "otp": "123456",
                    "phone": "+12025550123",
                }
                with self.assertRaises(urllib.error.HTTPError) as unauthorized:
                    request("wrong-token")
                self.assertEqual(unauthorized.exception.code, 401)
                with request("a" * 48) as response:
                    self.assertEqual(response.status, 200)
                with request("a" * 48) as response:
                    self.assertEqual(response.status, 200)
                start_processing.assert_called_once_with(ghif_dir, timeout_seconds=600)
            finally:
                server.shutdown()
                server.server_close()
                thread.join(timeout=3)

    def test_processing_start_runner_is_bounded_and_does_not_log_command_output(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            ghif_dir = Path(temporary) / "ghif"
            ghif_dir.mkdir()
            runner = Mock(return_value=subprocess.CompletedProcess([], 0, stdout="", stderr=""))
            with patch.dict(
                bridge.os.environ,
                {
                    "PATH": "/usr/bin",
                    "GHIF_LOCAL_OTP_BRIDGE_TOKEN": "must-not-propagate",
                    "GHIF_LOCAL_PHONE": "+12025550123",
                    "GHIF_API_IMAGE": "ghcr.io/example/ghif-api@sha256:abc",
                    "GHIF_WORKER_IMAGE": "ghcr.io/example/ghif-worker@sha256:def",
                    "VOXPIPE_API_IMAGE": "ghcr.io/example/voxpipe-api@sha256:123",
                },
                clear=True,
            ):
                bridge.start_processing_services(ghif_dir, timeout_seconds=600, run_fn=runner)
            environment = runner.call_args.kwargs["env"]
            self.assertEqual(runner.call_args.args[0][-1], "processing")
            self.assertEqual(runner.call_args.kwargs["timeout"], 600)
            self.assertEqual(environment["GHIF_PRODUCT_CHECKOUT"], str(ghif_dir))
            self.assertEqual(environment["GHIF_PRODUCT_E2E"], "1")
            self.assertEqual(environment["GHIF_PRODUCT_PROCESSING_TIMEOUT_SECONDS"], "600")
            self.assertEqual(environment["GHIF_API_IMAGE"], "ghcr.io/example/ghif-api@sha256:abc")
            self.assertNotIn("GHIF_LOCAL_OTP_BRIDGE_TOKEN", environment)
            self.assertNotIn("GHIF_LOCAL_PHONE", environment)

    def test_fixture_is_written_with_private_permissions(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "nested" / "fixture.json"
            otp.write_fixture(path, "challenge-123", "123456", "+12025550123")
            self.assertEqual(json.loads(path.read_text(encoding="utf-8"))["otp"], "123456")
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)

if __name__ == "__main__":
    unittest.main()
