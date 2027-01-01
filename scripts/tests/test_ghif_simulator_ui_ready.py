from __future__ import annotations

import subprocess
import unittest
from unittest.mock import Mock

from scripts.ios.wait_for_simulator_ui_ready import (
    REQUIRED_PROCESSES,
    parse_running_processes,
    wait_for_simulator_ui,
)


DEVICE_ID = "AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA"


class SimulatorUIReadinessTests(unittest.TestCase):
    def test_parses_springboard_backboard_and_accessibility_processes(self):
        output = "\n".join(
            (
                "/System/Library/CoreServices/SpringBoard.app/SpringBoard",
                "/usr/libexec/backboardd",
                "/System/Library/CoreServices/AccessibilityUIServer.app/AccessibilityUIServer",
            )
        )
        self.assertEqual(parse_running_processes(output), set(REQUIRED_PROCESSES))

    def test_waits_until_all_required_system_ui_processes_are_running(self):
        incomplete = subprocess.CompletedProcess(
            ["ps"], 0, stdout="/usr/libexec/backboardd\n", stderr=""
        )
        complete = subprocess.CompletedProcess(
            ["ps"],
            0,
            stdout=(
                "/System/Library/CoreServices/SpringBoard.app/SpringBoard\n"
                "/usr/libexec/backboardd\n"
                "/System/Library/CoreServices/AccessibilityUIServer.app/AccessibilityUIServer\n"
            ),
            stderr="",
        )
        run = Mock(side_effect=[incomplete, complete])
        clock = Mock(side_effect=[0.0, 0.0, 1.0, 1.0])
        sleep = Mock()
        found = wait_for_simulator_ui(
            DEVICE_ID,
            60,
            run_fn=run,
            sleep_fn=sleep,
            monotonic_fn=clock,
        )
        self.assertEqual(found, set(REQUIRED_PROCESSES))
        self.assertEqual(run.call_count, 2)
        self.assertEqual(run.call_args.args[0], [
            "xcrun", "simctl", "spawn", DEVICE_ID, "ps", "-axo", "command"
        ])
        sleep.assert_called_once()

    def test_timeout_fails_closed_when_system_ui_never_becomes_ready(self):
        now = {"value": 0.0}

        def monotonic():
            return now["value"]

        def sleep(seconds):
            now["value"] += seconds

        run = Mock(
            return_value=subprocess.CompletedProcess(
                ["ps"], 0, stdout="/usr/libexec/backboardd\n", stderr=""
            )
        )
        with self.assertRaisesRegex(SystemExit, "did not become ready"):
            wait_for_simulator_ui(
                DEVICE_ID,
                30,
                run_fn=run,
                sleep_fn=sleep,
                monotonic_fn=monotonic,
            )
        self.assertGreater(run.call_count, 1)

    def test_rejects_unbounded_or_invalid_timeouts(self):
        with self.assertRaises(ValueError):
            wait_for_simulator_ui(DEVICE_ID, 29)
        with self.assertRaises(ValueError):
            wait_for_simulator_ui(DEVICE_ID, 901)
        with self.assertRaises(ValueError):
            wait_for_simulator_ui("", 60)


if __name__ == "__main__":
    unittest.main()
