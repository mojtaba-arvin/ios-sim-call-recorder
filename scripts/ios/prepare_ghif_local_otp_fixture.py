#!/usr/bin/env python3
"""Create a disposable local GHif OTP fixture with bounded, secret-safe I/O."""
from __future__ import annotations

import json
import os
import re
import subprocess
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Callable


OTP_CHALLENGE_URL = "http://127.0.0.1:8080/v1/auth/otp/challenges"
OTP_READER_COMMAND = [
    "docker", "compose", "--env-file", ".env.product.local",
    "-f", "compose.product.yaml", "exec", "-T",
    "ghif-api", "/ghif", "local-otp-read",
]


def request_challenge(
    phone: str,
    region: str = "US",
    timeout_seconds: int = 90,
    opener=None,
) -> str:
    payload = json.dumps({"phone": phone, "region": region}).encode("utf-8")
    request = urllib.request.Request(
        OTP_CHALLENGE_URL,
        data=payload,
        headers={"Content-Type": "application/json", "Accept": "application/json"},
        method="POST",
    )
    client = opener or urllib.request.build_opener(urllib.request.ProxyHandler({}))
    if timeout_seconds < 1:
        raise ValueError("timeout_seconds must be positive")
    started = time.monotonic()
    try:
        with client.open(request, timeout=timeout_seconds) as response:
            challenge = json.loads(response.read())
    except urllib.error.HTTPError as error:
        raise SystemExit(f"Local GHif OTP challenge request returned HTTP {error.code}.") from None
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as error:
        raise SystemExit(f"Local GHif OTP challenge request failed: {type(error).__name__}.") from None
    if not isinstance(challenge, dict):
        raise SystemExit("Local GHif returned an invalid OTP challenge response.")
    challenge_id = challenge.get("challenge_id")
    if not isinstance(challenge_id, str) or not challenge_id:
        raise SystemExit("Local GHif did not return a challenge identifier.")
    print(f"Local OTP challenge request completed in {time.monotonic() - started:.1f}s.", flush=True)
    return challenge_id


def read_local_otp(
    cwd: Path,
    timeout_seconds: int = 60,
    attempts: int = 3,
    retry_delay_seconds: int = 5,
    run: Callable | None = None,
    sleep: Callable | None = None,
) -> str:
    if timeout_seconds < 1 or attempts < 1 or attempts > 5 or retry_delay_seconds < 0:
        raise ValueError("invalid bounded local OTP reader settings")
    runner = run or subprocess.run
    pause = sleep or time.sleep
    for attempt in range(1, attempts + 1):
        try:
            result = runner(
                OTP_READER_COMMAND,
                cwd=str(cwd),
                check=True,
                capture_output=True,
                text=True,
                timeout=timeout_seconds,
            )
        except subprocess.TimeoutExpired:
            if attempt == attempts:
                raise SystemExit("Local OTP reader timed out after bounded retries.") from None
            print(f"Local OTP reader timed out (attempt {attempt}/{attempts}); retrying.", flush=True)
            pause(retry_delay_seconds)
            continue
        except subprocess.CalledProcessError:
            raise SystemExit("Local OTP reader command failed.") from None
        code = result.stdout.strip()
        if not re.fullmatch(r"[0-9]{6}", code):
            raise SystemExit("Local OTP reader did not return a six-digit code.")
        print(f"Local OTP read completed on attempt {attempt}.", flush=True)
        return code
    raise SystemExit("Local OTP reader did not complete.")


def write_fixture(path: Path, challenge_id: str, otp: str, phone: str) -> None:
    if not re.fullmatch(r"[0-9]{6}", otp):
        raise ValueError("OTP must contain exactly six digits")
    if not challenge_id or not phone:
        raise ValueError("challenge ID and phone are required")
    path.parent.mkdir(parents=True, exist_ok=True)
    descriptor = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(descriptor, "w", encoding="utf-8") as stream:
        json.dump({"challenge_id": challenge_id, "otp": otp, "phone": phone}, stream)
        stream.write("\n")
    path.chmod(0o600)


def _integer_setting(name: str, default: int) -> int:
    raw = os.environ.get(name, str(default))
    try:
        return int(raw)
    except ValueError:
        raise SystemExit(f"{name} must be an integer.") from None


def main() -> int:
    phone = os.environ.get("GHIF_LOCAL_PHONE", "")
    workspace_value = os.environ.get("GITHUB_WORKSPACE")
    if not phone or not workspace_value:
        raise SystemExit("GHIF_LOCAL_PHONE and GITHUB_WORKSPACE are required.")
    workspace = Path(workspace_value)
    if not workspace.is_dir():
        raise SystemExit("GITHUB_WORKSPACE must be an existing directory.")
    challenge_id = request_challenge(
        phone,
        timeout_seconds=_integer_setting("GHIF_OTP_HTTP_TIMEOUT_SECONDS", 90),
    )
    otp = read_local_otp(
        cwd=Path.cwd(),
        timeout_seconds=_integer_setting("GHIF_OTP_DOCKER_EXEC_TIMEOUT_SECONDS", 60),
        attempts=_integer_setting("GHIF_OTP_DOCKER_EXEC_ATTEMPTS", 3),
        retry_delay_seconds=_integer_setting("GHIF_OTP_DOCKER_EXEC_RETRY_DELAY_SECONDS", 5),
    )
    fixture = workspace / "Apps/CallRecorderApp/UITests/Fixtures/ghif-local-auth.json"
    write_fixture(fixture, challenge_id, otp, phone)
    print("Disposable OTP fixture prepared with mode 0600; secret values were not logged.", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
