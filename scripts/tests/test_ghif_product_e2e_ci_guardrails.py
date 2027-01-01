from __future__ import annotations

import os
import plistlib
import re
import runpy
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

from scripts.ios import prepare_ghif_product_backend as prepare
from scripts.ios import run_ghif_product_backend as backend
from scripts.ios import start_ghif_product_backend as starter
from scripts.ios import ghif_local_otp_bridge as otp_bridge


ROOT = Path(__file__).resolve().parents[2]


class GhifProductE2ECIGuardrailTests(unittest.TestCase):
    def test_workflow_limits_pr_events_and_serializes_same_pr_runs(self) -> None:
        workflow = (ROOT / ".github/workflows/ghif-product-e2e.yml").read_text(encoding="utf-8")
        self.assertIn('GHIF_PRODUCT_E2E_BOOT_SIMULATOR: "true"', workflow)
        self.assertIn('GHIF_PRODUCT_SIMULATOR_UI_TIMEOUT_SECONDS: "900"', workflow)
        build_step_start = workflow.index("- name: Build native iOS Simulator app and UI tests")
        docker_setup_start = workflow.index("- name: Set up Docker Desktop on the Intel macOS runner")
        self.assertLess(build_step_start, docker_setup_start)
        build_script = (ROOT / "scripts/ios/build_ghif_product_e2e.sh").read_text(encoding="utf-8")
        self.assertIn("boot_ghif_product_simulator.py", build_script)
        self.assertIn("wait_for_simulator_ui_ready.py", build_script)
        self.assertIn('wait "$SIMULATOR_UI_WAIT_PID"', build_script)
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
        self.assertIn("same exact immutable source revision used by the API and worker images", workflow)
        self.assertIn("ghcr.io/mojtaba-arvin/ghif-api@sha256:da1457d6de044ed457279a40997b77db1864dc07364ffdf592e2d9d5aa16d906", workflow)
        self.assertIn("ghcr.io/mojtaba-arvin/ghif-worker@sha256:bb6e8472fd51e30ff37ecf267bb935ce8768634dc0a5366cfe4f0b4a12f0bea7", workflow)
        self.assertIn('docker pull "$GHIF_API_IMAGE"', workflow)
        self.assertIn('docker pull "$GHIF_WORKER_IMAGE"', workflow)
        self.assertIn('test "$image_revision" = "$GHIF_SOURCE_SHA"', workflow)
        self.assertIn("ref: ${{ env.GHIF_SOURCE_SHA }}", workflow)
        self.assertIn("run-name: GHif product E2E /", workflow)
        self.assertIn("/ GHif ca3bac746fd2", workflow)
        self.assertIn("Verify exact GHif runtime source checkout", workflow)
        self.assertIn('actual_ghif_sha="$(git -C ghif rev-parse HEAD)"', workflow)
        self.assertIn('test "$actual_ghif_sha" = "$GHIF_SOURCE_SHA"', workflow)
        self.assertIn("Verify successful E2E source manifest matches exact pins", workflow)
        self.assertIn("GHIF_PUBLISH_RUN_ID: 51936963810", workflow)
        self.assertIn('"ghif_api_image": sys.argv[5]', workflow)
        self.assertIn('"ghif_worker_image": sys.argv[6]', workflow)
        self.assertIn('"ghif_publish_run_id": sys.argv[7]', workflow)
        self.assertIn("Provenance and SBOM: GHif publish run #51936963810", workflow)
        self.assertIn('"ghif_commit": sys.argv[3]', workflow)
        self.assertIn('"voxpipe_commit": sys.argv[4]', workflow)
        self.assertIn('"ios_commit": sys.argv[2]', workflow)
        self.assertIn('evidence.get(key) != value', workflow)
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
        self.assertIn("capture_ghif_product_e2e_diagnostics.py", workflow)
        self.assertIn("--phase before-start", workflow)
        self.assertIn("--phase before-otp", workflow)
        self.assertIn("--phase after-otp", workflow)
        self.assertIn("ghif-docker-before-start.log", workflow)
        self.assertIn("ghif-docker-before-otp.log", workflow)
        self.assertIn("ghif-docker-after-otp.log", workflow)
        run_script = (ROOT / "scripts/ios/run_ghif_product_e2e.sh").read_text(encoding="utf-8")
        self.assertIn('"ghif_api_image": os.environ.get("GHIF_API_IMAGE")', run_script)
        self.assertIn('"ghif_worker_image": os.environ.get("GHIF_WORKER_IMAGE")', run_script)
        self.assertIn('"ghif_publish_run_id": os.environ.get("GHIF_PUBLISH_RUN_ID")', run_script)
        bridge_script = (ROOT / "scripts/ios/ghif_local_otp_bridge.py").read_text(encoding="utf-8")
        self.assertIn("ghif_local_otp_bridge.py", run_script)
        self.assertIn("GHIF_LOCAL_OTP_BRIDGE_TOKEN", run_script)
        self.assertIn("ghif-local-otp-bridge.json", run_script)
        self.assertIn("GHIF_LOCAL_PHONE", run_script)
        self.assertIn("hmac.compare_digest", bridge_script)
        self.assertIn("request_challenge", bridge_script)
        self.assertIn("read_local_otp", bridge_script)
        self.assertIn("write_fixture", bridge_script)
        self.assertNotIn("Create a disposable real GHif OTP challenge", workflow)
        self.assertNotIn("Stage fresh OTP fixture in the built UI-test bundle", workflow)
        self.assertIn("Capture Docker Desktop state after OTP-backed E2E", workflow)
        failure_diagnostics_start = workflow.index("- name: Capture bounded Docker diagnostics on failure")
        failure_diagnostics_end = workflow.index("\n      - name:", failure_diagnostics_start + 1)
        failure_diagnostics = workflow[failure_diagnostics_start:failure_diagnostics_end]
        self.assertIn("timeout-minutes: 5", failure_diagnostics)
        self.assertIn("--total-timeout-seconds 180", failure_diagnostics)

        self.assertIn("ghif-local-otp-bridge.log", workflow)
        self.assertIn("GHIF_PRODUCT_PROCESSING_TIMEOUT_SECONDS", run_script)
        guide = (ROOT / "docs/engineering/ghif-local-product-e2e.md").read_text(encoding="utf-8")
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        self.assertIn("[GHif local Product E2E guide](docs/engineering/ghif-local-product-e2e.md)", readme)
        self.assertIn("Core backend", guide)
        self.assertIn("Processing backend", guide)
        self.assertIn("start-processing", guide)
        self.assertIn("exited 0", guide)
        product_run_start = workflow.index("- name: Run native iOS Simulator product E2E")
        product_run_end = workflow.index("\n      - name:", product_run_start + 1)
        product_run_step = workflow[product_run_start:product_run_end]
        self.assertIn('GHIF_PRODUCT_E2E: "1"', product_run_step)
        self.assertIn('GHIF_PRODUCT_PROCESSING_TIMEOUT_SECONDS: "600"', product_run_step)
        self.assertIn('"/start-processing"', bridge_script)
        self.assertIn("def do_POST", bridge_script)
        ui_test = (ROOT / "Apps/CallRecorderApp/UITests/GhifLocalProductE2ETests.swift").read_text(encoding="utf-8")
        fixture_request = ui_test.split("private func loadLocalAuthFixture", 1)[1].split("private func startProcessingServices", 1)[0]
        processing_request = ui_test.split("private func startProcessingServices", 1)[1].split("@MainActor", 1)[0]
        self.assertIn('request.httpMethod = "GET"', fixture_request)
        self.assertIn('request.httpMethod = "POST"', processing_request)
        self.assertIn("processing_lock", bridge_script)
        self.assertIn("processing_started", bridge_script)
        self.assertIn("start_processing_services", bridge_script)
        starter = (ROOT / "scripts/ios/start_ghif_product_backend.py").read_text(encoding="utf-8")
        self.assertIn('_CORE_HEALTHY_SERVICES = ("ghif-postgres", "ghif-api")', starter)
        self.assertIn('_CORE_COMPLETED_SERVICES = ("ghif-minio-ready",)', starter)
        self.assertIn('"ghif-api", "ghif-postgres", "ghif-minio-ready"', starter)
        self.assertIn('"up", "--detach", "--no-build", "ghif-worker"', starter)
        self.assertIn('_PROCESSING_HEALTHY_SERVICES = (', starter)
        self.assertNotIn('product_dev.compose("up", "--detach", "--no-build")', starter)
        polling = (ROOT / "scripts/ios/prepare_ghif_product_backend.py").read_text(encoding="utf-8")
        self.assertIn("configure_resource_aware_e2e_polling", polling)
        ui_test = (ROOT / "Apps/CallRecorderApp/UITests/GhifLocalProductE2ETests.swift").read_text(encoding="utf-8")
        self.assertIn("try await startProcessingServices(using: context)", ui_test)
        self.assertIn("request.timeoutInterval = 660", ui_test)
        project = (ROOT / "project.yml").read_text(encoding="utf-8")
        live_e2e_entry = project.split(
            "path: Apps/CallRecorderApp/Resources/LiveE2E", 1
        )[1].split(chr(10), 2)[1]
        self.assertIn("optional: true", live_e2e_entry)
        self.assertIn("path: Apps/CallRecorderApp/UITests/Info.plist", project)
        info_plist = ROOT / "Apps/CallRecorderApp/UITests/Info.plist"
        self.assertTrue(info_plist.is_file())
        with info_plist.open("rb") as handle:
            plistlib.load(handle)
        self.assertNotIn("Apps/CallRecorderApp/Resources/ghif-local-sample.wav", project)
        self.assertIn('timeout-minutes: 8', workflow)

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
            stdout="ghif-postgres running healthy\nghif-api running healthy\nghif-minio-ready exited 0\n",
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


    def test_otp_bridge_is_loopback_only_and_issues_one_fixture_on_demand(self) -> None:
        self.assertEqual(otp_bridge.validate_host("127.0.0.1"), "127.0.0.1")
        with self.assertRaises(SystemExit):
            otp_bridge.validate_host("0.0.0.0")
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            ghif_dir = root / "ghif"
            ghif_dir.mkdir()
            fixture_path = root / "fixture.json"
            with patch.object(otp_bridge, "request_challenge", return_value="challenge-123") as request:
                with patch.object(otp_bridge, "read_local_otp", return_value="123456") as read:
                    with patch.object(otp_bridge, "write_fixture") as write:
                        fixture = otp_bridge.issue_fixture("+12025550123", ghif_dir, fixture_path)
            self.assertEqual(fixture["challenge_id"], "challenge-123")
            self.assertEqual(fixture["otp"], "123456")
            request.assert_called_once_with("+12025550123", timeout_seconds=90)
            read.assert_called_once_with(cwd=ghif_dir, timeout_seconds=60, attempts=2, retry_delay_seconds=2)
            write.assert_called_once_with(fixture_path, "challenge-123", "123456", "+12025550123")

    def test_processing_startup_budget_reserves_time_for_compose_and_health_readback(self) -> None:
        source = (ROOT / "scripts/ios/start_ghif_product_backend.py").read_text(encoding="utf-8")
        self.assertIn("phase_budget_seconds = max(60, timeout_seconds - 60)", source)
        self.assertIn("(phase_budget_seconds * 3) // 4", source)
        self.assertIn("timeout_seconds=compose_timeout_seconds", source)
        self.assertIn("timeout_seconds=health_timeout_seconds", source)

    def test_processing_startup_failure_diagnostics_are_redacted_and_bounded(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            fixture_path = Path(temporary) / "fixture.json"
            fixture_path.write_text(
                '{"phone":"+12025550123","otp":"123456","challenge_id":"challenge-123"}',
                encoding="utf-8",
            )
            error = subprocess.CalledProcessError(
                1,
                ["docker", "compose", "up"],
                output="dependency not healthy\nGHIF_POSTGRES_PASSWORD=secret-password\n",
                stderr="otp=123456 challenge_id=challenge-123\n",
            )
            with patch.object(otp_bridge, "FIXTURE_PATH", fixture_path):
                rendered = otp_bridge.sanitized_startup_failure_output(error)
        self.assertIn("dependency not healthy", rendered)
        self.assertNotIn("secret-password", rendered)
        self.assertNotIn("123456", rendered)
        self.assertNotIn("challenge-123", rendered)
        self.assertLessEqual(len(rendered), 12000)

    def test_native_product_e2e_readiness_and_xcresult_metadata_are_reported(self) -> None:
        script = (ROOT / "scripts/ios/run_ghif_product_e2e.sh").read_text(encoding="utf-8")
        self.assertIn('GHIF_API_READINESS_TIMEOUT_SECONDS:-300', script)
        self.assertIn('READINESS_TIMEOUT_SECONDS < 30 || READINESS_TIMEOUT_SECONDS > 900', script)
        self.assertIn('while (( SECONDS - READINESS_STARTED < READINESS_TIMEOUT_SECONDS )); do', script)
        self.assertIn('--connect-timeout 2 --max-time 5', script)
        self.assertIn('--connect-timeout 2 --max-time 18', script)
        self.assertIn('elapsed_seconds=$READINESS_ELAPSED', script)
        self.assertIn('if [[ "$READINESS_STATUS" != "200" ]]; then', script)
        self.assertIn('after ${READINESS_ELAPSED}s and ${READINESS_ATTEMPT} bounded attempts', script)
        self.assertIn('if [[ -d "$RESULT_BUNDLE" ]]; then', script)
        self.assertIn('ls -ld "$RESULT_BUNDLE"', script)
        self.assertIn("xcrun xcresulttool version || true", script)
        self.assertIn('xcodebuild_status=$?', script)
        self.assertIn('if [[ "$xcodebuild_status" -ne 0 ]]; then', script)
        self.assertIn("ghif-local-otp-bridge.json", script)
        self.assertIn("ghif_local_otp_bridge.py", script)
        self.assertIn('BRIDGE_HOST="127.0.0.1"', script)
        self.assertIn("trap cleanup_otp_bridge EXIT", script)
        self.assertIn("python3 -u scripts/ios/ghif_local_otp_bridge.py", script)
        self.assertIn("for attempt in {1..30}; do", script)
        self.assertIn('kill -0 "$BRIDGE_PID"', script)
        self.assertIn("OTP fixture bridge exited during startup", script)
        self.assertIn("no startup diagnostics", script)
        self.assertIn('cat "$BRIDGE_LOG"', script)
        self.assertIn("after 30 bounded attempts", script)

    def test_live_otp_ui_test_is_skipped_only_outside_dedicated_product_e2e(self) -> None:
        ui_test = (ROOT / "Apps/CallRecorderApp/UITests/GhifLocalProductE2ETests.swift").read_text(encoding="utf-8")
        runner = (ROOT / "scripts/ios/run_ghif_product_e2e.sh").read_text(encoding="utf-8")
        preflight = (ROOT / ".github/workflows/release-preflight.yml").read_text(encoding="utf-8")
        self.assertIn('ProcessInfo.processInfo.environment["GHIF_LOCAL_PRODUCT_E2E_REQUIRED"] == "1"', ui_test)
        self.assertIn("throw XCTSkip(", ui_test)
        self.assertIn("GHIF_LOCAL_PRODUCT_E2E_REQUIRED=1 xcodebuild", runner)
        self.assertNotIn("GHIF_LOCAL_PRODUCT_E2E_REQUIRED", preflight)

    def test_ghif_retry_uploads_are_complete_protected_and_excluded_from_backup(self) -> None:
        source = (ROOT / "Apps/CallRecorderApp/Sources/GhifAccountSettingsView.swift").read_text(encoding="utf-8")
        self.assertIn("try protectPendingUploadFile(uploadURL)", source)
        self.assertIn("[.protectionKey: FileProtectionType.complete]", source)
        self.assertIn("resourceValues.isExcludedFromBackup = true", source)
        self.assertIn("try? FileManager.default.removeItem(at: queuedURL)", source)


if __name__ == "__main__":
    unittest.main()
