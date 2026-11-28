import AppKit
import SwiftUI

/// Главное окно всегда показывается при запуске и при клике по иконке в Dock,
/// даже если в прошлый раз его закрыли или оно осталось на другом рабочем столе.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // SwiftUI показывает окно не сразу: пробуем несколько раз, пока оно не станет видимым.
        for delay in [0.3, 0.8, 1.5, 2.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { Self.showMainWindow(onlyIfHidden: true) }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Self.showMainWindow()
        return true
    }

    @MainActor static func showMainWindow(onlyIfHidden: Bool = false) {
        guard let w = NSApp.windows.first(where: { $0.identifier?.rawValue == "main" }) else { return }
        if onlyIfHidden && w.isVisible && w.isOnActiveSpace { return }
        NSApp.activate(ignoringOtherApps: true)
        // Окно переходит на текущий рабочий стол.
        w.collectionBehavior.insert(.moveToActiveSpace)
        if w.isMiniaturized { w.deminiaturize(nil) }
        w.makeKeyAndOrderFront(nil)
    }
}

@main
struct LumenApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = Store()
    @AppStorage("theme") private var theme: ThemeChoice = .system

    init() {
        MainActor.assumeIsolated {
            IconExport.runIfRequested()
            DiagramExport.runIfRequested()
            SocialExport.runIfRequested()
            ProbeCLI.runIfRequested()
            UpdateCLI.runIfRequested()
            LinkSelfTest.runIfRequested()
            Snapshot.runIfRequested()
        }
    }

    var body: some Scene {
        Window("Lumen", id: "main") {
            Group {
                if store.showWizard { WizardView() } else { RootView() }
            }
                .environment(store)
                .frame(minWidth: 780, minHeight: 620)
                .background(WindowShot(store: store))
                .onAppear { theme.apply() }
                .onChange(of: theme) { _, t in t.apply() }
                .task { if WindowShot.dir == nil { store.startPolling() } }
                .background(WindowChrome(store: store))
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 860, height: 660)

        MenuBarExtra {
            MenuBarView().environment(store)
        } label: {
            Image(nsImage: MenuBarIcon.image(menuIcon))
        }
        .menuBarExtraStyle(.window)
    }

    private var menuIcon: MenuBarIcon.Kind {
        switch store.tunnelState {
        case .on: .on
        case .broken, .blockedByVPN: .problem
        default: .off
        }
    }
}

/// Заголовок окна как в Telegram и Fork.
/// В обычном окне — пустая панель инструментов (заголовок выше, кнопки окна внутри бокового меню).
/// На весь экран панель снимается: macOS при наведении к верху экрана показывает обычную
/// невысокую строку с кнопками окна. При выходе из полноэкранного режима панель возвращается.
struct WindowChrome: NSViewRepresentable {
    var store: Store

    func makeCoordinator() -> Coordinator { Coordinator(store: store) }

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { context.coordinator.attach(v.window) }
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if context.coordinator.window == nil {
            DispatchQueue.main.async { context.coordinator.attach(nsView.window) }
        }
    }

    @MainActor final class Coordinator {
        let store: Store
        weak var window: NSWindow?
        private var observers: [NSObjectProtocol] = []

        init(store: Store) { self.store = store }

        func attach(_ w: NSWindow?) {
            guard let w, window == nil else { return }
            window = w
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            applyWindowedToolbar(w)
            let nc = NotificationCenter.default
            observers.append(nc.addObserver(forName: NSWindow.willEnterFullScreenNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    w.toolbar = nil
                    self?.store.isFullScreen = true
                }
            })
            observers.append(nc.addObserver(forName: NSWindow.didExitFullScreenNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.applyWindowedToolbar(w)
                    self?.store.isFullScreen = false
                }
            })
        }

        private func applyWindowedToolbar(_ w: NSWindow) {
            let t = NSToolbar(identifier: "lumen.chrome")
            t.showsBaselineSeparator = false
            t.allowsUserCustomization = false
            w.toolbar = t
            w.toolbarStyle = .unified
        }
    }
}

// MARK: - Корневой экран: боковая панель + страница

enum Layout {
    /// Отступ плавающей боковой панели от краёв окна.
    static let inset: CGFloat = 8
    static let sidebarWidth: CGFloat = 92
    /// Место сверху панели под кнопки окна (закрыть / свернуть / развернуть).
    static let trafficLights: CGFloat = 40
    static var contentLeading: CGFloat { inset + sidebarWidth }
}

struct RootView: View {
    @Environment(Store.self) private var store

    var body: some View {
        HStack(spacing: 0) {
            Sidebar()
                .padding(.leading, Layout.inset)
                .padding(.vertical, Layout.inset)
            GeometryReader { geo in
                // Широкое окно (на весь экран или просто растянутое) — страницы в две колонки.
                let wide = geo.size.width >= 1000
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        PageBody()
                    }
                    .frame(maxWidth: wide ? min(geo.size.width - 96, 1180) : 640)
                    .padding(.horizontal, wide ? 48 : 36)
                    .padding(.top, 44)
                    .padding(.bottom, 32)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.never)
                .environment(\.isWide, wide)
                .environment(\.pageHeight, geo.size.height)
            }
        }
        .background(AppBackground())
        .overlay(alignment: .bottom) { Toast() }
        .ignoresSafeArea(.container, edges: .top)
    }
}

/// Боковое меню как в Telegram и Fork: скруглённая панель, кнопки окна внутри неё сверху,
/// под ними пункты — иконка с подписью.
struct Sidebar: View {
    @Environment(Store.self) private var store

    var body: some View {
        VStack(spacing: 4) {
            Color.clear.frame(height: store.isFullScreen ? 10 : Layout.trafficLights)
            ForEach(Store.Page.allCases) { p in
                SidebarItem(page: p, selected: store.page == p,
                            badge: p == .journal && store.unseenProblems) { store.page = p }
            }
            Spacer()
            VStack(spacing: 6) {
                StatusOrb(tone: overviewTone(store.tunnelState), size: 24)
                Text(shortState).font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(overviewTone(store.tunnelState).color)
                    .multilineTextAlignment(.center)
            }
            .padding(.bottom, 14)
            .help(stateTitle(store.tunnelState))
        }
        .frame(width: Layout.sidebarWidth)
        .frame(maxHeight: .infinity)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.border))
    }

    private var shortState: String {
        switch store.tunnelState {
        case .on: "Вкл"
        case .starting: "…"
        case .broken: "Сбой"
        case .blockedByVPN: "VPN"
        case .noProxy, .notInstalled: "Не настроен"
        case .off: "Выкл"
        }
    }
}

struct SidebarItem: View {
    var page: Store.Page
    var selected: Bool
    var badge: Bool = false
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: selected ? page.iconSelected : page.icon)
                    .font(.system(size: 19, weight: .regular))
                    .frame(height: 22)
                    .overlay(alignment: .topTrailing) {
                        if badge {
                            Circle().fill(Palette.loss).frame(width: 8, height: 8)
                                .overlay(Circle().strokeBorder(Palette.surface, lineWidth: 1.5))
                                .offset(x: 5, y: -2)
                        }
                    }
                Text(page.shortTitle).font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(selected ? Palette.accent : (hover ? Palette.silver : Palette.silverDim))
            .frame(width: Layout.sidebarWidth - 14, height: 58)
            .background(selected ? Palette.accent.opacity(0.10) : (hover ? Palette.surface2 : .clear),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.14), value: hover)
        .animation(.easeOut(duration: 0.14), value: selected)
    }
}

extension Store.Page {
    var shortTitle: String {
        switch self {
        case .overview: "Обзор"
        case .proxy: "Прокси"
        case .routes: "Маршруты"
        case .killswitch: "Kill switch"
        case .ip: "IP"
        case .journal: "Журнал"
        case .settings: "Настройки"
        }
    }
    var iconSelected: String {
        switch self {
        case .overview: "house.fill"
        case .proxy: "globe"
        case .routes: "arrow.triangle.branch"
        case .killswitch: "shield.lefthalf.filled"
        case .ip: "gauge.with.needle.fill"
        case .journal: "list.bullet.rectangle.fill"
        case .settings: "slider.horizontal.3"
        }
    }
}

struct BrandMark: View {
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: Radius.card)
                .fill(Palette.surface2)
                .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Palette.borderStrong))
                .frame(width: 44, height: 44)
                .overlay(
                    Image(systemName: "point.3.filled.connected.trianglepath.dotted")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Palette.accent)
                )
            Circle().fill(Palette.accent).frame(width: 9, height: 9).offset(x: 3, y: 3)
        }
    }
}

struct Toast: View {
    @Environment(Store.self) private var store

    var body: some View {
        Group {
            if let e = store.error {
                Banner(tone: .bad, text: e)
            } else if let n = store.notice {
                Banner(tone: .ok, text: n)
            }
        }
        .frame(maxWidth: 520)
        .padding(.bottom, 18)
        .padding(.leading, Layout.contentLeading)
        .animation(.easeOut(duration: 0.2), value: store.error)
        .animation(.easeOut(duration: 0.2), value: store.notice)
        .onTapGesture { store.error = nil; store.notice = nil }
    }
}

// MARK: - Общие подписи состояний

func overviewTone(_ s: Store.TunnelState) -> Tone {
    switch s {
    case .on: .ok
    case .broken, .notInstalled: .bad
    case .blockedByVPN, .noProxy, .starting: .warn
    case .off: .idle
    }
}

func stateTitle(_ s: Store.TunnelState) -> String {
    switch s {
    case .notInstalled: "Ядро не установлено"
    case .noProxy: "Прокси не указан"
    case .off: "Туннель выключен"
    case .starting: "Включаю…"
    case .on: "Туннель активен"
    case .broken: "Туннель упал"
    case .blockedByVPN: "Мешает другой VPN"
    }
}

// MARK: - Меню в строке меню

struct MenuBarView: View {
    @Environment(Store.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                StatusOrb(tone: overviewTone(store.tunnelState), size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(stateTitle(store.tunnelState)).font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.fg)
                    Text(store.killSwitchOn ? "Kill switch для Anthropic включён"
                         : (store.coreInstalled && !store.killSwitchWanted ? "Kill switch выключен" : "Kill switch не активен"))
                        .font(.system(size: 12))
                        .foregroundStyle(store.killSwitchOn ? Palette.ok : Palette.loss)
                }
                Spacer()
            }
            switch store.tunnelState {
            case .on, .broken:
                Button("Отключить") { store.disconnect() }.buttonStyle(SecondaryButtonStyle())
            case .starting:
                Text(store.step ?? "Подключаю…").font(.system(size: 12)).foregroundStyle(Palette.silverDim)
            case .noProxy:
                Button("Указать прокси…") {
                    store.page = .overview
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                .buttonStyle(PrimaryButtonStyle())
            default:
                Button("Подключить") { store.connect() }.buttonStyle(PrimaryButtonStyle())
                    .disabled(store.busy != nil)
            }
            if let e = store.error { Text(e).font(.system(size: 12)).foregroundStyle(Palette.loss) }
            CardDivider()
            HStack {
                Button("Открыть окно") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                .buttonStyle(.plain).foregroundStyle(Palette.silver)
                Spacer()
                Button("Выйти") { NSApp.terminate(nil) }
                    .buttonStyle(.plain).foregroundStyle(Palette.silverDim)
            }
            .font(.system(size: 13))
        }
        .padding(16)
        .frame(width: 290)
        .background(Palette.surface)
    }
}
