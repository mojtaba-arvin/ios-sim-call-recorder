from __future__ import annotations

import json
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import MagicMock, Mock

from scripts.ios import prepare_ghif_local_otp_fixture as otp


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

    def test_fixture_is_written_with_private_permissions(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "nested" / "fixture.json"
            otp.write_fixture(path, "challenge-123", "123456", "+12025550123")
            self.assertEqual(json.loads(path.read_text(encoding="utf-8"))["otp"], "123456")
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)


if __name__ == "__main__":
    unittest.main()
