# Строит конфиг sing-box из настроек пользователя.
# Вход (stdin): settings.json пользователя. Структуру конфига задаёт только этот
# файл (он принадлежит root); из настроек берутся лишь проверенные значения.
# Аргументы: --arg home <домашний каталог пользователя>, --argjson port <порт входа терминала>,
#            --arg data <каталог ядра> — где лежит geosite-anthropic.srs,
#            --arg api_secret <32 hex> — включить статистику (Clash API только на 127.0.0.1:20808, с секретом).

def fail(msg): error("settings: " + msg);

def anth_domains: [
  "anthropic.com", "claude.ai", "claude.com", "clau.de", "claudeusercontent.com",
  # сторонние сервисы, к которым ходят приложения Anthropic (телеметрия, флаги, антифрод)
  "o1158394.ingest.us.sentry.io", "http-intake.logs.us5.datadoghq.com", "cdn.growthbook.io",
  "sift.com", "siftscience.com", "hexagon-cdn.com", "hexagon-analytics.com"
];

# Общая база доменов Anthropic (geosite-anthropic из SagerNet/sing-geosite, источник — v2fly).
# Работает вместе с anth_domains: в ней больше доменов Anthropic, но нет GrowthBook, Sift и Hexagon.
# Файл лежит рядом с ядром, служба обновляет его раз в сутки через прокси; sing-box перечитывает его сам.
def geosite: "geosite-anthropic";

# https://platform.claude.com/docs/en/api/ip-addresses
def anth_ips: ["160.79.104.0/21", "153.61.208.0/20", "153.61.224.0/22", "2607:6bc0::/48"];

def private_nets: [
  "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "169.254.0.0/16", "100.64.0.0/10",
  "fc00::/7", "fe80::/10"
];

def re_escape: gsub("(?<c>[.^$*+?()\\[\\]{}|\\\\])"; "\\\(.c)");

def str_ok: type == "string" and (explode | all(. >= 32 and . != 127));

# --- проверка входа -------------------------------------------------------
def host_ok: type == "string" and test("^[A-Za-z0-9.:-]{1,253}$");
def secret_ok: str_ok and length <= 512;
def opt($k; cond; msg): if has($k) and .[$k] != null and ((.[$k] | cond) | not) then fail(msg) else . end;

def proxy_types: ["socks5", "http", "vless", "trojan", "shadowsocks", "hysteria2", "anytls"];
def ss_methods: [
  "2022-blake3-aes-128-gcm", "2022-blake3-aes-256-gcm", "2022-blake3-chacha20-poly1305",
  "aes-128-gcm", "aes-192-gcm", "aes-256-gcm", "chacha20-ietf-poly1305", "xchacha20-ietf-poly1305"
];
def utls_fingerprints: ["chrome", "firefox", "edge", "safari", "360", "qq", "ios", "android", "random", "randomized"];

def check_tls($name):
  if . == null then . elif type != "object" then fail("\($name).tls: ожидается объект") else
    opt("server_name"; host_ok; "\($name).tls.server_name: имя хоста")
    | opt("insecure"; type == "boolean"; "\($name).tls.insecure: true/false")
    | opt("alpn"; type == "array" and length <= 3 and all(IN("h2", "http/1.1", "h3")); "\($name).tls.alpn: h2, http/1.1, h3")
    | opt("fingerprint"; IN(utls_fingerprints[]); "\($name).tls.fingerprint: chrome, firefox, safari…")
    | opt("reality_public_key"; type == "string" and test("^[A-Za-z0-9_-]{42,44}$"); "\($name).tls.reality_public_key: ключ base64url")
    | opt("reality_short_id"; type == "string" and test("^[0-9a-fA-F]{0,16}$"); "\($name).tls.reality_short_id: до 16 hex")
  end;

def check_transport($name):
  if . == null then . elif type != "object" then fail("\($name).transport: ожидается объект") else
    if (.type | IN("ws", "grpc", "http", "httpupgrade") | not)
      then fail("\($name).transport.type: ws, grpc, http или httpupgrade") else . end
    | opt("path"; type == "string" and test("^/[!-~]{0,255}$"); "\($name).transport.path: путь от /")
    | opt("host"; host_ok; "\($name).transport.host: имя хоста")
    | opt("service_name"; type == "string" and test("^[A-Za-z0-9._/-]{1,128}$"); "\($name).transport.service_name")
  end;

def check_proxy($name):
  . as $p
  | if (type != "object") then fail("\($name): ожидается объект") else . end
  | (($p.type // "socks5")) as $t
  | if ($t | IN(proxy_types[]) | not)
      then fail("\($name).type: " + (proxy_types | join(", "))) else . end
  | if ($p.server | host_ok | not) then fail("\($name).server: ожидается IP или имя хоста") else . end
  | if ($p.port | type) != "number" or $p.port != ($p.port | floor) or $p.port < 1 or $p.port > 65535
      then fail("\($name).port: ожидается число 1-65535") else . end
  | if ($p.username // "" | secret_ok | not) or ($p.password // "" | secret_ok | not)
      then fail("\($name).username/password: строки без управляющих символов") else . end
  | ($p.tls | check_tls($name)) as $_
  | ($p.transport | check_transport($name)) as $_
  | if $t == "vless" then
      (if ($p.uuid | type) != "string" or ($p.uuid | test("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$") | not)
         then fail("\($name).uuid: UUID") else . end)
      | (if ($p.flow // "") | IN("", "xtls-rprx-vision") | not then fail("\($name).flow: пусто или xtls-rprx-vision") else . end)
      | (if ($p.tls.reality_public_key // "") != "" and ($p.transport != null)
           then fail("\($name): Reality работает только без транспорта (tcp)") else . end)
    elif $t == "shadowsocks" then
      (if ($p.method // "") | IN(ss_methods[]) | not then fail("\($name).method: " + (ss_methods | join(", "))) else . end)
      | (if ($p.password // "") == "" then fail("\($name).password: нужен пароль") else . end)
      | (if $p.tls != null or $p.transport != null then fail("\($name): у Shadowsocks нет TLS и транспорта") else . end)
    elif $t == "trojan" or $t == "hysteria2" or $t == "anytls" then
      (if ($p.password // "") == "" then fail("\($name).password: нужен пароль") else . end)
      | (if $t != "trojan" and $p.transport != null then fail("\($name): у \($t) нет транспорта") else . end)
      | (if $t == "hysteria2" then opt("obfs_password"; secret_ok and length > 0; "\($name).obfs_password") else . end)
    else
      (if $p.tls != null or $p.transport != null then fail("\($name): у SOCKS5/HTTP нет TLS и транспорта") else . end)
    end;

# --- выход в прокси --------------------------------------------------------
# tls в настройках есть — TLS включён. Reality требует uTLS; у trojan, hysteria2, anytls TLS обязателен.
def tls_out($p; $required):
  ($p.tls // (if $required then {} else null end)) as $t
  | if $t == null then {} else
      { tls: (
          { enabled: true, server_name: ($t.server_name // $p.server) }
          + (if $t.insecure == true then { insecure: true } else {} end)
          + (if ($t.alpn // []) | length > 0 then { alpn: $t.alpn } else {} end)
          + (if ($t.fingerprint // "") != "" or ($t.reality_public_key // "") != ""
               then { utls: { enabled: true, fingerprint: ($t.fingerprint // "chrome") } } else {} end)
          + (if ($t.reality_public_key // "") != ""
               then { reality: { enabled: true, public_key: $t.reality_public_key, short_id: ($t.reality_short_id // "") } }
               else {} end)
        ) }
    end;

def transport_out($p):
  ($p.transport) as $tr
  | if $tr == null then {}
    elif $tr.type == "ws" then
      { transport: ({ type: "ws", path: ($tr.path // "/") }
                    + (if ($tr.host // "") != "" then { headers: { Host: $tr.host } } else {} end)) }
    elif $tr.type == "grpc" then { transport: { type: "grpc", service_name: ($tr.service_name // "") } }
    elif $tr.type == "http" then
      { transport: ({ type: "http", path: ($tr.path // "/") }
                    + (if ($tr.host // "") != "" then { host: [$tr.host] } else {} end)) }
    else
      { transport: ({ type: "httpupgrade", path: ($tr.path // "/") }
                    + (if ($tr.host // "") != "" then { host: $tr.host } else {} end)) }
    end;

def proxy_outbound($p):
  ($p.type // "socks5") as $t
  | { tag: "proxy", server: $p.server, server_port: $p.port }
  + if $t == "socks5" then
      { type: "socks", version: "5" }
      + (if ($p.username // "") != "" then { username: $p.username, password: ($p.password // "") } else {} end)
    elif $t == "http" then
      { type: "http" }
      + (if ($p.username // "") != "" then { username: $p.username, password: ($p.password // "") } else {} end)
    elif $t == "vless" then
      { type: "vless", uuid: $p.uuid, packet_encoding: "xudp" }
      + (if ($p.flow // "") != "" then { flow: $p.flow } else {} end)
      + tls_out($p; false) + transport_out($p)
    elif $t == "trojan" then
      { type: "trojan", password: $p.password } + tls_out($p; true) + transport_out($p)
    elif $t == "shadowsocks" then
      { type: "shadowsocks", method: $p.method, password: $p.password }
    elif $t == "hysteria2" then
      { type: "hysteria2", password: $p.password }
      + (if ($p.obfs_password // "") != "" then { obfs: { type: "salamander", password: $p.obfs_password } } else {} end)
      + tls_out($p; true)
    else
      { type: "anytls", password: $p.password } + tls_out($p; true)
    end;

def validate:
  ((.proxy // fail("нет блока proxy")) | check_proxy("proxy")) as $_
  | if (.apps // {} | type) != "object" or ((.apps // {}) | [.[]] | all(type == "boolean") | not)
      then fail("apps: ожидается объект с true/false") else . end
  | if ((.extra_process_paths // []) | type) != "array"
       or ((.extra_process_paths // []) | all(str_ok and length > 1 and startswith("/")) | not)
      then fail("extra_process_paths: абсолютные пути") else . end
  | if ((.direct_domains // []) | type) != "array"
       or ((.direct_domains // []) | all(type == "string" and test("^[A-Za-z0-9.-]{1,253}$")) | not)
      then fail("direct_domains: имена доменов") else . end
  | if ((.exclude_addresses // []) | type) != "array"
       or ((.exclude_addresses // []) | all(type == "string" and test("^[0-9A-Fa-f.:]{2,39}/[0-9]{1,3}$")) | not)
      then fail("exclude_addresses: CIDR, например 203.0.113.5/32") else . end;

# --- правила по приложениям ----------------------------------------------
def app_regexes($home):
  ($home | re_escape) as $h
  | (.apps // {}) as $a
  | [
      (if $a.vscode then
         "^/Applications/Visual Studio Code\\.app/",
         "^\($h)/Applications/Visual Studio Code\\.app/",
         "^\($h)/\\.vscode/extensions/"
       else empty end),
      (if $a.claude_code_vscode then "^\($h)/\\.vscode/extensions/anthropic\\.claude-code-" else empty end),
      (if $a.claude_desktop then
         "^/Applications/Claude\\.app/",
         "^\($h)/Applications/Claude\\.app/",
         "^\($h)/Library/Application Support/Claude/claude-code-vm/"
       else empty end),
      (if $a.claude_code_cli then "^\($h)/\\.local/share/claude/" else empty end),
      (if $a.terminal then "^/System/Applications/Utilities/Terminal\\.app/" else empty end),
      ((.extra_process_paths // [])[] | "^" + re_escape)
    ]
  | unique;

($ARGS.named.data // "/Library/Application Support/Lumen") as $data
| ($ARGS.named.api_secret // "") as $api_secret
| if $api_secret != "" and ($api_secret | test("^[0-9a-f]{32}$") | not) then fail("api_secret: 32 шестнадцатеричных символа") else . end
| validate
| .proxy as $p
| app_regexes($home) as $apps
| (.direct_domains // []) as $direct
| {
    log: { level: "warn", timestamp: true },
    # Счётчики трафика для «Обзора»: только локально и только с секретом, который знает root.
    experimental: (if $api_secret != "" then
      { clash_api: { external_controller: "127.0.0.1:20808", secret: $api_secret } } else {} end),
    dns: {
      servers: [
        { type: "local", tag: "local" },
        { type: "https", tag: "remote", server: "1.1.1.1", detour: "proxy" }
      ],
      rules: [
        { domain_suffix: anth_domains, server: "remote" },
        { rule_set: [geosite], server: "remote" }
      ],
      final: "local"
    },
    inbounds: [
      {
        type: "tun", tag: "tun-in",
        interface_name: "utun199",
        address: ["172.19.0.1/30", "fdfe:dcba:9876::1/126"],
        auto_route: true,
        strict_route: true,
        stack: "mixed",
        # частные сети и то, что не должно попадать в туннель (например, сервер корпоративного IPSec)
        route_exclude_address: (private_nets + (.exclude_addresses // []))
      },
      { type: "mixed", tag: "term-in", listen: "127.0.0.1", listen_port: $port }
    ],
    outbounds: [
      # Выход в прокси: SOCKS5, HTTP (CONNECT), VLESS, Trojan, Shadowsocks, Hysteria2 или AnyTLS.
      proxy_outbound($p),
      { type: "direct", tag: "direct" }
    ],
    route: {
      auto_detect_interface: true,
      find_process: true,
      default_domain_resolver: "local",
      rules: (
        # Вход терминала закрыт целиком, если терминал выключен (иначе он был бы открытым прокси в локальную сеть).
        (if (.apps // {}).terminal then [] else [ { inbound: ["term-in"], action: "reject" } ] end)
        + [
          { action: "sniff" },
          # DNS, дошедший до туннеля, обрабатывает sing-box. Системный резолвер в локальной сети
          # в туннель не попадает: имена Anthropic он видит (сами соединения всё равно идут через прокси).
          { protocol: "dns", action: "hijack-dns" },
          { ip_is_private: true, action: "route", outbound: "direct" },
          # Anthropic: только через прокси. UDP (QUIC) отбиваем, чтобы клиент сразу ушёл на TCP.
          { network: "udp", domain_suffix: anth_domains, action: "reject" },
          { network: "udp", ip_cidr: anth_ips, action: "reject" },
          { network: "udp", rule_set: [geosite], action: "reject" },
          { domain_suffix: anth_domains, action: "route", outbound: "proxy" },
          { rule_set: [geosite], action: "route", outbound: "proxy" },
          { ip_cidr: anth_ips, action: "route", outbound: "proxy" }
        ]
        + (if ($direct | length) > 0
             then [ { domain_suffix: $direct, action: "route", outbound: "direct" } ] else [] end)
        + (if ($apps | length) > 0
             then [
               { network: "udp", port: 443, process_path_regex: $apps, action: "reject" },
               { process_path_regex: $apps, action: "route", outbound: "proxy" }
             ] else [] end)
        + (if (.apps // {}).terminal
             then [ { inbound: ["term-in"], action: "route", outbound: "proxy" } ] else [] end)
      ),
      rule_set: [
        { type: "local", tag: geosite, format: "binary", path: ($data + "/geosite-anthropic.srs") }
      ],
      final: "direct"
    }
  }
