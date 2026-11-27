#!/bin/bash
# Сборка «Lumen.app»: ./build.sh  →  app/build/Lumen.app
set -euo pipefail
cd "$(dirname "$0")"
APP_VERSION="$(tr -d '[:space:]' < ../VERSION)"

# Пути к исходникам в бинарнике заменяются на относительные: в релиз не попадает имя пользователя.
SWIFT_FLAGS=(-c release -Xswiftc -file-prefix-map -Xswiftc "$(cd .. && pwd)=.")
swift build "${SWIFT_FLAGS[@]}"
BIN="$(swift build "${SWIFT_FLAGS[@]}" --show-bin-path)/Lumen"

APP="build/Lumen.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/core"
cp "$BIN" "$APP/Contents/MacOS/Lumen"
for f in ctl render.jq geosite-anthropic.srs install.sh uninstall.sh terminal-env.sh settings.example.json; do
  cp "../core/$f" "$APP/Contents/Resources/core/"
done
chmod 755 "$APP/Contents/Resources/core/"{ctl,install.sh,uninstall.sh,terminal-env.sh}

# sing-box едет внутри приложения: пользователю не нужен Homebrew.
SB="${SINGBOX:-$(command -v sing-box || echo /opt/homebrew/bin/sing-box)}"
[ -x "$SB" ] || { echo "Нужен sing-box для сборки: brew install sing-box" >&2; exit 1; }
cp "$(readlink -f "$SB")" "$APP/Contents/Resources/core/sing-box"
chmod 755 "$APP/Contents/Resources/core/sing-box"
"$APP/Contents/Resources/core/sing-box" version | head -1
mkdir -p "$APP/Contents/Resources/third_party/sing-box"
cp ../third_party/sing-box/LICENSE ../third_party/sing-box/NOTICE.md "$APP/Contents/Resources/third_party/sing-box/"
mkdir -p "$APP/Contents/Resources/third_party/geosite"
cp ../third_party/geosite/NOTICE.md "$APP/Contents/Resources/third_party/geosite/"
cp ../LICENSE "$APP/Contents/Resources/LICENSE"

# Иконка: рисует само приложение (AppIcon.swift), отсюда — все размеры и .icns.
ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET"
LUMEN_ICON_OUT="$ICONSET/icon_512x512@2x.png" "$BIN"
for s in 16 32 128 256 512; do
  sips -z $s $s "$ICONSET/icon_512x512@2x.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  [ $s -eq 512 ] || sips -z $d $d "$ICONSET/icon_512x512@2x.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

BUILD="${BUILD_NUMBER:-$(git -C .. rev-list --count HEAD 2>/dev/null || echo 1)}"
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Lumen</string>
  <key>CFBundleDisplayName</key><string>Lumen</string>
  <key>CFBundleIdentifier</key><string>local.lumen.app</string>
  <key>CFBundleExecutable</key><string>Lumen</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$APP_VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Запрос пароля администратора для установки ядра.</string>
</dict>
</plist>
EOF

# Убираем отладочные и локальные символы (в них тоже лежат пути к исходникам).
strip -S -x "$APP/Contents/MacOS/Lumen"
codesign --force --deep --sign - "$APP"
echo "Готово: $(pwd)/$APP"
