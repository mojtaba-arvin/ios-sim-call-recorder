from __future__ import annotations

import subprocess
import unittest
from pathlib import Path

from scripts.ios.resolve_ghif_product_simulator import (
    parse_simctl_devices,
    parse_xcode_destinations,
    select_destination,
    xcode_destination_command,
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

    def test_reuse_requires_the_same_device_and_never_switches(self):
        payload = simctl_payload(device(DEVICE_B))
        output = xcode_destination(DEVICE_B)
        with self.assertRaisesRegex(ValueError, "refusing to silently switch"):
            select_destination(payload, output, "iPhone 16", preferred_udid=DEVICE_A)


if __name__ == "__main__":
    unittest.main()
