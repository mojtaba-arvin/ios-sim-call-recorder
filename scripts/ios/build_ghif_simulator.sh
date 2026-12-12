#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

python3 scripts/ios/validate_ghif_build_config.py
GHIF_BUILD_ENABLED=true xcodegen generate
DERIVED_DATA_PATH="${DERIVED_DATA_PATH:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/GhifDerivedData}"
MARKETING_VERSION="${MARKETING_VERSION:-0.1.0}"
CURRENT_PROJECT_VERSION="${CURRENT_PROJECT_VERSION:-1}"

xcodebuild \
  -project CallRecorder.xcodeproj \
  -scheme Ghif \
  -configuration "Ghif Debug" \
  -destination "generic/platform=iOS Simulator" \
  -derivedDataPath "$DERIVED_DATA_PATH" \
  CODE_SIGNING_ALLOWED=NO \
  "MARKETING_VERSION=$MARKETING_VERSION" \
  "CURRENT_PROJECT_VERSION=$CURRENT_PROJECT_VERSION" \
  "GHIF_BUNDLE_IDENTIFIER=$GHIF_BUNDLE_IDENTIFIER" \
  "GHIF_DISPLAY_NAME=$GHIF_DISPLAY_NAME" \
  "GHIF_APP_GROUP_IDENTIFIER=$GHIF_APP_GROUP_IDENTIFIER" \
  "GHIF_ACCENT_COLOR_HEX=$GHIF_ACCENT_COLOR_HEX" \
  "GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE=$GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE" \
  "GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER=$GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER" \
  build

APP_INFO="$DERIVED_DATA_PATH/Build/Products/Ghif Debug-iphonesimulator/CallRecorder.app/Info.plist"
EXTENSION_INFO="$DERIVED_DATA_PATH/Build/Products/Ghif Debug-iphonesimulator/CallRecorder.app/PlugIns/CallRecorderShareExtension.appex/Info.plist"

assert_plist_value() {
  local plist="$1"
  local key="$2"
  local expected="$3"
  local actual
  if [[ ! -f "$plist" ]]; then
    echo "Expected built Info.plist is missing: $plist" >&2
    exit 1
  fi
  actual="$(plutil -extract "$key" raw -o - "$plist" 2>/dev/null || true)"
  if [[ "$actual" != "$expected" ]]; then
    echo "Unexpected $key in $plist: expected '$expected', got '$actual'." >&2
    exit 1
  fi
}

assert_plist_value "$APP_INFO" CFBundleIdentifier "$GHIF_BUNDLE_IDENTIFIER"
assert_plist_value "$APP_INFO" CFBundleDisplayName "$GHIF_DISPLAY_NAME"
assert_plist_value "$APP_INFO" CFBundleShortVersionString "$MARKETING_VERSION"
assert_plist_value "$APP_INFO" CFBundleVersion "$CURRENT_PROJECT_VERSION"
assert_plist_value "$APP_INFO" APP_PRODUCT_VARIANT ghif
assert_plist_value "$APP_INFO" APP_GROUP_IDENTIFIER "$GHIF_APP_GROUP_IDENTIFIER"
assert_plist_value "$APP_INFO" GHIF_ACCENT_COLOR_HEX "$GHIF_ACCENT_COLOR_HEX"
assert_plist_value "$APP_INFO" REMOTE_VAULT_KEYCHAIN_SERVICE "$GHIF_REMOTE_VAULT_KEYCHAIN_SERVICE"
assert_plist_value "$APP_INFO" REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER "$GHIF_REMOTE_VAULT_BACKGROUND_SESSION_IDENTIFIER"

assert_plist_value "$EXTENSION_INFO" CFBundleIdentifier "$GHIF_BUNDLE_IDENTIFIER.share"
assert_plist_value "$EXTENSION_INFO" CFBundleDisplayName "$GHIF_DISPLAY_NAME"
assert_plist_value "$EXTENSION_INFO" CFBundleShortVersionString "$MARKETING_VERSION"
assert_plist_value "$EXTENSION_INFO" CFBundleVersion "$CURRENT_PROJECT_VERSION"
assert_plist_value "$EXTENSION_INFO" APP_PRODUCT_VARIANT ghif
assert_plist_value "$EXTENSION_INFO" APP_GROUP_IDENTIFIER "$GHIF_APP_GROUP_IDENTIFIER"

echo "Ghif app and Share Extension build identities verified."
