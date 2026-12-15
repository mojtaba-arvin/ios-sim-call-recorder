#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

GHIF_BRAND_ID="${GHIF_BRAND_ID:-ghif}"
GHIF_BRAND_PROFILE_REVISION="${GHIF_BRAND_PROFILE_REVISION:-}"
GHIF_BRAND_PROFILE_SOURCE_COMMIT="${GHIF_BRAND_PROFILE_SOURCE_COMMIT:-}"
GHIF_BRAND_PROFILE_SHA256="${GHIF_BRAND_PROFILE_SHA256:-}"
GHIF_BRAND_ARCHIVE_SHA256="${GHIF_BRAND_ARCHIVE_SHA256:-}"
GHIF_BRAND_ON_PRIMARY_HEX="${GHIF_BRAND_ON_PRIMARY_HEX:-}"
GHIF_BRAND_SECONDARY_HEX="${GHIF_BRAND_SECONDARY_HEX:-}"
GHIF_API_BASE_URL="${GHIF_API_BASE_URL:-}"
GHIF_CLIENT_ID="${GHIF_CLIENT_ID:-}"
GHIF_API_ALLOW_LOCAL_HTTP="${GHIF_API_ALLOW_LOCAL_HTTP:-false}"
export GHIF_API_BASE_URL GHIF_CLIENT_ID GHIF_API_ALLOW_LOCAL_HTTP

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
  "GHIF_BRAND_ID=$GHIF_BRAND_ID" \
  "GHIF_BRAND_PROFILE_REVISION=$GHIF_BRAND_PROFILE_REVISION" \
  "GHIF_BRAND_PROFILE_SOURCE_COMMIT=$GHIF_BRAND_PROFILE_SOURCE_COMMIT" \
  "GHIF_BRAND_PROFILE_SHA256=$GHIF_BRAND_PROFILE_SHA256" \
  "GHIF_BRAND_ARCHIVE_SHA256=$GHIF_BRAND_ARCHIVE_SHA256" \
  "GHIF_BRAND_ON_PRIMARY_HEX=$GHIF_BRAND_ON_PRIMARY_HEX" \
  "GHIF_BRAND_SECONDARY_HEX=$GHIF_BRAND_SECONDARY_HEX" \
  "GHIF_API_BASE_URL=$GHIF_API_BASE_URL" \
  "GHIF_CLIENT_ID=$GHIF_CLIENT_ID" \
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
assert_plist_value "$APP_INFO" GHIF_BRAND_ID "$GHIF_BRAND_ID"
assert_plist_value "$APP_INFO" GHIF_API_BASE_URL "$GHIF_API_BASE_URL"
assert_plist_value "$APP_INFO" GHIF_CLIENT_ID "$GHIF_CLIENT_ID"

assert_plist_value "$EXTENSION_INFO" CFBundleIdentifier "$GHIF_BUNDLE_IDENTIFIER.share"
assert_plist_value "$EXTENSION_INFO" CFBundleDisplayName "$GHIF_DISPLAY_NAME"
assert_plist_value "$EXTENSION_INFO" CFBundleShortVersionString "$MARKETING_VERSION"
assert_plist_value "$EXTENSION_INFO" CFBundleVersion "$CURRENT_PROJECT_VERSION"
assert_plist_value "$EXTENSION_INFO" APP_PRODUCT_VARIANT ghif
assert_plist_value "$EXTENSION_INFO" APP_GROUP_IDENTIFIER "$GHIF_APP_GROUP_IDENTIFIER"
assert_plist_value "$EXTENSION_INFO" GHIF_BRAND_ID "$GHIF_BRAND_ID"
assert_plist_value "$EXTENSION_INFO" GHIF_API_BASE_URL "$GHIF_API_BASE_URL"
assert_plist_value "$EXTENSION_INFO" GHIF_CLIENT_ID "$GHIF_CLIENT_ID"

if [[ -n "$GHIF_BRAND_PROFILE_REVISION" ]]; then
  for plist in "$APP_INFO" "$EXTENSION_INFO"; do
    assert_plist_value "$plist" GHIF_BRAND_PROFILE_REVISION "$GHIF_BRAND_PROFILE_REVISION"
    assert_plist_value "$plist" GHIF_BRAND_PROFILE_SOURCE_COMMIT "$GHIF_BRAND_PROFILE_SOURCE_COMMIT"
    assert_plist_value "$plist" GHIF_BRAND_PROFILE_SHA256 "$GHIF_BRAND_PROFILE_SHA256"
    assert_plist_value "$plist" GHIF_BRAND_ARCHIVE_SHA256 "$GHIF_BRAND_ARCHIVE_SHA256"
    assert_plist_value "$plist" GHIF_BRAND_ON_PRIMARY_HEX "$GHIF_BRAND_ON_PRIMARY_HEX"
    assert_plist_value "$plist" GHIF_BRAND_SECONDARY_HEX "$GHIF_BRAND_SECONDARY_HEX"
    assert_plist_value "$plist" GHIF_API_BASE_URL "$GHIF_API_BASE_URL"
    assert_plist_value "$plist" GHIF_CLIENT_ID "$GHIF_CLIENT_ID"
  done
fi

echo "Ghif app and Share Extension build identities verified."
