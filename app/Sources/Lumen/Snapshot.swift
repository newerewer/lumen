import AppKit
import SwiftUI

/// Снимки экранов для проверки вёрстки без запуска окна:
///   LUMEN_SNAPSHOT_DIR=/path ./Lumen   → PNG каждой страницы в разных состояниях.
/// Ядро и сеть не трогаются: состояние подставляется вручную.
@MainActor
enum Snapshot {
    static func runIfRequested() {
        guard let dir = ProcessInfo.processInfo.environment["LUMEN_SNAPSHOT_DIR"] else { return }
        let out = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        let ks = KillSwitchState(pf_enabled: true, rules_loaded: true, anchor_hooked: true)
        let on = CoreStatus(running: true, tun_up: true, active: true, tun_if: "utun199", term_port: 20807,
                            egress_if: "utun199", other_vpn_if: "", killswitch: ks)
        let blocked = CoreStatus(running: false, tun_up: false, active: false, tun_if: "utun199", term_port: 20807,
                                 egress_if: "utun226", other_vpn_if: "utun226", killswitch: ks)

        var settings = TunnelSettings()
        settings.proxy = ProxySettings(server: "203.0.113.10", port: 1080, username: "user", password: "secret")
        settings.direct_domains = ["corp.example.com"]
        settings.exclude_addresses = ["203.0.113.5/32", "198.51.100.7/32"]

        let cases: [(String, Store.Page, CoreStatus?, Bool)] = [
            ("overview-on", .overview, on, true),
            ("overview-happ", .overview, blocked, true),
            ("overview-notinstalled", .overview, nil, false),
            ("proxy", .proxy, on, true),
            ("routes", .routes, on, true),
            ("killswitch", .killswitch, on, true),
            ("settings", .settings, on, true),
        ]
        snapshotMode = true
        do {
            var parsedSettings = settings
            parsedSettings.proxy.server = "203.0.113.10"
            let w = Store(preview: parsedSettings)
            w.coreInstalled = false
            w.status = on
            w.lastProbe = ProxyProbe.Result(ok: true, message: "", millis: 74)
            for (name, step) in [("wizard-1-proxy", WizardView.Step.proxy), ("wizard-2-apps", .apps)] {
                renderView(WizardView(step: step).environment(w), name, out)
            }
            w.phases = [.probe: .ok, .vpn: .ok, .core: .run, .apply: .pending, .terminal: .pending,
                        .tunnel: .pending, .login: .pending]
            renderView(WizardView(step: .install).environment(w), "wizard-3-install", out)
            w.phases = [.probe: .ok, .vpn: .ok, .core: .ok, .apply: .ok, .terminal: .ok,
                        .tunnel: .warn("Трафик держит другой VPN (utun226). Выключите его сами — туннель поднимется по кнопке"),
                        .login: .ok]
            renderView(WizardView(step: .install).environment(w), "wizard-3-install-happ", out)
            renderView(WizardView(step: .done).environment(w), "wizard-4-done", out)
            w.blockedByVPN = "utun226"
            renderView(WizardView(step: .done).environment(w), "wizard-4-done-happ", out)
        }
        do {
            let first = Store(preview: TunnelSettings())
            first.hasSettings = false
            first.coreInstalled = false
            render(first, "first-run", out)
        }
        for (name, page, status, installed) in cases {
            let store = Store(preview: settings)
            store.page = page
            store.status = status
            store.coreInstalled = installed
            store.terminalEnv = true
            if name == "overview-on" {
                store.lastProbe = ProxyProbe.Result(ok: true, message: "Прокси работает, api.anthropic.com доступен", millis: 74)
                store.tunnelSince = Date().addingTimeInterval(-(7 * 3600 + 46 * 60))
            }
            render(store, name, out)
        }
        // Вкладка «IP»: проверка по кнопке и при выключенном туннеле; IP сменился после проверки.
        let trust = IPTrust(t: Date().addingTimeInterval(-3 * 3600).timeIntervalSince1970, ip: "203.0.113.10",
                            country: "NL", seen_by_claude: true, type: "residential", provider: "Test ISP",
                            asn: "AS64500", risk: 5, hosting: false, mobile: false, tor: false,
                            proxy_proxycheck: false, proxy_ipapi: false, restricted: false, score: 95,
                            verdict: "clean", sources: ["claude.ai", "proxycheck.io", "ip-api.com"])
        for (name, st) in [("ip-tunnel-off", blocked), ("ip-changed", on)] {
            var s = st
            s.trust = trust
            if name == "ip-changed" {
                s.exit = ExitInfo(ip: "198.51.100.20", country: "DE", city: "", org: "", t: Date().timeIntervalSince1970)
            }
            let store = Store(preview: settings)
            store.page = .ip
            store.status = s
            store.coreInstalled = true
            render(store, name, out)
        }
        do {
            let list = InfoList {
                InfoRow(icon: "globe", title: "Прокси", value: "не указан", action: {}, highlighted: true)
                RowDivider()
                InfoRow(icon: "shield.lefthalf.filled", title: "Kill switch", value: "Не установлен", tone: .bad, action: {}, highlighted: true)
                RowDivider()
                InfoRow(icon: "arrow.triangle.branch", title: "Через прокси", value: "4 приложения", action: {})
                RowDivider()
                InfoRow(icon: "list.bullet.rectangle", title: "Журнал", value: "Сбоев нет", tone: .ok, action: {})
            }
            renderView(list.padding(20).background(Palette.bg), "inforow-hover", out)
        }
        do {
            var noProxy = settings
            noProxy.proxy = ProxySettings()
            let store = Store(preview: noProxy)
            store.page = .ip
            store.coreInstalled = false
            var t = trust
            t.ip = "192.0.2.33"; t.via = "direct"; t.country = "RU"; t.seen_by_claude = false
            t.restricted = true; t.score = 0; t.verdict = "bad"; t.sources = ["proxycheck.io", "ip-api.com"]
            store.directTrust = t
            render(store, "ip-direct", out)
        }
        exit(0)
    }

    private static func renderView<V: View>(_ v: V, _ name: String, _ out: URL) {
        let view = v.frame(width: 760, height: 640).environment(\.colorScheme, .dark)
        let r = ImageRenderer(content: view)
        r.scale = 2
        guard let img = r.nsImage, let tiff = img.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: out.appendingPathComponent("\(name).png"))
    }

    private static func render(_ store: Store, _ name: String, _ out: URL) {
        let view = SnapshotFrame { PageBody() }.environment(store)
        let r = ImageRenderer(content: view)
        r.scale = 2
        guard let img = r.nsImage, let tiff = img.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: out.appendingPathComponent("\(name).png"))
    }
}

/// Снимок настоящего окна (с кнопками окна и полями ввода), без доступа к записи экрана:
///   LUMEN_WINDOW_SHOT=/dir open -n "Lumen.app"  →  /dir/window-*.png, затем выход.
/// Состояние подставляется вручную, ядро не опрашивается, файлы настроек не пишутся.
struct WindowShot: NSViewRepresentable {
    var store: Store
    static var dir: String? { ProcessInfo.processInfo.environment["LUMEN_WINDOW_SHOT"] }

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        guard let dir = Self.dir else { return v }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(800))
            guard let window = v.window else { exit(2) }
            snapshotMode = true
            window.setContentSize(NSSize(width: 900, height: 680))
            let out = URL(fileURLWithPath: dir, isDirectory: true)
            try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

            var s = TunnelSettings()
            s.proxy = ProxySettings(server: "203.0.113.10", port: 1080, username: "user", password: "secret")
            let ks = KillSwitchState(pf_enabled: true, rules_loaded: true, anchor_hooked: true)

            store.showWizard = true
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-wizard.png"))

            // «Обзор»: не настроено → отключено → подключено.
            store.showWizard = false
            store.page = .overview
            store.hasSettings = false
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-overview-noproxy.png"))
            store.saved = s; store.draft = s; store.hasSettings = true; store.coreInstalled = true
            store.status = CoreStatus(running: false, tun_up: false, active: false, tun_if: "utun199", term_port: 20807,
                                      egress_if: "en0", other_vpn_if: "", killswitch: ks)
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-overview-off.png"))

            store.saved = s; store.draft = s; store.hasSettings = true; store.coreInstalled = true
            store.status = CoreStatus(running: true, tun_up: true, active: true, tun_if: "utun199", term_port: 20807,
                                      egress_if: "utun199", other_vpn_if: "", killswitch: ks)
            store.showWizard = false
            do {
                let c = window.standardWindowButton(.closeButton)
                let f = c.flatMap { $0.superview?.convert($0.frame, to: nil) } ?? .zero
                let info = "windowed toolbar=\(window.toolbar == nil ? "нет" : "есть") style=\(window.toolbarStyle.rawValue) " +
                    "closeHidden=\(c?.isHidden ?? true) alpha=\(c?.alphaValue ?? -1) closeFrame=\(f) " +
                    "titlebarHeight=\(window.frame.height - window.contentLayoutRect.height) winHeight=\(window.frame.height)"
                try? info.write(to: out.appendingPathComponent("windowed.txt"), atomically: true, encoding: .utf8)
            }
            NSApp.appearance = NSAppearance(named: .darkAqua)
            for page in [Store.Page.overview, .proxy, .routes, .ip, .settings] {
                store.page = page
                try? await Task.sleep(for: .milliseconds(500))
                capture(window, out.appendingPathComponent("window-\(page.rawValue).png"))
            }
            // Kill switch: включён и выключен переключателем.
            store.page = .killswitch
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-killswitch.png"))
            let onStatus = store.status
            store.status?.killswitch = KillSwitchState(pf_enabled: false, rules_loaded: false, anchor_hooked: true, wanted: false)
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-killswitch-off.png"))
            store.page = .overview
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-overview-ksoff.png"))
            store.status = onStatus

            // Журнал: примерные события за два дня и результат проверки.
            let now = Date().timeIntervalSince1970
            func e(_ ago: Double, _ src: String, _ lvl: String, _ kind: String, _ msg: String) -> LumenEvent {
                LumenEvent(t: now - ago, src: src, lvl: lvl, kind: kind, msg: msg)
            }
            store.events = [
                e(60, "app", "ok", "diag", "Проверка: всё в порядке"),
                e(600, "core", "ok", "tunnel_up", "Туннель снова работает, перерыв 40 с"),
                e(640, "core", "warn", "singbox_restart", "sing-box перезапустился"),
                e(640, "core", "bad", "tunnel_down", "Туннель перестал работать: интерфейс utun199 пропал"),
                e(3600, "core", "warn", "ks_pf", "pf выключила другая программа — kill switch включил его снова"),
                e(7200, "app", "ok", "probe_ok", "Прокси отвечает за 182 мс"),
                e(7210, "core", "ok", "tunnel_on", "Туннель включён"),
                e(90000, "core", "info", "tunnel_off", "Туннель выключен"),
                e(91000, "core", "warn", "other_vpn", "Трафик держит другой VPN (интерфейс utun226)"),
                e(91010, "core", "warn", "other_vpn", "Трафик держит другой VPN (интерфейс utun226)"),
                e(95000, "core", "info", "boot", "Mac перезагружен"),
            ]
            store.diagnostics = [
                DiagItem(id: "proxy", tone: .ok, title: "Прокси отвечает", detail: "SOCKS5 · 203.0.113.10:1080 · 182 мс"),
                DiagItem(id: "tunnel", tone: .ok, title: "Туннель работает", detail: "Интерфейс utun199"),
                DiagItem(id: "anthropic", tone: .ok, title: "Anthropic отвечает через туннель", detail: "api.anthropic.com · HTTP 404 · 412 мс"),
                DiagItem(id: "ks", tone: .ok, title: "Kill switch работает", detail: "pf включён, правило для Anthropic загружено"),
                DiagItem(id: "direct", tone: .ok, title: "Прямой путь к Anthropic закрыт", detail: "Пробное соединение через en0 в обход туннеля отклонил файрвол"),
            ]
            store.diagnosticsAt = Date(timeIntervalSince1970: now - 60)
            store.journalSeen = 0
            store.page = .overview
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-overview-journal.png"))
            store.page = .journal
            try? await Task.sleep(for: .milliseconds(600))
            capture(window, out.appendingPathComponent("window-journal.png"))
            NSApp.appearance = NSAppearance(named: .aqua)
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-journal-light.png"))

            // Выход, обновление, отложенные маршруты, прокси, маршруты.
            NSApp.appearance = NSAppearance(named: .darkAqua)
            store.status?.exit = ExitInfo(ip: "203.0.113.10", country: "NL", city: "Amsterdam", org: "AS64500 Example", t: now - 300)
            store.status?.proxy_state = "ok"
            store.update = Updater.Release(version: "0.4.0", page: URL(string: "https://github.com/newerewer/lumen/releases")!,
                                           dmg: URL(string: "https://github.com/newerewer/lumen/releases/download/v0.4.0/Lumen-0.4.0-arm64.dmg"), sha: nil, notes: "")
            store.page = .overview
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-overview-exit.png"))
            store.update = nil
            store.status?.pending = true
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-overview-pending.png"))
            store.page = .routes
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-routes-pending.png"))
            store.status?.pending = false
            store.status?.proxy_state = "bad"
            store.page = .overview
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-overview-proxy-down.png"))
            store.status?.proxy_state = "ok"
            store.page = .proxy
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-proxy.png"))
            store.draft.proxy.server = "198.51.100.20"
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-proxy-dirty.png"))
            store.draft = store.saved
            // Сервер по ссылке VLESS и подписка со списком серверов.
            var vl = store.saved
            vl.proxy = (try? ProxyParser.parseOrExplain("vless://0b7c3c5e-1111-4222-8333-123456789abc@203.0.113.7:443?security=reality&sni=www.microsoft.com&fp=chrome&pbk=jNXHt1yRo0vDuchQlIP6Z0ZvjT3KtzVI-T4E7RoLJS0&sid=6ba85179e30d4fc2&flow=xtls-rprx-vision#%F0%9F%87%B3%F0%9F%87%B1%20Amsterdam").get()) ?? vl.proxy
            store.saved = vl; store.draft = vl
            store.page = .proxy
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-proxy-vless.png"))
            store.page = .overview
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-overview-vless.png"))
            let subLinks = [
                "vless://0b7c3c5e-1111-4222-8333-123456789abc@203.0.113.7:443?security=reality&sni=www.microsoft.com&pbk=jNXHt1yRo0vDuchQlIP6Z0ZvjT3KtzVI-T4E7RoLJS0&flow=xtls-rprx-vision#%F0%9F%87%B3%F0%9F%87%B1%20Amsterdam",
                "vless://0b7c3c5e-1111-4222-8333-123456789abc@198.51.100.8:443?security=reality&sni=www.apple.com&pbk=jNXHt1yRo0vDuchQlIP6Z0ZvjT3KtzVI-T4E7RoLJS0#%F0%9F%87%A9%F0%9F%87%AA%20Frankfurt",
                "hy2://pw@203.0.113.9:8443?obfs=salamander&obfs-password=x#%F0%9F%87%AB%F0%9F%87%AE%20Helsinki%20UDP",
                "vless://0b7c3c5e-1111-4222-8333-123456789abc@198.51.100.9:443?security=reality&pbk=jNXHt1yRo0vDuchQlIP6Z0ZvjT3KtzVI-T4E7RoLJS0&type=xhttp#%F0%9F%87%B8%F0%9F%87%AA%20Stockholm%20XHTTP",
            ]
            var sd = SubscriptionData(url: "https://sub.example.com/api/sub/AbCdEf123", fetched: Date(timeIntervalSince1970: now - 1800),
                                      title: "Example VPN", nodes: (try? Subscription.parse(body: subLinks.joined(separator: "\n"))) ?? [])
            sd.total = 100 * 1_073_741_824; sd.download = 37 * 1_073_741_824; sd.expire = Date(timeIntervalSince1970: now + 40 * 86400)
            store.subscription = sd
            var sub = store.saved
            sub.subscription = SubscriptionSettings(url: sd.url, selected: sd.nodes.first?.name)
            sub.proxy = sd.nodes.first?.proxy ?? sub.proxy
            store.saved = sub; store.draft = sub
            store.page = .proxy
            try? await Task.sleep(for: .milliseconds(600))
            capture(window, out.appendingPathComponent("window-proxy-subscription.png"))
            store.saved = s; store.draft = s; store.subscription = nil
            store.page = .settings
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-settings-toggles.png"))
            store.update = Updater.Release(version: "0.4.0", page: URL(string: "https://github.com/newerewer/lumen/releases")!,
                                           dmg: URL(string: "https://github.com/newerewer/lumen/releases/download/v0.4.0/Lumen-0.4.0-arm64.dmg"),
                                           sha: nil, notes: "")
            store.singboxVersion = "1.14.4"
            store.coreUpToDate = false
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-settings-update.png"))
            store.update = nil
            store.coreUpToDate = true
            try? await Task.sleep(for: .milliseconds(400))
            capture(window, out.appendingPathComponent("window-settings-uptodate.png"))
            // Репутация IP: чистый адрес и плохой.
            store.events.insert(LumenEvent(t: now - 290, src: "core", lvl: "info", kind: "ip_trust",
                                           msg: "Репутация IP выхода 203.0.113.10 (NL): 95 из 100"), at: 0)
            store.status?.trust = IPTrust(t: now - 290, ip: "203.0.113.10", country: "NL", seen_by_claude: true,
                                          type: "residential", provider: "Example Broadband", asn: "AS64500", risk: 5,
                                          hosting: false, mobile: false, tor: false, proxy_proxycheck: false, proxy_ipapi: false,
                                          restricted: false, score: 95, verdict: "clean",
                                          sources: ["claude.ai", "proxycheck.io", "ip-api.com"])
            store.page = .ip
            try? await Task.sleep(for: .milliseconds(600))
            capture(window, out.appendingPathComponent("window-ip.png"))
            store.status?.trust = IPTrust(t: now - 60, ip: "198.51.100.20", country: "DE", seen_by_claude: true,
                                          type: "hosting", provider: "Example Cloud", asn: "AS64501", risk: 66,
                                          hosting: true, mobile: false, tor: false, proxy_proxycheck: true, proxy_ipapi: true,
                                          restricted: false, score: 0, verdict: "bad",
                                          sources: ["claude.ai", "proxycheck.io", "ip-api.com"])
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-ip-bad.png"))
            NSApp.appearance = NSAppearance(named: .aqua)
            store.status?.trust = IPTrust(t: now - 290, ip: "203.0.113.10", country: "NL", seen_by_claude: true,
                                          type: "residential", provider: "Example Broadband", asn: "AS64500", risk: 5,
                                          hosting: false, mobile: false, tor: false, proxy_proxycheck: false, proxy_ipapi: false,
                                          restricted: false, score: 95, verdict: "clean",
                                          sources: ["claude.ai", "proxycheck.io", "ip-api.com"])
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-ip-light.png"))
            NSApp.appearance = NSAppearance(named: .darkAqua)
            store.ping = PingResult(proxyMs: 38, claudeMs: 184, error: nil, at: Date())
            var meterDemo = TrafficMeter()
            let st0 = now - 361
            meterDemo.feed(CoreStats(started: st0, up: 1_000, down: 2_000, conns: [.init(i: "a", u: 1_000, d: 2_000, p: true)]),
                           at: Date(timeIntervalSince1970: now - 3))
            meterDemo.feed(CoreStats(started: st0, up: 16_900_000, down: 4_830_000,
                                     conns: [.init(i: "a", u: 16_850_000, d: 4_720_000, p: true)]),
                           at: Date(timeIntervalSince1970: now))
            store.traffic = meterDemo.value
            store.status?.stats = CoreStats(started: st0, up: 16_900_000, down: 4_830_000, conns: [])
            store.page = .overview
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-overview-trust.png"))
            store.page = .settings
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-settings-autostart.png"))
            store.saved = s; store.draft = s
            NSApp.appearance = NSAppearance(named: .aqua)
            NSApp.appearance = NSAppearance(named: .aqua)
            for page in [Store.Page.overview, .proxy, .routes, .ip, .settings] {
                store.page = page
                try? await Task.sleep(for: .milliseconds(500))
                capture(window, out.appendingPathComponent("window-\(page.rawValue)-light.png"))
            }
            store.showWizard = true
            try? await Task.sleep(for: .milliseconds(500))
            capture(window, out.appendingPathComponent("window-wizard-light.png"))

            // Полноэкранный режим.
            NSApp.appearance = NSAppearance(named: .darkAqua)
            store.showWizard = false
            store.page = .proxy
            window.toggleFullScreen(nil)
            try? await Task.sleep(for: .milliseconds(2500))
            capture(window, out.appendingPathComponent("window-fullscreen.png"))
            for page in [Store.Page.overview, .proxy, .routes, .killswitch, .ip, .settings] {
                store.page = page
                try? await Task.sleep(for: .milliseconds(600))
                capture(window, out.appendingPathComponent("window-fullscreen-\(page.rawValue).png"))
            }
            let close = window.standardWindowButton(.closeButton)
            let info = "fullscreen=\(window.styleMask.contains(.fullScreen)) toolbar=\(window.toolbar == nil ? "нет" : "есть") " +
                "closeHidden=\(close?.isHidden ?? true) titlebarHeight=\(window.frame.height - window.contentLayoutRect.height)"
            try? info.write(to: out.appendingPathComponent("fullscreen.txt"), atomically: true, encoding: .utf8)
            window.toggleFullScreen(nil)
            try? await Task.sleep(for: .milliseconds(1500))
            exit(0)
        }
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    private func capture(_ window: NSWindow, _ url: URL) {
        guard let frameView = window.contentView?.superview,
              let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else { return }
        frameView.cacheDisplay(in: frameView.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

/// Тот же макет, что RootView, но без ScrollView (ImageRenderer его не рисует).
struct SnapshotFrame<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 0) {
            Sidebar().frame(height: 760 - 2 * Layout.inset)
                .padding(.leading, Layout.inset).padding(.vertical, Layout.inset)
            VStack(alignment: .leading, spacing: 20) { content }
                .frame(maxWidth: 640)
                .padding(.horizontal, 36).padding(.top, 44).padding(.bottom, 32)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(width: 860, height: 760)
        .background(AppBackground())
        .environment(\.colorScheme, .dark)
    }
}

struct PageBody: View {
    @Environment(Store.self) private var store
    var body: some View {
        switch store.page {
        case .overview: OverviewPage()
        case .proxy: ProxyPage()
        case .routes: RoutesPage()
        case .killswitch: KillSwitchPage()
        case .ip: IPPage()
        case .journal: JournalPage()
        case .settings: SettingsPage()
        }
    }
}
