#!/bin/bash
# 编译 Release 版并安装到 /Applications（会先退出正在运行的旧版本）
set -euo pipefail
cd "$(dirname "$0")/.."

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
BUILD_DIR="$(mktemp -d)"
trap 'rm -rf "$BUILD_DIR"' EXIT

echo "→ 编译 Release…"
xcodebuild -project PhDProjectManager.xcodeproj -scheme PhDProjectManager \
  -configuration Release -derivedDataPath "$BUILD_DIR" -quiet build

echo "→ 退出旧版本…"
osascript -e 'tell application id "com.qichen.PhDProjectManager" to quit' 2>/dev/null || true
sleep 1

echo "→ 安装到 /Applications…"
rm -rf /Applications/PhDProjectManager.app
ditto "$BUILD_DIR/Build/Products/Release/PhDProjectManager.app" /Applications/PhDProjectManager.app

open /Applications/PhDProjectManager.app
echo "✓ 完成"
