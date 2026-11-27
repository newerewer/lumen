# Строит конфиг sing-box из настроек пользователя.
# Вход (stdin): settings.json пользователя. Структуру конфига задаёт только этот
# файл (он принадлежит root); из настроек берутся лишь проверенные значения.
# Аргументы: --arg home <домашний каталог пользователя>, --argjson port <порт входа терминала>,
#            --arg which main|backup — какой прокси сделать выходом (по умолчанию основной),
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
def check_proxy($name):
  . as $p
  | if (type != "object") then fail("\($name): ожидается объект") else . end
  | if ($p.server | type) != "string" or ($p.server | test("^[A-Za-z0-9.:-]{1,253}$") | not)
      then fail("\($name).server: ожидается IP или имя хоста") else . end
  | if ($p.port | type) != "number" or $p.port != ($p.port | floor) or $p.port < 1 or $p.port > 65535
      then fail("\($name).port: ожидается число 1-65535") else . end
  | if (($p.type // "socks5") | IN("socks5", "http") | not)
      then fail("\($name).type: socks5 или http") else . end
  | if ($p.username // "" | str_ok | not) or ($p.password // "" | str_ok | not)
      then fail("\($name).username/password: строки без управляющих символов") else . end;

# Запасной прокси задан, если у него есть адрес.
def has_backup: ((.backup_proxy // {}) | type) == "object" and ((.backup_proxy // {}).server // "") != "";

def validate:
  ((.proxy // fail("нет блока proxy")) | check_proxy("proxy")) as $_
  | (if has_backup then (.backup_proxy | check_proxy("backup_proxy")) else . end) as $_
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

($ARGS.named.which // "main") as $which
| ($ARGS.named.data // "/Library/Application Support/Lumen") as $data
| ($ARGS.named.api_secret // "") as $api_secret
| if $api_secret != "" and ($api_secret | test("^[0-9a-f]{32}$") | not) then fail("api_secret: 32 шестнадцатеричных символа") else . end
| validate
| if $which == "backup" and (has_backup | not) then fail("запасной прокси не задан") else . end
| (if $which == "backup" then .backup_proxy else .proxy end) as $p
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
      # Выход в прокси: SOCKS5 или HTTP (CONNECT).
      ((if ($p.type // "socks5") == "socks5"
          then { type: "socks", tag: "proxy", version: "5", server: $p.server, server_port: $p.port }
          else { type: "http", tag: "proxy", server: $p.server, server_port: $p.port } end)
        + (if ($p.username // "") != "" then { username: $p.username, password: ($p.password // "") } else {} end)),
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
