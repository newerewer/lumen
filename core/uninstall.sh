#!/bin/bash
# Полное удаление ядра lumen: sudo ./uninstall.sh
# Останавливает туннель, снимает kill switch, удаляет все установленные файлы.
set -uo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
[ "$(id -u)" -eq 0 ] || { echo "Запускайте через sudo" >&2; exit 1; }

launchctl bootout system/local.lumen.singbox >/dev/null 2>&1
launchctl bootout system/local.lumen.killswitch >/dev/null 2>&1
pfctl -q -a com.apple/lumen -F all >/dev/null 2>&1
# Отдаём свою ссылку на pf: если его больше никто не держит, он выключится, как было до установки.
TOKEN="/Library/Application Support/Lumen/pf.token"
[ -s "$TOKEN" ] && pfctl -X "$(cat "$TOKEN")" >/dev/null 2>&1
rm -f /Library/LaunchDaemons/local.lumen.killswitch.plist \
      /Library/PrivilegedHelperTools/local.lumen.ctl \
      /etc/sudoers.d/local-lumen
rm -rf "/Library/Application Support/Lumen"
echo "Удалено. Блок в ~/.zshenv снимается отдельно: core/terminal-env.sh off"
