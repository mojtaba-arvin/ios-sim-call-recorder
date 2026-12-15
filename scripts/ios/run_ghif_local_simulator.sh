#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

: "${SIMULATOR_UDID:=}"
SIMULATOR_NAME="${SIMULATOR_NAME:-iPhone 16}"
export SIMULATOR_NAME
GHIF_BUNDLE_IDENTIFIER="${GHIF_BUNDLE_IDENTIFIER:-com.example.ghif.local.test}"
GHIF_DISPLAY_NAME="${GHIF_DISPLAY_NAME:-Ghif Local}"
GHIF_APP_GROUP_IDENTIFIER="${GHIF_APP_GROUP_IDENTIFIER:-group.com.example.ghif.local.test}"
GHIF_ACCENT_COLOR_HEX="${GHIF_ACCENT_COLOR_HEX:-#374151}"
GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE="${GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE:-com.example.ghif.local.test.remote-vault}"
GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER="${GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER:-com.example.ghif.local.test.remote-vault.uploads}"
GHIF_BRAND_ID=ghif
GHIF_BRAND_ASSETS_MODE=test
GHIF_ALLOW_TEST_BRANDING=true
GHIF_API_BASE_URL="${GHIF_API_BASE_URL:-http://127.0.0.1:8080}"
GHIF_CLIENT_ID="${GHIF_CLIENT_ID:-ghif-ios-local}"
GHIF_API_ALLOW_LOCAL_HTTP=true
DERIVED_DATA_PATH="${DERIVED_DATA_PATH:-${TMPDIR:-/tmp}/GhifLocalDerivedData}"

export GHIF_BUNDLE_IDENTIFIER GHIF_DISPLAY_NAME GHIF_APP_GROUP_IDENTIFIER
export GHIF_ACCENT_COLOR_HEX GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE
export GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER GHIF_BRAND_ID
export GHIF_BRAND_ASSETS_MODE GHIF_ALLOW_TEST_BRANDING
export GHIF_API_BASE_URL GHIF_CLIENT_ID GHIF_API_ALLOW_LOCAL_HTTP DERIVED_DATA_PATH

if [[ "$GHIF_API_BASE_URL" != "http://127.0.0.1:8080" ]]; then
  echo "The local simulator runner requires GHIF_API_BASE_URL=http://127.0.0.1:8080." >&2
  exit 2
fi
if ! curl --fail --silent --show-error "$GHIF_API_BASE_URL/readyz" >/dev/null; then
  echo "GHif API is not ready. Start the combined GHif + VoxPipe stack from the GHif repository first." >&2
  exit 2
fi

if [[ -z "$SIMULATOR_UDID" ]]; then
  SIMULATOR_UDID="$(xcrun simctl list devices available -j | python3 -c '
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
fi
if [[ -z "$SIMULATOR_UDID" ]]; then
  echo "No available iOS Simulator named '$SIMULATOR_NAME' was found. Set SIMULATOR_UDID explicitly." >&2
  xcrun simctl list devices available >&2
  exit 2
fi

python3 scripts/ios/create_test_ghif_assets.py
bash scripts/ios/build_ghif_simulator.sh

APP_PATH="$DERIVED_DATA_PATH/Build/Products/Ghif Debug-iphonesimulator/CallRecorder.app"
if [[ ! -d "$APP_PATH" ]]; then
  echo "Built Ghif simulator app is missing: $APP_PATH" >&2
  exit 1
fi

if ! xcrun simctl list devices available | grep -F "$SIMULATOR_UDID" | grep -q '(Booted)'; then
  xcrun simctl boot "$SIMULATOR_UDID"
fi
xcrun simctl bootstatus "$SIMULATOR_UDID" -b
xcrun simctl install "$SIMULATOR_UDID" "$APP_PATH"
xcrun simctl launch "$SIMULATOR_UDID" "$GHIF_BUNDLE_IDENTIFIER"

echo "Ghif Local is running on the selected iOS Simulator."
echo "Local API: $GHIF_API_BASE_URL"
echo "Local app identifier: $GHIF_BUNDLE_IDENTIFIER"
echo "Use the reserved local test number +12025550123 in the Ghif account screen."
