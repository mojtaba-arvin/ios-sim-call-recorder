#!/usr/bin/env python3
"""Serve a just-in-time GHif OTP fixture and start processing only after login."""
from __future__ import annotations

import hmac
import json
import os
import subprocess
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Callable

try:
    from .prepare_ghif_local_otp_fixture import read_local_otp, request_challenge, write_fixture
    from .sanitize_ghif_product_e2e_log import sanitize_text
except ImportError:  # Direct script execution from scripts/ios.
    from prepare_ghif_local_otp_fixture import read_local_otp, request_challenge, write_fixture
    from sanitize_ghif_product_e2e_log import sanitize_text


ROOT = Path(__file__).resolve().parents[2]
FIXTURE_PATH = ROOT / "Apps/CallRecorderApp/UITests/Fixtures/ghif-local-auth.json"

_PROCESSING_START_ENV_KEYS = frozenset({
    "PATH", "HOME", "TMPDIR", "TMP", "TEMP", "USER", "LOGNAME", "LANG", "LC_ALL",
    "DOCKER_HOST", "DOCKER_CONTEXT", "DOCKER_CONFIG", "DOCKER_CERT_PATH", "DOCKER_TLS_VERIFY",
    "GHIF_API_IMAGE", "GHIF_WORKER_IMAGE",
    "VOXPIPE_API_IMAGE", "VOXPIPE_POSTGRES_IMAGE", "VOXPIPE_BOOTSTRAP_IMAGE",
    "VOXPIPE_WORKER_IMAGE", "VOXPIPE_MODEL_INIT_IMAGE", "VOXPIPE_WORKFLOW_WORKER_IMAGE",
})


def setting(name: str, default: int, minimum: int = 1, maximum: int = 600) -> int:
    raw = os.environ.get(name, str(default))
    try:
        value = int(raw)
    except ValueError:
        raise SystemExit(f"{name} must be an integer.") from None
    if value < minimum or value > maximum:
        raise SystemExit(f"{name} is outside its permitted bound.")
    return value


def validate_host(host: str) -> str:
    if host != "127.0.0.1":
        raise SystemExit("GHif OTP bridge must bind exclusively to 127.0.0.1.")
    return host


def issue_fixture(
    phone: str,
    ghif_dir: Path,
    fixture_path: Path,
    *,
    http_timeout_seconds: int = 90,
    docker_timeout_seconds: int = 60,
    docker_attempts: int = 2,
    retry_delay_seconds: int = 2,
    request_fn: Callable | None = None,
    read_fn: Callable | None = None,
    write_fn: Callable | None = None,
) -> dict[str, str]:
    if not phone:
        raise ValueError("phone is required")
    challenge_id = (request_fn or request_challenge)(
        phone, timeout_seconds=http_timeout_seconds
    )
    otp = (read_fn or read_local_otp)(
        cwd=ghif_dir,
        timeout_seconds=docker_timeout_seconds,
        attempts=docker_attempts,
        retry_delay_seconds=retry_delay_seconds,
    )
    (write_fn or write_fixture)(fixture_path, challenge_id, otp, phone)
    return {"challenge_id": challenge_id, "otp": otp, "phone": phone}


def sanitized_startup_failure_output(error: BaseException, max_chars: int = 12000) -> str:
    """Return bounded subprocess diagnostics with local fixture values and secrets redacted."""
    pieces: list[str] = []
    stdout = getattr(error, "stdout", None) or getattr(error, "output", None)
    stderr = getattr(error, "stderr", None)
    for label, value in (("stdout", stdout), ("stderr", stderr)):
        if isinstance(value, bytes):
            value = value.decode("utf-8", errors="replace")
        if isinstance(value, str) and value.strip():
            pieces.append(f"{label}:\n{value}")
    if not pieces:
        return ""
    fixture = None
    try:
        fixture = json.loads(FIXTURE_PATH.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        pass
    sanitized = sanitize_text("\n".join(pieces), fixture)
    return sanitized[-max_chars:]


def start_processing_services(
    ghif_dir: Path,
    *,
    timeout_seconds: int = 600,
    run_fn: Callable | None = None,
) -> None:
    if timeout_seconds < 60 or timeout_seconds > 600:
        raise ValueError("processing startup timeout must be between 60 and 600 seconds")
    command = [
        sys.executable,
        str(ROOT / "scripts/ios/start_ghif_product_backend.py"),
        "processing",
    ]
    # Do not forward the bridge bearer token, OTP settings, application secrets,
    # or unrelated runner credentials into the Docker/Compose subprocess tree.
    environment = {
        key: value for key, value in os.environ.items()
        if key in _PROCESSING_START_ENV_KEYS
    }
    environment["GHIF_PRODUCT_E2E"] = "1"
    environment["GHIF_PRODUCT_PROCESSING_TIMEOUT_SECONDS"] = str(timeout_seconds)
    environment["GHIF_PRODUCT_CHECKOUT"] = str(ghif_dir)
    runner = run_fn or subprocess.run
    try:
        runner(
            command,
            cwd=str(ROOT),
            env=environment,
            check=True,
            capture_output=True,
            text=True,
            timeout=timeout_seconds,
        )
    except subprocess.TimeoutExpired as error:
        detail = sanitized_startup_failure_output(error)
        if detail:
            print("Sanitized processing startup timeout diagnostics follow:\\n" + detail, file=sys.stderr, flush=True)
        raise SystemExit("Processing services did not become ready before the bounded deadline.") from None
    except subprocess.CalledProcessError as error:
        detail = sanitized_startup_failure_output(error)
        if detail:
            print("Sanitized processing startup failure diagnostics follow:\\n" + detail, file=sys.stderr, flush=True)
        raise SystemExit(f"Processing service startup failed (exit={error.returncode}).") from None
    print("Deferred GHif/VoxPipe processing services became healthy.", flush=True)


class OTPBridgeHandler(BaseHTTPRequestHandler):
    def _send_json(self, status: int, payload: dict[str, str]) -> None:
        body = json.dumps(payload, separators=(",", ":")).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store, max-age=0")
        self.send_header("Pragma", "no-cache")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)

    def _authorized(self) -> bool:
        expected = f"Bearer {self.server.bridge_token}"
        supplied = self.headers.get("Authorization", "")
        return hmac.compare_digest(supplied, expected)

    def do_GET(self) -> None:
        if self.path == "/healthz":
            self._send_json(200, {"status": "ok"})
            return
        if self.path != "/fixture":
            self._send_json(404, {"error": "not_found"})
            return
        if not self._authorized():
            self._send_json(401, {"error": "unauthorized"})
            return
        try:
            with self.server.fixture_lock:
                if self.server.fixture is None:
                    self.server.fixture = issue_fixture(
                        phone=self.server.phone,
                        ghif_dir=self.server.ghif_dir,
                        fixture_path=self.server.fixture_path,
                        http_timeout_seconds=self.server.http_timeout_seconds,
                        docker_timeout_seconds=self.server.docker_timeout_seconds,
                        docker_attempts=self.server.docker_attempts,
                        retry_delay_seconds=self.server.retry_delay_seconds,
                    )
                fixture = dict(self.server.fixture)
        except (SystemExit, OSError, ValueError) as error:
            print(f"OTP fixture creation failed ({type(error).__name__}).", file=sys.stderr, flush=True)
            self._send_json(503, {"error": "fixture_unavailable"})
            return
        self._send_json(200, fixture)

    def do_POST(self) -> None:
        if self.path != "/start-processing":
            self._send_json(404, {"error": "not_found"})
            return
        if not self._authorized():
            self._send_json(401, {"error": "unauthorized"})
            return
        if self.server.fixture is None:
            self._send_json(409, {"error": "otp_fixture_required"})
            return
        try:
            with self.server.processing_lock:
                if not self.server.processing_started:
                    self.server.start_processing_fn(
                        self.server.ghif_dir,
                        timeout_seconds=self.server.processing_timeout_seconds,
                    )
                    self.server.processing_started = True
        except (SystemExit, OSError, ValueError, subprocess.SubprocessError) as error:
            print(
                f"Deferred processing service startup failed ({type(error).__name__}).",
                file=sys.stderr,
                flush=True,
            )
            self._send_json(503, {"error": "processing_unavailable"})
            return
        self._send_json(200, {"status": "ready"})

    def log_message(self, format: str, *args: object) -> None:
        # Never log request headers, fixture values, or bearer tokens.
        return


class OTPBridgeServer(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def __init__(
        self,
        address: tuple[str, int],
        *,
        bridge_token: str,
        phone: str,
        ghif_dir: Path,
        fixture_path: Path,
        http_timeout_seconds: int,
        docker_timeout_seconds: int,
        docker_attempts: int,
        retry_delay_seconds: int,
        processing_timeout_seconds: int = 600,
        start_processing_fn: Callable | None = None,
    ) -> None:
        self.bridge_token = bridge_token
        self.phone = phone
        self.ghif_dir = ghif_dir
        self.fixture_path = fixture_path
        self.http_timeout_seconds = http_timeout_seconds
        self.docker_timeout_seconds = docker_timeout_seconds
        self.docker_attempts = docker_attempts
        self.retry_delay_seconds = retry_delay_seconds
        self.processing_timeout_seconds = processing_timeout_seconds
        self.start_processing_fn = start_processing_fn or start_processing_services
        self.fixture: dict[str, str] | None = None
        self.fixture_lock = threading.Lock()
        self.processing_started = False
        self.processing_lock = threading.Lock()
        super().__init__(address, OTPBridgeHandler)


def main() -> int:
    host = validate_host(os.environ.get("GHIF_LOCAL_OTP_BRIDGE_HOST", "127.0.0.1"))
    port = setting("GHIF_LOCAL_OTP_BRIDGE_PORT", 8765, minimum=1024, maximum=65535)
    token = os.environ.get("GHIF_LOCAL_OTP_BRIDGE_TOKEN", "")
    if len(token) < 32:
        raise SystemExit("GHIF_LOCAL_OTP_BRIDGE_TOKEN must contain at least 32 characters.")
    phone = os.environ.get("GHIF_LOCAL_PHONE", "+12025550123")
    ghif_dir = Path(os.environ.get("GHIF_PRODUCT_GHIF_DIR", ROOT / "ghif")).resolve()
    if not ghif_dir.is_dir():
        raise SystemExit("The pinned GHif checkout is unavailable.")
    server = OTPBridgeServer(
        (host, port),
        bridge_token=token,
        phone=phone,
        ghif_dir=ghif_dir,
        fixture_path=FIXTURE_PATH,
        http_timeout_seconds=setting("GHIF_OTP_HTTP_TIMEOUT_SECONDS", 90, 1, 180),
        docker_timeout_seconds=setting("GHIF_OTP_DOCKER_EXEC_TIMEOUT_SECONDS", 60, 1, 120),
        docker_attempts=setting("GHIF_OTP_DOCKER_EXEC_ATTEMPTS", 2, 1, 3),
        retry_delay_seconds=setting("GHIF_OTP_DOCKER_EXEC_RETRY_DELAY_SECONDS", 2, 0, 10),
        processing_timeout_seconds=setting("GHIF_PRODUCT_PROCESSING_TIMEOUT_SECONDS", 600, 60, 600),
    )
    print("Loopback-only GHif OTP fixture bridge ready; no challenge has been issued yet.", flush=True)
    try:
        server.serve_forever(poll_interval=0.25)
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
