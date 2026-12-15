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
GHIF_BRAND_ASSETS_MODE="${GHIF_BRAND_ASSETS_MODE:-test}"
GHIF_ALLOW_TEST_BRANDING="${GHIF_ALLOW_TEST_BRANDING:-true}"
GHIF_API_BASE_URL="${GHIF_API_BASE_URL:-http://127.0.0.1:8080}"
GHIF_CLIENT_ID="${GHIF_CLIENT_ID:-ghif-ios-local}"
GHIF_API_ALLOW_LOCAL_HTTP="${GHIF_API_ALLOW_LOCAL_HTTP:-true}"
SIMULATOR_NAME="${SIMULATOR_NAME:-iPhone 16}"
DERIVED_DATA_PATH="${DERIVED_DATA_PATH:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/GhifIOSProductE2E}"
RESULT_BUNDLE="${RESULT_BUNDLE:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/GhifIOSProductE2E.xcresult}"

export GHIF_BUNDLE_IDENTIFIER GHIF_DISPLAY_NAME GHIF_APP_GROUP_IDENTIFIER
export GHIF_ACCENT_COLOR_HEX GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE
export GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER GHIF_BRAND_ID
export GHIF_BRAND_ASSETS_MODE GHIF_ALLOW_TEST_BRANDING
export GHIF_API_BASE_URL GHIF_CLIENT_ID GHIF_API_ALLOW_LOCAL_HTTP

if [[ "$GHIF_API_BASE_URL" != "http://127.0.0.1:8080" ]]; then
  echo "The live local-product simulator test requires GHIF_API_BASE_URL=http://127.0.0.1:8080." >&2
  exit 2
fi
if ! curl --fail --silent --show-error "$GHIF_API_BASE_URL/readyz" >/dev/null; then
  echo "GHif API is not ready. Start the integrated GHif + VoxPipe Compose stack first." >&2
  exit 2
fi
if [[ ! -s Apps/CallRecorderApp/Resources/ghif-local-sample.wav ]]; then
  echo "The real VoxPipe WAV fixture is missing from the app resources." >&2
  exit 2
fi
if [[ ! -s Apps/CallRecorderApp/UITests/Fixtures/ghif-local-auth.json ]]; then
  echo "The disposable local OTP fixture is missing from the UI-test resources." >&2
  exit 2
fi

python3 scripts/ios/create_test_ghif_assets.py
python3 scripts/ios/validate_ghif_build_config.py
GHIF_BUILD_ENABLED=true xcodegen generate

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
  xcrun simctl list devices available >&2
  exit 2
fi

rm -rf "$RESULT_BUNDLE"
mkdir -p "$(dirname "$RESULT_BUNDLE")"
set -o pipefail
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
  test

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
    "ghif_commit": sha("../ghif"),
    "voxpipe_commit": sha("../voxpipe"),
}
Path(os.environ.get("RUNNER_TEMP", "/tmp"), "ghif-ios-product-e2e-evidence.json").write_text(
    json.dumps(evidence, indent=2) + "\n",
    encoding="utf-8",
)
PY
