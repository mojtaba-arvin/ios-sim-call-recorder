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

export GHIF_BUNDLE_IDENTIFIER GHIF_DISPLAY_NAME GHIF_APP_GROUP_IDENTIFIER
export GHIF_ACCENT_COLOR_HEX GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE
export GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER GHIF_BRAND_ID
export GHIF_BRAND_ASSETS_MODE GHIF_ALLOW_TEST_BRANDING
export GHIF_API_BASE_URL GHIF_CLIENT_ID GHIF_API_ALLOW_LOCAL_HTTP
export SIMULATOR_NAME DERIVED_DATA_PATH

python3 scripts/ios/create_test_ghif_assets.py
python3 scripts/ios/validate_ghif_build_config.py
GHIF_BUILD_ENABLED=true xcodegen generate

SIMULATOR_DESTINATION_FILE="${SIMULATOR_DESTINATION_FILE:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/ghif-product-e2e-simulator.json}"
export SIMULATOR_DESTINATION_FILE
DEVICE_ID="$(python3 scripts/ios/resolve_ghif_product_simulator.py \
  --project CallRecorder.xcodeproj \
  --scheme Ghif \
  --configuration "Ghif Debug" \
  --name "$SIMULATOR_NAME" \
  --selection-file "$SIMULATOR_DESTINATION_FILE")"

SIMULATOR_UI_WAIT_PID=""
cleanup_simulator_ui_waiter() {
  if [[ -n "${SIMULATOR_UI_WAIT_PID:-}" ]] && kill -0 "$SIMULATOR_UI_WAIT_PID" 2>/dev/null; then
    kill "$SIMULATOR_UI_WAIT_PID" 2>/dev/null || true
    wait "$SIMULATOR_UI_WAIT_PID" 2>/dev/null || true
  fi
}
trap cleanup_simulator_ui_waiter EXIT

BOOT_SIMULATOR="${GHIF_PRODUCT_E2E_BOOT_SIMULATOR:-true}"
case "$BOOT_SIMULATOR" in
  true|1)
    python3 scripts/ios/boot_ghif_product_simulator.py --device-id "$DEVICE_ID"
    SIMULATOR_UI_READY_TIMEOUT_SECONDS="${GHIF_PRODUCT_SIMULATOR_UI_TIMEOUT_SECONDS:-900}"
    python3 scripts/ios/wait_for_simulator_ui_ready.py \
      --device-id "$DEVICE_ID" \
      --timeout-seconds "$SIMULATOR_UI_READY_TIMEOUT_SECONDS" &
    SIMULATOR_UI_WAIT_PID=$!
    ;;
  false|0)
    echo "Simulator boot deferred until GHif product E2E execution (device=$DEVICE_ID)."
    ;;
  *)
    echo "GHIF_PRODUCT_E2E_BOOT_SIMULATOR must be true or false." >&2
    exit 2
    ;;
esac

xcodebuild -quiet \
  -project CallRecorder.xcodeproj \
  -scheme Ghif \
  -configuration "Ghif Debug" \
  -destination "platform=iOS Simulator,id=$DEVICE_ID" \
  -derivedDataPath "$DERIVED_DATA_PATH" \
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
  build-for-testing

if [[ -n "$SIMULATOR_UI_WAIT_PID" ]]; then
  wait "$SIMULATOR_UI_WAIT_PID"
  SIMULATOR_UI_WAIT_PID=""
fi
