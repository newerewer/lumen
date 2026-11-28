<div align="center">

<img src="docs/logo.png" width="112" alt="Lumen" />

# Lumen

**Claude, VS Code и терминал — через ваш прокси. Всё остальное — напрямую.**<br/>
И ни одного запроса к Anthropic с вашего настоящего IP, даже если прокси упал.

<p>
  <a href="https://github.com/newerewer/lumen/releases/latest"><img src="https://img.shields.io/github/v/release/newerewer/lumen?style=for-the-badge&label=%D0%B2%D0%B5%D1%80%D1%81%D0%B8%D1%8F&labelColor=11121a&color=907bf8" alt="Последняя версия" /></a>
  <img src="https://img.shields.io/badge/macOS%2014%2B%20%C2%B7%20Apple%20Silicon-1a1b24?style=for-the-badge&labelColor=11121a" alt="macOS 14+, Apple Silicon" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/MIT-1a1b24?style=for-the-badge&label=%D0%BB%D0%B8%D1%86%D0%B5%D0%BD%D0%B7%D0%B8%D1%8F&labelColor=11121a" alt="Лицензия MIT" /></a>
  <a href="https://github.com/newerewer/lumen/actions/workflows/build.yml"><img src="https://img.shields.io/github/actions/workflow/status/newerewer/lumen/build.yml?branch=main&style=for-the-badge&label=%D1%81%D0%B1%D0%BE%D1%80%D0%BA%D0%B0&labelColor=11121a" alt="Сборка" /></a>
</p>

[**Скачать**](https://github.com/newerewer/lumen/releases/latest) · [**Сайт и гайд**](https://newerewer.github.io/lumen/) · [Возможности](#возможности) · [Как это работает](#как-это-работает) · [Установка](#установка) · [Вопросы](#частые-вопросы) · [Для разработчиков](#для-разработчиков)

<br/>

<img src="docs/screenshots/overview.png" width="760" alt="Lumen — главный экран: туннель подключён" />

</div>

<br/>

<details>
<summary><b>🇬🇧 In English</b></summary>
<br/>

**Lumen** is a free, open-source **split-tunneling app for macOS**. It routes Claude Desktop, Claude Code
(CLI and the VS Code extension), VS Code and your terminal — plus every request to Anthropic from any app —
through **your own proxy or VPN server** — SOCKS5, HTTP, VLESS (Reality, Vision), Trojan, Shadowsocks-2022,
Hysteria2 or AnyTLS, a single link or a provider subscription — while everything else goes direct.

- **Two-layer kill switch:** inside the tunnel Anthropic traffic has no direct route, and a macOS firewall (pf)
  rule blocks direct connections to Anthropic IP ranges even when the tunnel is off.
- **One-click setup:** paste a proxy string, press connect — Lumen installs its core (sing-box TUN) and the kill
  switch, and starts on login.
- **Corporate VPNs stay untouched:** IPSec / IKEv2 / L2TP servers are excluded from the tunnel automatically.
- **No telemetry, no auto-updates, no analytics.** Native SwiftUI, light and dark themes, menu bar icon.

Requires macOS 14+ on Apple Silicon. [Download the DMG](https://github.com/newerewer/lumen/releases/latest) ·
[Website & guide](https://newerewer.github.io/lumen/) (in Russian).
</details>

<br/>

## Зачем это

Обычный VPN гонит через себя **весь** компьютер: медленнее, дороже по трафику, а банки и местные сервисы
начинают ругаться на чужую страну. Настройки прокси в каждой программе — это долго, и половина программ их
просто игнорирует.

**Lumen** перехватывает трафик на уровне системы и раскладывает его сам: Claude, VS Code, терминал и любые
запросы к Anthropic — через ваш прокси или сервер (SOCKS5, HTTP, VLESS Reality, Trojan, Shadowsocks, Hysteria2,
AnyTLS — ссылкой или подпиской), всё остальное — напрямую. Одна кнопка, никаких переменных окружения
и ручных настроек в приложениях.

<br/>

## Возможности

<table>
<tr>
<td width="50%" valign="top">

### 🎯 Только нужное — через прокси
VS Code целиком, Claude Code для VS Code, Claude Desktop (вместе с режимом Code), Claude Code CLI и терминал.
Список можно менять и дополнять любыми своими программами.

</td>
<td width="50%" valign="top">

### 🛡 Kill switch в два слоя
В туннеле у трафика Anthropic нет прямого пути: прокси упал — соединение обрывается. А файрвол macOS не
выпускает запросы к Anthropic напрямую, даже когда туннель выключен.

</td>
</tr>
<tr>
<td valign="top">

### ⚡ Одна кнопка
Вставили строку прокси — Lumen сам проверит его, установит ядро и kill switch, поднимет туннель и включит
автозапуск. Пароль администратора нужен один раз.

</td>
<td valign="top">

### 🏢 Рабочий VPN не трогается
Серверы IPSec / IKEv2 / L2TP из системных настроек сами исключаются из туннеля. Чужие VPN-клиенты Lumen не
отключает — только подскажет, если они мешают.

</td>
</tr>
<tr>
<td valign="top">

### 🔒 Ничего лишнего наружу
Нет телеметрии, автообновлений, аналитики и сторонних сервисов. Проверка прокси идёт только через сам прокси
к `api.anthropic.com`.

</td>
<td valign="top">

### 🌗 Удобно каждый день
Большая кнопка питания, иконка в строке меню, светлая и тёмная тема, раскладка в две колонки на весь экран.
После перезагрузки туннель поднимается сам.

</td>
</tr>
</table>

<div align="center">
<br/>
<img src="docs/screenshots/wizard.png" width="49%" alt="Мастер первого запуска" />
<img src="docs/screenshots/proxy-light.png" width="49%" alt="Настройки прокси, светлая тема" />
</div>

<br/>

## Как это работает

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/how-it-works-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="docs/how-it-works-light.png">
    <img src="docs/how-it-works-dark.png" width="860" alt="Схема: приложения на Mac → Lumen (туннель sing-box) → через SOCKS5- или HTTP-прокси либо напрямую; kill switch блокирует прямой выход к Anthropic">
  </picture>
</p>

- **Ядро** — [sing-box](https://github.com/SagerNet/sing-box) в режиме TUN, служба launchd. Правила: процессы по пути
  к бинарнику, домены и IP Anthropic → прокси; частные сети и исключения → напрямую. Домены Anthropic — это
  собственный список Lumen (с телеметрией и антифродом) плюс общая база
  [geosite-anthropic](https://github.com/v2fly/domain-list-community/blob/master/data/anthropic), которую служба
  раз в сутки обновляет через прокси.
- **Kill switch** — отдельная служба: каждые 10 секунд проверяет правило pf в якоре `com.apple/lumen` и
  восстанавливает его, если его сбросили.
- **Управление** — один root-скрипт `local.lumen.ctl`, который разрешено запускать через sudo без пароля.
  Конфиг sing-box он собирает сам из проверенных полей настроек: произвольный JSON в ядро не попадает.
- **Приложение** — SwiftUI, без сторонних зависимостей.

<details>
<summary><b>Что именно ставится в систему</b></summary>

| Путь | Что это |
|---|---|
| `/Library/Application Support/Lumen/` | sing-box, конфиг, журнал |
| `/Library/PrivilegedHelperTools/local.lumen.ctl` | скрипт управления ядром |
| `/Library/LaunchDaemons/local.lumen.killswitch.plist` | служба kill switch |
| `/etc/sudoers.d/local-lumen` | разрешение запускать только `local.lumen.ctl` без пароля |
| `~/Library/Application Support/Lumen/settings.json` | настройки (права 0600) |
| блок `# >>> lumen >>>` в `~/.zshenv` | прокси для терминала, пока туннель включён |

</details>

<br/>

## Установка

<table>
<tr>
<td align="center" width="25%" valign="top">
<br/>
<img src="https://img.shields.io/badge/1-907bf8?style=for-the-badge" alt="Шаг 1" /><br/><br/>
⬇️<br/>
<b>Скачайте DMG</b><br/>
<sub><code>Lumen-&lt;версия&gt;-arm64.dmg</code><br/>со страницы <a href="https://github.com/newerewer/lumen/releases/latest">Releases</a></sub>
<br/><br/>
</td>
<td align="center" width="25%" valign="top">
<br/>
<img src="https://img.shields.io/badge/2-907bf8?style=for-the-badge" alt="Шаг 2" /><br/><br/>
📦<br/>
<b>Перетащите в «Программы»</b><br/>
<sub>откройте DMG и перенесите<br/>Lumen на ярлык «Программы»</sub>
<br/><br/>
</td>
<td align="center" width="25%" valign="top">
<br/>
<img src="https://img.shields.io/badge/3-907bf8?style=for-the-badge" alt="Шаг 3" /><br/><br/>
🔓<br/>
<b>Разрешите запуск</b><br/>
<sub>один раз: приложение не подписано<br/>Apple — <a href="#если-macos-не-даёт-открыть">как это сделать</a></sub>
<br/><br/>
</td>
<td align="center" width="25%" valign="top">
<br/>
<img src="https://img.shields.io/badge/4-907bf8?style=for-the-badge" alt="Шаг 4" /><br/><br/>
🔌<br/>
<b>Вставьте прокси</b><br/>
<sub>и выберите приложения —<br/>дальше всё настроится само</sub>
<br/><br/>
</td>
</tr>
</table>

### Если macOS не даёт открыть

Lumen не подписан сертификатом Apple, поэтому при первом запуске macOS его остановит. Достаточно одного из способов:

| Способ | Что сделать |
|---|---|
| 🖱 **Правой кнопкой** | В «Программах» правой кнопкой по Lumen → **Открыть** → **Открыть** |
| ⚙️ **Системные настройки** | «Конфиденциальность и безопасность» → внизу **«Всё равно открыть»** |
| ⌨️ **Терминал** | `xattr -dr com.apple.quarantine /Applications/Lumen.app` |

### Какой прокси подходит

**Ссылка на сервер** — то, что выдают панели (3x-ui, Marzban, Remnawave) и VPN-провайдеры:

| Протокол | Ссылка | Что поддерживается |
|---|---|---|
| VLESS | `vless://…` | Reality, TLS, без TLS; Vision; транспорт TCP, WebSocket, gRPC, HTTP/2, HTTPUpgrade |
| Trojan | `trojan://…` | TLS; TCP, WebSocket, gRPC, HTTP/2, HTTPUpgrade |
| Shadowsocks | `ss://…` | 2022-blake3-* и AEAD (aes-gcm, chacha20) |
| Hysteria2 | `hysteria2://…`, `hy2://…` | маскировка salamander |
| AnyTLS | `anytls://…` | |

Не поддерживаются: **XHTTP** (его нет в sing-box), VLESS Encryption, VMess, плагины Shadowsocks. Такой сервер
Lumen не примет и скажет почему — попросите у провайдера VLESS + TCP + Reality.

**Подписка** — https-ссылка провайдера со списком серверов. Lumen показывает серверы (с трафиком и сроком, если
провайдер их отдаёт), вы выбираете один. Раз в 12 часов (или как задал провайдер) и сразу, если сервер перестал
отвечать, Lumen обновляет подписку: если провайдер заменил выбранный сервер, подхватит новый адрес. **На другой
сервер сам не переключается** — это сменило бы IP посреди сессии. Нужна обычная подписка (base64, «для v2rayN»);
форматы Clash и sing-box не подходят.

**SOCKS5** или **HTTP** — строкой или полями. Тип берётся из схемы `socks5://` / `http://`, а без схемы — из
переключателя «Тип прокси». Lumen понимает строку в любом из форматов:

| Формат | Пример |
|---|---|
| `socks5://логин:пароль@хост:порт` | `socks5://user:pass@203.0.113.10:1080` |
| `http://логин:пароль@хост:порт` | `http://user:pass@203.0.113.10:8080` |
| `логин:пароль@хост:порт` | `user:pass@203.0.113.10:1080` |
| `хост:порт:логин:пароль` | `203.0.113.10:1080:user:pass` |
| `хост:порт` | `203.0.113.10:1080` — без логина |

Lumen сразу проверит, что сервер отвечает и пропускает к `api.anthropic.com` (VLESS и остальные — через
временный sing-box без прав администратора). macOS один раз спросит пароль
администратора — он нужен, чтобы поставить ядро и kill switch.

> 🔐 Контрольная сумма лежит рядом с DMG в релизе: `shasum -a 256 Lumen-*.dmg`

<br/>

## Частые вопросы

### 🔌 Подключение

<details>
<summary><b>Туннель не включается: «Мешает другой VPN»</b></summary>
<br/>

Lumen работает через собственный туннельный интерфейс, поэтому одновременно с другим «полным» VPN
(Happ и похожими клиентами) туннель не поднимется.

> [!TIP]
> Выключите другой VPN и нажмите кнопку питания ещё раз. Lumen сам чужие VPN **не** отключает,
> а kill switch работает и вместе с ними.
</details>

<details>
<summary><b>Что будет, если прокси упадёт?</b></summary>
<br/>

Запросы к Anthropic и приложения из списка перестанут ходить — **но не уйдут с вашего настоящего IP**.
Остальные программы продолжат работать напрямую. Lumen заметит это примерно за минуту, покажет на «Обзоре»
и запишет в «Журнал».

Запасного прокси нет намеренно: другой прокси — это другой IP посреди сессии, а для аккаунта это хуже, чем
короткий обрыв.
</details>

<details>
<summary><b>Как обновлять Lumen?</b></summary>
<br/>

Ничего делать не нужно: «Настройки» → «О программе» — там версия, «Проверить сейчас» и два переключателя.
Если включено **«Устанавливать автоматически»** (по умолчанию), Lumen сам скачает новую версию с GitHub,
сверит контрольную сумму SHA-256 с файлом из того же релиза, убедится, что внутри тот же Lumen нужной версии
с целой подписью, заменит себя и перезапустится. Туннель и kill switch при этом не прерываются. Если ядро после
обновления устарело, Lumen предложит обновить его — macOS один раз спросит пароль.

Автоустановка работает, когда Lumen лежит в папке «Программы»; иначе вместо неё будет кнопка «Скачать».
</details>

<details>
<summary><b>Как проверить, что IP прокси «чистый» для Claude?</b></summary>
<br/>

Вкладка **«IP»**: оценка доверия 0–100 и из чего она сложилась — какой IP и страну видит сам Claude
(`claude.ai/cdn-cgi/trace`), тип адреса (домашний, мобильный, датацентр), помечен ли адрес как прокси или VPN
(`proxycheck.io`, `ip-api.com`), нет ли страны, где Claude недоступен. Проверка — только по кнопке
«Проверить», с включённым туннелем и без. Если прокси ещё не указан, проверяется ваш текущий IP напрямую
(без claude.ai — Anthropic не увидит ваш адрес); плохая оценка попадает в журнал. Все запросы идут через ваш прокси, сервисы видят только его адрес.
</details>

<details>
<summary><b>Как понять, что что-то упало?</b></summary>
<br/>

Вкладка **«Журнал»**: падения и восстановления туннеля, перезапуски sing-box, появление другого VPN, сброс правил
файрвола. Их пишет служба ядра, даже когда Lumen закрыт. Кнопка **«Проверить всё»** проверяет прокси, туннель,
доступ к Anthropic и что прямой путь с вашего IP закрыт. Сбои за сутки видны и на «Обзоре». Журналы хранятся
только на этом Mac 7 дней и никуда не отправляются.
</details>

<details>
<summary><b>Можно ли выключить kill switch?</b></summary>
<br/>

Да: вкладка «Kill switch» → переключатель **«Блокировать прямой выход к Anthropic»**. Lumen переспросит — после
выключения запросы к Anthropic без туннеля уйдут с вашего настоящего IP. Выбор сохраняется после перезагрузки;
включается тем же переключателем.
</details>

<details>
<summary><b>Терминал не идёт через прокси</b></summary>
<br/>

> [!IMPORTANT]
> Откройте **новое** окно терминала: переменные прокси попадают только в новые окна zsh (блок в `~/.zshenv`).

Процессы, запущенные не из zsh (bash, `sudo`), идут напрямую — но к Anthropic всё равно только через прокси.
</details>

<details>
<summary><b>Какой прокси подходит?</b></summary>
<br/>

**SOCKS5** или **HTTP** в нужной вам стране — с логином и паролем или без; строку `https://логин:пароль@хост:порт`
Lumen считает HTTP-прокси. Или **сервер VLESS, Trojan, Shadowsocks, Hysteria2, AnyTLS** — ссылкой или подпиской.
Там, где режут VPN (Россия, Китай), простые SOCKS5 и HTTP видны DPI и их легко заблокировать — лучше VLESS + Reality.
Подробности — в разделе [«Установка»](#какой-прокси-подходит).
</details>

### 🔒 Безопасность и приватность

<details>
<summary><b>Lumen куда-то отправляет данные?</b></summary>
<br/>

Телеметрии и аналитики нет. Все сетевые запросы Lumen:

| Куда | Зачем | Как часто | Можно выключить |
|---|---|---|---|
| `api.anthropic.com` **через ваш прокси** | проверка, что прокси пускает к Anthropic | раз в минуту, пока туннель включён | нет — без неё не заметить, что прокси упал |
| `ipinfo.io` (запасной — `ifconfig.co`) **через ваш прокси** | IP и страна выхода | раз в 30 минут и после смены прокси | «IP» → «Следить за IP выхода» |
| `claude.ai/cdn-cgi/trace`, `proxycheck.io`, `ip-api.com` **через ваш прокси** | репутация IP выхода: какой IP видит Claude, риск, хостинг, метки прокси/VPN | только по кнопке во вкладке «IP» (туннель не нужен); без прокси — `proxycheck.io` и `ip-api.com` напрямую, claude.ai не спрашиваем | не нажимать кнопку |
| `api.github.com` и `github.com` напрямую | есть ли новая версия; скачивание DMG и контрольной суммы для установки | раз в 12 часов и по кнопке | «Настройки» → «Проверять обновления автоматически» |
| `raw.githubusercontent.com` **через ваш прокси** | свежая база доменов Anthropic (geosite) | раз в сутки | нет — без неё новые домены Anthropic пойдут напрямую |

Сервисы IP видят только адрес прокси; GitHub видит ваш IP, как при открытии страницы релизов.
</details>

<details>
<summary><b>Где хранится пароль от прокси?</b></summary>
<br/>

В `~/Library/Application Support/Lumen/settings.json` с правами только для вашего пользователя.
Наружу он уходит только на сам прокси при подключении.
</details>

<details>
<summary><b>Видит ли провайдер, что я хожу в Claude?</b></summary>
<br/>

Сами соединения идут через прокси.

> [!NOTE]
> DNS-запросы к системному резолверу идут напрямую, поэтому провайдер может видеть **имена доменов**
> (но не содержимое и не сами соединения).
</details>

<details>
<summary><b>Зачем Lumen пароль администратора?</b></summary>
<br/>

Один раз — чтобы поставить ядро (sing-box) и kill switch: туннель и правила файрвола требуют прав root.
Дальше Lumen управляет ядром через один-единственный скрипт `local.lumen.ctl`, которому разрешён sudo без
пароля. Список того, что ставится в систему, — в разделе [«Как это работает»](#как-это-работает).
</details>

### 💻 Система

<details>
<summary><b>Работает на Intel-маке?</b></summary>
<br/>

Пока нет: только Apple Silicon (arm64) и macOS 14 Sonoma или новее.
</details>

<details>
<summary><b>macOS пишет, что приложение повреждено или не проверено</b></summary>
<br/>

Это из-за того, что Lumen не подписан сертификатом Apple. Способы открыть — в разделе
[«Если macOS не даёт открыть»](#если-macos-не-даёт-открыть).
</details>

<details>
<summary><b>Как удалить?</b></summary>
<br/>

«Настройки» → **«Удалить ядро»** (снимает туннель, kill switch и правило sudo), затем удалите Lumen из «Программ».

```sh
# вручную то же самое
sudo /Applications/Lumen.app/Contents/Resources/core/uninstall.sh
/Applications/Lumen.app/Contents/Resources/core/terminal-env.sh off
```
</details>

<br/>

## Для разработчиков

<details>
<summary><b>🛠 Сборка из исходников</b></summary>
<br/>

Нужны Xcode 16+ (Swift 6) и Mac на Apple Silicon.

```sh
brew install sing-box          # бинарник, который поедет внутрь приложения
cd app
./build.sh                     # → app/build/Lumen.app
./make-dmg.sh                  # → dist/Lumen-<версия>-arm64.dmg (+ .sha256)
```

Версия берётся из файла [`VERSION`](VERSION). Для тестовых сборок можно задать суффикс:
`DMG_SUFFIX=-dev.7 BUILD_NUMBER=7 ./make-dmg.sh`.
</details>

<details>
<summary><b>📁 Структура проекта</b></summary>
<br/>

| Путь | Что там |
|---|---|
| `app/Sources/Lumen/` | приложение на SwiftUI: экраны, мастер, иконка, схема для README |
| `app/build.sh`, `app/make-dmg.sh` | сборка `.app` и DMG |
| `core/ctl` | root-скрипт управления ядром (ставится как `local.lumen.ctl`) |
| `core/render.jq` | сборка конфига sing-box из проверенных полей настроек |
| `core/install.sh`, `core/uninstall.sh` | установка и удаление ядра и kill switch |
| `core/terminal-env.sh` | блок прокси в `~/.zshenv` |
| `site/` | сайт и гайд для GitHub Pages |
| `docs/` | логотип, схема и скриншоты для README |
| `third_party/sing-box/` | лицензия и уведомление о sing-box |
</details>

<details>
<summary><b>🌿 Ветки и версии</b></summary>
<br/>

| Ветка | Что происходит при пуше |
|---|---|
| **`main`** | стабильные версии: GitHub Actions собирает DMG; если версии из `VERSION` ещё нет — выходит релиз `vX.Y.Z` |
| **`dev`** | разработка: пересобирается тестовая сборка — пререлиз [`dev`](https://github.com/newerewer/lumen/releases/tag/dev) с DMG `Lumen-X.Y.Z-dev.N-arm64.dmg` |

Пуш в `main` без смены `VERSION` новый релиз не выпускает — свежий DMG лежит в артефактах сборки.
</details>

<details>
<summary><b>🚀 Как выпустить новую версию</b></summary>
<br/>

1. Работайте в ветке `dev` и проверяйте тестовую сборку из пререлиза `dev`.
2. Поднимите номер в файле `VERSION` (например, `0.1.0` → `0.2.0`) и запушьте в `dev`.
3. Откройте пулл-реквест `dev` → `main` и влейте его.
4. GitHub Actions соберёт DMG и выпустит релиз `v0.2.0` — кнопки «Скачать» в README и на сайте сами поведут на него.
</details>

<details>
<summary><b>🤖 Что делает GitHub Actions</b></summary>
<br/>

| Workflow | Когда | Что делает |
|---|---|---|
| [`build.yml`](.github/workflows/build.yml) | пуш в `main` или `dev` | собирает DMG на macOS (arm64) с официальным sing-box закреплённой версии, публикует релиз или тестовую сборку |
| [`pages.yml`](.github/workflows/pages.yml) | изменения в `site/` на `main` | публикует сайт на [newerewer.github.io/lumen](https://newerewer.github.io/lumen/) |
</details>

<details>
<summary><b>🔧 Ядро: команды и журналы</b></summary>
<br/>

Команды скрипта управления (`sudo /Library/PrivilegedHelperTools/local.lumen.ctl <команда>`):

| Команда | Что делает |
|---|---|
| `apply` | собирает конфиг sing-box из `~/Library/Application Support/Lumen/settings.json`, проверяет его и, если он изменился, перезапускает работающий туннель |
| `apply --defer` | то же, но работающий туннель не трогает: новый конфиг ждёт «Переподключить» или следующего включения (так применяются «Маршруты») |
| `start` / `stop` | поднимает или опускает туннель (kill switch остаётся) |
| `status` | состояние туннеля и kill switch в JSON |
| `killswitch` | восстанавливает правило pf (его же раз в 10 секунд вызывает служба) |
| `killswitch-on` / `killswitch-off` | включает или выключает kill switch; выбор хранится в файле `ks.off` |
| `watch` | работа службы раз в 10 секунд: kill switch, журнал событий (только перемены), обрезка журналов |
| `logs events\|core\|killswitch\|clear` | журналы для вкладки «Журнал»; сами файлы доступны только root |
| `proxy-check` | проверить прокси и IP выхода сейчас (VLESS и прочие — через временный sing-box на 127.0.0.1 со случайным паролем) |
| `proxy-test [N]` | без root: проверить черновик настроек со stdin, N раз запросить `api.anthropic.com` через сервер |

Тесты ядра (без root и без сети, с подставными системными командами): `core/tests/run.sh`; с переменной
`SINGBOX=/путь/к/sing-box` они ещё и прогоняют `sing-box check` на собранных конфигах. Те же тесты идут в CI.

Журналы: `/Library/Application Support/Lumen/sing-box.log` и `killswitch.log` там же.
</details>

<details>
<summary><b>🧪 Отладочные режимы приложения</b></summary>
<br/>

Запуск бинарника с переменной окружения — приложение делает своё и выходит, сеть и ядро не трогает:

| Переменная | Что получится |
|---|---|
| `LUMEN_WINDOW_SHOT=/папка` | снимки настоящего окна всех разделов, в светлой, тёмной и полноэкранной раскладке |
| `LUMEN_SNAPSHOT_DIR=/папка` | снимки экранов и шагов мастера без открытия окна |
| `LUMEN_DIAGRAM_OUT=/папка` | схема «Как это работает» для README (светлая и тёмная) |
| `LUMEN_ICON_OUT=/файл.png` | иконка приложения 1024×1024 |
| `LUMEN_MENUICON_OUT=/папка` | иконка строки меню во всех состояниях |

```sh
LUMEN_WINDOW_SHOT=/tmp/shots app/build/Lumen.app/Contents/MacOS/Lumen
```
</details>

<details>
<summary><b>🤝 Как предложить изменения</b></summary>
<br/>

Сделайте форк, создайте ветку от `dev` и откройте пулл-реквест **в `dev`**. Перед этим соберите
`./build.sh` и проверьте свои изменения в приложении.
</details>

<br/>

## Лицензия

Код Lumen — [MIT](LICENSE). DMG содержит немодифицированный бинарник sing-box (GPL-3.0-or-later):
см. [third_party/sing-box/NOTICE.md](third_party/sing-box/NOTICE.md).

<sub>Lumen не связан с Anthropic. Claude и Claude Code — товарные знаки их владельцев.</sub>
