from __future__ import annotations

import subprocess
import unittest
from unittest.mock import Mock

from scripts.ios.boot_ghif_product_simulator import boot_selected_simulator


DEVICE_ID = "AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA"


class SelectedSimulatorBootTests(unittest.TestCase):
    def _inventory(self, state: str) -> subprocess.CompletedProcess:
        return subprocess.CompletedProcess(
            ["xcrun", "simctl", "list", "devices", "available"],
            0,
            stdout=f"iPhone 16 ({DEVICE_ID}) ({state})\\n",
            stderr="",
        )

    def test_boots_only_the_selected_shutdown_device_and_opens_simulator(self):
        run = Mock(side_effect=[
            self._inventory("Shutdown"),
            subprocess.CompletedProcess(["xcrun", "simctl", "boot"], 0),
            subprocess.CompletedProcess(["open", "-a", "Simulator"], 0),
            subprocess.CompletedProcess(["xcrun", "simctl", "bootstatus"], 0),
        ])

        self.assertEqual(boot_selected_simulator(DEVICE_ID, run_fn=run), DEVICE_ID)

        calls = run.call_args_list
        self.assertEqual(
            calls[0].args[0],
            ["xcrun", "simctl", "list", "devices", "available"],
        )
        self.assertEqual(calls[0].kwargs["timeout"], 30)
        self.assertTrue(calls[0].kwargs["capture_output"])
        self.assertEqual(calls[1].args[0], ["xcrun", "simctl", "boot", DEVICE_ID])
        self.assertEqual(calls[1].kwargs["timeout"], 30)
        self.assertEqual(calls[2].args[0], ["open", "-a", "Simulator"])
        self.assertEqual(calls[2].kwargs["timeout"], 30)
        self.assertEqual(
            calls[3].args[0],
            ["xcrun", "simctl", "bootstatus", DEVICE_ID, "-b"],
        )
        self.assertEqual(calls[3].kwargs["timeout"], 360)
        self.assertTrue(calls[3].kwargs["capture_output"])

    def test_already_booted_device_is_not_rebooted_or_reselected(self):
        run = Mock(side_effect=[
            self._inventory("Booted"),
            subprocess.CompletedProcess(["open", "-a", "Simulator"], 0),
            subprocess.CompletedProcess(["xcrun", "simctl", "bootstatus"], 0),
        ])

        self.assertEqual(boot_selected_simulator(DEVICE_ID, run_fn=run), DEVICE_ID)

        self.assertEqual(run.call_count, 3)
        self.assertEqual(run.call_args_list[1].args[0], ["open", "-a", "Simulator"])
        self.assertEqual(
            run.call_args_list[2].args[0],
            ["xcrun", "simctl", "bootstatus", DEVICE_ID, "-b"],
        )
        self.assertEqual(run.call_args_list[2].kwargs["timeout"], 360)

    def test_bootstatus_timeout_fails_closed(self):
        run = Mock(side_effect=[
            self._inventory("Shutdown"),
            subprocess.CompletedProcess(["xcrun", "simctl", "boot"], 0),
            subprocess.CompletedProcess(["open", "-a", "Simulator"], 0),
            subprocess.TimeoutExpired(
                ["xcrun", "simctl", "bootstatus", DEVICE_ID, "-b"], 360
            ),
        ])

        with self.assertRaises(SystemExit) as raised:
            boot_selected_simulator(DEVICE_ID, run_fn=run)

        self.assertEqual(raised.exception.code, 124)
        self.assertEqual(run.call_count, 4)
        self.assertEqual(run.call_args_list[3].kwargs["timeout"], 360)

    def test_missing_selected_device_fails_closed(self):
        run = Mock(return_value=subprocess.CompletedProcess(
            ["xcrun", "simctl", "list", "devices", "available"],
            0,
            stdout="iPhone 16 (BBBBBBBB-BBBB-4BBB-8BBB-BBBBBBBBBBBB) (Shutdown)\\n",
            stderr="",
        ))

        with self.assertRaises(SystemExit):
            boot_selected_simulator(DEVICE_ID, run_fn=run)

        run.assert_called_once()

    def test_unexpected_device_state_fails_closed(self):
        run = Mock(return_value=self._inventory("Creating"))

        with self.assertRaises(SystemExit):
            boot_selected_simulator(DEVICE_ID, run_fn=run)

        run.assert_called_once()

    def test_inventory_timeout_fails_closed(self):
        run = Mock(side_effect=subprocess.TimeoutExpired(
            ["xcrun", "simctl", "list", "devices", "available"], 30
        ))

        with self.assertRaises(SystemExit) as raised:
            boot_selected_simulator(DEVICE_ID, run_fn=run)

        self.assertEqual(raised.exception.code, 124)

    def test_rejects_malformed_udid_before_running_simctl(self):
        run = Mock()

        with self.assertRaises(SystemExit):
            boot_selected_simulator("not-a-device", run_fn=run)

        run.assert_not_called()


if __name__ == "__main__":
    unittest.main()
