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
SIMULATOR_NAME="${SIMULATOR_NAME:-iPhone 16}"
DERIVED_DATA_PATH="${DERIVED_DATA_PATH:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/GhifIOSProductE2E}"
RESULT_BUNDLE="${RESULT_BUNDLE:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/GhifIOSProductE2E.xcresult}"

export SIMULATOR_NAME DERIVED_DATA_PATH RESULT_BUNDLE

LIVENESS_STATUS="000"
READINESS_STATUS="000"
for attempt in {1..10}; do
  LIVENESS_STATUS="$(curl --silent --output /dev/null --write-out '%{http_code}' --max-time 1 "$GHIF_API_BASE_URL/healthz" || true)"
  READINESS_STATUS="$(curl --silent --output /dev/null --write-out '%{http_code}' --max-time 1 "$GHIF_API_BASE_URL/readyz" || true)"
  if [[ "$READINESS_STATUS" == "200" ]]; then
    echo "GHif API readiness confirmed (attempt=$attempt, healthz_http=$LIVENESS_STATUS, readyz_http=$READINESS_STATUS)."
    break
  fi
  if [[ "$attempt" -lt 10 ]]; then
    sleep 1
  fi
done
if [[ "$READINESS_STATUS" != "200" ]]; then
  echo "GHif API readiness failed after 10 bounded attempts (healthz_http=$LIVENESS_STATUS, readyz_http=$READINESS_STATUS)." >&2
  exit 2
fi
if [[ ! -s Apps/CallRecorderApp/Resources/LiveE2E/ghif-local-sample.wav ]]; then
  echo "The VoxPipe-generated WAV fixture is missing." >&2
  exit 2
fi
if [[ ! -s Apps/CallRecorderApp/UITests/Fixtures/ghif-local-auth.json ]]; then
  echo "The fresh local OTP fixture is missing." >&2
  exit 2
fi

TEST_BUNDLE="$(find "$DERIVED_DATA_PATH/Build/Products" -type d -name "CallRecorderAppUITests.xctest" -print -quit)"
if [[ -z "$TEST_BUNDLE" || ! -s "$TEST_BUNDLE/ghif-local-auth.json" ]]; then
  echo "The fresh OTP fixture was not staged in the built UI-test bundle." >&2
  exit 2
fi

DEVICE_ID="$(xcrun simctl list devices available -j | python3 -c '
import json, os, sys
data = json.load(sys.stdin)
name = os.environ.get("SIMULATOR_NAME", "iPhone 16")
matches = [
    device["udid"]
    for group in data["devices"].values()
    for device in group
    if device.get("isAvailable") and device.get("name") == name
]
print(matches[0] if matches else "")
')"
if [[ -z "$DEVICE_ID" ]]; then
  echo "No available iOS Simulator named '$SIMULATOR_NAME' was found." >&2
  exit 2
fi

rm -rf "$RESULT_BUNDLE"
mkdir -p "$(dirname "$RESULT_BUNDLE")"
set +e
xcodebuild -quiet \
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
}
Path(os.environ.get("RUNNER_TEMP", "/tmp"), "ghif-ios-product-e2e-evidence.json").write_text(
    json.dumps(evidence, indent=2) + "\n",
    encoding="utf-8",
)
PY
