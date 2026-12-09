#!/usr/bin/env bash
# Build debug mobile packages and boot them: an APK on the Android emulator and
# an iOS Simulator app. macOS only (needs Xcode). Outputs land in builds/ (gitignored).
#
# Usage: tools/build_mobile.sh [android|ios|all] [--no-launch]
#   AVD_NAME  Android AVD to boot if no device is attached (default: wc_phone)
#   SIM_NAME  iOS simulator device name; created (iPhone 17, newest runtime) if absent (default: wc_ios)
# No keystore, password or team id is read from or written to the repo: the Android
# debug keystore comes from Godot's editor settings, and the simulator build is unsigned.
set -euo pipefail

target="${1:-all}"
launch=1
[[ "${2:-}" == "--no-launch" ]] && launch=0
root="$(cd "$(dirname "$0")/.." && pwd)"
pkg="com.wildlifecrossing.game"
avd="${AVD_NAME:-wc_phone}"
sim="${SIM_NAME:-wc_ios}"
android_sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
adb="$android_sdk/platform-tools/adb"
shots="$root/builds/mobile-screenshots"
mkdir -p "$shots"

import_project() {
  (cd "$root/game" && godot --headless --import >/dev/null 2>&1 || true)
}

build_android() {
  local out="$root/builds/wildlife-crossing-android"
  mkdir -p "$out"
  (cd "$root/game" && godot --headless --export-debug Android "$out/wildlife-crossing-debug.apk")
  echo "Android APK: $out/wildlife-crossing-debug.apk"
  [[ $launch -eq 1 ]] || return 0
  "$adb" start-server >/dev/null 2>&1
  if ! "$adb" devices | awk 'NR>1 && $2=="device"' | grep -q .; then
    echo "Booting emulator $avd ..."
    nohup "$android_sdk/emulator/emulator" -avd "$avd" -no-snapshot -no-audio >/tmp/wc-emulator.log 2>&1 &
    "$adb" wait-for-device
    until [[ "$("$adb" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" == "1" ]]; do sleep 3; done
  fi
  "$adb" install -r "$out/wildlife-crossing-debug.apk"
  "$adb" shell am force-stop "$pkg" || true
  "$adb" shell am start -n "$pkg/com.godot.game.GodotAppLauncher"
  sleep 15
  "$adb" exec-out screencap -p > "$shots/android-title.png"
  echo "Android screenshot: $shots/android-title.png"
}

build_ios() {
  local out="$root/builds/wildlife-crossing-ios"
  rm -rf "$out"; mkdir -p "$out"
  # Godot refuses to export iOS without a Team ID, and none is committed. Swap in an
  # obviously fake one for the export and restore the preset file on any exit. The
  # simulator build is unsigned, so the value is never used.
  local presets="$root/game/export_presets.cfg" backup
  backup="$(mktemp)"
  cp "$presets" "$backup"
  trap 'cp "$backup" "$presets"; rm -f "$backup"' EXIT
  sed -i '' 's/^application\/app_store_team_id=""/application\/app_store_team_id="AAAAAAAAAA"/' "$presets"
  (cd "$root/game" && godot --headless --export-debug iOS "$out/WildlifeCrossing.xcodeproj")
  cp "$backup" "$presets"
  echo "iOS Xcode project: $out"
  local proj
  proj="$(find "$out" -maxdepth 1 -name '*.xcodeproj' | head -1)"
  # x86_64, not arm64: Godot 4.6.3's ios.zip "ios-arm64_x86_64-simulator" slice holds
  # x86_64 objects only (GH-102149), so an arm64 link fails with "_main" undefined.
  # The x86_64 build runs in the simulator under Rosetta on Apple Silicon.
  xcodebuild -project "$proj" -scheme "$(basename "$proj" .xcodeproj)" -configuration Debug \
    -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "$out/derived" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
    ARCHS=x86_64 ONLY_ACTIVE_ARCH=NO build | tail -5
  local app
  app="$(find "$out/derived/Build/Products" -maxdepth 2 -name '*.app' | head -1)"
  echo "iOS Simulator app: $app"
  [[ $launch -eq 1 ]] || return 0
  if ! xcrun simctl list devices | grep -q " $sim ("; then
    local runtime
    runtime="$(xcrun simctl list runtimes | awk '/iOS/ {id=$NF} END {print id}')"
    xcrun simctl create "$sim" com.apple.CoreSimulator.SimDeviceType.iPhone-17 "$runtime" >/dev/null
  fi
  xcrun simctl boot "$sim" 2>/dev/null || true
  xcrun simctl bootstatus "$sim" -b >/dev/null
  if ! xcrun simctl install booted "$app"; then
    echo "iOS Simulator install failed. Godot 4.6.3's template has no arm64 simulator slice" >&2
    echo "(GH-102149) and the iOS 26 simulator no longer runs x86_64 apps. The Xcode project" >&2
    echo "and the simulator build above are valid; re-run when a template with arm64-simulator ships." >&2
    exit 3
  fi
  xcrun simctl terminate booted "$pkg" 2>/dev/null || true
  xcrun simctl launch booted "$pkg"
  sleep 15
  xcrun simctl io booted screenshot "$shots/ios-title.png"
  echo "iOS screenshot: $shots/ios-title.png"
}

import_project
case "$target" in
  android) build_android ;;
  ios) build_ios ;;
  all) build_android; build_ios ;;
  *) echo "usage: $0 [android|ios|all] [--no-launch]" >&2; exit 2 ;;
esac
