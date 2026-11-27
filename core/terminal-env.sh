#!/bin/bash
# Терминал через туннель: блок в ~/.zshenv (без root).
#   ./terminal-env.sh on [домен ...]   — добавить/обновить блок; домены идут в NO_PROXY (напрямую)
#   ./terminal-env.sh off              — убрать блок
# Переменные выставляются только пока туннель включён (есть файл active), поэтому
# с выключенным туннелем терминал работает как обычно.
set -euo pipefail
RC="${LUMEN_RC:-$HOME/.zshenv}"
BEGIN="# >>> lumen >>>"
END="# <<< lumen <<<"
PORT=20807

strip() {
  [ -f "$RC" ] || return 0
  local tmp; tmp="$(mktemp)"
  awk -v b="$BEGIN" -v e="$END" '$0==b{skip=1;next} $0==e{skip=0;next} !skip' "$RC" > "$tmp"
  # Пишем через cat, а не mv: если ~/.zshenv — ссылка (dotfiles), она останется ссылкой.
  cat "$tmp" > "$RC"; rm -f "$tmp"
}

case "${1:-}" in
  on)
    shift
    no_proxy="localhost,127.0.0.1,::1,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,.local"
    for d in "$@"; do
      case "$d" in *[!A-Za-z0-9.-]*|"") echo "плохой домен: $d" >&2; exit 1 ;; esac
      no_proxy="$no_proxy,.$d"
    done
    strip
    cat >> "$RC" <<EOF
$BEGIN
if [ -e "/Library/Application Support/Lumen/active" ]; then
  export HTTPS_PROXY="http://127.0.0.1:$PORT" HTTP_PROXY="http://127.0.0.1:$PORT" ALL_PROXY="socks5h://127.0.0.1:$PORT"
  export https_proxy="\$HTTPS_PROXY" http_proxy="\$HTTP_PROXY" all_proxy="\$ALL_PROXY"
  export NO_PROXY="$no_proxy" no_proxy="$no_proxy"
fi
$END
EOF
    echo "Блок добавлен в $RC (действует в новых окнах терминала)"
    ;;
  off) strip; echo "Блок удалён из $RC" ;;
  *) echo "использование: $0 on [домен ...] | off" >&2; exit 1 ;;
esac
