#!/usr/bin/env bash
# 构建 TermIsland.app（release），输出到 build/TermIsland.app
# 可选环境变量：VERSION（默认取最新 git v* tag，否则 0.1.0）、BUILD_NUMBER（默认 1）、
#               ARCH=arm64|x86_64（指定单一架构；不设则按本机架构编译）
set -euo pipefail
cd "$(dirname "$0")/.."
if [ -z "${VERSION:-}" ]; then
  LATEST_TAG="$(git describe --tags --match 'v*' --abbrev=0 2>/dev/null || true)"
  VERSION="${LATEST_TAG#v}"
  VERSION="${VERSION:-0.1.0}"
fi
BUILD_NUMBER="${BUILD_NUMBER:-1}"
case "${ARCH:-}" in
  "") ARCH_FLAGS=() ;;
  arm64|x86_64) ARCH_FLAGS=(--arch "$ARCH") ;;
  *) echo "不支持的 ARCH=$ARCH（可选 arm64 / x86_64）" >&2; exit 1 ;;
esac
swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN_DIR="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"
APP=build/TermIsland.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN_DIR/TermIsland" "$APP/Contents/MacOS/TermIsland"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.chen.termisland</string>
  <key>CFBundleName</key><string>TermIsland</string>
  <key>CFBundleDisplayName</key><string>TermIsland</string>
  <key>CFBundleExecutable</key><string>TermIsland</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>TermIsland 需要读取「终端」窗口的标题和内容来判断 agent 是否在运行，并在点击时切换到对应窗口。</string>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP"
echo "built $APP ($(lipo -archs "$APP/Contents/MacOS/TermIsland"))"
