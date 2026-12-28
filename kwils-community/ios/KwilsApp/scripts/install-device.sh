#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
PROJECT="$IOS_ROOT/Kwils.xcodeproj"
SCHEME="Kwils"
BUNDLE_ID="com.kwils.app"
DERIVED_DATA="${TMPDIR:-/tmp}/kwils-device-install"
DEVICE_JSON="$(mktemp "${TMPDIR:-/tmp}/kwils-device.XXXXXX.json")"
BUILD_LOG="$(mktemp "${TMPDIR:-/tmp}/kwils-device-build.XXXXXX.log")"

cleanup() {
  rm -f "$DEVICE_JSON" "$BUILD_LOG"
}
trap cleanup EXIT

echo "Detecting a ready iPhone..."
xcrun devicectl list devices --json-output "$DEVICE_JSON" >/dev/null

DEVICE_ROW="$(
  jq -c '
    [
      .result.devices[]
      | select(.hardwareProperties.reality == "physical")
      | select(.hardwareProperties.deviceType == "iPhone")
      | select(.connectionProperties.pairingState == "paired")
      | select(.deviceProperties.developerModeStatus == "enabled")
    ]
    | .[0] // empty
  ' "$DEVICE_JSON"
)"

if [ -z "$DEVICE_ROW" ]; then
  echo "No paired iPhone with Developer Mode enabled was found. Connect and unlock it, then retry." >&2
  exit 1
fi

DEVICE_ID="$(printf '%s' "$DEVICE_ROW" | jq -r '.hardwareProperties.udid')"

launch_app() {
  echo "Launching Kwils..."
  xcrun devicectl device process launch \
    --device "$DEVICE_ID" \
    --terminate-existing \
    "$BUNDLE_ID" >/dev/null
  echo "Kwils is running on the paired iPhone."
}

if [ "${1:-}" = "--launch-only" ]; then
  launch_app
  exit 0
fi

DESTINATIONS="$(xcodebuild -project "$PROJECT" -scheme "$SCHEME" -showdestinations 2>/dev/null || true)"
if ! printf '%s' "$DESTINATIONS" | grep -Fq "$DEVICE_ID"; then
  echo "The paired iPhone is currently unreachable. Connect it by USB, unlock it, and keep the screen awake, then retry." >&2
  exit 1
fi

echo "Building the verified Kwils version..."
if ! xcodebuild build \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Debug \
  -destination "platform=iOS,id=$DEVICE_ID" \
  -derivedDataPath "$DERIVED_DATA" \
  -allowProvisioningUpdates \
  >"$BUILD_LOG" 2>&1; then
  echo "Device build failed. Open Xcode to inspect the signing or compiler error." >&2
  exit 1
fi

APP_PATH="$(find "$DERIVED_DATA/Build/Products" -maxdepth 2 -name 'Kwils.app' -print -quit)"
if [ -z "$APP_PATH" ]; then
  echo "Device build succeeded but Kwils.app was not found." >&2
  exit 1
fi

echo "Installing Kwils..."
xcrun devicectl device install app --device "$DEVICE_ID" "$APP_PATH" >/dev/null

launch_app
