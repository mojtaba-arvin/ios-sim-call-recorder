import subprocess
import tempfile
import unittest

import scripts.ios.capture_ghif_product_e2e_diagnostics as diagnostics
from pathlib import Path
from unittest.mock import patch

from scripts.ios.capture_ghif_product_e2e_diagnostics import capture_diagnostics, run_bounded


class GhifProductE2EDiagnosticsTests(unittest.TestCase):
    @patch("scripts.ios.capture_ghif_product_e2e_diagnostics.subprocess.run")
    def test_command_timeout_is_reported_with_partial_output(self, run):
        run.side_effect = subprocess.TimeoutExpired(
            cmd=["docker", "logs"], timeout=3, output=b"partial database log"
        )
        with tempfile.TemporaryDirectory() as directory:
            result = run_bounded(
                "database logs", ["docker", "logs"], cwd=Path(directory), timeout=3
            )
        self.assertIn("command timed out after 3 seconds", result)
        self.assertIn("partial database log", result)
        self.assertEqual(run.call_args.kwargs["timeout"], 3)
        self.assertTrue(run.call_args.kwargs["capture_output"])

    @patch("scripts.ios.capture_ghif_product_e2e_diagnostics.subprocess.run")
    def test_capture_uses_direct_docker_queries_and_collects_service_logs(self, run):
        postgres_id = "a" * 64
        api_id = "b" * 64
        minio_id = "e" * 64
        minio_ready_id = "f" * 64

        def fake_run(command, **kwargs):
            if command[:2] in ([ "docker", "version" ], [ "docker", "info" ], [ "docker", "context" ], [ "docker", "compose" ], [ "docker", "events" ], [ "docker", "stats" ]):
                return subprocess.CompletedProcess(command, 0, stdout="daemon diagnostic", stderr="")
            if command[:3] == ["xcrun", "simctl", "list"]:
                return subprocess.CompletedProcess(command, 0, stdout="simulator inventory", stderr="")
            if command[:2] == ["log", "show"]:
                return subprocess.CompletedProcess(command, 0, stdout="CoreAudio host log", stderr="")
            if command[:4] == ["xcrun", "simctl", "spawn", "booted"]:
                return subprocess.CompletedProcess(command, 0, stdout="CoreAudio guest log", stderr="")
            if command[:2] == ["ps", "-axo"]:
                return subprocess.CompletedProcess(command, 0, stdout="docker process diagnostic", stderr="")
            if command == ["df", "-i"] or command == ["mount"]:
                return subprocess.CompletedProcess(command, 0, stdout="runner mount diagnostic", stderr="")
            if command[:2] == ["docker", "ps"]:
                output = (
                    f"{postgres_id}|ghif-product-ghif-postgres-1|Up 2 minutes (healthy)|ghif-postgres|ghif-product\n"
                    f"{api_id}|ghif-product-ghif-api-1|Up 2 minutes (unhealthy)|ghif-api|ghif-product\n"
                    f"{minio_id}|ghif-product-ghif-minio-1|Up 2 minutes|ghif-minio|ghif-product\n"
                    f"{minio_ready_id}|ghif-product-ghif-minio-ready-1|Exited (0)|ghif-minio-ready|ghif-product\n"
                )
                return subprocess.CompletedProcess(command, 0, stdout=output, stderr="")
            if command[:2] == ["docker", "inspect"]:
                return subprocess.CompletedProcess(command, 0, stdout="postgres status=running health_failing_streak=0\napi status=running", stderr="")
            if command[:2] == ["docker", "logs"]:
                service = {
                    postgres_id: "postgres", api_id: "api",
                    minio_id: "minio", minio_ready_id: "minio-ready",
                }[command[-1]]
                return subprocess.CompletedProcess(command, 0, stdout=f"{service} diagnostic log", stderr="")
            if command[:3] == ["docker", "system", "df"]:
                return subprocess.CompletedProcess(command, 0, stdout="docker storage", stderr="")
            if command == ["df", "-h"]:
                return subprocess.CompletedProcess(command, 0, stdout="runner filesystem", stderr="")
            raise AssertionError(f"Unexpected command: {command}")

        run.side_effect = fake_run
        with tempfile.TemporaryDirectory() as directory:
            output = capture_diagnostics(Path(directory), per_command_timeout=5, logs_timeout=10)
        commands = [call.args[0] for call in run.call_args_list]
        self.assertTrue(any(command[:2] == ["docker", "compose"] for command in commands))
        self.assertTrue(any(command[:2] == ["docker", "version"] for command in commands))
        self.assertTrue(any(command[:2] == ["docker", "info"] for command in commands))
        self.assertTrue(any(command[:2] == ["docker", "events"] for command in commands))
        self.assertTrue(any(command == ["df", "-i"] for command in commands))
        self.assertFalse(any(command == ["mount"] for command in commands))
        self.assertTrue(any(command[:2] == ["ps", "-axo"] for command in commands))
        self.assertTrue(any(command[:3] == ["xcrun", "simctl", "list"] and command[-1] == "booted" for command in commands))
        self.assertTrue(any(command[:3] == ["xcrun", "simctl", "list"] and command[-1] == "runtimes" for command in commands))
        self.assertTrue(any(command[:2] == ["log", "show"] for command in commands))
        self.assertTrue(any(command[:4] == ["xcrun", "simctl", "spawn", "booted"] for command in commands))
        self.assertTrue(any(command[:2] == ["docker", "stats"] for command in commands))
        docker_ps = next(command for command in commands if command[:2] == ["docker", "ps"])
        self.assertIn("label=com.docker.compose.project=ghif-product", docker_ps)
        stats = next(command for command in commands if command[:2] == ["docker", "stats"])
        self.assertTrue(all(container_id in stats for container_id in (postgres_id, api_id, minio_id, minio_ready_id)))
        events = next(command for command in commands if command[:2] == ["docker", "events"])
        self.assertIn("label=com.docker.compose.project=ghif-product", events)
        for container_id in (postgres_id, api_id, minio_id, minio_ready_id):
            self.assertNotIn(container_id, output)
        self.assertTrue(any(command[:2] == ["docker", "inspect"] for command in commands))
        self.assertTrue(any(command[:2] == ["docker", "logs"] and command[-1] == postgres_id for command in commands))
        self.assertTrue(any(command[:2] == ["docker", "logs"] and command[-1] == api_id for command in commands))
        self.assertTrue(any(command[:2] == ["docker", "logs"] and command[-1] == minio_id for command in commands))
        self.assertTrue(any(command[:2] == ["docker", "logs"] and command[-1] == minio_ready_id for command in commands))
        self.assertIn("postgres diagnostic log", output)
        self.assertIn("api diagnostic log", output)
        self.assertIn("minio diagnostic log", output)
        self.assertIn("minio-ready diagnostic log", output)
        self.assertIn("health_failing_streak=0", output)
        self.assertIn("Runner process resource snapshot", output)
        self.assertIn("Simulator booted-device snapshot", output)
        self.assertIn("Simulator runtime inventory", output)
        self.assertIn("CoreAudio simulator migration logs", output)
        self.assertIn("Booted Simulator CoreAudio migration logs", output)
        self.assertIn("Docker container resource snapshot", output)
        self.assertIn("Docker storage summary", output)

    @patch("scripts.ios.capture_ghif_product_e2e_diagnostics.subprocess.run")
    def test_one_shot_voxpipe_init_services_include_exit_state_and_logs(self, run):
        services = (
            "voxpipe-bootstrap",
            "voxpipe-storage-init",
            "voxpipe-model-volume-init",
            "voxpipe-model-init",
        )
        identifiers = {service: f"{chr(97 + index)}" * 64 for index, service in enumerate(services)}

        def fake_run(command, **kwargs):
            if command[:2] == ["docker", "ps"]:
                output = "\n".join(
                    f"{identifiers[service]}|ghif-product-{service}-1|Exited (1)|{service}|ghif-product"
                    for service in services
                )
                return subprocess.CompletedProcess(command, 0, stdout=output, stderr="")
            if command[:2] == ["docker", "inspect"]:
                return subprocess.CompletedProcess(
                    command, 0,
                    stdout="\n".join(
                        f"name=/{service} service={service} status=exited exit_code=1 oom_killed=false"
                        for service in services
                    ),
                    stderr="",
                )
            if command[:2] == ["docker", "logs"]:
                service = next(name for name, identifier in identifiers.items() if identifier == command[-1])
                return subprocess.CompletedProcess(command, 0, stdout=f"{service} initialization failure detail", stderr="")
            if command[:2] == ["docker", "stats"]:
                return subprocess.CompletedProcess(command, 0, stdout="container stats", stderr="")
            return subprocess.CompletedProcess(command, 0, stdout="diagnostic", stderr="")

        run.side_effect = fake_run
        with tempfile.TemporaryDirectory() as directory:
            output = capture_diagnostics(Path(directory), per_command_timeout=5, logs_timeout=10)

        commands = [call.args[0] for call in run.call_args_list]
        for service, identifier in identifiers.items():
            self.assertTrue(any(
                command[:2] == ["docker", "logs"] and command[-1] == identifier
                for command in commands
            ), service)
            self.assertIn(f"Container logs for {service}", output)
            self.assertIn(f"{service} initialization failure detail", output)
            self.assertIn(f"service={service}", output)
        self.assertIn("exit_code=1", output)
        self.assertIn("oom_killed=false", output)

    def test_total_diagnostic_budget_stops_additional_commands(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            compose_dir = Path(temporary)
            completed = subprocess.CompletedProcess(args=["docker"], returncode=0, stdout="", stderr="")
            with patch.object(diagnostics.time, "monotonic", side_effect=[0.0, 0.0, 2.0]):
                with patch.object(diagnostics.subprocess, "run", return_value=completed) as run:
                    output = diagnostics.capture_diagnostics(
                        compose_dir,
                        per_command_timeout=5,
                        logs_timeout=10,
                        total_timeout_seconds=1,
                    )
        self.assertEqual(run.call_count, 1)
        self.assertIn("total diagnostic time budget exhausted", output)
        self.assertIn("diagnostic_budget_exhausted=true", output)

    @patch("scripts.ios.capture_ghif_product_e2e_diagnostics.subprocess.run")
    def test_one_hung_container_log_does_not_skip_later_services(self, run):
        postgres_id = "c" * 64
        api_id = "d" * 64

        def fake_run(command, **kwargs):
            if command[:2] in ([ "docker", "version" ], [ "docker", "info" ], [ "docker", "context" ], [ "docker", "compose" ], [ "docker", "events" ], [ "docker", "stats" ]):
                return subprocess.CompletedProcess(command, 0, stdout="daemon diagnostic", stderr="")
            if command[:3] == ["xcrun", "simctl", "list"]:
                return subprocess.CompletedProcess(command, 0, stdout="simulator inventory", stderr="")
            if command[:2] == ["log", "show"]:
                return subprocess.CompletedProcess(command, 0, stdout="CoreAudio host log", stderr="")
            if command[:4] == ["xcrun", "simctl", "spawn", "booted"]:
                return subprocess.CompletedProcess(command, 0, stdout="CoreAudio guest log", stderr="")
            if command[:2] == ["ps", "-axo"]:
                return subprocess.CompletedProcess(command, 0, stdout="docker process diagnostic", stderr="")
            if command == ["df", "-i"] or command == ["mount"]:
                return subprocess.CompletedProcess(command, 0, stdout="runner mount diagnostic", stderr="")
            if command[:2] == ["docker", "ps"]:
                output = (
                    f"{postgres_id}|ghif-product-ghif-postgres-1|Up 2 minutes (unhealthy)|ghif-postgres|ghif-product\n"
                    f"{api_id}|ghif-product-voxpipe-api-1|Up 2 minutes (unhealthy)|voxpipe-api|ghif-product\n"
                )
                return subprocess.CompletedProcess(command, 0, stdout=output, stderr="")
            if command[:2] == ["docker", "inspect"]:
                return subprocess.CompletedProcess(command, 0, stdout="container state", stderr="")
            if command[:2] == ["docker", "logs"] and command[-1] == postgres_id:
                raise subprocess.TimeoutExpired(command, timeout=2, output=b"partial postgres log")
            if command[:2] == ["docker", "logs"]:
                return subprocess.CompletedProcess(command, 0, stdout="voxpipe API log", stderr="")
            if command[:3] == ["docker", "system", "df"]:
                return subprocess.CompletedProcess(command, 0, stdout="docker storage", stderr="")
            if command == ["df", "-h"]:
                return subprocess.CompletedProcess(command, 0, stdout="runner filesystem", stderr="")
            raise AssertionError(f"Unexpected command: {command}")

        run.side_effect = fake_run
        with tempfile.TemporaryDirectory() as directory:
            output = capture_diagnostics(Path(directory), per_command_timeout=5, logs_timeout=2)
        self.assertIn("command timed out after 2 seconds", output)
        self.assertIn("partial postgres log", output)
        self.assertIn("voxpipe API log", output)
        self.assertIn("CoreAudio simulator migration logs", output)
        self.assertIn("Booted Simulator CoreAudio migration logs", output)
        self.assertTrue(any(command[:2] == ["log", "show"] for command in (call.args[0] for call in run.call_args_list)))
        self.assertTrue(any(command[:4] == ["xcrun", "simctl", "spawn", "booted"] for command in (call.args[0] for call in run.call_args_list)))
        self.assertTrue(any(
            call.args[0][:2] == ["docker", "logs"] and call.args[0][-1] == api_id
            for call in run.call_args_list
        ))


if __name__ == "__main__":
    unittest.main()
