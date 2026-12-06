#!/usr/bin/env bash
# Adds the macOS version of Guard Browser to this project.
#
# Flutter generates the macOS runner (Xcode project, plists, icons). This script
# generates it in a scratch folder, copies only the macos/ folder in (so no
# other file of the project is touched), then applies the Guard Browser parts:
#   * the WebKit tracker blocker (macos_support/MainFlutterWindow.swift)
#   * network access inside the macOS app sandbox (the entitlements)
#   * the app name, bundle identifier and icon
#
# Run from the guard-browser folder, on a Mac with Flutter and Xcode:
#   bash tool/setup_macos.sh
#   flutter build macos --release
set -euo pipefail

cd "$(dirname "$0")/.."

if [ ! -d macos ]; then
  scratch="$(mktemp -d)"
  (cd "$scratch" && flutter create --platforms=macos --org com.homenetguard \
    --project-name guard_browser app >/dev/null)
  cp -R "$scratch/app/macos" ./macos
  rm -rf "$scratch"
fi

cp macos_support/MainFlutterWindow.swift macos/Runner/MainFlutterWindow.swift
cp macos_support/DebugProfile.entitlements macos/Runner/DebugProfile.entitlements
cp macos_support/Release.entitlements macos/Runner/Release.entitlements

config=macos/Runner/Configs/AppInfo.xcconfig
sed -i '' 's/^PRODUCT_NAME = .*/PRODUCT_NAME = Guard Browser/' "$config"
sed -i '' 's/^PRODUCT_BUNDLE_IDENTIFIER = .*/PRODUCT_BUNDLE_IDENTIFIER = com.homenetguard.guardBrowser/' "$config"

# Use Flutter's older Skia renderer on macOS. The newer Impeller renderer can
# freeze at launch on some Intel Mac graphics chips.
plist=macos/Runner/Info.plist
/usr/libexec/PlistBuddy -c "Delete :FLTEnableImpeller" "$plist" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :FLTEnableImpeller bool false" "$plist"

# Mac icon sizes from the iPhone icon.
source_icon=ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png
icons=macos/Runner/Assets.xcassets/AppIcon.appiconset
for size in 16 32 64 128 256 512 1024; do
  sips -z "$size" "$size" "$source_icon" --out "$icons/app_icon_$size.png" >/dev/null
done

echo "macOS target ready. Build with: flutter build macos --release"
