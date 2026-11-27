#!/bin/bash
# Сборка DMG: ./make-dmg.sh  →  dist/Lumen-<версия>[-dev.N]-arm64.dmg (версия — из файла VERSION)
# Внутри: Lumen.app и ярлык «Программы» для перетаскивания.
set -euo pipefail
cd "$(dirname "$0")"

./build.sh
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' build/Lumen.app/Contents/Info.plist)"
ARCH="$(uname -m)"
# DMG_SUFFIX — для тестовых сборок из ветки dev (например, -dev.42).
OUT="../dist/Lumen-${VERSION}${DMG_SUFFIX:-}-${ARCH}.dmg"
mkdir -p ../dist

STAGE="$(mktemp -d)"
cp -R build/Lumen.app "$STAGE/"
ln -s /Applications "$STAGE/Программы"
cp ../LICENSE "$STAGE/LICENSE.txt"

rm -f "$OUT"
hdiutil create -volname "Lumen ${VERSION}" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$OUT" >/dev/null
rm -rf "$STAGE"

shasum -a 256 "$OUT" | tee "$OUT.sha256"
echo "Готово: $(cd ../dist && pwd)/$(basename "$OUT")"
