#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

GHIF_BUNDLE_IDENTIFIER="${GHIF_BUNDLE_IDENTIFIER:-com.example.ghif.local.test}"
GHIF_DISPLAY_NAME="${GHIF_DISPLAY_NAME:-Ghif Local}"
GHIF_APP_GROUP_IDENTIFIER="${GHIF_APP_GROUP_IDENTIFIER:-group.com.example.ghif.local.test}"
GHIF_ACCENT_COLOR_HEX="${GHIF_ACCENT_COLOR_HEX:-#374151}"
GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE="${GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE:-com.example.ghif.local.test.remote-vault}"
GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER="${GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER:-com.example.ghif.local.test.remote-vault.uploads}"
GHIF_BRAND_ID="${GHIF_BRAND_ID:-ghif}"
GHIF_API_BASE_URL="${GHIF_API_BASE_URL:-http://127.0.0.1:8080}"
GHIF_CLIENT_ID="${GHIF_CLIENT_ID:-ghif-ios-local}"
GHIF_LOCAL_PHONE="${GHIF_LOCAL_PHONE:-+12025550123}"
SIMULATOR_NAME="${SIMULATOR_NAME:-iPhone 16}"
DERIVED_DATA_PATH="${DERIVED_DATA_PATH:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/GhifIOSProductE2E}"
RESULT_BUNDLE="${RESULT_BUNDLE:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/GhifIOSProductE2E.xcresult}"

export SIMULATOR_NAME DERIVED_DATA_PATH RESULT_BUNDLE

READINESS_TIMEOUT_SECONDS="${GHIF_API_READINESS_TIMEOUT_SECONDS:-300}"
if ! [[ "$READINESS_TIMEOUT_SECONDS" =~ ^[0-9]+$ ]] || (( READINESS_TIMEOUT_SECONDS < 30 || READINESS_TIMEOUT_SECONDS > 900 )); then
  echo "GHIF_API_READINESS_TIMEOUT_SECONDS must be an integer between 30 and 900." >&2
  exit 2
fi

LIVENESS_STATUS="000"
READINESS_STATUS="000"
READINESS_STARTED="$SECONDS"
READINESS_ATTEMPT=0
while (( SECONDS - READINESS_STARTED < READINESS_TIMEOUT_SECONDS )); do
  READINESS_ATTEMPT=$((READINESS_ATTEMPT + 1))
  LIVENESS_STATUS="$(curl --silent --output /dev/null --write-out '%{http_code}' --connect-timeout 2 --max-time 5 "$GHIF_API_BASE_URL/healthz" || true)"
  if [[ "$LIVENESS_STATUS" == "200" ]]; then
    READINESS_STATUS="$(curl --silent --output /dev/null --write-out '%{http_code}' --connect-timeout 2 --max-time 18 "$GHIF_API_BASE_URL/readyz" || true)"
    if [[ "$READINESS_STATUS" == "200" ]]; then
      READINESS_ELAPSED=$((SECONDS - READINESS_STARTED))
      echo "GHif API readiness confirmed (attempt=$READINESS_ATTEMPT, elapsed_seconds=$READINESS_ELAPSED, healthz_http=$LIVENESS_STATUS, readyz_http=$READINESS_STATUS)."
      break
    fi
  fi
  sleep 2
done
READINESS_ELAPSED=$((SECONDS - READINESS_STARTED))
if [[ "$READINESS_STATUS" != "200" ]]; then
  echo "GHif API readiness failed after ${READINESS_ELAPSED}s and ${READINESS_ATTEMPT} bounded attempts (timeout=${READINESS_TIMEOUT_SECONDS}s, healthz_http=$LIVENESS_STATUS, readyz_http=$READINESS_STATUS)." >&2
  exit 2
fi
if [[ ! -s Apps/CallRecorderApp/Resources/LiveE2E/ghif-local-sample.wav ]]; then
  echo "The VoxPipe-generated WAV fixture is missing." >&2
  exit 2
fi
rm -f Apps/CallRecorderApp/UITests/Fixtures/ghif-local-auth.json

TEST_BUNDLE="$(find "$DERIVED_DATA_PATH/Build/Products" -type d -name "CallRecorderAppUITests.xctest" -print -quit)"
if [[ -z "$TEST_BUNDLE" ]]; then
  echo "The built CallRecorderApp UI-test bundle was not found." >&2
  exit 2
fi

BRIDGE_HOST="127.0.0.1"
BRIDGE_PORT="8765"
BRIDGE_URL="http://$BRIDGE_HOST:$BRIDGE_PORT/fixture"
BRIDGE_TOKEN="$(python3 -c 'import secrets; print(secrets.token_urlsafe(32))')"
python3 - "$TEST_BUNDLE/ghif-local-otp-bridge.json" "$BRIDGE_URL" "$BRIDGE_TOKEN" <<'PY'
import json
import os
import sys
from pathlib import Path

path = Path(sys.argv[1])
path.write_text(json.dumps({"url": sys.argv[2], "token": sys.argv[3]}) + "\n", encoding="utf-8")
path.chmod(0o600)
PY

BRIDGE_LOG="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/ghif-local-otp-bridge.raw.log"
GHIF_LOCAL_OTP_BRIDGE_TOKEN="$BRIDGE_TOKEN" \
GHIF_LOCAL_PHONE="$GHIF_LOCAL_PHONE" \
GHIF_PRODUCT_GHIF_DIR="$ROOT/ghif" \
GHIF_LOCAL_OTP_BRIDGE_HOST="$BRIDGE_HOST" \
GHIF_LOCAL_OTP_BRIDGE_PORT="$BRIDGE_PORT" \
GHIF_OTP_HTTP_TIMEOUT_SECONDS="${GHIF_OTP_HTTP_TIMEOUT_SECONDS:-90}" \
GHIF_OTP_DOCKER_EXEC_TIMEOUT_SECONDS="${GHIF_OTP_DOCKER_EXEC_TIMEOUT_SECONDS:-60}" \
GHIF_OTP_DOCKER_EXEC_ATTEMPTS="${GHIF_OTP_DOCKER_EXEC_ATTEMPTS:-2}" \
GHIF_OTP_DOCKER_EXEC_RETRY_DELAY_SECONDS="${GHIF_OTP_DOCKER_EXEC_RETRY_DELAY_SECONDS:-2}" \
GHIF_PRODUCT_PROCESSING_TIMEOUT_SECONDS="${GHIF_PRODUCT_PROCESSING_TIMEOUT_SECONDS:-600}" \
  python3 -u scripts/ios/ghif_local_otp_bridge.py > "$BRIDGE_LOG" 2>&1 &
BRIDGE_PID=$!
cleanup_otp_bridge() {
  if [[ -n "${BRIDGE_PID:-}" ]]; then
    kill "$BRIDGE_PID" 2>/dev/null || true
    wait "$BRIDGE_PID" 2>/dev/null || true
  fi
}
report_otp_bridge_startup_failure() {
  local reason="$1"
  echo "$reason" >&2
  if [[ -s "$BRIDGE_LOG" ]]; then
    echo "OTP bridge startup diagnostics follow; the workflow sanitizes this output before upload." >&2
    cat "$BRIDGE_LOG" >&2
  else
    echo "OTP bridge process emitted no startup diagnostics." >&2
  fi
}
trap cleanup_otp_bridge EXIT

BRIDGE_HEALTH_STATUS="000"
for attempt in {1..30}; do
  BRIDGE_HEALTH_STATUS="$(curl --silent --output /dev/null --write-out '%{http_code}' --max-time 1 "http://$BRIDGE_HOST:$BRIDGE_PORT/healthz" || true)"
  if [[ "$BRIDGE_HEALTH_STATUS" == "200" ]]; then
    echo "Loopback-only GHif OTP fixture bridge readiness confirmed (attempt=$attempt)."
    break
  fi
  if ! kill -0 "$BRIDGE_PID" 2>/dev/null; then
    BRIDGE_EXIT_STATUS=0
    wait "$BRIDGE_PID" || BRIDGE_EXIT_STATUS=$?
    report_otp_bridge_startup_failure "The GHif OTP fixture bridge exited during startup (exit_status=$BRIDGE_EXIT_STATUS)."
    exit 2
  fi
  if [[ "$attempt" -lt 30 ]]; then
    sleep 1
  fi
done
if [[ "$BRIDGE_HEALTH_STATUS" != "200" ]]; then
  report_otp_bridge_startup_failure "The loopback-only GHif OTP fixture bridge did not become ready after 30 bounded attempts (last_http_status=$BRIDGE_HEALTH_STATUS)."
  exit 2
fi

SIMULATOR_DESTINATION_FILE="${SIMULATOR_DESTINATION_FILE:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/ghif-product-e2e-simulator.json}"
export SIMULATOR_DESTINATION_FILE
DEVICE_ID="$(python3 scripts/ios/resolve_ghif_product_simulator.py \
  --project CallRecorder.xcodeproj \
  --scheme Ghif \
  --configuration "Ghif Debug" \
  --name "$SIMULATOR_NAME" \
  --selection-file "$SIMULATOR_DESTINATION_FILE" \
  --reuse-selection)"

echo "Booting selected iOS Simulator after backend readiness (device_id=$DEVICE_ID)."
python3 - "$DEVICE_ID" "${GHIF_PRODUCT_SIMULATOR_BOOT_TIMEOUT_SECONDS:-900}" <<'PY'
import json
import subprocess
import sys
import time

device_id = sys.argv[1]
boot_timeout = int(sys.argv[2])
if not 60 <= boot_timeout <= 900:
    raise SystemExit(
        "GHIF_PRODUCT_SIMULATOR_BOOT_TIMEOUT_SECONDS must be an integer between 60 and 900."
    )

def run(command, timeout):
    try:
        result = subprocess.run(command, capture_output=True, text=True, timeout=timeout, check=False)
    except subprocess.TimeoutExpired as exc:
        print(f"Command timed out after {timeout}s: {' '.join(command)}", file=sys.stderr)
        for captured in (exc.stdout, exc.stderr):
            if captured:
                if isinstance(captured, bytes):
                    captured = captured.decode("utf-8", errors="replace")
                print(captured, file=sys.stderr, end="" if captured.endswith("\n") else "\n")
        raise SystemExit(124)
    if result.stdout:
        print(result.stdout, end="" if result.stdout.endswith("\n") else "\n")
    if result.stderr:
        print(result.stderr, file=sys.stderr, end="" if result.stderr.endswith("\n") else "\n")
    if result.returncode:
        raise SystemExit(result.returncode)
    return result.stdout

devices = json.loads(run(["xcrun", "simctl", "list", "devices", "available", "-j"], 30))
device = next(
    (item for group in devices.get("devices", {}).values() for item in group if item.get("udid") == device_id),
    None,
)
if device is None:
    raise SystemExit(f"Selected Simulator {device_id} is absent from the available-device inventory.")

boot_started = time.monotonic()
state = device.get("state")
print(f"Selected Simulator state before explicit boot: {state}.")
if state not in {"Booted", "Booting"}:
    run(["xcrun", "simctl", "boot", device_id], 60)

# simctl bootstatus can finish while the GUI-backed system UI is still coming up.
# Launch the selected Simulator window explicitly so SpringBoard and AX services
# are started before XCTest asks for the AX-loaded notification.
try:
    subprocess.Popen(
        ["open", "-a", "Simulator", "--args", "-CurrentDeviceUDID", device_id],
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
except OSError as error:
    raise SystemExit(
        f"Could not launch the selected Simulator GUI ({type(error).__name__})."
    ) from None
remaining = boot_timeout - int(time.monotonic() - boot_started)
if remaining <= 0:
    raise SystemExit("Simulator boot consumed the entire bounded UI-readiness budget.")
run(["xcrun", "simctl", "bootstatus", device_id, "-b"], remaining)

remaining = boot_timeout - int(time.monotonic() - boot_started)
if remaining < 30:
    raise SystemExit(
        "Simulator boot left insufficient time to verify SpringBoard and accessibility readiness."
    )
run(
    [
        sys.executable,
        "scripts/ios/wait_for_simulator_ui_ready.py",
        "--device-id",
        device_id,
        "--timeout-seconds",
        str(remaining),
    ],
    remaining,
)
print(f"Simulator {device_id} and its system UI are ready after backend readiness.")
PY

rm -rf "$RESULT_BUNDLE"
mkdir -p "$(dirname "$RESULT_BUNDLE")"
set +e
python3 scripts/ios/run_bounded_command.py \
  --timeout-seconds "${GHIF_PRODUCT_E2E_XCODEBUILD_TIMEOUT_SECONDS:-1800}" \
  -- env GHIF_LOCAL_PRODUCT_E2E_REQUIRED=1 xcodebuild \
  -project CallRecorder.xcodeproj \
  -scheme Ghif \
  -configuration "Ghif Debug" \
  -destination "platform=iOS Simulator,id=$DEVICE_ID" \
  -derivedDataPath "$DERIVED_DATA_PATH" \
  -resultBundlePath "$RESULT_BUNDLE" \
  -parallel-testing-enabled NO \
  CODE_SIGNING_ALLOWED=NO \
  "GHIF_BUNDLE_IDENTIFIER=$GHIF_BUNDLE_IDENTIFIER" \
  "GHIF_DISPLAY_NAME=$GHIF_DISPLAY_NAME" \
  "GHIF_APP_GROUP_IDENTIFIER=$GHIF_APP_GROUP_IDENTIFIER" \
  "GHIF_ACCENT_COLOR_HEX=$GHIF_ACCENT_COLOR_HEX" \
  "GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE=$GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE" \
  "GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER=$GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER" \
  "GHIF_BRAND_ID=$GHIF_BRAND_ID" \
  "GHIF_API_BASE_URL=$GHIF_API_BASE_URL" \
  "GHIF_CLIENT_ID=$GHIF_CLIENT_ID" \
  -only-testing:CallRecorderAppUITests/GhifLocalProductE2ETests/testNativeSimulatorUploadsRealVoxPipeAudioAndRestoresTranscriptAfterRestart \
  test-without-building
xcodebuild_status=$?
set -e

if [[ -d "$RESULT_BUNDLE" ]]; then
  echo "=== XCTest result bundle metadata ==="
  ls -ld "$RESULT_BUNDLE"
  xcrun xcresulttool version || true
  echo "=== Sanitizable XCTest result details ==="
  TESTS_JSON="$(xcrun xcresulttool get test-results tests --path "$RESULT_BUNDLE" --format json 2>&1 || true)"
  printf '%s\n' "$TESTS_JSON"
  xcrun xcresulttool get test-results summary --path "$RESULT_BUNDLE" --format json || true
  while IFS= read -r test_id; do
    [[ -n "$test_id" ]] || continue
    echo "=== Failed XCTest details: $test_id ==="
    xcrun xcresulttool get test-results test-details --path "$RESULT_BUNDLE" --test-id "$test_id" --format json || true
    xcrun xcresulttool get test-results activities --path "$RESULT_BUNDLE" --test-id "$test_id" --format json || true
  done < <(python3 -c '
import json
import sys

def walk(value):
    if isinstance(value, dict):
        if value.get("nodeType") == "Test Case" and str(value.get("result", "")).lower() == "failed":
            identifier = value.get("nodeIdentifier")
            if identifier:
                print(identifier)
        for child in value.values():
            walk(child)
    elif isinstance(value, list):
        for child in value:
            walk(child)

try:
    walk(json.loads(sys.stdin.read()))
except json.JSONDecodeError:
    pass
' <<< "$TESTS_JSON")
fi
if [[ "$xcodebuild_status" -ne 0 ]]; then
  exit "$xcodebuild_status"
fi

python3 - <<'PY'
import json
import os
import subprocess
from pathlib import Path

def sha(path):
    return subprocess.check_output(["git", "-C", path, "rev-parse", "HEAD"], text=True).strip()

evidence = {
    "status": "passed",
    "test": "GhifLocalProductE2ETests.testNativeSimulatorUploadsRealVoxPipeAudioAndRestoresTranscriptAfterRestart",
    "simulator": os.environ.get("SIMULATOR_NAME", "iPhone 16"),
    "ios_commit": sha("."),
    "ghif_commit": sha("ghif"),
    "voxpipe_commit": sha("voxpipe"),
    "ghif_api_image": os.environ.get("GHIF_API_IMAGE"),
    "ghif_worker_image": os.environ.get("GHIF_WORKER_IMAGE"),
    "ghif_publish_run_id": os.environ.get("GHIF_PUBLISH_RUN_ID"),
    "minio_image": os.environ.get("GHIF_PRODUCT_MINIO_IMAGE"),
}
Path(os.environ.get("RUNNER_TEMP", "/tmp"), "ghif-ios-product-e2e-evidence.json").write_text(
    json.dumps(evidence, indent=2) + "\n",
    encoding="utf-8",
)
PY
