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

## Зачем это

Обычный VPN гонит через себя **весь** компьютер: медленнее, дороже по трафику, а банки и местные сервисы
начинают ругаться на чужую страну. Настройки прокси в каждой программе — это долго, и половина программ их
просто игнорирует.

**Lumen** перехватывает трафик на уровне системы и раскладывает его сам: Claude, VS Code, терминал и любые
запросы к Anthropic — через ваш SOCKS5, всё остальное — напрямую. Одна кнопка, никаких переменных окружения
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
    <img src="docs/how-it-works-dark.png" width="860" alt="Схема: приложения на Mac → Lumen (туннель sing-box) → через SOCKS5-прокси или напрямую; kill switch блокирует прямой выход к Anthropic">
  </picture>
</p>

- **Ядро** — [sing-box](https://github.com/SagerNet/sing-box) в режиме TUN, служба launchd. Правила: процессы по пути
  к бинарнику, домены и IP Anthropic → прокси; частные сети и исключения → напрямую.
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

Нужен **SOCKS5**. Мастер понимает строку в любом из форматов:

| Формат | Пример |
|---|---|
| `socks5://логин:пароль@хост:порт` | `socks5://user:pass@203.0.113.10:1080` |
| `логин:пароль@хост:порт` | `user:pass@203.0.113.10:1080` |
| `хост:порт:логин:пароль` | `203.0.113.10:1080:user:pass` |
| `хост:порт` | `203.0.113.10:1080` — без логина |

Lumen сразу проверит, что прокси отвечает и пропускает к `api.anthropic.com`. macOS один раз спросит пароль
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
Остальные программы продолжат работать напрямую.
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

Любой **SOCKS5** в нужной вам стране — с логином и паролем или без. HTTP-прокси пока не поддерживается.
Форматы строки — в разделе [«Установка»](#какой-прокси-подходит).
</details>

### 🔒 Безопасность и приватность

<details>
<summary><b>Lumen куда-то отправляет данные?</b></summary>
<br/>

Нет. В нём нет телеметрии, автообновлений, аналитики и сторонних сервисов. Lumen обращается только к вашему
прокси, а проверка прокси — это запрос к `api.anthropic.com` **через сам прокси**.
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

```sh
brew install sing-box          # бинарник, который поедет внутрь приложения
cd app
./build.sh                     # → app/build/Lumen.app
./make-dmg.sh                  # → dist/Lumen-<версия>-arm64.dmg
```

Нужен Xcode 16+ (Swift 6). `app/` — приложение на SwiftUI, `core/` — скрипты ядра
(`ctl`, `install.sh`, `uninstall.sh`, `render.jq`, `terminal-env.sh`).

**Версии и ветки**

- **`main`** — стабильные версии. Номер — в файле [`VERSION`](VERSION). Каждый пуш в `main` собирает DMG в
  GitHub Actions; если такой версии ещё не было, выходит релиз `vX.Y.Z`.
- **`dev`** — разработка. Каждый пуш обновляет тестовую сборку — пререлиз
  [`dev`](https://github.com/newerewer/lumen/releases/tag/dev) с DMG `Lumen-X.Y.Z-dev.N-arm64.dmg`.
- Новая версия: работа в `dev` → поднять `VERSION` → влить `dev` в `main`.

<br/>

## Лицензия

Код Lumen — [MIT](LICENSE). DMG содержит немодифицированный бинарник sing-box (GPL-3.0-or-later):
см. [third_party/sing-box/NOTICE.md](third_party/sing-box/NOTICE.md).

<sub>Lumen не связан с Anthropic. Claude и Claude Code — товарные знаки их владельцев.</sub>
