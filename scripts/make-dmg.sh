#!/usr/bin/env bash
# 把 build/TermIsland.app 做成可拖拽安装的 dmg：scripts/make-dmg.sh <输出路径.dmg>
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${1:?用法：scripts/make-dmg.sh <输出路径.dmg>}"
APP=build/TermIsland.app
[ -d "$APP" ] || { echo "找不到 $APP，先运行 scripts/build-app.sh" >&2; exit 1; }

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"   # 拖到这里即完成安装

rm -f "$OUT"
hdiutil create -volname "TermIsland" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$OUT" >/dev/null
hdiutil verify "$OUT" >/dev/null
echo "built $OUT"
