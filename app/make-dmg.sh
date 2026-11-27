#!/bin/bash
# Сборка DMG для релиза: ./make-dmg.sh  →  dist/Lumen-<версия>-arm64.dmg
# Внутри: Lumen.app и ярлык «Программы» для перетаскивания.
set -euo pipefail
cd "$(dirname "$0")"

./build.sh
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' build/Lumen.app/Contents/Info.plist)"
ARCH="$(uname -m)"
OUT="../dist/Lumen-${VERSION}-${ARCH}.dmg"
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
