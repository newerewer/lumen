#!/bin/bash
# Тесты ядра Lumen без root и без сети.
#
# ctl копируется во временный каталог; PATH, каталог данных и проверка на root подменяются,
# а pfctl, launchctl, ifconfig, route, curl, dscl, sudo, chown и sing-box заменены заглушками,
# состояние которых задают файлы st.* — так сценарии (падение туннеля, отказ прокси, сброс pf)
# воспроизводятся за секунды.
#
#   core/tests/run.sh                  — всё
#   SINGBOX=/путь/к/sing-box core/tests/run.sh   — ещё и `sing-box check` для собранных конфигов
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CORE="$ROOT/core"
T="$(mktemp -d "${TMPDIR:-/tmp}/lumen-tests.XXXXXX")"
trap 'rm -rf "$T"' EXIT
B="$T/bin" D="$T/data" H="$T/home"
export TMPDIR="$T/tmp/"; mkdir -p "$TMPDIR"
mkdir -p "$B" "$D" "$H/Library/Application Support/Lumen"

PASS=0 FAIL=0
pass() { PASS=$((PASS + 1)); }
fail() { FAIL=$((FAIL + 1)); printf '  ✗ %s\n' "$*"; }
check() { if eval "$2"; then pass; else fail "$1"; fi; }
section() { printf '• %s\n' "$*"; }

# ------------------------------------------------------------------ заглушки
cat > "$B/pfctl" <<EOF
#!/bin/bash
case "\$*" in
  "-s info") [ -e "$T/st.en" ] && echo "Status: Enabled" || echo "Status: Disabled" ;;
  "-a com.apple/lumen -s rules") [ -e "$T/st.rules" ] && echo "block return out quick on en0 to <lumen_anthropic>" ;;
  "-s rules") echo 'anchor "com.apple/*" all' ;;
  "-q -a com.apple/lumen -f -") cat >/dev/null; touch "$T/st.rules" ;;
  "-q -a com.apple/lumen -F all") rm -f "$T/st.rules" ;;
  "-E") touch "$T/st.en"; echo "Token : 4242" ;;
  -X*) rm -f "$T/st.en" ;;
esac
exit 0
EOF
cat > "$B/launchctl" <<EOF
#!/bin/bash
case "\$1" in
  print) [ -e "$T/st.loaded" ] || exit 1; printf '\tpid = %s\n' "\$(cat "$T/st.pid" 2>/dev/null || echo 100)" ;;
  bootstrap) touch "$T/st.loaded" "$T/st.tun" ;;
  bootout) rm -f "$T/st.loaded" "$T/st.tun" ;;
  kickstart) touch "$T/st.tun"; echo \$(( \$(cat "$T/st.pid" 2>/dev/null || echo 100) + 1 )) > "$T/st.pid" ;;
esac
exit 0
EOF
cat > "$B/ifconfig" <<EOF
#!/bin/bash
[ "\$1" = "-l" ] && { echo "lo0 en0"; exit 0; }
[ "\$1" = utun199 ] && [ -e "$T/st.tun" ] && exit 0
exit 1
EOF
cat > "$B/route" <<EOF
#!/bin/bash
echo "  interface: \$(cat "$T/st.egress" 2>/dev/null || echo en0)"
EOF
# curl: настройки берёт из stdin (-K -). Прокси «лежит», если есть файл st.down.<хост>.
cat > "$B/curl" <<EOF
#!/bin/bash
cfg="\$(cat)"
w="" url="" out=""
while [ \$# -gt 0 ]; do
  case "\$1" in -w) w="\$2"; shift ;; -o) out="\$2"; shift ;; -K|--max-time) shift ;; -*) ;; *) url="\$1" ;; esac
  shift
done
host="\$(printf '%s\n' "\$cfg" | sed -n 's|^proxy = "[a-z0-9]*://\[\{0,1\}\([^]"]*\)\]\{0,1\}:[0-9]*"\$|\1|p')"
printf '%s\n' "\$cfg" | sed -n 's/^proxy-user = //p' > "$T/curl.user"
# через временный sing-box (VLESS и т. п.): «прокси» — его сервер
if [ "\$host" = 127.0.0.1 ]; then
  grep -q '^proxy-user = "lumen:[0-9a-f]\{32\}"\$' <<< "\$cfg" || { echo "box: нет пароля" >&2; exit 97; }
  host="\$(cat "$T/st.box.server")"
fi
[ -n "\$cfg" ] || printf '%s\n' "\$url" >> "$T/curl.direct"   # запрос без прокси
[ ! -e "$T/st.down.\$host" ] || { echo "curl: (7) Failed to connect" >&2; exit 7; }
case "\$url" in
  https://api.anthropic.com/*) printf '%s' "\${w:+404 0.123}" ;;
  https://ipinfo.io/json)
    if [ -e "$T/st.ipinfo" ]; then cat "$T/st.ipinfo"
    else printf '{"ip":"%s","country":"%s","city":"City","org":"AS1 Test"}' "\$host" "\$(cat "$T/st.cc.\$host" 2>/dev/null || echo NL)"; fi ;;
  https://claude.ai/cdn-cgi/trace)
    [ -e "$T/st.trust_on" ] && [ ! -e "$T/st.trace_fail" ] || exit 7
    if [ -e "$T/st.trace" ]; then cat "$T/st.trace"
    else printf 'fl=1\nip=%s\nloc=%s\n' "\$host" "\$(cat "$T/st.cc.\$host" 2>/dev/null || echo NL)"; fi ;;
  https://proxycheck.io/v2/*) [ -e "$T/st.trust_on" ] || exit 7; cat "$T/st.pc" ;;
  http://127.0.0.1:20808/connections)
    printf '%s\n' "\$cfg" | grep -q "^header = \"Authorization: Bearer \$(cat "$D/api.secret")\"\$" || exit 22
    cat "$T/st.clash" 2>/dev/null || exit 7 ;;
  http://ip-api.com/json/*) [ -e "$T/st.trust_on" ] || exit 7; cat "$T/st.ia" ;;
  https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/geosite-anthropic.srs)
    [ -e "$T/st.srs" ] || exit 22
    cp "$T/st.srs" "\${out:-/dev/stdout}" ;;
  *) exit 6 ;;
esac
EOF
# nc: порт временного sing-box открыт, пока он «запущен»
cat > "$B/nc" <<EOF
#!/bin/bash
pgrep -f lumen-box-mock >/dev/null
EOF
cat > "$B/dscl" <<EOF
#!/bin/bash
printf '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>dsAttrTypeStandard:NFSHomeDirectory</key><array><string>%s</string></array></dict></plist>' "$H"
EOF
cat > "$B/sudo" <<'EOF'
#!/bin/bash
[ "$1" = "-u" ] && shift 2
exec "$@"
EOF
printf '#!/bin/bash\nexit 0\n' > "$B/chown"
chmod +x "$B"/*

# sing-box в каталоге данных: настоящий, если передан SINGBOX. Иначе заглушка: `check` всегда «ок»,
# `rule-set decompile` отдаёт заранее подготовленный JSON (st.decompile) или падает.
# Временный sing-box для проверок (run) — всегда заглушка: настоящий пошёл бы к выдуманному серверу.
cat > "$D/sing-box" <<EOF
#!/bin/bash
if [ "\$1" = run ]; then
  [ ! -e "$T/st.box.fail" ] || exit 1
  jq -r '.outbounds[0].server' "\$3" > "$T/st.box.server"
  jq -r '.inbounds[0] | "\(.listen) \(.users[0].username)"' "\$3" > "$T/st.box.in"
  echo run >> "$T/box.runs"
  exec -a lumen-box-mock sleep 30
fi
EOF
if [ -n "${SINGBOX:-}" ]; then
  printf 'exec %q "$@"\n' "$SINGBOX" >> "$D/sing-box"
else
  cat >> "$D/sing-box" <<EOF
if [ "\$1 \$2" = "rule-set decompile" ]; then
  [ -e "$T/st.decompile" ] && cmp -s "\$3" "$T/st.srs" || exit 1
  cp "$T/st.decompile" "\$5"
fi
exit 0
EOF
fi
chmod +x "$D/sing-box"
ln -s "$D/sing-box" "$T/sing-box"      # временный sing-box без root берётся рядом с ctl
cp "$CORE/render.jq" "$T/render.jq"
cp "$CORE/render.jq" "$D/render.jq"
cp "$CORE/geosite-anthropic.srs" "$D/geosite-anthropic.srs"

# ctl: свои PATH и каталог данных, без проверки на root, без пауз между проверками прокси.
sed -e "s|^export PATH=.*|export PATH=\"$B:/usr/bin:/bin:/usr/sbin:/sbin\"|" \
    -e "s|^DATA=.*|DATA=\"$D\"|" \
    -e 's|^\[ "$(id -u)" -eq 0 \].*||' \
    -e 's|^PROBE_EVERY=.*|PROBE_EVERY=0|' \
    -e 's|^EXIT_EVERY=.*|EXIT_EVERY=0|' \
    -e 's|^GEOSITE_EVERY=.*|GEOSITE_EVERY=86400|' \
    "$CORE/ctl" > "$T/ctl"
grep -q "^DATA=\"$D\"" "$T/ctl" || { echo "не удалось подменить DATA в ctl"; exit 1; }
# Та же копия, но с проверкой на root — чтобы проверить, что без root работает только ip-check-direct.
sed -e "s|^export PATH=.*|export PATH=\"$B:/usr/bin:/bin:/usr/sbin:/sbin\"|" -e "s|^DATA=.*|DATA=\"$D\"|" \
  "$CORE/ctl" > "$T/ctl.root"
# Пауза «при сбое — каждые 20 с» в тестах тоже не нужна.
sed -i '' -e 's/\[ "\$H_FAILS" -eq 0 \] || every=20/:/' "$T/ctl" 2>/dev/null \
  || sed -i -e 's/\[ "\$H_FAILS" -eq 0 \] || every=20/:/' "$T/ctl"

export SUDO_USER=tester
ctl() { bash "$T/ctl" "$@"; }
SETTINGS="$H/Library/Application Support/Lumen/settings.json"
kinds() { jq -r .kind "$D/events.log" 2>/dev/null | tr '\n' ' '; }
last_kinds() { jq -r .kind "$D/events.log" 2>/dev/null | tail -n "$1" | tr '\n' ' ' | sed 's/ $//'; }
clear_events() { : > "$D/events.log"; }
render() { jq -f "$CORE/render.jq" --arg home /Users/t --argjson port 20807 --arg data "$CORE" "$@"; }

# ------------------------------------------------------------------ render.jq
section "render.jq: проверка настроек"
EX="$CORE/settings.example.json"
check "пример собирается" 'render "$EX" > "$T/r1.json"'
check "выход — SOCKS5 по умолчанию" '[ "$(jq -r ".outbounds[0].type" "$T/r1.json")" = socks ]'
check "http-прокси" '[ "$(jq ".proxy.type=\"http\"" "$EX" | render | jq -r ".outbounds[0].type")" = http ]'
check "тип https отклоняется" '! jq ".proxy.type=\"https\"" "$EX" | render >/dev/null 2>&1'
check "адрес с пробелом отклоняется" '! jq ".proxy.server=\"a b\"" "$EX" | render >/dev/null 2>&1'
check "управляющий символ в пароле отклоняется" '! jq ".proxy.password=\"a\\u0001b\"" "$EX" | render >/dev/null 2>&1'
check "порт 0 отклоняется" '! jq ".proxy.port=0" "$EX" | render >/dev/null 2>&1'
jq '.backup_proxy={type:"http",server:"x y",port:8080}' "$EX" > "$T/s-backup.json"
check "старый запасной прокси в настройках игнорируется" \
  '[ "$(render "$T/s-backup.json" | jq -r "[.outbounds[] | select(.tag == \"proxy\")] | length, .[0].server")" = "$(printf "1\n203.0.113.10")" ]'
VL='.proxy={type:"vless",server:"vpn.example.com",port:443,uuid:"0b7c3c5e-1111-4222-8333-123456789abc",flow:"xtls-rprx-vision",tls:{server_name:"www.microsoft.com",fingerprint:"chrome",reality_public_key:"jNXHt1yRo0vDuchQlIP6Z0ZvjT3KtzVI-T4E7RoLJS0",reality_short_id:"6ba85179e30d4fc2"}}'
TJ='.proxy={type:"trojan",server:"t.example.com",port:443,password:"pw",transport:{type:"ws",path:"/ws",host:"cdn.example.com"}}'
SS='.proxy={type:"shadowsocks",server:"203.0.113.9",port:8388,method:"2022-blake3-aes-128-gcm",password:"AAAAAAAAAAAAAAAAAAAAAA=="}'
HY='.proxy={type:"hysteria2",server:"h.example.com",port:443,password:"pw",obfs_password:"ob",tls:{insecure:true}}'
AT='.proxy={type:"anytls",server:"a.example.com",port:443,password:"pw"}'
VG='.proxy={type:"vless",server:"g.example.com",port:443,uuid:"0b7c3c5e-1111-4222-8333-123456789abc",tls:{alpn:["h2"]},transport:{type:"grpc",service_name:"grpc"}}'
check "VLESS Reality Vision: uTLS и reality" \
  '[ "$(jq "$VL" "$EX" | render | jq -c ".outbounds[0] | [.type, .flow, .tls.utls.fingerprint, .tls.reality.short_id, .tls.server_name]")" = "[\"vless\",\"xtls-rprx-vision\",\"chrome\",\"6ba85179e30d4fc2\",\"www.microsoft.com\"]" ]'
check "Trojan по ws: TLS обязателен, Host в заголовке" \
  '[ "$(jq "$TJ" "$EX" | render | jq -c ".outbounds[0] | [.tls.enabled, .tls.server_name, .transport.headers.Host]")" = "[true,\"t.example.com\",\"cdn.example.com\"]" ]'
check "Shadowsocks-2022" '[ "$(jq "$SS" "$EX" | render | jq -r ".outbounds[0].method")" = 2022-blake3-aes-128-gcm ]'
check "Hysteria2 с obfs" '[ "$(jq "$HY" "$EX" | render | jq -c ".outbounds[0] | [.obfs.type, .tls.insecure]")" = "[\"salamander\",true]" ]'
check "AnyTLS" '[ "$(jq "$AT" "$EX" | render | jq -r ".outbounds[0].tls.server_name")" = a.example.com ]'
check "VLESS gRPC" '[ "$(jq "$VG" "$EX" | render | jq -r ".outbounds[0].transport.service_name")" = grpc ]'
for bad in '.proxy.uuid="x"' '.proxy.flow="xtls-rprx-direct"' '.proxy.transport={type:"ws"}' \
           '.proxy.transport={type:"xhttp"}' '.proxy.tls.server_name="a b"' '.proxy.tls.fingerprint="opera"' \
           '.proxy.tls.reality_public_key="ключ"' '.proxy.tls.reality_short_id="zz"'; do
  check "VLESS: отклоняется $bad" '! jq "$VL | $bad" "$EX" | render >/dev/null 2>&1'
done
check "Shadowsocks: неизвестный метод отклоняется" '! jq "$SS | .proxy.method=\"rc4-md5\"" "$EX" | render >/dev/null 2>&1'
check "Trojan без пароля отклоняется" '! jq "$TJ | .proxy.password=\"\"" "$EX" | render >/dev/null 2>&1'
check "путь с пробелом отклоняется" '! jq "$TJ | .proxy.transport.path=\"/a b\"" "$EX" | render >/dev/null 2>&1'
check "SOCKS5 с TLS отклоняется" '! jq ".proxy.tls={}" "$EX" | render >/dev/null 2>&1'
check "неизвестный тип отклоняется" '! jq ".proxy.type=\"wireguard\"" "$EX" | render >/dev/null 2>&1'
if [ -n "${SINGBOX:-}" ]; then
  for v in VL TJ SS HY AT VG; do
    check "sing-box check: $v" 'jq "${!v}" "$EX" | render > "$T/rp.json" && "$SINGBOX" check -c "$T/rp.json"'
  done
fi
check "geosite: rule-set подключён и указывает на файл ядра" \
  '[ "$(jq -r ".route.rule_set[0].path" "$T/r1.json")" = "$CORE/geosite-anthropic.srs" ]'
check "geosite: TCP через прокси, UDP отклоняется" \
  '[ "$(jq -c "[.route.rules[] | select(.rule_set == [\"geosite-anthropic\"]) | .action] " "$T/r1.json")" = "[\"reject\",\"route\"]" ]'
check "geosite: DNS этих доменов — через прокси" \
  '[ "$(jq -r ".dns.rules[] | select(.rule_set == [\"geosite-anthropic\"]) | .server" "$T/r1.json")" = remote ]'
check "geosite: правило Anthropic раньше «напрямую»" \
  '[ "$(jq ".direct_domains=[\"claude.ai\"]" "$EX" | render | jq "[.route.rules[] | (.rule_set // .domain_suffix // [] | tostring)] | (index(\"[\\\"geosite-anthropic\\\"]\") < index(\"[\\\"claude.ai\\\"]\"))")" = true ]'
check "без секрета статистика выключена" '[ "$(jq -c .experimental "$T/r1.json")" = "{}" ]'
check "с секретом — Clash API только на 127.0.0.1" \
  '[ "$(render --arg api_secret 0123456789abcdef0123456789abcdef "$EX" | jq -r .experimental.clash_api.external_controller)" = 127.0.0.1:20808 ]'
check "кривой секрет отклоняется" '! render --arg api_secret "x\" y" "$EX" >/dev/null 2>&1'
if [ -n "${SINGBOX:-}" ]; then
  check "sing-box check: со статистикой" 'render --arg api_secret 0123456789abcdef0123456789abcdef "$EX" > "$T/r3.json" && "$SINGBOX" check -c "$T/r3.json"'
fi
check "терминал выключен — вход term-in закрыт" \
  '[ "$(jq ".apps.terminal=false" "$EX" | render | jq -r ".route.rules[0].action")" = reject ]'
if [ -n "${SINGBOX:-}" ]; then
  check "sing-box check: основной" '"$SINGBOX" check -c "$T/r1.json"'
fi

# ------------------------------------------------------------------ apply
section "apply: конфиг"
cp "$EX" "$SETTINGS"
touch "$D/config.main.json" "$D/config.backup.json" "$D/proxy.active"
check "apply" 'ctl apply >/dev/null 2>&1'
check "рабочий конфиг только для root (600)" '[ "$(stat -f %Lp "$D/config.json" 2>/dev/null || stat -c %a "$D/config.json")" = 600 ]'
check "остатки запасного прокси удалены" '[ ! -e "$D/config.main.json" ] && [ ! -e "$D/config.backup.json" ] && [ ! -e "$D/proxy.active" ]'
jq '.proxy.username="bk" | .proxy.password="p\"a\\\\ s"' "$EX" > "$SETTINGS"
check "apply с логином и паролем" 'ctl apply >/dev/null 2>&1'
jq '.exit_check=false' "$SETTINGS" > "$T/s.json" && cp "$T/s.json" "$SETTINGS"
ctl apply >/dev/null 2>&1
check "exit_check=false → exit.off" '[ -e "$D/exit.off" ]'
jq 'del(.exit_check)' "$SETTINGS" > "$T/s.json" && cp "$T/s.json" "$SETTINGS"
ctl apply >/dev/null 2>&1
check "проверка IP снова включена" '[ ! -e "$D/exit.off" ]'

# ------------------------------------------------------------------ туннель и kill switch
section "служба: туннель, kill switch, другой VPN"
ctl watch >/dev/null
clear_events
check "start" 'ctl start >/dev/null 2>&1'
check "событие «туннель включён»" '[ "$(last_kinds 1)" = tunnel_on ]'
ctl watch >/dev/null
clear_events
rm -f "$T/st.tun"; ctl watch >/dev/null; ctl watch >/dev/null
check "туннель упал — одно событие" '[ "$(kinds)" = "tunnel_down " ]'
touch "$T/st.tun"; ctl watch >/dev/null
check "туннель поднялся" '[ "$(last_kinds 1)" = tunnel_up ]'
check "в событии есть длительность перерыва" 'jq -r "select(.kind==\"tunnel_up\").msg" "$D/events.log" | grep -q "перерыв"'
clear_events
echo 555 > "$T/st.pid"; ctl watch >/dev/null
check "sing-box перезапустился" '[ "$(kinds)" = "singbox_restart " ]'
clear_events
rm -f "$T/st.en"; ctl watch >/dev/null
check "pf выключили — восстановлен и записано" '[ "$(kinds)" = "ks_pf " ] && [ -e "$T/st.en" ]'
clear_events
rm -f "$T/st.rules"; ctl watch >/dev/null
check "правило пропало — восстановлено" '[ "$(kinds)" = "ks_rules " ] && [ -e "$T/st.rules" ]'
clear_events
ctl killswitch-off >/dev/null; ctl watch >/dev/null
check "kill switch выключен: правило снято" '[ ! -e "$T/st.rules" ] && [ -e "$D/ks.off" ]'
check "служба его не возвращает" 'ctl watch >/dev/null; [ ! -e "$T/st.rules" ]'
check "status: wanted=false" '[ "$(ctl status | jq .killswitch.wanted)" = false ]'
ctl killswitch-on >/dev/null
check "kill switch включён: правило на месте" '[ -e "$T/st.rules" ] && [ ! -e "$D/ks.off" ]'
check "события ks_off и ks_on" '[ "$(kinds)" = "ks_off ks_on " ]'
clear_events
sed -i.bak 's/^BOOT=.*/BOOT=1/' "$D/health"; rm -f "$T/st.en" "$T/st.rules"; ctl watch >/dev/null
check "перезагрузка: «Mac перезагружен» без ложной тревоги про pf" '[ "$(kinds)" = "boot " ]'

# ------------------------------------------------------------------ прокси
section "служба: проверка прокси"
ctl stop >/dev/null; ctl start >/dev/null 2>&1; ctl watch >/dev/null
clear_events
ctl watch >/dev/null
check "прокси в порядке — тишина" '[ -z "$(kinds)" ]'
check "IP выхода записан" '[ "$(jq -r .ip "$D/exit.json")" = 203.0.113.10 ] && [ "$(jq -r .country "$D/exit.json")" = NL ]'
check "exit.json только для root" '[ "$(stat -f %Lp "$D/exit.json" 2>/dev/null || stat -c %a "$D/exit.json")" = 600 ]'
check "логин и пароль дошли до curl без искажений" '[ "$(jq -r . "$T/curl.user")" = "bk:p\"a\\\\ s" ]'
check "status: IP выхода, полей запасного прокси нет" \
  '[ "$(ctl status | jq -r ".exit.ip + \" \" + ((has(\"proxy_active\") or has(\"has_backup\")) | tostring)")" = "203.0.113.10 false" ]'
cp "$D/config.json" "$T/config.before"
touch "$T/st.down.203.0.113.10"
ctl watch >/dev/null
check "один провал — ещё не событие" '[ -z "$(kinds)" ]'
ctl watch >/dev/null
check "второй провал — одно событие, никуда не переключаемся" \
  '[ "$(kinds)" = "proxy_down " ] && cmp -s "$D/config.json" "$T/config.before" && [ "$(ctl status | jq -r .proxy_state)" = bad ]'
ctl watch >/dev/null
check "без повторов" '[ "$(kinds)" = "proxy_down " ]'
rm -f "$T/st.down.203.0.113.10"
clear_events
ctl watch >/dev/null
check "прокси снова отвечает" '[ "$(kinds)" = "proxy_ok " ]'
check "команды proxy-use больше нет" '! ctl proxy-use main >/dev/null 2>&1'
echo DE > "$T/st.cc.198.51.100.20"
jq '.proxy.username="bk" | .proxy.password="p\"a\\\\ s" | .proxy.server="198.51.100.20"' "$EX" > "$SETTINGS"
ctl apply >/dev/null 2>&1; clear_events; ctl proxy-check >/dev/null
check "сменили прокси, другая страна выхода — сбой" 'jq -r "select(.kind==\"exit_country\").lvl" "$D/events.log" | grep -qx bad'
rm -f "$T/st.cc.198.51.100.20"
check "proxy-check отвечает JSON" '[ "$(ctl proxy-check | jq -r .probe | cut -d" " -f1)" = ok ]'
printf '{"ip":"203.0.113.10","country":"N\\u0007L","city":"%s","org":"x\\u0000y"}' "$(printf 'a%.0s' $(seq 1 200))" > "$T/st.ipinfo"
ctl proxy-check >/dev/null
check "ответ сервиса IP очищается" \
  '[ "$(jq -r .country "$D/exit.json")" = "" ] && [ "$(jq -r .city "$D/exit.json" | wc -c | tr -d " ")" -le 81 ] && [ "$(jq -r .org "$D/exit.json")" = xy ]'
printf '{"ip":"1.2.3.4; rm -rf /","country":"NL"}' > "$T/st.ipinfo"
cp "$D/exit.json" "$T/exit.before"
ctl proxy-check >/dev/null
check "кривой IP не принимается" 'cmp -s "$D/exit.json" "$T/exit.before"'
rm -f "$T/st.ipinfo"
cp "$EX" "$SETTINGS"; ctl apply >/dev/null 2>&1
clear_events
ctl stop >/dev/null
touch "$T/st.down.203.0.113.10"; ctl watch >/dev/null; ctl watch >/dev/null
check "туннель выключен — прокси не проверяется" '[ "$(kinds)" = "tunnel_off " ]'
rm -f "$T/st.down.203.0.113.10"

# ------------------------------------------------------------------ статистика
section "статистика трафика"
cp "$EX" "$SETTINGS"; ctl apply >/dev/null 2>&1
check "секрет API создан, только для root" '[ "$(stat -f %Lp "$D/api.secret" 2>/dev/null || stat -c %a "$D/api.secret")" = 600 ] && grep -qE "^[0-9a-f]{32}$" "$D/api.secret"'
check "секрет попал в конфиг" '[ "$(jq -r .experimental.clash_api.secret "$D/config.json")" = "$(cat "$D/api.secret")" ]'
old_secret="$(cat "$D/api.secret")"; ctl apply >/dev/null 2>&1
check "повторный apply секрет не меняет" '[ "$(cat "$D/api.secret")" = "$old_secret" ]'
check "туннель выключен — stats: null" '[ "$(ctl status | jq -c .stats)" = null ]'
ctl start >/dev/null 2>&1
printf '{"uploadTotal":1000,"downloadTotal":5000,"connections":[{"id":"a1","upload":300,"download":4000,"chains":["proxy"]},{"id":"b2","upload":"x","download":-5,"chains":["direct"]}]}' > "$T/st.clash"
check "stats: итоги и соединения, мусор обнулён" \
  '[ "$(ctl status | jq -c "[.stats.up, .stats.down, (.stats.conns|map([.u,.d,.p]))]")" = "[1000,5000,[[300,4000,true],[0,0,false]]]" ]'
check "stats: время включения туннеля" '[ "$(ctl status | jq .stats.started)" -gt 0 ]'
printf 'not json' > "$T/st.clash"
check "API ответил мусором — null" '[ "$(ctl status | jq -c .stats)" = null ]'
rm -f "$T/st.clash"
ctl stop >/dev/null

# ------------------------------------------------------------------ VLESS и прочие: временный sing-box
section "проверки через временный sing-box (VLESS и т. п.)"
VLIP="$VL | .proxy.server=\"198.51.100.30\""   # ipinfo-заглушка отвечает адресом сервера — нужен IP
jq "$VLIP" "$EX" > "$SETTINGS"; ctl apply >/dev/null 2>&1; ctl start >/dev/null 2>&1
rm -f "$T/box.runs" "$D/exit.json"; clear_events
ctl proxy-check >/dev/null
check "проверка прокси идёт через sing-box: сервер VLESS, вход 127.0.0.1 с паролем" \
  '[ "$(cat "$T/st.box.server")" = 198.51.100.30 ] && [ "$(cat "$T/st.box.in")" = "127.0.0.1 lumen" ]'
check "один sing-box на всю команду (проверка + IP выхода)" '[ "$(wc -l < "$T/box.runs" | tr -d " ")" = 1 ] && [ "$(jq -r .ip "$D/exit.json")" = 198.51.100.30 ]'
sleep 0.3
check "после команды sing-box остановлен, каталог удалён" \
  '! pgrep -f lumen-box-mock >/dev/null && ! ls -d "${TMPDIR:-/tmp}"/lumen-box.* >/dev/null 2>&1'
touch "$T/st.down.198.51.100.30"; clear_events; ctl watch >/dev/null; ctl watch >/dev/null
check "сервер VLESS лежит — событие proxy_down" '[ "$(kinds)" = "proxy_down " ]'
rm -f "$T/st.down.198.51.100.30"
touch "$T/st.box.fail"
check "sing-box не запустился — понятная причина" '[ "$(ctl proxy-check | jq -r .probe)" = "fail sing-box не принял настройки сервера" ]'
rm -f "$T/st.box.fail"
ctl stop >/dev/null
check "туннель выключен — проверка всё равно работает" '[ "$(ctl proxy-check | jq -r .probe | cut -d" " -f1)" = ok ]'
check "proxy-test без root: черновик VLESS проверяется, 3 замера" \
  '[ "$(jq "$VL" "$EX" | bash "$T/ctl.root" proxy-test 3 | jq -c "[.ok, (.ms | length)]")" = "[true,3]" ]'
check "proxy-test: кривые настройки — причина из render.jq" \
  'jq "$VL | .proxy.uuid=\"x\"" "$EX" | bash "$T/ctl.root" proxy-test | jq -r .error | grep -q "proxy.uuid"'
touch "$T/st.down.vpn.example.com"
check "proxy-test: сервер лежит — ok=false" '[ "$(jq "$VL" "$EX" | bash "$T/ctl.root" proxy-test | jq .ok)" = false ]'
rm -f "$T/st.down.vpn.example.com"
check "proxy-test: SOCKS5 тоже проверяется (без sing-box)" '[ "$(bash "$T/ctl.root" proxy-test < "$EX" | jq .ok)" = true ]'
sleep 0.3
check "после proxy-test ничего не осталось" '! pgrep -f lumen-box-mock >/dev/null && ! ls "${TMPDIR:-/tmp}"/lumen-box.* >/dev/null 2>&1'
cp "$EX" "$SETTINGS"; ctl apply >/dev/null 2>&1

# ------------------------------------------------------------------ репутация IP
section "служба: репутация IP выхода"
cp "$EX" "$SETTINGS"; ctl apply >/dev/null 2>&1
ctl start >/dev/null 2>&1; ctl watch >/dev/null
touch "$T/st.trust_on"
pc() { printf '{"status":"ok","%s":{"proxy":"%s","type":"%s","risk":%s,"provider":"Test ISP","asn":"AS64500","isocode":"NL"}}' "$1" "$2" "$3" "$4" > "$T/st.pc"; }
ia() { printf '{"status":"success","countryCode":"NL","isp":"Test ISP","as":"AS64500 Test","mobile":%s,"proxy":%s,"hosting":%s}' "$1" "$2" "$3" > "$T/st.ia"; }
pc 203.0.113.10 no Residential 5; ia false false false
clear_events
check "чистый жилой адрес: 95, все три источника" \
  '[ "$(ctl ip-check | jq -r "\"\(.score) \(.verdict) \(.type) \(.seen_by_claude) \(.sources|length)\"")" = "95 clean residential true 3" ]'
check "событие с оценкой (info)" '[ "$(kinds)" = "ip_trust " ] && [ "$(jq -r .lvl "$D/events.log")" = info ]'
clear_events
ctl watch >/dev/null
check "тот же IP — повторно сама не проверяет" '[ -z "$(kinds)" ]'
pc 203.0.113.10 yes Hosting 66; ia false true true
check "хостинг + прокси у обоих источников — 0, плохая" '[ "$(ctl ip-check | jq -r "\"\(.score) \(.verdict) \(.hosting)\"")" = "0 bad true" ]'
check "событие «плохая» (bad)" '[ "$(jq -r .lvl "$D/events.log" | tail -1)" = bad ]'
pc 203.0.113.10 no Residential 5; ia false false false
clear_events; ctl ip-check >/dev/null
check "снова в норме — событие ok" '[ "$(jq -r .lvl "$D/events.log")" = ok ]'
pc 203.0.113.10 no Wireless 20; ia true false false
check "мобильный адрес" '[ "$(ctl ip-check | jq -r "\"\(.type) \(.score)\"")" = "mobile 80" ]'
printf 'ip=203.0.113.10\nloc=RU\n' > "$T/st.trace"
check "страна, где Claude недоступен — 0" '[ "$(ctl ip-check | jq -r "\"\(.score) \(.restricted) \(.country)\"")" = "0 true RU" ]'
rm -f "$T/st.trace"; touch "$T/st.trace_fail"
check "claude.ai не ответил — IP из exit.json, без отметки «видит Claude»" \
  '[ "$(ctl ip-check | jq -r "\"\(.ip) \(.seen_by_claude)\"")" = "203.0.113.10 false" ]'
rm -f "$T/st.trace_fail"
printf 'ip=1.2.3.4; rm -rf /\nloc=N\n' > "$T/st.trace"
check "кривой ответ claude.ai не принимается" '[ "$(ctl ip-check | jq -r "\"\(.ip) \(.seen_by_claude)\"")" = "203.0.113.10 false" ]'
rm -f "$T/st.trace"
printf '{"status":"ok","203.0.113.10":{"proxy":"maybe","type":"Res\\u0007idential","risk":"999","provider":"%s","asn":"AS1; rm -rf /"}}' "$(printf 'p%.0s' $(seq 1 200))" > "$T/st.pc"
ia false false false
check "мусор от proxycheck очищается" '[ "$(ctl ip-check | jq -c "[.risk, .proxy_proxycheck, .asn, (.provider|length), .type]")" = "[null,null,\"\",80,\"residential\"]" ]'
check "без риска — оценка по ip-api (100−30)" '[ "$(ctl ip-check | jq .score)" = 70 ]'
printf 'garbage' > "$T/st.pc"; printf 'garbage' > "$T/st.ia"
check "оба сервиса молчат — оценки нет" '[ "$(ctl ip-check | jq -r "\"\(.score) \(.verdict)\"")" = "null unknown" ]'
check "status отдаёт репутацию" '[ "$(ctl status | jq -r .trust.verdict)" = unknown ]'
check "iptrust.json только для root" '[ "$(stat -f %Lp "$D/iptrust.json" 2>/dev/null || stat -c %a "$D/iptrust.json")" = 600 ]'
pc 198.51.100.20 no Business 10; ia false false false
clear_events
jq '.proxy.server="198.51.100.20"' "$EX" > "$SETTINGS"; ctl apply >/dev/null 2>&1; ctl watch >/dev/null
check "сменился IP выхода — служба репутацию сама не проверяет" \
  '[ "$(jq -r .ip "$D/iptrust.json")" = 203.0.113.10 ] && ! grep -q ip_trust "$D/events.log"'
ctl stop >/dev/null
check "туннель выключен — проверка по кнопке всё равно идёт через прокси" \
  '[ "$(ctl ip-check | jq -r "\"\(.ip) \(.score)\"")" = "198.51.100.20 90" ]'

section "проверка IP без прокси (ip-check-direct)"
[ "$(id -u)" -ne 0 ] || echo "  (тесты запущены от root — проверка «без root» пропущена)"
if [ "$(id -u)" -ne 0 ]; then
  check "без root остальные команды не работают" '! bash "$T/ctl.root" status >/dev/null 2>&1'
fi
cp "$D/iptrust.json" "$T/trust.before"; clear_events; rm -f "$T/curl.direct"
printf '{"status":"success","query":"192.0.2.33","countryCode":"RU","isp":"Home ISP","as":"AS64501 Home","mobile":false,"proxy":false,"hosting":false}' > "$T/st.ia"
pc 192.0.2.33 no Residential 3
out_direct="$(bash "$T/ctl.root" ip-check-direct 2>/dev/null)"
check "без root и без прокси: IP из ip-api, via=direct, claude.ai не спрашивали" \
  '[ "$(printf "%s" "$out_direct" | jq -r "\"\(.ip) \(.via) \(.seen_by_claude) \(.country) \(.restricted) \(.score)\"")" = "192.0.2.33 direct false NL false 97" ]'
check "все запросы — напрямую, к claude.ai и Anthropic ни одного" \
  '[ "$(wc -l < "$T/curl.direct" | tr -d " ")" = 2 ] && ! grep -qE "claude|anthropic" "$T/curl.direct"'
check "ничего не записано: ни iptrust.json, ни журнал" 'cmp -s "$D/iptrust.json" "$T/trust.before" && [ -z "$(kinds)" ]'
printf '{"status":"success","query":"12345","countryCode":"NL"}' > "$T/st.ia"
check "ip-api вернул не IP — ошибка" '! ctl ip-check-direct >/dev/null 2>&1'
printf '{"status":"success","query":"1.2.3.4; rm -rf /"}' > "$T/st.ia"
check "IP с мусором — ошибка" '! ctl ip-check-direct >/dev/null 2>&1'
printf 'garbage' > "$T/st.ia"
check "ip-api молчит — ошибка" '! ctl ip-check-direct >/dev/null 2>&1'
rm -f "$T/st.trust_on" "$T/curl.direct"
cp "$EX" "$SETTINGS"; ctl apply >/dev/null 2>&1

# ------------------------------------------------------------------ применение без обрыва
section "apply: туннель перезапускается, только когда нужно"
cp "$EX" "$SETTINGS"; ctl apply >/dev/null 2>&1; ctl start >/dev/null 2>&1
pid0="$(cat "$T/st.pid")"
check "те же настройки — туннель не трогаем" \
  '[ "$(ctl apply | jq -c "[.restarted, .pending]")" = "[false,false]" ] && [ "$(cat "$T/st.pid")" = "$pid0" ]'
jq '.exit_check=false' "$EX" > "$SETTINGS"
check "только проверка IP (--defer) — применено сразу, без перезапуска" \
  '[ "$(ctl apply --defer | jq -c "[.applied, .pending]")" = "[true,false]" ] && [ -e "$D/exit.off" ] && [ "$(cat "$T/st.pid")" = "$pid0" ]'
jq '.direct_domains=["intra.example.org"]' "$EX" > "$SETTINGS"
cp "$D/config.json" "$T/config.before"
check "маршруты изменились (--defer) — конфиг ждёт, туннель не тронут" \
  '[ "$(ctl apply --defer | jq .pending)" = true ] && cmp -s "$D/config.json" "$T/config.before" && [ "$(cat "$T/st.pid")" = "$pid0" ]'
check "status: pending" '[ "$(ctl status | jq .pending)" = true ]'
check "проверка IP снова включена и без перезапуска" '[ ! -e "$D/exit.off" ]'
check "ctl apply — перезапуск, ожидание снято" \
  '[ "$(ctl apply | jq -c "[.restarted, .pending]")" = "[true,false]" ] && [ "$(cat "$T/st.pid")" != "$pid0" ] && [ ! -e "$D/config.pending.json" ] && grep -q intra.example.org "$D/config.json"'
cp "$EX" "$SETTINGS"; ctl apply --defer >/dev/null
check "отложено снова" '[ -e "$D/config.pending.json" ]'
ctl stop >/dev/null
check "start подхватывает отложенный конфиг" \
  'ctl start >/dev/null 2>&1 && [ ! -e "$D/config.pending.json" ] && ! grep -q intra.example.org "$D/config.json"'
ctl stop >/dev/null
jq '.direct_domains=["intra.example.org"]' "$EX" > "$SETTINGS"
check "туннель выключен — --defer применяет сразу" \
  '[ "$(ctl apply --defer | jq -c "[.applied, .pending]")" = "[true,false]" ] && grep -q intra.example.org "$D/config.json"'
cp "$EX" "$SETTINGS"; ctl apply >/dev/null 2>&1

# ------------------------------------------------------------------ база доменов
section "служба: обновление базы доменов Anthropic"
cp "$EX" "$SETTINGS"; ctl apply >/dev/null 2>&1
ctl start >/dev/null 2>&1; ctl watch >/dev/null
before="$(cksum < "$D/geosite-anthropic.srs")"
clear_events
sed -i.bak 's/^GEO_AT=.*/GEO_AT=0/' "$D/health"; rm -f "$T/st.srs"; ctl watch >/dev/null
check "база не скачалась — файл прежний, тишина" '[ "$(cksum < "$D/geosite-anthropic.srs")" = "$before" ] && [ -z "$(kinds)" ]'
# make_srs <json>: база для «скачивания». С настоящим sing-box — настоящий .srs, иначе заглушка.
make_srs() {
  printf '%s' "$1" > "$T/st.decompile"
  if [ -n "${SINGBOX:-}" ]; then
    "$SINGBOX" rule-set compile "$T/st.decompile" -o "$T/st.srs"
  else
    printf 'SRS-%s' "$(printf '%s' "$1" | cksum | cut -d" " -f1)" > "$T/st.srs"
  fi
}
make_srs '{"version":1,"rules":[{"domain_suffix":["anthropic.com","example.org"]}]}'
sed -i.bak 's/^GEO_AT=.*/GEO_AT=0/' "$D/health"; ctl watch >/dev/null
check "в базе нет claude.ai — не ставим, предупреждение" '[ "$(cksum < "$D/geosite-anthropic.srs")" = "$before" ] && [ "$(kinds)" = "geosite_bad " ]'
clear_events
make_srs '{"version":1,"rules":[{"domain_suffix":["anthropic.com","claude.ai","claude.com"],"domain":"x.sentry.io"}]}'
sed -i.bak 's/^GEO_AT=.*/GEO_AT=0/' "$D/health"; ctl watch >/dev/null
check "хорошая база — поставлена" 'cmp -s "$D/geosite-anthropic.srs" "$T/st.srs" && [ "$(kinds)" = "geosite_updated " ]'
check "в событии число доменов" 'jq -r .msg "$D/events.log" | grep -q "4 доменов"'
clear_events
sed -i.bak 's/^GEO_AT=.*/GEO_AT=0/' "$D/health"; ctl watch >/dev/null
check "та же база ещё раз — без события" '[ -z "$(kinds)" ]'
ctl watch >/dev/null
check "раньше суток не скачиваем" '[ -z "$(kinds)" ]'
ctl stop >/dev/null

# ------------------------------------------------------------------ другой VPN, запуск
section "другой VPN"
clear_events
echo utun5 > "$T/st.egress"; ctl watch >/dev/null; ctl watch >/dev/null
check "появился другой VPN — одно событие" '[ "$(kinds)" = "other_vpn " ]'
check "start при другом VPN — отказ" '! ctl start >/dev/null 2>&1'
rm -f "$T/st.egress"; ctl watch >/dev/null
check "другой VPN выключен" '[ "$(last_kinds 1)" = other_vpn_gone ]'

# ------------------------------------------------------------------ журналы
section "журналы: права, обрезка, logs"
head -c 3000000 /dev/zero | tr '\0' 'a' | fold -w 99 > "$D/sing-box.log"; chmod 644 "$D/sing-box.log"
ctl watch >/dev/null
check "sing-box.log обрезан до 1 МБ" '[ "$(stat -f %z "$D/sing-box.log" 2>/dev/null || stat -c %s "$D/sing-box.log")" -le 1048576 ]'
check "sing-box.log только для root" '[ "$(stat -f %Lp "$D/sing-box.log" 2>/dev/null || stat -c %a "$D/sing-box.log")" = 600 ]'
check "events.log только для root" '[ "$(stat -f %Lp "$D/events.log" 2>/dev/null || stat -c %a "$D/events.log")" = 600 ]'
check "logs events — JSON по строке" 'ctl logs events | jq -e . >/dev/null'
check "logs неизвестное — ошибка" '! ctl logs nope >/dev/null 2>&1'
ctl logs clear
check "logs clear очищает" '[ ! -s "$D/events.log" ] && [ ! -s "$D/sing-box.log" ]'

printf '\nпройдено: %d, провалено: %d\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
