#!/bin/bash
# Build Release and replace the installed application after quitting the running copy.
set -euo pipefail
cd "$(dirname "$0")/.."

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
BUILD_DIR="$(mktemp -d)"
trap 'rm -rf "$BUILD_DIR"' EXIT

echo "Building Release…"
xcodebuild -project PhDProjectManager.xcodeproj -scheme PhDProjectManager \
  -configuration Release -derivedDataPath "$BUILD_DIR" -quiet build

echo "Quitting the previous version…"
osascript -e 'tell application id "com.qichen.PhDProjectManager" to quit' 2>/dev/null || true
sleep 1

echo "Installing in /Applications…"
rm -rf /Applications/PhDProjectManager.app
ditto "$BUILD_DIR/Build/Products/Release/PhDProjectManager.app" /Applications/PhDProjectManager.app

open /Applications/PhDProjectManager.app
echo "Installation complete."
