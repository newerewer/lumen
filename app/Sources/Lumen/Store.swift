import Foundation
import Observation

@MainActor
@Observable
final class Store {
    enum Page: String, CaseIterable, Identifiable {
        case overview, proxy, routes, killswitch, ip, journal, settings
        var id: String { rawValue }
        var title: String {
            switch self {
            case .overview: "Обзор"
            case .proxy: "Прокси"
            case .routes: "Маршруты"
            case .killswitch: "Kill switch"
            case .ip: "Репутация IP"
            case .journal: "Журнал"
            case .settings: "Настройки"
            }
        }
        var icon: String {
            switch self {
            case .overview: "house"
            case .proxy: "globe"
            case .routes: "arrow.triangle.branch"
            case .killswitch: "shield.lefthalf.filled"
            case .ip: "gauge.with.needle"
            case .journal: "list.bullet.rectangle"
            case .settings: "slider.horizontal.3"
            }
        }
    }

    var page: Page = .overview {
        didSet { if page == .journal { markJournalSeen() } }
    }

    /// Сохранённые настройки и черновик, который правят экраны.
    var saved: TunnelSettings
    var draft: TunnelSettings
    var hasSettings: Bool

    var coreInstalled = Core.isInstalled
    var status: CoreStatus?
    var statusError: String?
    var lastProbe: ProxyProbe.Result?
    var terminalEnv = Core.terminalEnvEnabled
    var launchAtLogin = Core.launchAtLogin

    var busy: String?          // что сейчас выполняется
    var step: String?          // текущий шаг подключения, для подписи
    var error: String?         // последняя ошибка действия
    var notice: String?        // последнее успешное действие
    var tunnelSince: Date?

    /// Журнал: события ядра и приложения, новые сверху.
    var events: [LumenEvent] = []
    var coreJournalAvailable = true
    var diagnostics: [DiagItem]?
    var diagnosing = false
    var diagnosticsAt: Date?
    var journalSeen: Double = UserDefaults.standard.double(forKey: "journalSeen")

    /// Новая версия на GitHub (если проверка обновлений включена и версию не отложили).
    var ipChecking = false
    /// Проверка текущего IP без прокси — только в памяти, на диск настоящий IP не пишем.
    var directTrust: IPTrust?
    var update: Updater.Release?
    var updateCheckOn = Updater.enabled
    var updateAutoInstall = Updater.autoInstall
    var updateChecking = false
    var updateStep: String?     // идёт установка: «Скачиваю…», «Проверяю…», «Устанавливаю…»
    var updateError: String?
    /// Ядро совпадает с тем, что внутри программы (после обновления Lumen — нет, пока его не переустановят).
    var coreUpToDate = true
    var singboxVersion: String?

    /// «Включать туннель при запуске Lumen» (по умолчанию — да). Новый ключ: старый «autoConnect»
    /// выключался кнопкой «Отключить» и значил другое.
    var autoConnect: Bool = UserDefaults.standard.object(forKey: "autoConnectOnLaunch") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoConnect, forKey: "autoConnectOnLaunch") }
    }

    /// Трафик для «Обзора» (из счётчиков sing-box в ctl status).
    var traffic = Traffic()
    @ObservationIgnored private var meter = TrafficMeter()

    /// Подписка: последний скачанный список серверов (кэш в subscription.json).
    var subscription: SubscriptionData?
    var subscriptionBusy = false
    var subscriptionError: String?
    @ObservationIgnored private var lastSubscriptionAttempt: Date?

    /// Последний замер пинга.
    var ping: PingResult?
    var pinging = false

    @ObservationIgnored private var pollTask: Task<Void, Never>?
    /// Пользователь выключил туннель кнопкой — до следующего запуска Lumen сами не включаем.
    @ObservationIgnored private var userStopped = false
    @ObservationIgnored private var lastAutoAttempt: Date?
    @ObservationIgnored private var autoProblemLogged = false
    @ObservationIgnored private var pollTick = 0

    init() {
        let loaded = TunnelSettings.load()
        hasSettings = loaded != nil
        let initial = loaded ?? TunnelSettings()
        saved = initial
        draft = initial
        subscription = Subscription.loadCache()
        showWizard = !UserDefaults.standard.bool(forKey: "wizardDone")
    }

    /// Для снимков экранов: без чтения файлов и опроса ядра.
    init(preview settings: TunnelSettings) {
        hasSettings = true
        saved = settings
        draft = settings
    }

    var isDirty: Bool { draft != saved }

    // MARK: производные состояния

    enum TunnelState { case notInstalled, noProxy, off, starting, on, broken, blockedByVPN }

    var tunnelState: TunnelState {
        if busy == "connect" { return .starting }
        if !hasSettings || saved.proxy.server.isEmpty { return .noProxy }
        if !coreInstalled { return .notInstalled }
        guard let s = status else { return .off }
        if s.active && s.tun_up { return .on }
        if s.active && !s.tun_up { return .broken }
        if !s.other_vpn_if.isEmpty { return .blockedByVPN }
        return .off
    }

    var killSwitchOn: Bool { status?.killswitch.active ?? false }
    /// Пользователь не выключал kill switch (до установки ядра — тоже «да»).
    var killSwitchWanted: Bool { status?.killswitch.isWanted ?? true }

    // MARK: опрос состояния

    func startPolling() {
        guard pollTask == nil else { return }
        noteVersionChange()
        refreshCoreFreshness()
        applyLoginItemDefault()
        Task { singboxVersion = await Updater.bundledSingBoxVersion() }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                await self?.autoConnectTick()
                await self?.subscriptionTick()
                await self?.pollEvents()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    func refresh() async {
        coreInstalled = Core.isInstalled
        terminalEnv = Core.terminalEnvEnabled
        launchAtLogin = Core.launchAtLogin
        guard coreInstalled else { status = nil; return }
        do {
            let st = try await Core.status()
            if let s = st.stats {
                meter.feed(s)
                traffic = meter.value
                tunnelSince = traffic.startedAt
            } else {
                if st.tun_up && tunnelSince == nil { tunnelSince = Date() }
                if !st.tun_up { tunnelSince = nil }
            }
            status = st
            statusError = nil
        } catch {
            statusError = error.localizedDescription
        }
    }

    // MARK: подписка

    /// Скачать подписку. Ручное обновление только показывает новый список; автоматическое ещё и
    /// подхватывает новые параметры выбранного сервера (тот же сервер по имени — новый адрес или ключ).
    func refreshSubscription(_ url: String, auto: Bool = false) async {
        guard !subscriptionBusy else { return }
        subscriptionBusy = true
        lastSubscriptionAttempt = Date()
        defer { subscriptionBusy = false }
        do {
            let d = try await Subscription.fetch(url)
            subscription = d
            subscriptionError = nil
            Subscription.saveCache(d)
            if auto { adoptSubscriptionUpdate(d) }
        } catch {
            subscriptionError = error.localizedDescription
            if auto { log("warn", "subscription_failed", "Подписка не обновилась: \(error.localizedDescription)") }
        }
    }

    /// Выбранный сервер в новой версии подписки отличается — сохраняем. Прокси сейчас не отвечает —
    /// переподключаемся сразу (старый сервер, видимо, заблокировали); иначе — по кнопке «Переподключить».
    private func adoptSubscriptionUpdate(_ d: SubscriptionData) {
        guard let sub = saved.subscription, sub.url == d.url else { return }
        guard let node = d.node(named: sub.selected), let fresh = node.proxy else {
            log("warn", "subscription_server_gone", "В подписке больше нет сервера «\(sub.selected ?? "?")» — выберите другой во вкладке «Прокси»")
            return
        }
        guard fresh != saved.proxy else { return }
        let editing = draft.proxy != saved.proxy
        let down = status?.proxy_state == "bad"
        commit(immediate: down) { $0.proxy = fresh }
        if editing { draft.proxy = fresh }
        log("info", "subscription_server_updated",
            "Подписка обновила сервер «\(node.name)»" + (down ? " — переподключаюсь" : " — переподключите туннель, когда удобно"))
    }

    /// Раз в N часов (по умолчанию 12) и сразу, если прокси из подписки перестал отвечать (не чаще раза в 10 минут).
    private func subscriptionTick() async {
        guard !snapshotMode, hasSettings, let sub = saved.subscription, sub.auto_update != false else { return }
        let now = Date()
        if let last = lastSubscriptionAttempt, now.timeIntervalSince(last) < 600 { return }
        let hours = Double(subscription?.updateHours ?? 12)
        let stale = subscription.map { $0.url != sub.url || now.timeIntervalSince($0.fetched) > hours * 3600 } ?? true
        let down = status?.proxy_state == "bad"
        guard stale || down else { return }
        await refreshSubscription(sub.url, auto: true)
    }

    /// Автовключение туннеля: при запуске Lumen и дальше, пока он не поднимется (раз в 30 с), —
    /// например, когда выключат другой VPN. Без запросов пароля: устаревшее ядро ждёт обновления.
    /// О помехах пишем в журнал по одному разу.
    private func autoConnectTick() async {
        guard autoConnect, !userStopped, !snapshotMode, hasSettings, coreInstalled, busy == nil,
              let s = status else { return }
        if s.tun_up { autoProblemLogged = false; return }
        func problem(_ msg: String) {
            if !autoProblemLogged { log("warn", "autoconnect_wait", msg); autoProblemLogged = true }
        }
        guard coreUpToDate else { problem("Туннель не включён автоматически: ядро устарело — обновите его в «Настройках»"); return }
        guard s.other_vpn_if.isEmpty else {
            problem("Туннель включится сам, когда выключат другой VPN (интерфейс \(s.other_vpn_if))")
            return
        }
        if let last = lastAutoAttempt, Date().timeIntervalSince(last) < 30 { return }
        lastAutoAttempt = Date()
        busy = "connect"
        do {
            try await Core.ctl("start")
            autoProblemLogged = false
        } catch {
            problem("Туннель не включился автоматически: \(error.localizedDescription)")
        }
        busy = nil
        await refresh()
        await refreshEvents()
        if status?.tun_up == true { await measurePing() }
    }

    func setAutoConnect(_ on: Bool) {
        autoConnect = on
        if on { userStopped = false; lastAutoAttempt = nil }
    }

    /// Lumen в «Программах» при первом запуске сам встаёт в автозапуск (по умолчанию — да).
    private func applyLoginItemDefault() {
        guard !snapshotMode, UserDefaults.standard.object(forKey: "loginItemDefaultApplied") == nil else { return }
        let parent = Bundle.main.bundleURL.deletingLastPathComponent().path
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        guard parent == "/Applications" || parent == home + "/Applications" else { return }
        if !Core.launchAtLogin { Core.setLaunchAtLogin(true) }
        launchAtLogin = Core.launchAtLogin
        UserDefaults.standard.set(true, forKey: "loginItemDefaultApplied")
    }

    /// Пинг до прокси и до Claude через сохранённый прокси.
    func measurePing() async {
        guard !pinging, !snapshotMode else { return }
        let proxy = saved.proxy
        guard !proxy.server.isEmpty else { return }
        pinging = true
        ping = await Ping.measure(proxy)
        pinging = false
    }

    // MARK: журнал

    private func pollEvents() async {
        if pollTick % 10 == 0 { await refreshEvents() }
        if pollTick % 14400 == 0 { await checkUpdates() }   // при запуске и раз в 12 часов
        pollTick += 1
    }

    /// Автопроверка уважает «Пропустить эту версию», ручная — нет.
    func checkUpdates(manual: Bool = false) async {
        guard !snapshotMode, manual || Updater.enabled, !updateChecking, updateStep == nil else { return }
        updateChecking = true
        updateError = nil
        defer { updateChecking = false }
        guard let r = await Updater.latest() else {
            if manual { updateError = "GitHub не ответил — попробуйте позже" }
            return
        }
        Updater.checkedAt = Date()
        guard Updater.isNewer(r.version, than: Updater.currentVersion), manual || r.version != Updater.skipped else {
            update = nil
            return
        }
        update = r
        // Автоустановка: только если программу можно заменить на месте и сейчас ничего не выполняется.
        if !manual, Updater.autoInstall, Updater.canInstallInPlace, r.dmg != nil, busy == nil {
            log("info", "app_update_auto", "Найдена версия \(r.version) — устанавливаю автоматически")
            installUpdate()
        }
    }

    func skipUpdate() {
        Updater.skipped = update?.version
        update = nil
    }

    func setAutoInstall(_ on: Bool) {
        Updater.autoInstall = on
        updateAutoInstall = on
    }

    /// Скачать, проверить и поставить новую версию, затем перезапустить Lumen.
    /// Туннель и kill switch работают без программы — перезапуск защиту не прерывает.
    func installUpdate() {
        guard let r = update, updateStep == nil else { return }
        updateError = nil
        updateStep = "Готовлюсь…"
        Task {
            do {
                try await Updater.install(r) { [weak self] s in self?.updateStep = s }
                log("info", "app_updated", "Lumen \(r.version) установлен, перезапускаю")
                updateStep = "Перезапускаю…"
                try? await Task.sleep(for: .milliseconds(400))
                Updater.relaunch()
            } catch {
                updateStep = nil
                updateError = "Обновление не удалось: \(error.localizedDescription)"
                log("bad", "app_update_failed", "Обновление до \(r.version) не удалось: \(error.localizedDescription)")
            }
        }
    }

    /// После обновления — запись в журнал «Lumen обновлён: A → B».
    private func noteVersionChange() {
        guard !snapshotMode else { return }
        let cur = Updater.currentVersion
        let last = UserDefaults.standard.string(forKey: "lastVersion")
        if let last, last != cur {
            log(Updater.isNewer(cur, than: last) ? "ok" : "info", "app_version", "Lumen обновлён: \(last) → \(cur)")
            if update?.version == cur { update = nil }
        }
        UserDefaults.standard.set(cur, forKey: "lastVersion")
    }

    /// Сверка ядра с программой: хэшируется и sing-box (~30 МБ), поэтому не на каждом опросе.
    func refreshCoreFreshness() {
        guard !snapshotMode else { return }
        coreUpToDate = !Core.isInstalled || Core.isUpToDate
    }

    func setUpdateCheck(_ on: Bool) {
        Updater.enabled = on
        updateCheckOn = on
        if on { Task { await checkUpdates() } } else { update = nil }
    }

    func refreshEvents() async {
        guard !snapshotMode else { return }
        var list = AppEventLog.load()
        if coreInstalled {
            do {
                list += LumenEvent.parse(lines: try await Core.ctl("logs", "events"))
                coreJournalAvailable = true
            } catch {
                // Старое ядро не знает команды logs: события ядра появятся после обновления.
                coreJournalAvailable = false
            }
        }
        events = list.sorted { $0.t > $1.t }
        if page == .journal { markJournalSeen() }
    }

    /// В журнале есть предупреждения или сбои, которые ещё не видели.
    var unseenProblems: Bool { events.contains { $0.isProblem && $0.t > journalSeen } }

    func markJournalSeen() {
        guard !snapshotMode else { return }
        let now = Date().timeIntervalSince1970
        guard now - journalSeen > 1 else { return }
        journalSeen = now
        UserDefaults.standard.set(now, forKey: "journalSeen")
    }

    /// Запись приложения в журнал (сразу видна в ленте).
    func log(_ lvl: String, _ kind: String, _ msg: String) {
        AppEventLog.add(lvl, kind, msg)
        events.insert(LumenEvent(t: Date().timeIntervalSince1970.rounded(), src: "app", lvl: lvl, kind: kind, msg: msg), at: 0)
    }

    func logProbe(_ r: ProxyProbe.Result) {
        if r.ok { log("ok", "probe_ok", "Прокси отвечает" + (r.millis.map { " за \($0) мс" } ?? "")) }
        else { log("bad", "probe_fail", "Прокси не отвечает: \(r.message)") }
    }

    func runDiagnostics() {
        guard !diagnosing else { return }
        diagnosing = true
        let settings = saved
        Task {
            await refresh()
            // Свежий IP выхода и состояние прокси от службы (только при работающем туннеле).
            // Репутацию IP здесь не проверяем — только по кнопке во вкладке «IP».
            if status?.tun_up == true {
                _ = try? await Core.ctl("proxy-check")
                await refresh()
            }
            let items = await Diagnostics.run(settings: settings, status: status, coreInstalled: coreInstalled)
            diagnostics = items
            diagnosticsAt = Date()
            diagnosing = false
            let bad = items.filter { $0.tone == .bad }, warn = items.filter { $0.tone == .warn }
            if bad.isEmpty && warn.isEmpty {
                log("ok", "diag", "Проверка: всё в порядке")
            } else {
                log(bad.isEmpty ? "warn" : "bad", "diag", "Проверка: " + (bad + warn).map(\.title).joined(separator: "; "))
            }
        }
    }

    /// Проверить репутацию IP выхода сейчас (через прокси, силами ядра).
    func checkIP() {
        guard !ipChecking else { return }
        ipChecking = true
        if saved.proxy.server.isEmpty {
            Task {
                do {
                    let t = try await Core.ipCheckDirect()
                    directTrust = t
                    log(t.tone == .bad ? "bad" : (t.tone == .warn ? "warn" : "info"), "ip_trust",
                        "Проверка IP без прокси: " + (t.score.map { "\($0) из 100" } ?? "нет данных"))
                } catch {
                    self.error = error.localizedDescription
                    log("bad", "ip_check_failed", "Проверка IP без прокси: \(error.localizedDescription)")
                }
                ipChecking = false
            }
            return
        }
        Task {
            do {
                _ = try await Core.ctl("ip-check")
            } catch {
                let msg = Core.isUpToDate ? error.localizedDescription
                    : "Ядро устарело — нажмите «Подключить» или «Переустановить ядро» в «Настройках»"
                self.error = msg
                log("bad", "ip_check_failed", "Проверка репутации IP: \(msg)")
            }
            await refresh()
            await refreshEvents()
            ipChecking = false
        }
    }

    func clearJournal() {
        AppEventLog.clear()
        events = []
        Task {
            if coreInstalled { _ = try? await Core.ctl("logs", "clear") }
            await refreshEvents()
        }
    }

    private static func actionTitle(_ name: String) -> String {
        switch name {
        case "connect": "Подключение"
        case "stop": "Отключение"
        case "ks-on", "ks-off": "Kill switch"
        case "install": "Переустановка ядра"
        case "uninstall": "Удаление ядра"
        case "save": "Сохранение настроек"
        case "reconnect": "Переподключение туннеля"
        default: "Действие"
        }
    }

    // MARK: действия

    private func perform(_ name: String, _ work: @escaping () async throws -> String?) {
        guard busy == nil else { return }
        busy = name
        error = nil
        notice = nil
        Task {
            do {
                notice = try await work()
            } catch {
                self.error = error.localizedDescription
                if name != "probe" { log("bad", "action_failed", "\(Self.actionTitle(name)): \(error.localizedDescription)") }
            }
            busy = nil
            step = nil
            refreshCoreFreshness()
            await refresh()
            await refreshEvents()
        }
    }

    // MARK: подключение по фазам (его показывает мастер и кнопка «Подключить»)

    enum SetupPhase: String, CaseIterable, Identifiable {
        case probe, vpn, core, apply, terminal, tunnel, login
        var id: String { rawValue }
        var label: String {
            switch self {
            case .probe: "Проверяю прокси настоящим запросом к Anthropic"
            case .vpn: "Ищу корпоративные VPN, чтобы их не задеть"
            case .core: "Устанавливаю ядро и kill switch — macOS спросит пароль"
            case .apply: "Применяю правила: что через прокси, что напрямую"
            case .terminal: "Направляю терминал через туннель"
            case .tunnel: "Поднимаю туннель"
            case .login: "Включаю автозапуск при входе"
            }
        }
    }

    enum PhaseState: Equatable { case pending, run, ok, skip, warn(String), err(String) }

    var phases: [SetupPhase: PhaseState] = [:]
    /// Туннель не поднят, потому что трафик держит другой VPN (интерфейс). Всё остальное настроено.
    var blockedByVPN: String?

    /// Всё в одну кнопку: проверить прокси → поставить или обновить ядро → применить настройки → поднять туннель.
    func connect() {
        if isDirty || !hasSettings {
            guard !draft.proxy.server.isEmpty else {
                error = "Укажите прокси"
                page = .proxy
                return
            }
        }
        guard busy == nil else { return }
        Task { await runSetup() }
    }

    /// Возвращает true, если всё настроено (туннель может быть не поднят из-за другого VPN — см. blockedByVPN).
    @discardableResult
    func runSetup() async -> Bool {
        guard busy == nil else { return false }
        busy = "connect"
        error = nil
        notice = nil
        blockedByVPN = nil
        phases = Dictionary(uniqueKeysWithValues: SetupPhase.allCases.map { ($0, PhaseState.pending) })
        defer { busy = nil; step = nil }

        var current: SetupPhase = .probe
        func begin(_ p: SetupPhase) { current = p; phases[p] = .run; step = p.label + "…" }

        do {
            begin(.probe)
            var settings = draft
            let probe = await ProxyProbe.check(settings.proxy)
            lastProbe = probe
            logProbe(probe)
            guard probe.ok else { throw Core.Failure(message: probe.message) }
            phases[.probe] = .ok

            // Серверы системных VPN (корпоративный IPSec и т. п.) не заворачиваем в туннель.
            begin(.vpn)
            var found = 0
            for cidr in await Core.systemVPNServerAddresses() where !settings.exclude_addresses.contains(cidr) {
                settings.exclude_addresses.append(cidr)
                found += 1
            }
            try settings.save()
            saved = settings
            draft = settings
            hasSettings = true
            phases[.vpn] = found > 0 ? .ok : .skip

            begin(.core)
            let controllable = await Core.canControl()
            if !Core.isUpToDate || !controllable {
                try await Core.install()
                log("info", "core_installed", "Ядро установлено или обновлено")
                phases[.core] = .ok
            } else {
                phases[.core] = .skip
            }

            begin(.apply)
            try await Core.ctl("apply")
            phases[.apply] = .ok

            begin(.terminal)
            try await Core.setTerminalEnv(settings.apps.terminal, directDomains: settings.direct_domains)
            phases[.terminal] = settings.apps.terminal ? .ok : .skip

            begin(.tunnel)
            let st = try await Core.status()
            if !st.tun_up && !st.other_vpn_if.isEmpty {
                blockedByVPN = st.other_vpn_if
                phases[.tunnel] = .warn("Трафик держит другой VPN (\(st.other_vpn_if)). Выключите его сами — туннель поднимется по кнопке")
            } else {
                try await Core.ctl("start")
                phases[.tunnel] = .ok
            }
            userStopped = false

            begin(.login)
            if !Core.launchAtLogin { Core.setLaunchAtLogin(true) }
            phases[.login] = Core.launchAtLogin ? .ok : .warn("Не включилось, можно позже в «Настройках»")

            notice = blockedByVPN == nil ? "Подключено" : nil
            await refresh()
            await refreshEvents()
            if status?.tun_up == true { Task { await measurePing() } }
            return true
        } catch {
            phases[current] = .err(error.localizedDescription)
            self.error = error.localizedDescription
            if current != .probe { log("bad", "connect_failed", "Подключение, шаг «\(current.label)»: \(error.localizedDescription)") }
            await refresh()
            await refreshEvents()
            return false
        }
    }

    // MARK: мастер первого запуска

    var wizardDone: Bool {
        get { UserDefaults.standard.bool(forKey: "wizardDone") }
        set { UserDefaults.standard.set(newValue, forKey: "wizardDone") }
    }
    var showWizard = false
    /// Окно развёрнуто на весь экран: кнопок окна в панели нет, отступ под них не нужен.
    var isFullScreen = false

    func finishWizard() {
        wizardDone = true
        showWizard = false
        page = .overview
    }

    func disconnect() {
        perform("stop") { [weak self] in
            try await Core.ctl("stop")
            await MainActor.run { self?.userStopped = true; self?.ping = nil }
            return "Туннель выключен. Kill switch для Anthropic продолжает работать."
        }
    }

    /// Переключатель kill switch. Старое ядро таких команд не знает — сначала обновляем его (пароль администратора).
    func setKillSwitch(_ on: Bool) {
        perform(on ? "ks-on" : "ks-off") {
            if !Core.isUpToDate { try await Core.install() }
            try await Core.ctl(on ? "killswitch-on" : "killswitch-off")
            return on ? "Kill switch включён: напрямую к Anthropic с вашего IP нельзя"
                      : "Kill switch выключен. Без туннеля запросы к Anthropic уйдут с вашего IP"
        }
    }

    func toggleTunnel() {
        switch tunnelState {
        case .on, .broken: disconnect()
        case .starting: break
        default: connect()
        }
    }

    /// Сохранить черновик и, если туннель уже настроен, применить.
    /// «Проверить и сохранить» на вкладке «Прокси». Прокси не ответил — сохраняем только после
    /// вопроса (force). Прокси сменился — туннель переподключается сразу: пользователь сам нажал кнопку.
    func save(force: Bool = false) {
        let draft = self.draft
        confirmSaveUnchecked = nil
        perform("save") { [weak self] in
            if !force {
                let r = await ProxyProbe.check(draft.proxy)
                await MainActor.run { self?.lastProbe = r; self?.logProbe(r) }
                if !r.ok {
                    await MainActor.run { self?.confirmSaveUnchecked = r.message }
                    return nil
                }
            }
            try draft.save()
            await MainActor.run {
                self?.saved = draft
                self?.hasSettings = true
            }
            try await Core.setTerminalEnv(draft.apps.terminal, directDomains: draft.direct_domains)
            guard Core.isInstalled, await Core.canControl() else { return "Сохранено" }
            let out = try await Core.ctl("apply")
            let r = try? JSONDecoder().decode(ApplyResult.self, from: Data(out.utf8))
            return r?.restarted == true ? "Сохранено — туннель переподключён" : "Сохранено"
        }
    }

    /// Прокси не ответил на проверку перед сохранением: текст ошибки для вопроса «Сохранить всё равно?».
    var confirmSaveUnchecked: String?

    // MARK: мгновенное применение (маршруты, проверка IP)

    private var commitGen = 0
    private var commitImmediate = false
    private var commitTask: Task<Void, Never>?

    /// Изменение применяется сразу, без кнопки «Сохранить». Неподтверждённая правка прокси
    /// (черновик на вкладке «Прокси») при этом не сохраняется. Если новые маршруты требуют
    /// перезапуска работающего туннеля, ядро его не трогает (`apply --defer`), а «Обзор»
    /// и «Маршруты» показывают «нужно переподключить».
    func commit(immediate: Bool = false, _ change: (inout TunnelSettings) -> Void) {
        change(&draft)
        change(&saved)
        guard hasSettings, !snapshotMode else { return }
        if immediate { commitImmediate = true }
        commitGen += 1
        let gen = commitGen
        let prev = commitTask
        commitTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))   // серия щелчков — одно применение
            await prev?.value
            guard let self, gen == self.commitGen else { return }
            await self.persistSaved()
        }
    }

    private func persistSaved() async {
        let s = saved
        do {
            try s.save()
            try await Core.setTerminalEnv(s.apps.terminal, directDomains: s.direct_domains)
            if Core.isInstalled, await Core.canControl() {
                if commitImmediate { commitImmediate = false; _ = try await Core.ctl("apply") }
                else { _ = try await Core.ctl("apply", "--defer") }
            }
        } catch {
            self.error = "Не удалось применить: \(error.localizedDescription)"
            log("bad", "action_failed", "Применение настроек: \(error.localizedDescription)")
        }
        await refresh()
    }

    /// Переподключить туннель, чтобы вступили в силу отложенные маршруты.
    func reconnect() {
        perform("reconnect") {
            _ = try await Core.ctl("apply")
            return "Туннель переподключён"
        }
    }

    func revert() { draft = saved }

    func probe() {
        let proxy = draft.proxy
        perform("probe") { [weak self] in
            let r = await ProxyProbe.check(proxy)
            await MainActor.run { self?.lastProbe = r; self?.logProbe(r) }
            if !r.ok { throw Core.Failure(message: r.message) }
            return nil
        }
    }

    func reinstallCore() {
        perform("install") {
            try await Core.install()
            if TunnelSettings.load() != nil { try await Core.ctl("apply") }
            await MainActor.run { self.log("info", "core_installed", "Ядро переустановлено") }
            return "Ядро переустановлено"
        }
    }

    func uninstallCore() {
        perform("uninstall") { [weak self] in
            try? await Core.setTerminalEnv(false, directDomains: [])
            try await Core.uninstall()
            await MainActor.run {
                self?.log("info", "core_removed", "Ядро удалено, kill switch снят")
            }
            return "Ядро удалено, kill switch снят"
        }
    }

    func setLaunchAtLogin(_ on: Bool) {
        Core.setLaunchAtLogin(on)
        launchAtLogin = Core.launchAtLogin
    }
}
