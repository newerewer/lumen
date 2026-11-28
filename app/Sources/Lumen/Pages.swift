import AppKit
import SwiftUI

// MARK: - Обзор: как в VPN-клиентах — большая кнопка питания, статус и строки-переходы

struct OverviewPage: View {
    @Environment(Store.self) private var store
    @Environment(\.isWide) private var wide
    @Environment(\.pageHeight) private var pageHeight

    var body: some View {
        let state = store.tunnelState
        if wide {
            // Большой экран: слева кнопка и статус, справа подробности — всё по центру по вертикали.
            HStack(alignment: .center, spacing: 56) {
                hero(state).frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 18) {
                    details(state)
                    AppsPreview()
                }
                .frame(maxWidth: 480)
            }
            .frame(maxWidth: .infinity, minHeight: max(pageHeight - 120, 0))
        } else {
            VStack(spacing: 0) {
                hero(state)
                details(state)
                    .frame(maxWidth: 520)
                    .padding(.top, 26)
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private func hero(_ state: Store.TunnelState) -> some View {
        VStack(spacing: 0) {
            PowerButton(state: state, action: power)
                .disabled(store.busy != nil && state != .starting)
                .help(powerHelp(state))
                .padding(.top, 4)

            VStack(spacing: 6) {
                Text(title(state)).font(.system(size: wide ? 30 : 26, weight: .bold)).foregroundStyle(titleColor(state))
                Text(caption(state)).font(.system(size: 13.5)).foregroundStyle(Palette.silverDim)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 420)
                if let step = store.step {
                    Text(step).font(.system(size: 12.5)).foregroundStyle(Palette.accentBright).padding(.top, 2)
                } else if let since = store.tunnelSince, state == .on {
                    TimelineView(.periodic(from: .now, by: 30)) { _ in
                        Text(durationText(since)).font(.system(size: 13, weight: .medium, design: .monospaced))
                            .foregroundStyle(Palette.silver).padding(.top, 2)
                    }
                }
                if state == .noProxy {
                    Button("Настроить") { store.showWizard = true }
                        .buttonStyle(PrimaryButtonStyle())
                        .padding(.top, 10)
                }
            }
            .padding(.top, 4)
        }
    }

    @ViewBuilder private func details(_ state: Store.TunnelState) -> some View {
        VStack(spacing: 14) {
            if let u = store.update { UpdateBanner(release: u) }
            if state == .on, let s = store.status, s.proxy_state == "bad" {
                Banner(tone: .bad, text: s.onBackup || s.has_backup != true
                       ? "Прокси не отвечает. Запросы к Anthropic и приложения из списка сейчас никуда не уходят — подробности в «Журнале»."
                       : "Основной прокси не отвечает, запасной тоже. Подробности в «Журнале».")
            } else if state == .on, store.status?.onBackup == true {
                Banner(tone: .warn, text: "Основной прокси не отвечал — работает запасной, IP выхода другой. Lumen вернётся на основной сам.")
            }
            if state == .blockedByVPN, let i = store.status?.other_vpn_if {
                Banner(tone: .warn, text: "Трафик держит другой VPN (интерфейс \(i), например Happ). Выключите его сами — Lumen его не трогает. Kill switch для Anthropic работает и с ним.")
            }
            if state == .broken {
                Banner(tone: .bad, text: "Интерфейс туннеля не поднят, sing-box перезапускается. Запросы к Anthropic и приложения из списка в это время никуда не уходят.")
            }

            InfoList {
                InfoRow(icon: "globe", title: "Прокси", value: proxyValue,
                        tone: proxyTone,
                        mono: !store.saved.proxy.server.isEmpty) { store.page = .proxy }
                RowDivider()
                if state == .on, let e = store.status?.exit {
                    InfoRow(icon: "location", title: "Выход", value: exitValue(e),
                            tone: store.status?.trust.flatMap { $0.ip == e.ip ? $0.tone : nil } ?? .ok) { store.page = .ip }
                    RowDivider()
                }
                if state == .on || store.ping != nil || store.pinging {
                    InfoRow(icon: "speedometer", title: "Пинг", value: pingValue,
                            tone: store.pinging ? .idle : (store.ping?.tone ?? .idle)) {
                        Task { await store.measurePing() }
                    }
                    .help("Нажмите, чтобы измерить заново: до прокси и до Claude через прокси, медиана из трёх замеров")
                    RowDivider()
                }
                InfoRow(icon: "shield.lefthalf.filled", title: "Kill switch",
                        value: store.killSwitchOn ? "Активен"
                            : !store.coreInstalled ? "Не установлен"
                            : store.killSwitchWanted ? "Не активен" : "Выключен",
                        tone: store.killSwitchOn ? .ok : (store.killSwitchWanted ? .bad : .warn)) { store.page = .killswitch }
                RowDivider()
                InfoRow(icon: "square.grid.2x2", title: "Через прокси", value: appsCountText,
                        tone: state == .on ? .ok : .idle) { store.page = .apps }
                RowDivider()
                InfoRow(icon: "list.bullet.rectangle", title: "Журнал", value: store.journalShort,
                        tone: store.journalTone) { store.page = .journal }
            }
            if state == .on && store.status?.stats != nil {
                StatsCard()
            }
        }
    }

    private func power() {
        switch store.tunnelState {
        case .noProxy: store.showWizard = true
        case .starting: break
        default: store.toggleTunnel()
        }
    }

    private func powerHelp(_ s: Store.TunnelState) -> String {
        switch s {
        case .on, .broken: "Отключить"
        case .noProxy: "Сначала настройте прокси"
        default: "Подключить"
        }
    }

    private func title(_ s: Store.TunnelState) -> String {
        switch s {
        case .on: "Подключено"
        case .starting: "Подключаю…"
        case .off, .notInstalled: "Отключено"
        case .noProxy: "Не настроено"
        case .broken: "Сбой туннеля"
        case .blockedByVPN: "Мешает другой VPN"
        }
    }

    private func titleColor(_ s: Store.TunnelState) -> Color {
        switch s {
        case .on: Palette.fg
        case .broken: Palette.loss
        case .blockedByVPN: Palette.warn
        default: Palette.fg
        }
    }

    private func caption(_ s: Store.TunnelState) -> String {
        switch s {
        case .on: "Anthropic и выбранные приложения идут через прокси"
        case .starting: "Проверяю прокси и поднимаю туннель"
        case .off: store.killSwitchOn ? "Нажмите, чтобы подключить. Anthropic пока заблокирован" : "Нажмите, чтобы подключить"
        case .notInstalled: "Нажмите, чтобы подключить — ядро установится само"
        case .noProxy: "Прокси не указан. Настройка займёт минуту"
        case .broken: "Нажмите, чтобы отключить"
        case .blockedByVPN: "Выключите его и нажмите кнопку ещё раз"
        }
    }

    private var proxyValue: String {
        guard !store.saved.proxy.server.isEmpty else { return "не указан" }
        if store.status?.onBackup == true, let b = store.saved.backup_proxy {
            return "Запасной · " + b.type.title + " · " + b.server + ":" + String(b.port)
        }
        var v = store.saved.proxy.type.title + " · " + store.saved.proxy.server + ":" + String(store.saved.proxy.port)
        if let ms = store.lastProbe?.millis { v += "  ·  \(ms) мс" }
        return v
    }

    private var pingValue: String {
        if store.pinging { return "Измеряю…" }
        guard let p = store.ping else { return "Нажмите, чтобы измерить" }
        if let e = p.error, p.claudeMs == nil { return e }
        var parts: [String] = []
        if let t = p.proxyMs { parts.append("до прокси \(t) мс") }
        if let c = p.claudeMs { parts.append("до Claude \(c) мс") }
        return parts.joined(separator: " · ")
    }

    private func exitValue(_ e: ExitInfo) -> String {
        guard let t = store.status?.trust, t.ip == e.ip, let s = t.score else { return Country.label(e) }
        return Country.label(e) + " · \(s)/100"
    }

    private var proxyTone: Tone {
        if let s = store.status, s.tun_up {
            if s.proxy_state == "bad" { return .bad }
            if s.onBackup { return .warn }
            if s.proxy_state == "ok" { return .ok }
        }
        return store.lastProbe.map { $0.ok ? .ok : .bad } ?? .idle
    }

    private var appsCountText: String {
        let a = store.saved.apps
        var n = [a.vscode, a.claude_desktop, a.claude_code_cli, a.terminal].filter { $0 }.count
        if a.claude_code_vscode && !a.vscode { n += 1 }
        n += store.saved.extra_process_paths.count
        if n == 0 { return "только Anthropic" }
        let m10 = n % 10, m100 = n % 100
        let word = (m10 == 1 && m100 != 11) ? "приложение"
            : ((2...4).contains(m10) && !(12...14).contains(m100)) ? "приложения" : "приложений"
        return "\(n) \(word)"
    }

    private func durationText(_ since: Date) -> String {
        let s = Int(Date().timeIntervalSince(since))
        return String(format: "%02d:%02d", s / 3600, (s % 3600) / 60)
    }
}

/// Для широкого «Обзора»: какие приложения сейчас идут через прокси — иконки и названия.
struct AppsPreview: View {
    @Environment(Store.self) private var store

    var body: some View {
        let a = store.saved.apps
        let on = store.tunnelState == .on
        let items: [(ProgramIconKind, String, Bool)] = [
            (.app("/Applications/Visual Studio Code.app"), "Visual Studio Code", a.vscode),
            (.app("/Applications/Visual Studio Code.app"), "Claude Code для VS Code", a.claude_code_vscode || a.vscode),
            (.app("/Applications/Claude.app"), "Claude Desktop", a.claude_desktop),
            (.symbol("chevron.left.forwardslash.chevron.right"), "Claude Code CLI", a.claude_code_cli),
            (.app("/System/Applications/Utilities/Terminal.app"), "Терминал", a.terminal),
        ] + store.saved.extra_process_paths.map { (.app($0), ($0 as NSString).lastPathComponent, true) }
        FormSection(title: "Через прокси") {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                if i > 0 { RowDivider(inset: 50) }
                HStack(spacing: 12) {
                    ProgramIcon(icon: item.0).frame(width: 24, height: 24)
                    Text(item.1).font(.system(size: 13)).foregroundStyle(item.2 ? Palette.fg : Palette.silverFaint)
                    Spacer()
                    Text(item.2 ? (on ? "через прокси" : "ждёт подключения") : "напрямую")
                        .font(.system(size: 12)).foregroundStyle(item.2 && on ? Palette.ok : Palette.silverFaint)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
            }
        }
    }
}

// MARK: - Прокси: форма в стиле системных настроек

struct ProxyPage: View {
    @Environment(Store.self) private var store
    @State private var paste = ""
    @State private var showPassword = false
    @State private var backupPaste = ""
    @State private var backupProbe: ProxyProbe.Result?
    @State private var backupProbing = false

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(title: "Прокси", subtitle: "SOCKS5- или HTTP-прокси, через который идут Anthropic и выбранные приложения")

            Columns {
            FormSection(title: "Быстрая вставка",
                        footer: "Подходят socks5:// и http://логин:пароль@хост:порт (https:// — это тот же HTTP-прокси), а также логин:пароль@хост:порт и хост:порт:логин:пароль — для строки без схемы тип берётся из переключателя ниже.") {
                FormRow(label: "Строка") {
                    InputField("socks5:// или http://логин:пароль@хост:порт", text: $paste).formField().onSubmit(applyPaste)
                    Button("Разобрать", action: applyPaste).buttonStyle(SecondaryButtonStyle())
                        .disabled(paste.isEmpty)
                }
            }

            FormSection(title: "Сервер") {
                FormRow(label: "Тип") {
                    ProxyTypePicker(selection: $store.draft.proxy.type)
                    Spacer()
                }
                RowDivider(inset: 14)
                FormRow(label: "Адрес") {
                    InputField("203.0.113.10", text: $store.draft.proxy.server).formField()
                }
                RowDivider(inset: 14)
                FormRow(label: "Порт") {
                    TextField("", value: $store.draft.proxy.port, format: .number.grouping(.never))
                        .formField().frame(width: 110)
                    Spacer()
                }
            }

            backupSection

            } right: {
            FormSection(title: "Вход", footer: "Пароль хранится в файле настроек, доступном только вам.") {
                FormRow(label: "Логин") {
                    InputField("необязательно", text: $store.draft.proxy.username).formField()
                }
                RowDivider(inset: 14)
                FormRow(label: "Пароль") {
                    Group {
                        if showPassword { TextField("", text: $store.draft.proxy.password) }
                        else { SecureField("", text: $store.draft.proxy.password) }
                    }
                    .formField()
                    Button { showPassword.toggle() } label: { Image(systemName: showPassword ? "eye.slash" : "eye") }
                        .buttonStyle(IconButtonStyle())
                }
            }

            FormSection(title: "Проверка",
                        footer: "Lumen подключается к прокси и просит соединение с api.anthropic.com:443. Сторонние сервисы не используются.") {
                HStack(spacing: 10) {
                    if let p = store.lastProbe {
                        Image(systemName: p.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(p.ok ? Palette.ok : Palette.loss)
                        Text(p.ok ? "Прокси отвечает" + (p.millis.map { " · \($0) мс" } ?? "") : p.message)
                            .font(.system(size: 13)).foregroundStyle(Palette.silver)
                    } else {
                        Text("Ещё не проверялся").font(.system(size: 13)).foregroundStyle(Palette.silverFaint)
                    }
                    Spacer()
                    Button(store.busy == "probe" ? "Проверяю…" : "Проверить") { store.probe() }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(store.busy != nil || store.draft.proxy.server.isEmpty)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
            }

            }
            HStack {
                Spacer()
                if store.isDirty {
                    Button("Отменить") { store.revert() }.buttonStyle(SecondaryButtonStyle(tint: Palette.silverDim))
                }
                Button(store.busy == "save" ? "Сохраняю…" : "Сохранить") { store.save() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(store.busy != nil || !store.isDirty || store.draft.proxy.server.isEmpty)
            }
        }
    }

    private var backupSection: some View {
        FormSection(title: "Запасной прокси",
                    footer: "Необязательно. Если основной не отвечает около минуты, Lumen переключится на запасной, а когда основной оживёт — вернётся. IP выхода при этом меняется.") {
            if let b = store.draft.backup_proxy {
                FormRow(label: "Прокси") {
                    Text(Self.label(b))
                        .font(.system(size: 13, design: .monospaced)).foregroundStyle(Palette.fg)
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Убрать") { store.draft.backup_proxy = nil; backupProbe = nil }
                        .buttonStyle(SecondaryButtonStyle(tint: Palette.loss))
                }
                RowDivider(inset: 14)
                HStack(spacing: 10) {
                    if let p = backupProbe {
                        Image(systemName: p.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(p.ok ? Palette.ok : Palette.loss)
                        Text(p.ok ? "Отвечает" + (p.millis.map { " · \($0) мс" } ?? "") : p.message)
                            .font(.system(size: 13)).foregroundStyle(Palette.silver)
                    } else {
                        Text("Ещё не проверялся").font(.system(size: 13)).foregroundStyle(Palette.silverFaint)
                    }
                    Spacer()
                    Button(backupProbing ? "Проверяю…" : "Проверить") {
                        backupProbing = true
                        Task {
                            backupProbe = await ProxyProbe.check(b)
                            backupProbing = false
                        }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(backupProbing)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
            } else {
                FormRow(label: "Строка") {
                    InputField("socks5:// или http://логин:пароль@хост:порт", text: $backupPaste).formField()
                        .onSubmit(applyBackup)
                    Button("Добавить", action: applyBackup).buttonStyle(SecondaryButtonStyle())
                        .disabled(backupPaste.isEmpty)
                }
            }
        }
    }

    private static func label(_ b: ProxySettings) -> String {
        var s = b.type.title + " · " + b.server + ":" + String(b.port)
        if !b.username.isEmpty { s += " · " + b.username }
        return s
    }

    private func applyBackup() {
        guard let p = ProxyParser.parse(backupPaste, defaultType: store.draft.proxy.type) else {
            store.error = "Не удалось разобрать строку запасного прокси"
            return
        }
        store.draft.backup_proxy = p
        backupPaste = ""
        backupProbe = nil
        store.error = nil
    }

    private func applyPaste() {
        guard let p = ProxyParser.parse(paste, defaultType: store.draft.proxy.type) else {
            store.error = "Не удалось разобрать строку. Формат: socks5:// или http://логин:пароль@хост:порт"
            return
        }
        store.draft.proxy = p
        paste = ""
        store.error = nil
    }
}

// MARK: - Приложения

struct AppsPage: View {
    @Environment(Store.self) private var store

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 20) {
            PageHeader(title: "Приложения", subtitle: "Их трафик идёт только через прокси. Остальные программы — напрямую")

            Columns {
            Card(padding: 0) {
                AppRow(icon: .app("/Applications/Visual Studio Code.app"), title: "Visual Studio Code",
                       detail: "Всё приложение, включая расширения и Copilot", isOn: $store.draft.apps.vscode)
                CardDivider()
                AppRow(icon: .app("/Applications/Visual Studio Code.app"), title: "Claude Code для VS Code",
                       detail: "Только расширение Anthropic", isOn: $store.draft.apps.claude_code_vscode)
                CardDivider()
                AppRow(icon: .app("/Applications/Claude.app"), title: "Claude Desktop",
                       detail: "Включая режим Code (claude-code-vm)", isOn: $store.draft.apps.claude_desktop)
                CardDivider()
                AppRow(icon: .symbol("chevron.left.forwardslash.chevron.right"), title: "Claude Code CLI",
                       detail: "~/.local/share/claude", isOn: $store.draft.apps.claude_code_cli)
                CardDivider()
                AppRow(icon: .app("/System/Applications/Utilities/Terminal.app"), title: "Терминал",
                       detail: "Всё, что запущено из zsh: git, curl, node, claude", isOn: $store.draft.apps.terminal)
            }

            } right: {
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Другие программы").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.fg)
                        Spacer()
                        Button("Добавить…", action: pickApp).buttonStyle(SecondaryButtonStyle())
                    }
                    if store.draft.extra_process_paths.isEmpty {
                        Text("Пусто. Добавьте .app или исполняемый файл — его процессы пойдут через прокси.")
                            .font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint).fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(store.draft.extra_process_paths, id: \.self) { path in
                        HStack(spacing: 10) {
                            ProgramIcon(icon: .app(path)).frame(width: 22, height: 22)
                            Text(path).font(.system(size: 12.5, design: .monospaced)).foregroundStyle(Palette.silver)
                                .lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Button { store.draft.extra_process_paths.removeAll { $0 == path } } label: {
                                Image(systemName: "xmark")
                            }
                            .buttonStyle(IconButtonStyle())
                        }
                    }
                }
            }

            }
            SaveBar()
        }
    }

    private func pickApp() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var path = url.resolvingSymlinksInPath().path
        if url.pathExtension == "app" { path += "/" }
        if !store.draft.extra_process_paths.contains(path) { store.draft.extra_process_paths.append(path) }
    }
}

enum ProgramIconKind { case app(String), symbol(String) }

struct ProgramIcon: View {
    var icon: ProgramIconKind
    var body: some View {
        switch icon {
        case .app(let path):
            let p = path.hasSuffix("/") ? String(path.dropLast()) : path
            if FileManager.default.fileExists(atPath: p) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: p)).resizable().aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "app.dashed").resizable().aspectRatio(contentMode: .fit)
                    .foregroundStyle(Palette.silverFaint)
            }
        case .symbol(let name):
            RoundedRectangle(cornerRadius: 7).fill(Palette.surface2)
                .overlay(Image(systemName: name).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.accent))
        }
    }
}

struct AppRow: View {
    var icon: ProgramIconKind
    var title: String
    var detail: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 14) {
                ProgramIcon(icon: icon).frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.fg)
                    Text(detail).font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint)
                }
            }
        }
        .toggleStyle(BrandToggleStyle())
        .padding(.horizontal, 20).padding(.vertical, 14)
    }
}

struct SaveBar: View {
    @Environment(Store.self) private var store
    var body: some View {
        if store.isDirty {
            HStack {
                Text("Есть несохранённые изменения").font(.system(size: 13)).foregroundStyle(Palette.silverDim)
                Spacer()
                Button("Отменить") { store.revert() }.buttonStyle(SecondaryButtonStyle(tint: Palette.silverDim))
                Button(store.busy == "save" ? "Сохраняю…" : "Сохранить и применить") { store.save() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(store.busy != nil || store.draft.proxy.server.isEmpty)
            }
            .padding(14)
            .background(Palette.surface2, in: RoundedRectangle(cornerRadius: Radius.card))
            .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Palette.borderStrong))
        }
    }
}

// MARK: - Kill switch

struct KillSwitchPage: View {
    @Environment(Store.self) private var store
    @State private var confirmOff = false

    private var title: String {
        if store.killSwitchOn { return "Kill switch включён" }
        return store.coreInstalled && !store.killSwitchWanted ? "Kill switch выключен" : "Kill switch не активен"
    }

    var body: some View {
        let ks = store.status?.killswitch
        let wanted = store.killSwitchWanted
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 18) {
                StatusOrb(tone: store.killSwitchOn ? .ok : (wanted ? .bad : .warn))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 28, weight: .bold)).foregroundStyle(Palette.fg)
                    Text(wanted ? "запросы к Anthropic не уходят с вашего IP"
                                : "без туннеля запросы к Anthropic уйдут с вашего IP")
                        .font(.system(size: 14)).foregroundStyle(Palette.silverDim)
                }
                Spacer()
                Button { Task { await store.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(IconButtonStyle())
            }

            Card {
                Toggle(isOn: Binding(get: { wanted }, set: { on in
                    if on { store.setKillSwitch(true) } else { confirmOff = true }
                })) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Блокировать прямой выход к Anthropic").font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.fg)
                        Text(store.coreInstalled
                             ? "Правило pf работает, даже когда туннель выключен или упал"
                             : "Переключатель заработает после установки ядра — при первом «Подключить»")
                            .font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(BrandToggleStyle())
                .disabled(!store.coreInstalled || store.busy != nil)
            }
            .confirmationDialog("Выключить kill switch?", isPresented: $confirmOff) {
                Button("Выключить", role: .destructive) { store.setKillSwitch(false) }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("Пока туннель включён, Anthropic идёт через прокси. Но если выключить туннель или он упадёт, запросы к Anthropic уйдут с вашего настоящего IP.")
            }

            Columns {
            Card {
                VStack(alignment: .leading, spacing: 16) {
                    CheckRow(tone: (ks?.pf_enabled ?? false) ? .ok : .bad, title: "Файрвол pf включён",
                             detail: "Если его выключит другая программа, служба включит обратно за 10 секунд")
                    CheckRow(tone: (ks?.anchor_hooked ?? false) ? .ok : .bad, title: "Точка подключения правил на месте",
                             detail: "anchor com.apple/* в основном наборе правил")
                    CheckRow(tone: (ks?.rules_loaded ?? false) ? .ok : .bad, title: "Правило для Anthropic загружено",
                             detail: "160.79.104.0/21, 153.61.208.0/20, 153.61.224.0/22, 2607:6bc0::/48 — напрямую нельзя")
                }
            }

            } right: {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Как это работает").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.fg)
                    Group {
                        Text("• Первый слой — туннель: у трафика Anthropic и ваших приложений нет прямого пути. Прокси недоступен — соединение обрывается.")
                        Text("• Второй слой — pf: прямой выход на IP Anthropic через Wi-Fi и Ethernet запрещён, даже если туннель выключен или упал.")
                        Text("• Через другие VPN-туннели (Happ, корпоративный) запросы проходят: запрещён только выход с вашего IP.")
                        Text("• Выключить kill switch можно переключателем выше. Удаление ядра в «Настройках» тоже его снимает.")
                    }
                    .font(.system(size: 13)).foregroundStyle(Palette.silver)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }

            }
            if let e = store.statusError {
                Banner(tone: .bad, text: e)
            }
        }
    }
}

// MARK: - Настройки

struct SettingsPage: View {
    @Environment(Store.self) private var store
    @State private var newDomain = ""
    @State private var newAddress = ""
    @State private var confirmUninstall = false
    @AppStorage("theme") private var theme: ThemeChoice = .system

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 20) {
            PageHeader(title: "Настройки")

            AboutCard()

            Card {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Запуск").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.fg)
                    Toggle(isOn: Binding(get: { store.launchAtLogin }, set: { store.setLaunchAtLogin($0) })) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Запускать Lumen при входе в систему").font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.fg)
                            Text("Lumen будет в строке меню сразу после включения Mac")
                                .font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .toggleStyle(BrandToggleStyle())
                    CardDivider()
                    Toggle(isOn: Binding(get: { store.autoConnect }, set: { store.setAutoConnect($0) })) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Включать туннель при запуске Lumen").font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.fg)
                            Text("Без пароля. Если включён другой VPN — подождёт, пока его выключат. Выключили туннель кнопкой — до следующего запуска Lumen он сам не включится")
                                .font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .toggleStyle(BrandToggleStyle())
                }
            }

            Columns {
            FormSection(title: "Оформление") {
                FormRow(label: "Тема") {
                    Spacer()
                    ThemePicker(selection: $theme)
                }
            }

            Card {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Напрямую, мимо прокси").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.fg)
                    Text("Домены (с поддоменами), например корпоративные. Anthropic сюда добавить нельзя — он всегда через прокси.")
                        .font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint).fixedSize(horizontal: false, vertical: true)
                    ListEditor(items: $store.draft.direct_domains, input: $newDomain, placeholder: "corp.example.com")
                }
            }

            Card {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Не заворачивать в туннель").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.fg)
                    Text("Адреса в формате CIDR, например сервер корпоративного IPSec, чтобы его VPN не обрывался.")
                        .font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint).fixedSize(horizontal: false, vertical: true)
                    ListEditor(items: $store.draft.exclude_addresses, input: $newAddress, placeholder: "203.0.113.5/32")
                }
            }

            SaveBar()

            } right: {
            Card {
                VStack(alignment: .leading, spacing: 14) {
                    Toggle(isOn: Binding(get: { store.draft.exit_check != false },
                                         set: { store.draft.exit_check = $0 ? nil : false })) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Проверять IP выхода").font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.fg)
                            Text("Раз в 30 минут через ваш прокси к ipinfo.io — сервис видит только адрес прокси. Смена страны попадёт в журнал. Репутация IP проверяется только по кнопке во вкладке «IP»")
                                .font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .toggleStyle(BrandToggleStyle())
                }
            }

            Card {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Ядро").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.fg)
                            Text(store.coreInstalled ? "sing-box и kill switch установлены" : "установится при первом подключении")
                                .font(.system(size: 12.5))
                                .foregroundStyle(store.coreInstalled ? Palette.ok : Palette.silverDim)
                        }
                        Spacer()
                        if store.coreInstalled {
                            Button(store.busy == "install" ? "Устанавливаю…" : "Переустановить") { store.reinstallCore() }
                                .buttonStyle(SecondaryButtonStyle())
                                .disabled(store.busy != nil)
                        }
                    }
                    Text("Ставится автоматически при первом «Подключить» (один раз нужен пароль администратора): служба kill switch, правило sudo только для команды управления ядром и копия sing-box из приложения. Happ не трогается.")
                        .font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint)
                        .fixedSize(horizontal: false, vertical: true)
                    if store.coreInstalled {
                        CardDivider()
                        HStack {
                            Text("Удаление снимает и kill switch").font(.system(size: 12.5)).foregroundStyle(Palette.silverDim)
                            Spacer()
                            Button("Удалить ядро") { confirmUninstall = true }
                                .buttonStyle(SecondaryButtonStyle(tint: Palette.loss))
                                .disabled(store.busy != nil)
                        }
                    }
                }
            }
            }
        }
        .confirmationDialog("Удалить ядро и выключить kill switch?", isPresented: $confirmUninstall) {
            Button("Удалить", role: .destructive) { store.uninstallCore() }
        } message: {
            Text("После этого запросы к Anthropic смогут уходить напрямую с вашего IP.")
        }
    }
}

struct ListEditor: View {
    @Binding var items: [String]
    @Binding var input: String
    var placeholder: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(items, id: \.self) { item in
                HStack {
                    Text(item).font(.system(size: 13, design: .monospaced)).foregroundStyle(Palette.silver)
                    Spacer()
                    Button { items.removeAll { $0 == item } } label: { Image(systemName: "xmark") }
                        .buttonStyle(IconButtonStyle())
                }
            }
            HStack(spacing: 10) {
                InputField(placeholder, text: $input).field(mono: true).onSubmit(add)
                Button("Добавить", action: add).buttonStyle(SecondaryButtonStyle()).disabled(input.isEmpty)
            }
        }
    }

    private func add() {
        let v = input.trimmingCharacters(in: .whitespaces).lowercased()
        guard !v.isEmpty, !items.contains(v) else { return }
        items.append(v)
        input = ""
    }
}
