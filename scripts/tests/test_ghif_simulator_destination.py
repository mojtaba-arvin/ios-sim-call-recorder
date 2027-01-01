from __future__ import annotations

import argparse
import json
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from scripts.ios.resolve_ghif_product_simulator import (
    parse_simctl_devices,
    load_saved_destination,
    parse_xcode_destinations,
    select_destination,
    xcode_destination_command,
    resolve,
    SIMCTL_DISCOVERY_TIMEOUT_SECONDS,
    XCODE_DESTINATION_TIMEOUT_SECONDS,
)


DEVICE_A = "AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA"
DEVICE_B = "BBBBBBBB-BBBB-4BBB-8BBB-BBBBBBBBBBBB"
STALE = "CCCCCCCC-CCCC-4CCC-8CCC-CCCCCCCCCCCC"


def simctl_payload(*devices):
    return {
        "devices": {
            "com.apple.CoreSimulator.SimRuntime.iOS-18-0": list(devices),
        }
    }


def device(udid, name="iPhone 16", available=True):
    return {"udid": udid, "name": name, "isAvailable": available}


def xcode_destination(udid, name="iPhone 16", os_version="18.0"):
    return (
        "{ platform:iOS Simulator, arch:arm64, "
        f"id:{udid}, OS:{os_version}, name:{name} }}"
    )


class SimulatorDestinationTests(unittest.TestCase):
    def _resolve_args(self, selection_file: Path):
        return argparse.Namespace(
            project="CallRecorder.xcodeproj",
            scheme="Ghif",
            configuration="Ghif Debug",
            name="iPhone 16",
            selection_file=str(selection_file),
            reuse_selection=False,
        )

    def test_simctl_inventory_and_xcode_probe_use_bounded_timeouts(self):
        self.assertEqual(SIMCTL_DISCOVERY_TIMEOUT_SECONDS, 300)
        with tempfile.TemporaryDirectory() as temporary:
            args = self._resolve_args(Path(temporary) / "selection.json")
            simctl_result = subprocess.CompletedProcess(
                args=["xcrun", "simctl", "list", "devices", "available", "-j"],
                returncode=0,
                stdout=json.dumps(simctl_payload(device(DEVICE_A))),
                stderr="",
            )
            with (
                patch(
                    "scripts.ios.resolve_ghif_product_simulator.subprocess.run",
                    return_value=simctl_result,
                ) as simctl_run,
                patch(
                    "scripts.ios.resolve_ghif_product_simulator.run_command",
                    return_value=xcode_destination(DEVICE_A),
                ) as xcode_run,
            ):
                self.assertEqual(resolve(args), DEVICE_A)

            self.assertEqual(
                simctl_run.call_args.kwargs["timeout"],
                SIMCTL_DISCOVERY_TIMEOUT_SECONDS,
            )
            self.assertEqual(
                xcode_run.call_args.args[1],
                XCODE_DESTINATION_TIMEOUT_SECONDS,
            )

    def test_simctl_inventory_timeout_is_propagated_without_device_switch(self):
        with tempfile.TemporaryDirectory() as temporary:
            args = self._resolve_args(Path(temporary) / "selection.json")
            with patch(
                "scripts.ios.resolve_ghif_product_simulator.subprocess.run",
                side_effect=subprocess.TimeoutExpired(
                    cmd=["xcrun", "simctl", "list", "devices", "available", "-j"],
                    timeout=SIMCTL_DISCOVERY_TIMEOUT_SECONDS,
                ),
            ) as simctl_run:
                with self.assertRaises(subprocess.TimeoutExpired):
                    resolve(args)

            self.assertEqual(
                simctl_run.call_args.kwargs["timeout"],
                SIMCTL_DISCOVERY_TIMEOUT_SECONDS,
            )
            self.assertFalse(Path(args.selection_file).exists())

    def test_xcode_destination_probe_does_not_trigger_package_resolution_or_updates(self):
        command = xcode_destination_command(
            "CallRecorder.xcodeproj", "Ghif", "Ghif Debug"
        )
        self.assertIn("-showdestinations", command)
        self.assertIn("-disableAutomaticPackageResolution", command)
        self.assertIn("-skipPackageUpdates", command)
        self.assertEqual(command[-6:], [
            "-project", "CallRecorder.xcodeproj",
            "-scheme", "Ghif",
            "-configuration", "Ghif Debug",
        ])

    def test_selects_only_device_present_in_both_simctl_and_xcode(self):
        payload = simctl_payload(device(DEVICE_A), device(STALE, available=False))
        output = xcode_destination(DEVICE_A) + "\n" + xcode_destination(STALE)
        selected = select_destination(payload, output, "iPhone 16")
        self.assertEqual(selected["udid"], DEVICE_A)

    def test_rejects_stale_uuid_not_listed_by_xcode(self):
        payload = simctl_payload(device(DEVICE_A))
        output = xcode_destination(STALE)
        with self.assertRaisesRegex(ValueError, "No concrete Xcode-valid"):
            select_destination(payload, output, "iPhone 16")

    def test_rejects_xcode_placeholder_without_concrete_uuid(self):
        payload = simctl_payload(device(DEVICE_A))
        output = (
            "{ platform:iOS Simulator, id:dvtdevice-DVTiOSDeviceSimulatorPlaceholder-iphonesimulator:placeholder, "
            "name:Any iOS Simulator Device }"
        )
        self.assertEqual(parse_xcode_destinations(output, "iPhone 16"), {})
        with self.assertRaisesRegex(ValueError, "No concrete Xcode-valid"):
            select_destination(payload, output, "iPhone 16")

    def test_ignores_unavailable_simctl_devices(self):
        payload = simctl_payload(device(DEVICE_A, available=False))
        output = xcode_destination(DEVICE_A)
        self.assertEqual(parse_simctl_devices(payload, "iPhone 16"), {})
        with self.assertRaisesRegex(ValueError, "No concrete Xcode-valid"):
            select_destination(payload, output, "iPhone 16")

    def test_duplicate_names_choose_newest_xcode_runtime(self):
        payload = {
            "devices": {
                "com.apple.CoreSimulator.SimRuntime.iOS-17-5": [device(DEVICE_A)],
                "com.apple.CoreSimulator.SimRuntime.iOS-18-2": [device(DEVICE_B)],
            }
        }
        output = xcode_destination(DEVICE_A, os_version="17.5") + "\n" + xcode_destination(DEVICE_B, os_version="18.2")
        selected = select_destination(payload, output, "iPhone 16")
        self.assertEqual(selected["udid"], DEVICE_B)

    def test_native_simulator_preboots_selected_device_before_docker_and_waits_for_ui(self):
        repository_root = Path(__file__).resolve().parents[2]
        workflow = (repository_root / ".github/workflows/ghif-product-e2e.yml").read_text(
            encoding="utf-8"
        )
        build_start = workflow.index("- name: Build native iOS Simulator app and UI tests")
        build_end = workflow.index("\n      - name:", build_start + 1)
        docker_step = workflow.index("name: Set up Docker Desktop on the Intel macOS runner")
        backend_step = workflow.index("name: Start integrated backend and verify readiness")
        product_step = workflow.index("name: Run native iOS Simulator product E2E")
        self.assertLess(build_start, docker_step)
        self.assertLess(docker_step, backend_step)
        self.assertLess(backend_step, product_step)

        build_step = workflow[build_start:build_end]
        self.assertIn('GHIF_PRODUCT_E2E_BOOT_SIMULATOR: "true"', build_step)
        self.assertIn('GHIF_PRODUCT_SIMULATOR_UI_TIMEOUT_SECONDS: "900"', build_step)
        self.assertIn("timeout-minutes: 40", build_step)
        build_script = (repository_root / "scripts/ios/build_ghif_product_e2e.sh").read_text(
            encoding="utf-8"
        )
        self.assertIn('BOOT_SIMULATOR="${GHIF_PRODUCT_E2E_BOOT_SIMULATOR:-true}"', build_script)
        self.assertIn("boot_ghif_product_simulator.py", build_script)
        self.assertIn("wait_for_simulator_ui_ready.py", build_script)
        self.assertIn("trap cleanup_simulator_ui_waiter EXIT", build_script)
        self.assertIn('kill "$SIMULATOR_UI_WAIT_PID"', build_script)
        self.assertIn("Simulator boot deferred until GHif product E2E execution", build_script)
        boot = build_script.index("boot_ghif_product_simulator.py")
        waiter = build_script.index("wait_for_simulator_ui_ready.py")
        build = build_script.index("xcodebuild -quiet")
        wait = build_script.index('wait "$SIMULATOR_UI_WAIT_PID"', build)
        self.assertLess(boot, waiter)
        self.assertLess(waiter, build)
        self.assertLess(build, wait)

        run_script = (repository_root / "scripts/ios/run_ghif_product_e2e.sh").read_text(
            encoding="utf-8"
        )
        self.assertIn("test-without-building", run_script)
        self.assertIn("wait_for_simulator_ui_ready.py", run_script)
        self.assertIn("SpringBoard and accessibility readiness", run_script)

    def test_release_preflight_simulator_bootstatus_has_hard_timeout(self):
        repository_root = Path(__file__).resolve().parents[2]
        workflow = (repository_root / ".github/workflows/release-preflight.yml").read_text(
            encoding="utf-8"
        )
        self.assertIn(
            "run_bounded_command.py --timeout-seconds 360 -- xcrun simctl bootstatus",
            workflow,
        )

    def test_simulator_boot_timeout_is_bounded_and_allows_cold_runtime_migration(self):
        repository_root = Path(__file__).resolve().parents[2]
        run_script = (repository_root / "scripts/ios/run_ghif_product_e2e.sh").read_text(
            encoding="utf-8"
        )
        self.assertIn('GHIF_PRODUCT_SIMULATOR_BOOT_TIMEOUT_SECONDS:-900', run_script)
        self.assertIn("if not 60 <= boot_timeout <= 900:", run_script)
        self.assertIn("subprocess.run(command, capture_output=True, text=True, timeout=timeout", run_script)
        self.assertIn("xcrun", run_script)
        self.assertIn("simctl", run_script)
        self.assertIn("bootstatus", run_script)
        self.assertIn('open", "-a", "Simulator", "--args", "-CurrentDeviceUDID", device_id', run_script)
        self.assertIn("subprocess.Popen(", run_script)
        self.assertNotIn('run(["open", "-a", "Simulator"', run_script)
        self.assertIn("wait_for_simulator_ui_ready.py", run_script)
        self.assertIn("SpringBoard and accessibility readiness", run_script)

    def test_simulator_boot_timeout_diagnostics_decode_bytes_safely(self):
        repository_root = Path(__file__).resolve().parents[2]
        run_script = (repository_root / "scripts/ios/run_ghif_product_e2e.sh").read_text(
            encoding="utf-8"
        )
        self.assertIn("isinstance(captured, bytes)", run_script)
        self.assertIn('captured.decode("utf-8", errors="replace")', run_script)
        self.assertIn("subprocess.TimeoutExpired", run_script)

    def test_product_e2e_shell_scripts_pass_bash_syntax_check(self):
        repository_root = Path(__file__).resolve().parents[2]
        for relative_path in (
            "scripts/ios/build_ghif_product_e2e.sh",
            "scripts/ios/run_ghif_product_e2e.sh",
        ):
            with self.subTest(script=relative_path):
                subprocess.run(
                    ["bash", "-n", str(repository_root / relative_path)],
                    check=True,
                    capture_output=True,
                    text=True,
                )
        run_script = (repository_root / "scripts/ios/run_ghif_product_e2e.sh").read_text(encoding="utf-8")
        lines = run_script.splitlines()
        selection_line = next(index for index, line in enumerate(lines) if "--selection-file" in line)
        self.assertTrue(lines[selection_line].endswith("\\"))
        self.assertFalse(lines[selection_line].endswith("\\\\"))
        self.assertEqual(lines[selection_line + 1].strip(), '--reuse-selection)"')

    def test_reuses_saved_xcode_validated_uuid_without_switching(self):
        payload = simctl_payload(device(DEVICE_A))
        selection = Path("simulator-selection-test.json")
        selection.write_text(
            '{"name":"iPhone 16","udid":"' + DEVICE_A + '","os":"18.0"}\n',
            encoding="utf-8",
        )
        try:
            selected = load_saved_destination(payload, "iPhone 16", selection)
            self.assertEqual(selected["udid"], DEVICE_A)
            self.assertEqual(selected["os"], "18.0")
        finally:
            selection.unlink(missing_ok=True)

    def test_reuse_fails_closed_when_saved_simulator_disappears(self):
        payload = simctl_payload(device(DEVICE_B))
        selection = Path("simulator-selection-test.json")
        selection.write_text(
            '{"name":"iPhone 16","udid":"' + DEVICE_A + '","os":"18.0"}\n',
            encoding="utf-8",
        )
        try:
            with self.assertRaisesRegex(ValueError, "refusing to silently switch"):
                load_saved_destination(payload, "iPhone 16", selection)
        finally:
            selection.unlink(missing_ok=True)

    def test_reuse_requires_the_same_device_and_never_switches(self):
        payload = simctl_payload(device(DEVICE_B))
        output = xcode_destination(DEVICE_B)
        with self.assertRaisesRegex(ValueError, "refusing to silently switch"):
            select_destination(payload, output, "iPhone 16", preferred_udid=DEVICE_A)


if __name__ == "__main__":
    unittest.main()
