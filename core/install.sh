#!/bin/bash
# Установка ядра lumen. Запускать: sudo ./install.sh [путь к sing-box]
#
# Что делает (и больше ничего):
#   1. /Library/Application Support/Lumen/  — копия sing-box, render.jq, plist службы туннеля (всё root:wheel)
#   2. /Library/PrivilegedHelperTools/local.lumen.ctl — скрипт управления (root:wheel 755)
#   3. /etc/sudoers.d/local-lumen — вашему пользователю разрешён sudo без пароля ТОЛЬКО для ctl
#   4. /Library/LaunchDaemons/local.lumen.killswitch.plist — служба kill switch: при загрузке и раз в 10 с
#      держит pf-правило «к IP Anthropic напрямую нельзя» (через VPN-туннели можно); выключается через ctl killswitch-off
# Туннель НЕ запускается. Happ, маршруты и DNS не трогаются.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

[ "$(id -u)" -eq 0 ] || { echo "Запускайте через sudo" >&2; exit 1; }
export HOME=/var/root

# Пользователь: --user NAME (так вызывает приложение через запрос пароля) или SUDO_USER.
USER_NAME="${SUDO_USER:-}"
if [ "${1:-}" = "--user" ]; then USER_NAME="${2:-}"; shift 2; fi
case "$USER_NAME" in ""|root|*[!A-Za-z0-9._-]*) echo "Не указан пользователь (sudo от своего имени или --user NAME)" >&2; exit 1 ;; esac
id -u "$USER_NAME" >/dev/null 2>&1 || { echo "Нет пользователя $USER_NAME" >&2; exit 1; }

SRC="$(cd "$(dirname "$0")" && pwd)"
# sing-box: аргумент, иначе копия рядом со скриптом (внутри приложения), иначе Homebrew.
DEFAULT_SB="/opt/homebrew/bin/sing-box"
[ -f "$SRC/sing-box" ] && DEFAULT_SB="$SRC/sing-box"
SB_SRC="${1:-$DEFAULT_SB}"
SB_REAL="$(readlink -f "$SB_SRC" 2>/dev/null || true)"
[ -n "$SB_REAL" ] && [ -f "$SB_REAL" ] || { echo "Не найден sing-box: $SB_SRC (brew install sing-box)" >&2; exit 1; }

DATA="/Library/Application Support/Lumen"
CTL="/Library/PrivilegedHelperTools/local.lumen.ctl"
KS_PLIST="/Library/LaunchDaemons/local.lumen.killswitch.plist"
SUDOERS="/etc/sudoers.d/local-lumen"

# Родитель каталога данных не должен быть доступен на запись группе или всем:
# иначе каталог можно подменить и подсунуть root свой sing-box.
PARENT_MODE="$(stat -f '%Lp' "/Library/Application Support")"
case "$PARENT_MODE" in *[2367]?|*?[2367]) echo "/Library/Application Support доступен на запись не только root ($PARENT_MODE)" >&2; exit 1 ;; esac

install -d -o root -g wheel -m 755 "$DATA"
# Сначала копия в каталог root, потом запуск копии: root не исполняет файл, который может подменить пользователь.
install -o root -g wheel -m 755 "$SB_REAL" "$DATA/sing-box"
"$DATA/sing-box" version | head -1 || { echo "sing-box не запускается" >&2; exit 1; }
install -o root -g wheel -m 644 "$SRC/render.jq" "$DATA/render.jq"
# База доменов Anthropic: стартовая копия из приложения. Дальше её обновляет служба —
# более свежую скачанную не затираем.
[ -s "$DATA/geosite-anthropic.srs" ] || install -o root -g wheel -m 644 "$SRC/geosite-anthropic.srs" "$DATA/geosite-anthropic.srs"
install -o root -g wheel -m 755 "$SRC/ctl" "$CTL"

cat > "$DATA/local.lumen.singbox.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>local.lumen.singbox</string>
  <key>ProgramArguments</key>
  <array>
    <string>$DATA/sing-box</string>
    <string>run</string>
    <string>-c</string><string>$DATA/config.json</string>
    <string>-D</string><string>$DATA</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>3</integer>
  <key>Umask</key><integer>63</integer>
  <key>StandardErrorPath</key><string>$DATA/sing-box.log</string>
  <key>StandardOutPath</key><string>$DATA/sing-box.log</string>
</dict>
</plist>
EOF
chown root:wheel "$DATA/local.lumen.singbox.plist"; chmod 644 "$DATA/local.lumen.singbox.plist"

cat > "$KS_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>local.lumen.killswitch</string>
  <key>ProgramArguments</key>
  <array><string>$CTL</string><string>watch</string></array>
  <key>RunAtLoad</key><true/>
  <key>StartInterval</key><integer>10</integer>
  <key>StandardErrorPath</key><string>$DATA/killswitch.log</string>
  <key>Umask</key><integer>63</integer>
</dict>
</plist>
EOF
chown root:wheel "$KS_PLIST"; chmod 644 "$KS_PLIST"

TMP_SUDO="$(mktemp)"
printf '%s ALL=(root) NOPASSWD: %s\n' "$USER_NAME" "$CTL" > "$TMP_SUDO"
visudo -cf "$TMP_SUDO" >/dev/null || { rm -f "$TMP_SUDO"; echo "sudoers не прошёл проверку" >&2; exit 1; }
install -o root -g wheel -m 440 "$TMP_SUDO" "$SUDOERS"; rm -f "$TMP_SUDO"

launchctl bootout system/local.lumen.killswitch >/dev/null 2>&1 || true
launchctl bootstrap system "$KS_PLIST"
sleep 1
echo "kill switch: $("$CTL" killswitch 2>&1)"
echo "Готово. Туннель не запущен."
