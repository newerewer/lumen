import AppKit
import Network
import SwiftUI

// MARK: - Событие журнала

/// Одна запись журнала. Ядро пишет свои в /Library/Application Support/Lumen/events.log
/// (читаются через `ctl logs events`), приложение — свои в ~/Library/Application Support/Lumen/events.jsonl.
struct LumenEvent: Codable, Hashable {
    var t: Double
    var src: String     // core | app
    var lvl: String     // ok | info | warn | bad
    var kind: String
    var msg: String

    var date: Date { Date(timeIntervalSince1970: t) }
    var isProblem: Bool { lvl == "bad" || lvl == "warn" }
    var sourceTitle: String { src == "core" ? "Ядро" : "Lumen" }
    var tone: Tone {
        switch lvl {
        case "ok": .ok
        case "warn": .warn
        case "bad": .bad
        default: .idle
        }
    }

    static func parse(lines text: String) -> [LumenEvent] {
        let dec = JSONDecoder()
        return text.split(separator: "\n").compactMap { try? dec.decode(LumenEvent.self, from: Data($0.utf8)) }
    }
}

/// Журнал событий самого приложения: файл только для владельца, хранится 7 дней.
@MainActor
enum AppEventLog {
    static var url: URL { TunnelSettings.directory.appendingPathComponent("events.jsonl") }
    static let keep: TimeInterval = 7 * 86400

    static func add(_ lvl: String, _ kind: String, _ msg: String) {
        guard !snapshotMode else { return }
        let e = LumenEvent(t: Date().timeIntervalSince1970.rounded(), src: "app", lvl: lvl, kind: kind, msg: msg)
        guard var data = try? JSONEncoder().encode(e) else { return }
        data.append(0x0A)
        let fm = FileManager.default
        try? fm.createDirectory(at: TunnelSettings.directory, withIntermediateDirectories: true,
                                attributes: [.posixPermissions: 0o700])
        if !fm.fileExists(atPath: url.path) {
            fm.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        guard let h = try? FileHandle(forWritingTo: url) else { return }
        defer { try? h.close() }
        _ = try? h.seekToEnd()
        try? h.write(contentsOf: data)
    }

    static func load() -> [LumenEvent] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        let all = LumenEvent.parse(lines: text)
        let cut = Date().timeIntervalSince1970 - keep
        let fresh = all.filter { $0.t >= cut }
        // Старые записи убираем, когда их набирается заметное количество.
        if all.count - fresh.count > 200 {
            let enc = JSONEncoder()
            let body = fresh.compactMap { try? enc.encode($0) }.map { String(decoding: $0, as: UTF8.self) }.joined(separator: "\n")
            let tmp = TunnelSettings.directory.appendingPathComponent(".events.jsonl.tmp")
            FileManager.default.createFile(atPath: tmp.path, contents: Data((body + "\n").utf8),
                                           attributes: [.posixPermissions: 0o600])
            _ = try? FileManager.default.replaceItemAt(url, withItemAt: tmp)
        }
        return fresh
    }

    static func clear() {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try? Data().write(to: url)
    }
}

// MARK: - Проверка «всё ли работает»

struct DiagItem: Identifiable {
    var id: String
    var tone: Tone
    var title: String
    var detail: String
}

private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func take() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}

enum Diagnostics {
    /// Адрес api.anthropic.com из диапазона, который закрывает kill switch.
    static let anthropicIP = "160.79.104.10"

    static func run(settings: TunnelSettings, status: CoreStatus?, coreInstalled: Bool) async -> [DiagItem] {
        async let proxy = proxyItem(settings.proxy)
        async let anthropic = anthropicItem(status)
        async let direct = directItem(status, coreInstalled: coreInstalled)
        var items = [await proxy, tunnelItem(status, coreInstalled: coreInstalled), await anthropic,
                     killSwitchItem(status, coreInstalled: coreInstalled), await direct]
        if let s = status, s.tun_up {
            items.append(exitItem(s, checkOn: settings.exit_check != false))
            if let t = s.trust, let score = t.score {
                items.append(DiagItem(id: "trust", tone: t.tone, title: "Репутация IP: \(score) из 100 — \(t.verdictTitle.lowercased())",
                                      detail: t.verdictDetail))
            }
            if s.onBackup {
                items.append(DiagItem(id: "backup", tone: .warn, title: "Работает запасной прокси",
                                      detail: "Основной не отвечал. Lumen вернётся на него сам, когда он оживёт"))
            }
        }
        if let s = status, !s.other_vpn_if.isEmpty {
            items.append(DiagItem(id: "vpn", tone: .warn, title: "Трафик держит другой VPN (\(s.other_vpn_if))",
                                  detail: "Lumen его не трогает. Пока он включён, туннель Lumen не поднимется"))
        }
        return items
    }

    static func proxyItem(_ p: ProxySettings) async -> DiagItem {
        guard !p.server.isEmpty else {
            return DiagItem(id: "proxy", tone: .idle, title: "Прокси не указан", detail: "Укажите его на вкладке «Прокси»")
        }
        let r = await ProxyProbe.check(p)
        let addr = "\(p.type.title) · \(p.server):\(p.port)"
        if r.ok {
            return DiagItem(id: "proxy", tone: .ok, title: "Прокси отвечает",
                            detail: addr + (r.millis.map { " · \($0) мс" } ?? ""))
        }
        return DiagItem(id: "proxy", tone: .bad, title: "Прокси не отвечает", detail: "\(addr): \(r.message)")
    }

    static func exitItem(_ s: CoreStatus, checkOn: Bool) -> DiagItem {
        guard checkOn else {
            return DiagItem(id: "exit", tone: .idle, title: "IP выхода не проверяется", detail: "Включается в «Настройках»")
        }
        guard let e = s.exit else {
            return DiagItem(id: "exit", tone: .warn, title: "IP выхода узнать не удалось",
                            detail: "Сервис ipinfo.io не ответил через прокси")
        }
        var detail = [e.city, e.org].filter { !$0.isEmpty }.joined(separator: " · ")
        detail += (detail.isEmpty ? "" : " · ") + "проверено " + Fmt.relative(Date(timeIntervalSince1970: e.t))
        return DiagItem(id: "exit", tone: .ok, title: "Anthropic видит " + Country.label(e), detail: detail)
    }

    static func tunnelItem(_ s: CoreStatus?, coreInstalled: Bool) -> DiagItem {
        guard coreInstalled else {
            return DiagItem(id: "tunnel", tone: .idle, title: "Ядро не установлено", detail: "Установится при первом «Подключить»")
        }
        guard let s else {
            return DiagItem(id: "tunnel", tone: .warn, title: "Ядро не отвечает", detail: "Переустановите ядро в «Настройках»")
        }
        if s.tun_up { return DiagItem(id: "tunnel", tone: .ok, title: "Туннель работает", detail: "Интерфейс \(s.tun_if)") }
        if s.active {
            return DiagItem(id: "tunnel", tone: .bad, title: "Туннель упал",
                            detail: "sing-box перезапускается. Запросы к Anthropic в это время никуда не уходят")
        }
        return DiagItem(id: "tunnel", tone: .idle, title: "Туннель выключен",
                        detail: "Включите его на «Обзоре», чтобы проверить путь через прокси")
    }

    static func anthropicItem(_ s: CoreStatus?) async -> DiagItem {
        guard s?.tun_up == true else {
            return DiagItem(id: "anthropic", tone: .idle, title: "Доступ к Anthropic не проверялся",
                            detail: "Туннель выключен")
        }
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/")!, timeoutInterval: 10)
        req.httpMethod = "HEAD"
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        let session = URLSession(configuration: cfg)
        defer { session.invalidateAndCancel() }
        let start = Date()
        do {
            let (_, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            return DiagItem(id: "anthropic", tone: .ok, title: "Anthropic отвечает через туннель",
                            detail: "api.anthropic.com · HTTP \(code) · \(ms) мс")
        } catch {
            return DiagItem(id: "anthropic", tone: .bad, title: "Anthropic недоступен через туннель",
                            detail: error.localizedDescription)
        }
    }

    static func killSwitchItem(_ s: CoreStatus?, coreInstalled: Bool) -> DiagItem {
        guard coreInstalled, let ks = s?.killswitch else {
            return DiagItem(id: "ks", tone: .idle, title: "Kill switch не установлен", detail: "Установится вместе с ядром")
        }
        if !ks.isWanted {
            return DiagItem(id: "ks", tone: .warn, title: "Kill switch выключен вручную",
                            detail: "Без туннеля запросы к Anthropic уйдут с вашего IP")
        }
        if ks.active {
            return DiagItem(id: "ks", tone: .ok, title: "Kill switch работает", detail: "pf включён, правило для Anthropic загружено")
        }
        var missing: [String] = []
        if !ks.pf_enabled { missing.append("pf выключен") }
        if !ks.anchor_hooked { missing.append("нет точки подключения правил") }
        if !ks.rules_loaded { missing.append("правило не загружено") }
        return DiagItem(id: "ks", tone: .bad, title: "Kill switch не активен", detail: missing.joined(separator: ", "))
    }

    /// Пробное TCP-соединение с Anthropic через Wi-Fi/Ethernet в обход туннеля. Делается, только если
    /// kill switch считает себя включённым: проверяем, что правило действительно режет. Данные не отправляются.
    static func directItem(_ s: CoreStatus?, coreInstalled: Bool) async -> DiagItem {
        let title = "Прямой путь к Anthropic"
        guard coreInstalled, let ks = s?.killswitch else {
            return DiagItem(id: "direct", tone: .idle, title: title + " не проверялся", detail: "Kill switch не установлен")
        }
        guard ks.isWanted else {
            return DiagItem(id: "direct", tone: .warn, title: title + " не закрыт",
                            detail: "Kill switch выключен. Проверку не делаю, чтобы не открыть соединение с вашего IP")
        }
        guard ks.active else {
            return DiagItem(id: "direct", tone: .bad, title: title + " не закрыт",
                            detail: "Правило kill switch не работает. Проверку не делаю, чтобы не открыть соединение с вашего IP")
        }
        guard let iface = await physicalInterface() else {
            return DiagItem(id: "direct", tone: .idle, title: title + " не проверялся", detail: "Нет подключения по Wi-Fi или Ethernet")
        }
        switch await probeDirect(iface) {
        case .refused:
            return DiagItem(id: "direct", tone: .ok, title: title + " закрыт",
                            detail: "Пробное соединение через \(iface.name) в обход туннеля отклонил файрвол")
        case .open:
            return DiagItem(id: "direct", tone: .bad, title: title + " открыт",
                            detail: "Соединение через \(iface.name) в обход туннеля прошло — kill switch не сработал. Оно сразу закрыто, данные не отправлялись")
        case .other(let m):
            return DiagItem(id: "direct", tone: .warn, title: title + ": не удалось проверить", detail: m)
        }
    }

    enum DirectResult { case refused, open, other(String) }

    static func probeDirect(_ iface: NWInterface) async -> DirectResult {
        let params = NWParameters.tcp
        params.requiredInterface = iface
        let conn = NWConnection(host: NWEndpoint.Host(anthropicIP), port: 443, using: params)
        let once = Once()
        return await withCheckedContinuation { cont in
            @Sendable func finish(_ r: DirectResult) {
                guard once.take() else { return }
                conn.cancel()
                cont.resume(returning: r)
            }
            conn.stateUpdateHandler = { st in
                switch st {
                case .ready:
                    finish(.open)
                case .waiting(let e), .failed(let e):
                    if case .posix(let code) = e, code == .ECONNREFUSED || code == .ECONNRESET {
                        finish(.refused)
                    } else {
                        finish(.other(e.localizedDescription))
                    }
                default:
                    break
                }
            }
            conn.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global().asyncAfter(deadline: .now() + 6) { finish(.other("Нет ответа за 6 секунд")) }
        }
    }

    /// Физический интерфейс с интернетом: сначала Ethernet, потом Wi-Fi.
    static func physicalInterface() async -> NWInterface? {
        for type in [NWInterface.InterfaceType.wiredEthernet, .wifi] {
            if let i = await firstInterface(type) { return i }
        }
        return nil
    }

    private static func firstInterface(_ type: NWInterface.InterfaceType) async -> NWInterface? {
        let m = NWPathMonitor(requiredInterfaceType: type)
        let once = Once()
        return await withCheckedContinuation { cont in
            m.pathUpdateHandler = { path in
                guard once.take() else { return }
                m.cancel()
                cont.resume(returning: path.status == .satisfied ? path.availableInterfaces.first { $0.type == type } : nil)
            }
            m.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                guard once.take() else { return }
                m.cancel()
                cont.resume(returning: nil)
            }
        }
    }
}

// MARK: - Сводка для «Обзора» и шапки журнала

extension Store {
    var incidents24h: [LumenEvent] {
        let cut = Date().timeIntervalSince1970 - 86400
        return events.filter { $0.lvl == "bad" && $0.t >= cut }
    }

    var journalHeadline: String {
        let list = incidents24h
        guard let last = list.first else { return "Сбоев за сутки нет" }
        return "Сбоев за сутки: \(list.count), последний — \(Fmt.relative(last.date))"
    }

    var journalTone: Tone { incidents24h.isEmpty ? .ok : .bad }

    var journalShort: String {
        let n = incidents24h.count
        return n == 0 ? "Сбоев нет" : "Сбоев за сутки: \(n)"
    }
}

enum Fmt {
    static let ru = Locale(identifier: "ru_RU")

    static func relative(_ d: Date) -> String {
        if Date().timeIntervalSince(d) < 60 { return "только что" }
        let f = RelativeDateTimeFormatter()
        f.locale = ru
        f.unitsStyle = .full
        return f.localizedString(for: d, relativeTo: Date())
    }

    static func time(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = ru
        f.dateFormat = "HH:mm:ss"
        return f.string(from: d)
    }

    static func stamp(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = ru
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: d)
    }

    static func day(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Сегодня" }
        if cal.isDateInYesterday(d) { return "Вчера" }
        let f = DateFormatter()
        f.locale = ru
        f.dateFormat = "d MMMM, EEEE"
        return f.string(from: d)
    }
}

// MARK: - Вкладка «Журнал»

struct SegmentPicker<T: Hashable>: View {
    var options: [(T, String)]
    @Binding var selection: T

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, title in
                let on = selection == value
                Button { selection = value } label: {
                    Text(title).font(.system(size: 12.5, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? Color.white : Palette.silverDim)
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background {
                            if on { RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.brandGradient) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Palette.field, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Palette.fieldBorder))
        .animation(.easeOut(duration: 0.15), value: selection)
    }
}

/// Подряд идущие одинаковые события сворачиваются в одну строку «×N».
struct EventGroup: Identifiable {
    var id: Int
    var event: LumenEvent
    var count: Int
}

struct JournalPage: View {
    @Environment(Store.self) private var store
    @State private var onlyProblems = false
    @State private var confirmClear = false
    @State private var showTech = false
    @State private var techSource = "core"
    @State private var techLines: [TechLine] = []
    @State private var techError: String?

    private static let limit = 300

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 18) {
                StatusOrb(tone: store.journalTone)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Журнал").font(.system(size: 28, weight: .bold)).foregroundStyle(Palette.fg)
                    Text(store.journalHeadline).font(.system(size: 14)).foregroundStyle(Palette.silverDim)
                }
                Spacer()
                Button { Task { await store.refreshEvents() } } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(IconButtonStyle())
                    .help("Обновить")
            }

            diagnosticsCard
            timelineCard
            techCard

            if !store.coreJournalAvailable && store.coreInstalled {
                Banner(tone: .warn, text: "События ядра появятся после его обновления: нажмите «Подключить» на «Обзоре» или «Переустановить ядро» в «Настройках».")
            }
        }
        .onAppear {
            store.markJournalSeen()
            Task { await store.refreshEvents() }
        }
        .confirmationDialog("Очистить журнал?", isPresented: $confirmClear) {
            Button("Очистить", role: .destructive) { store.clearJournal(); techLines = [] }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Будут удалены события Lumen и ядра, а также технические журналы sing-box и kill switch.")
        }
    }

    // MARK: проверка

    private var diagnosticsCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Проверка").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.fg)
                        Text(store.diagnosticsAt.map { "Проверено \(Fmt.relative($0))" }
                             ?? "Прокси, туннель, доступ к Anthropic и что прямой путь закрыт")
                            .font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint)
                    }
                    Spacer()
                    Button { store.runDiagnostics() } label: {
                        HStack(spacing: 6) {
                            if store.diagnosing { ProgressView().controlSize(.small).tint(.white) }
                            Text(store.diagnosing ? "Проверяю…" : "Проверить всё")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(store.diagnosing)
                }
                if let items = store.diagnostics {
                    CardDivider()
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(items) { CheckRow(tone: $0.tone, title: $0.title, detail: $0.detail) }
                    }
                }
            }
        }
    }

    // MARK: лента событий

    private var groups: [EventGroup] {
        let src = onlyProblems ? store.events.filter(\.isProblem) : store.events
        var out: [EventGroup] = []
        for e in src.prefix(Self.limit * 3) {
            if let last = out.last, last.event.kind == e.kind, last.event.msg == e.msg, last.event.src == e.src,
               Calendar.current.isDate(last.event.date, inSameDayAs: e.date) {
                out[out.count - 1].count += 1
            } else {
                out.append(EventGroup(id: out.count, event: e, count: 1))
            }
            if out.count >= Self.limit { break }
        }
        return out
    }

    private var timelineCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    SegmentPicker(options: [(false, "Все"), (true, "Проблемы")], selection: $onlyProblems)
                    Spacer()
                    Button("Скопировать") { copyEvents() }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(store.events.isEmpty)
                    Button("Очистить") { confirmClear = true }
                        .buttonStyle(SecondaryButtonStyle(tint: Palette.loss))
                        .disabled(store.events.isEmpty)
                }
                let list = groups
                if list.isEmpty {
                    Text(onlyProblems ? "Проблем не было." : "Пока пусто. Здесь появятся включения туннеля, сбои и проверки.")
                        .font(.system(size: 13)).foregroundStyle(Palette.silverFaint)
                        .padding(.vertical, 6)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(list) { g in
                            if g.id == 0 || !Calendar.current.isDate(list[g.id - 1].event.date, inSameDayAs: g.event.date) {
                                Text(Fmt.day(g.event.date))
                                    .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Palette.silverFaint)
                                    .textCase(.uppercase)
                                    .padding(.top, g.id == 0 ? 0 : 14).padding(.bottom, 6)
                            }
                            EventRow(group: g)
                        }
                    }
                }
            }
        }
    }

    private func copyEvents() {
        let text = store.events.reversed().map {
            "\(Fmt.stamp($0.date))  [\($0.sourceTitle)] \($0.lvl.uppercased())  \($0.msg)"
        }.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        store.notice = "Журнал скопирован"
    }

    // MARK: технические журналы

    private var techCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { showTech.toggle() }
                    if showTech { loadTech() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .rotationEffect(.degrees(showTech ? 90 : 0))
                        Text("Технические журналы").font(.system(size: 14, weight: .medium))
                        Spacer()
                        Text("sing-box и служба kill switch").font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint)
                    }
                    .foregroundStyle(Palette.fg)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showTech {
                    HStack {
                        SegmentPicker(options: [("core", "sing-box"), ("killswitch", "Kill switch")], selection: $techSource)
                        Spacer()
                        Button { loadTech() } label: { Image(systemName: "arrow.clockwise") }
                            .buttonStyle(IconButtonStyle())
                    }
                    .onChange(of: techSource) { loadTech() }

                    if let techError {
                        Text(techError).font(.system(size: 12.5)).foregroundStyle(Palette.loss)
                    } else if techLines.isEmpty {
                        Text("Пусто — значит, ошибок не было.").font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 3) {
                                ForEach(techLines) { l in
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Text(l.text).textSelection(.enabled)
                                        if l.count > 1 {
                                            Text("×\(l.count)").foregroundStyle(Palette.warn)
                                        }
                                    }
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(Palette.silver)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .padding(10)
                        }
                        .frame(maxHeight: 280)
                        .background(Palette.field, in: RoundedRectangle(cornerRadius: Radius.md))
                        .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(Palette.fieldBorder))
                    }
                }
            }
        }
    }

    private func loadTech() {
        let source = techSource
        Task {
            do {
                let text = try await Core.ctl("logs", source)
                techLines = TechLine.collapse(text)
                techError = nil
            } catch {
                techLines = []
                techError = store.coreInstalled ? error.localizedDescription : "Ядро не установлено"
            }
        }
    }
}

struct EventRow: View {
    var group: EventGroup

    var body: some View {
        let e = group.event
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(Fmt.time(e.date))
                .font(.system(size: 12, design: .monospaced)).foregroundStyle(Palette.silverFaint)
                .frame(width: 62, alignment: .leading)
            Circle().fill(e.tone.color).frame(width: 7, height: 7)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            Text(e.msg).font(.system(size: 13)).foregroundStyle(Palette.fg)
                .fixedSize(horizontal: false, vertical: true)
            if group.count > 1 {
                Text("×\(group.count)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.silverDim)
            }
            Spacer(minLength: 8)
            Text(e.sourceTitle)
                .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Palette.silverDim)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(Palette.surface2, in: Capsule())
        }
        .padding(.vertical, 5)
    }
}

/// Строка технического журнала; одинаковые подряд (без учёта времени и номера соединения) — одной строкой.
struct TechLine: Identifiable {
    var id: Int
    var text: String
    var count: Int

    private static let stamp = try! NSRegularExpression(pattern: #"^[+-]\d{4} \d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\s*"#)
    private static let ansi = try! NSRegularExpression(pattern: "\u{1B}\\[[0-9;]*m")
    private static let connID = try! NSRegularExpression(pattern: #"\[\d+ [\d.]+[mµn]?s\]\s*"#)

    static func key(_ s: String) -> String {
        var k = s
        for re in [stamp, connID] {
            k = re.stringByReplacingMatches(in: k, range: NSRange(k.startIndex..., in: k), withTemplate: "")
        }
        return k
    }

    static func collapse(_ text: String) -> [TechLine] {
        var out: [TechLine] = []
        var lastKey: String?
        for raw in text.split(separator: "\n") {
            // sing-box может красить уровни ANSI-кодами — в окне они не нужны.
            let plain = String(raw)
            let line = ansi.stringByReplacingMatches(in: plain, range: NSRange(plain.startIndex..., in: plain), withTemplate: "")
            let k = key(line)
            if k == lastKey {
                out[out.count - 1].count += 1
            } else {
                out.append(TechLine(id: out.count, text: line, count: 1))
                lastKey = k
            }
        }
        return out.reversed().enumerated().map { TechLine(id: $0.offset, text: $0.element.text, count: $0.element.count) }
    }
}
