import SwiftUI

/// Мастер первого запуска: слева панель с логотипом и вертикальными шагами, справа содержимое шага.
/// Прокси → Приложения → Настройка → Готово.
struct WizardView: View {
    @Environment(Store.self) private var store

    enum Step: Int, CaseIterable {
        case proxy, apps, install, done
        var label: String {
            switch self {
            case .proxy: "Прокси"
            case .apps: "Приложения"
            case .install: "Настройка"
            case .done: "Готово"
            }
        }
        var caption: String {
            switch self {
            case .proxy: "Сервер или подписка"
            case .apps: "Что пустить через прокси"
            case .install: "Ядро, kill switch, туннель"
            case .done: "Проверка маршрута"
            }
        }
    }

    @State var step: Step = .proxy
    @State private var forward = true

    var body: some View {
        HStack(spacing: 0) {
            StepRail(step: step)
                .padding(.leading, Layout.inset)
                .padding(.vertical, Layout.inset)
            Group {
                switch step {
                case .proxy: WizardProxyStep(next: { go(.apps) })
                case .apps: WizardAppsStep(back: { go(.proxy) }, next: { go(.install) })
                case .install: WizardInstallStep(back: { go(.apps) }, done: { go(.done) })
                case .done: WizardDoneStep()
                }
            }
            .id(step)
            .transition(.asymmetric(
                insertion: .offset(y: forward ? 18 : -18).combined(with: .opacity),
                removal: .opacity))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(AppBackground())
        .ignoresSafeArea(.container, edges: .top)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32), value: step)
    }

    private func go(_ s: Step) {
        forward = s.rawValue >= step.rawValue
        step = s
    }
}

/// Левая панель мастера: кнопки окна, логотип, шаги сверху вниз с соединительной линией.
struct StepRail: View {
    var step: WizardView.Step
    @Environment(Store.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: store.isFullScreen ? 10 : Layout.trafficLights)
            HStack(spacing: 10) {
                LumenMark(size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Lumen").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.fg)
                    Text("первый запуск").font(.system(size: 11.5)).foregroundStyle(Palette.silverFaint)
                }
            }
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 26)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(WizardView.Step.allCases, id: \.self) { s in
                    let done = s.rawValue < step.rawValue
                    let current = s == step
                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 0) {
                            ZStack {
                                Circle().fill(current ? AnyShapeStyle(Palette.brandGradient)
                                              : done ? AnyShapeStyle(Palette.accent.opacity(0.18))
                                              : AnyShapeStyle(Palette.surface2))
                                if done {
                                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(Palette.accentBright)
                                } else {
                                    Text("\(s.rawValue + 1)").font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(current ? .white : Palette.silverFaint)
                                }
                            }
                            .frame(width: 24, height: 24)
                            if s != .done {
                                Rectangle().fill(done ? Palette.accent.opacity(0.45) : Palette.border)
                                    .frame(width: 2, height: 30)
                            }
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.label).font(.system(size: 13, weight: current ? .semibold : .medium))
                                .foregroundStyle(current ? Palette.fg : done ? Palette.silver : Palette.silverFaint)
                            Text(s.caption).font(.system(size: 11.5)).foregroundStyle(Palette.silverFaint)
                                .lineLimit(1)
                        }
                        .padding(.top, 3)
                    }
                }
            }
            .padding(.horizontal, 18)

            Spacer()
            Text("Запросы к Anthropic никогда не уйдут с вашего IP — даже если прокси упадёт.")
                .font(.system(size: 11.5)).foregroundStyle(Palette.silverFaint)
                .fixedSize(horizontal: false, vertical: true)
                .padding(18)
        }
        .frame(width: 232)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.border))
    }
}

/// Маленький логотип Lumen (та же картинка, что иконка приложения).
struct LumenMark: View {
    var size: CGFloat
    var body: some View {
        AppIconArt()
            .scaleEffect(size / 824)
            .frame(width: size, height: size)
            .clipped()
    }
}

// MARK: - Каркас шага

struct WizardTitle: View {
    var title: String
    var sub: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 24, weight: .bold)).foregroundStyle(Palette.fg)
            if let sub {
                Text(sub).font(.system(size: 13.5)).foregroundStyle(Palette.silverDim)
                    .lineSpacing(2)
                    .frame(maxWidth: 480, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 54)
    }
}

/// Режим снимков экрана: без прокрутки (ImageRenderer её не рисует) и без запуска настройки.
@MainActor var snapshotMode = false

/// Содержимое шага с кнопками в конце (без отдельной полосы-подвала во всю ширину).
struct WizardStepFrame<Content: View, Footer: View>: View {
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    var body: some View {
        VStack(spacing: 0) {
            if snapshotMode {
                VStack(alignment: .leading, spacing: 0) { content }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) { content }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.never)
            }
            HStack(spacing: 10) { footer }
                .padding(.top, 12)
        }
        .padding(.horizontal, 40).padding(.bottom, 28)
    }
}

/// «Пропустить»: тихая кнопка в подвале, сразу в главное окно. Подключиться можно потом.
struct SkipButton: View {
    @Environment(Store.self) private var store
    @State private var hover = false
    var body: some View {
        Button { store.finishWizard() } label: {
            Text("Пропустить").font(.system(size: 13))
                .foregroundStyle(hover ? Palette.silver : Palette.silverDim)
                .padding(.horizontal, 8).padding(.vertical, 6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("Открыть программу без настройки — подключиться можно позже")
    }
}

// MARK: - Шаг 1. Прокси

struct WizardProxyStep: View {
    @Environment(Store.self) private var store
    var next: () -> Void

    @State private var input = ""
    @State private var check: ProxyProbe.Result?
    @State private var checking = false
    @State private var checkTask: Task<Void, Never>?
    @State private var proxyType: ProxyType = .socks5
    /// Вставили подписку: выбранный из неё сервер.
    @State private var subNode: String?

    private var trimmed: String { input.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isSubscription: Bool { Subscription.looksLikeSubscription(trimmed) }
    private var subData: SubscriptionData? { store.subscription.flatMap { $0.url == trimmed ? $0 : nil } }
    /// Есть схема (socks5://, vless://…) — тип из неё главнее переключателя.
    private var hasScheme: Bool { trimmed.contains("://") }
    private var parsed: ProxySettings? {
        if isSubscription { return subData?.node(named: subNode)?.proxy }
        return ProxyParser.parse(input, defaultType: proxyType)
    }
    private var problem: String? {
        guard hasInput, !isSubscription else { return nil }
        if case .failure(let e) = ProxyParser.parseOrExplain(input, defaultType: proxyType) { return e.message }
        return nil
    }
    private var hasInput: Bool { !trimmed.isEmpty }

    var body: some View {
        WizardStepFrame {
            WizardTitle(title: "Вставьте прокси или подписку",
                        sub: "Ссылку на сервер (vless://, trojan://, ss://, hysteria2://, anytls://), SOCKS5 или HTTP строкой в любом из обычных форматов, либо https-ссылку подписки. Дальше всё настроится само.")
            HStack(spacing: 10) {
            InputField("vless://…, 1.2.3.4:1080:логин:пароль или https://подписка", text: $input)
                .textFieldStyle(.plain)
                .font(.system(size: 14, design: .monospaced))
                .foregroundStyle(Palette.fg)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(Palette.fieldOnBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(problem != nil ? Palette.warn.opacity(0.7) : Palette.fieldBorder, lineWidth: 1.2))
                .padding(.top, 20)
                .onSubmit(submit)
                .onChange(of: input) { _, _ in
                    subNode = nil
                    if isSubscription { loadSubscription() } else { scheduleCheck() }
                }
            PasteButton { input = $0 }
                .padding(.top, 20)
            }

            if !hasScheme {
                HStack(spacing: 12) {
                    Text("Тип прокси").font(.system(size: 13)).foregroundStyle(Palette.silverDim)
                    ProxyTypePicker(selection: $proxyType)
                }
                .padding(.top, 12)
                .onChange(of: proxyType) { _, _ in scheduleCheck() }
            }

            Group {
                if hasInput {
                    if isSubscription { subscriptionCard } else if let p = parsed { parsedCard(p) } else {
                        Text(problem ?? "Не получилось разобрать")
                            .font(.system(size: 12)).foregroundStyle(Palette.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.top, 12)
        } footer: {
            SkipButton()
            Spacer()
            Button(action: submit) {
                HStack(spacing: 6) { Text("Дальше"); Image(systemName: "arrow.right") }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(parsed == nil)
            .keyboardShortcut(.defaultAction)
        }
        .onAppear {
            if let sub = store.draft.subscription, !sub.url.isEmpty {
                input = sub.url
                subNode = sub.selected
            } else if !store.draft.proxy.server.isEmpty, store.draft.proxy.type.isManual {
                let p = store.draft.proxy
                proxyType = p.type
                input = p.username.isEmpty ? "\(p.server):\(p.port)" : "\(p.server):\(p.port):\(p.username):\(p.password)"
            }
        }
    }

    @ViewBuilder private var subscriptionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if store.subscriptionBusy {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.mini)
                    Text("Загружаю подписку…").font(.system(size: 12)).foregroundStyle(Palette.silverDim)
                }
            } else if let d = subData {
                HStack(spacing: 10) {
                    Text("Сервер").font(.system(size: 12)).foregroundStyle(Palette.silverFaint)
                    Picker("", selection: Binding(get: { subNode ?? "" }, set: { subNode = $0; scheduleCheck() })) {
                        Text("Выберите сервер").tag("")
                        ForEach(d.usable) { n in Text(n.name).tag(n.name) }
                    }
                    .labelsHidden().frame(maxWidth: 320)
                    Spacer()
                    Text("серверов: \(d.usable.count)").font(.system(size: 12)).foregroundStyle(Palette.silverFaint)
                }
                if let p = parsed { parsedCard(p) }
            } else {
                Text(store.subscriptionError ?? "Подписка не загрузилась")
                    .font(.system(size: 12)).foregroundStyle(Palette.warn)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func loadSubscription() {
        checkTask?.cancel()
        check = nil
        let url = trimmed
        Task {
            await store.refreshSubscription(url)
            if let d = subData, d.usable.count >= 1, subNode == nil {
                subNode = d.usable.first?.name
                scheduleCheck()
            }
        }
    }

    private func parsedCard(_ p: ProxySettings) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !p.type.isManual {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                    GridRow { label("Протокол"); value(p.summary) }
                    GridRow { label("Сервер"); value(p.endpoint) }
                    if let n = p.name { GridRow { label("Имя"); value(n) } }
                }
            } else {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                GridRow {
                    label("Тип"); value(p.type.title)
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]); Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                }
                GridRow {
                    label("Адрес"); value(p.server)
                    label("Порт"); value(String(p.port))
                }
                GridRow {
                    label("Логин"); value(p.username.isEmpty ? "—" : p.username)
                    label("Пароль")
                    if p.password.isEmpty {
                        Text(p.username.isEmpty ? "—" : "пусто").font(.system(size: 12))
                            .foregroundStyle(p.username.isEmpty ? Palette.silverFaint : Palette.warn)
                    } else { value("····") }
                }
            }
            }
            Rectangle().fill(Palette.border.opacity(0.6)).frame(height: 1)
            HStack(spacing: 8) {
                if checking {
                    ProgressView().controlSize(.mini)
                    Text("Проверяю, отвечает ли сервер…").font(.system(size: 12)).foregroundStyle(Palette.silverDim)
                } else if let c = check {
                    Image(systemName: c.ok ? "checkmark.circle" : "exclamationmark.circle")
                        .foregroundStyle(c.ok ? Palette.ok : Palette.warn)
                    Text(c.ok ? "Сервер отвечает, Anthropic доступен" : c.message)
                        .font(.system(size: 12)).foregroundStyle(c.ok ? Palette.silver : Palette.warn)
                    if let ms = c.millis {
                        Text("· \(ms) мс").font(.system(size: 12).monospacedDigit()).foregroundStyle(Palette.silverFaint)
                    }
                }
            }
            .frame(minHeight: 18)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.border))
    }

    private func label(_ s: String) -> some View {
        Text(s).font(.system(size: 12)).foregroundStyle(Palette.silverFaint)
    }
    private func value(_ s: String) -> some View {
        Text(s).font(.system(size: 12, design: .monospaced)).foregroundStyle(Palette.fg).lineLimit(1)
    }

    /// Быстрая проверка с задержкой 0,7 с; не блокирует «Дальше» — настоящая будет на шаге настройки.
    private func scheduleCheck() {
        checkTask?.cancel()
        check = nil
        guard let p = parsed, !snapshotMode else { checking = false; return }
        checking = true
        checkTask = Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            let r = await ProxyProbe.check(p)
            guard !Task.isCancelled else { return }
            check = r
            checking = false
        }
    }

    private func submit() {
        guard let p = parsed else { return }
        checkTask?.cancel()
        store.draft.proxy = p
        store.draft.subscription = isSubscription ? SubscriptionSettings(url: trimmed, selected: subNode) : nil
        next()
    }
}

// MARK: - Шаг 2. Приложения

struct WizardAppsStep: View {
    @Environment(Store.self) private var store
    var back: () -> Void
    var next: () -> Void

    var body: some View {
        @Bindable var store = store
        WizardStepFrame {
            WizardTitle(title: "Что пустить через прокси",
                        sub: "Запросы к Anthropic идут через прокси всегда, из любой программы. Здесь — приложения, весь трафик которых тоже пойдёт через прокси. Остальное — напрямую.")
            Card(padding: 0) {
                AppRow(icon: .app("/Applications/Visual Studio Code.app"), title: "Visual Studio Code",
                       detail: "Всё приложение, включая расширения", isOn: $store.draft.apps.vscode)
                CardDivider()
                AppRow(icon: .app("/Applications/Visual Studio Code.app"), title: "Claude Code для VS Code",
                       detail: "Только расширение Anthropic", isOn: $store.draft.apps.claude_code_vscode)
                CardDivider()
                AppRow(icon: .app("/Applications/Claude.app"), title: "Claude Desktop",
                       detail: "Включая режим Code", isOn: $store.draft.apps.claude_desktop)
                CardDivider()
                AppRow(icon: .symbol("chevron.left.forwardslash.chevron.right"), title: "Claude Code CLI",
                       detail: "Команда claude в терминале", isOn: $store.draft.apps.claude_code_cli)
                CardDivider()
                AppRow(icon: .app("/System/Applications/Utilities/Terminal.app"), title: "Терминал",
                       detail: "Всё, что запущено из zsh: git, curl, node", isOn: $store.draft.apps.terminal)
            }
            .padding(.top, 20)
            Text("Список можно поменять потом в разделе «Приложения».")
                .font(.system(size: 12)).foregroundStyle(Palette.silverFaint).padding(.top, 12)
        } footer: {
            Button("Назад", action: back).buttonStyle(SecondaryButtonStyle(tint: Palette.silverDim))
            SkipButton()
            Spacer()
            Button(action: next) {
                HStack(spacing: 6) { Text("Настроить"); Image(systemName: "arrow.right") }
            }
            .buttonStyle(PrimaryButtonStyle())
            .keyboardShortcut(.defaultAction)
        }
    }
}

// MARK: - Шаг 3. Настройка (идёт сама)

struct WizardInstallStep: View {
    @Environment(Store.self) private var store
    var back: () -> Void
    var done: () -> Void
    @State private var started = false

    private var failed: Bool {
        store.busy == nil && store.phases.values.contains { if case .err = $0 { true } else { false } }
    }

    var body: some View {
        WizardStepFrame {
            WizardTitle(title: failed ? "Настройка не закончилась" : "Настраиваю всё сам",
                        sub: failed ? "Причина — ниже. Проверьте прокси или просто повторите."
                                    : "Обычно меньше минуты. macOS один раз спросит пароль администратора — это для ядра и kill switch.")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(Store.SetupPhase.allCases.enumerated()), id: \.element) { i, phase in
                    PhaseRow(phase: phase, state: store.phases[phase] ?? .pending,
                             isLast: i == Store.SetupPhase.allCases.count - 1)
                }
            }
            .padding(.top, 22)
        } footer: {
            if failed {
                Button("Назад", action: back).buttonStyle(SecondaryButtonStyle(tint: Palette.silverDim))
                SkipButton()
                Spacer()
                Button("Повторить") { run() }.buttonStyle(PrimaryButtonStyle())
            } else {
                Spacer()
                if store.busy == "connect" {
                    ProgressView().controlSize(.small)
                }
            }
        }
        .onAppear {
            guard !started, !snapshotMode else { return }
            started = true
            run()
        }
    }

    private func run() {
        Task {
            if await store.runSetup() { done() }
        }
    }
}

struct PhaseRow: View {
    var phase: Store.SetupPhase
    var state: Store.PhaseState
    var isLast: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 0) {
                marker.frame(width: 18, height: 18)
                if !isLast {
                    Rectangle().fill(lineColor).frame(width: 2).frame(minHeight: 12)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(phase.label).font(.system(size: 13.5, weight: state == .run ? .medium : .regular))
                    .foregroundStyle(textColor)
                switch state {
                case .err(let m): note(m, Palette.loss)
                case .warn(let m): note(m, Palette.warn)
                case .skip: note(skipText, Palette.silverFaint)
                default: EmptyView()
                }
            }
            .padding(.bottom, isLast ? 0 : 8)
            Spacer(minLength: 0)
        }
    }

    private func note(_ s: String, _ c: Color) -> some View {
        Text(s).font(.system(size: 12)).foregroundStyle(c).fixedSize(horizontal: false, vertical: true)
    }

    private var skipText: String {
        switch phase {
        case .vpn: "Не найдено — пропускаю"
        case .core: "Уже установлено"
        case .terminal: "Терминал не выбран"
        default: "Пропущено"
        }
    }

    @ViewBuilder private var marker: some View {
        switch state {
        case .pending: Circle().strokeBorder(Palette.borderStrong, lineWidth: 2)
        case .run: ProgressView().controlSize(.small)
        case .ok: Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.ok)
        case .skip: Image(systemName: "minus.circle").foregroundStyle(Palette.silverFaint)
        case .warn: Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Palette.warn)
        case .err: Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.loss)
        }
    }

    private var lineColor: Color {
        switch state {
        case .ok, .skip, .warn: Palette.accentDim
        default: Palette.border
        }
    }

    private var textColor: Color {
        switch state {
        case .pending: Palette.silverFaint
        case .run: Palette.fg
        default: Palette.silver
        }
    }
}

// MARK: - Шаг 4. Готово

struct WizardDoneStep: View {
    @Environment(Store.self) private var store

    var body: some View {
        let blocked = store.blockedByVPN
        WizardStepFrame {
            WizardTitle(title: blocked == nil ? "Всё работает" : "Почти готово",
                        sub: blocked == nil
                            ? "Anthropic и выбранные приложения ходят через прокси, остальное — напрямую. Откройте новое окно терминала, чтобы он тоже пошёл через туннель."
                            : "Всё установлено, но трафик сейчас держит другой VPN (\(blocked!), например Happ). Выключите его сами и нажмите «Включить туннель». Kill switch уже работает.")

            HStack(spacing: 0) {
                RouteNode(icon: "laptopcomputer", label: "Этот компьютер")
                RouteLine(active: blocked == nil)
                RouteNode(icon: "point.3.connected.trianglepath.dotted",
                          label: store.saved.proxy.server.isEmpty ? "Прокси" : store.saved.proxy.server)
                RouteLine(active: blocked == nil)
                RouteNode(icon: "sparkle", label: "Anthropic")
            }
            .padding(.vertical, 22).padding(.horizontal, 20)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card))
            .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Palette.border))
            .padding(.top, 22)

            VStack(alignment: .leading, spacing: 14) {
                CheckRow(tone: store.killSwitchOn ? .ok : .bad,
                         title: store.killSwitchOn ? "Kill switch включён" : "Kill switch не активен",
                         detail: "К Anthropic с вашего IP не уйдёт ни один запрос, даже если туннель упадёт")
                CheckRow(tone: blocked == nil ? .ok : .warn,
                         title: blocked == nil ? "Туннель поднят" : "Туннель ждёт, пока выключат другой VPN",
                         detail: blocked == nil ? "После перезагрузки поднимется сам"
                                                : "Поднимется по кнопке или сам при следующем запуске, если другой VPN будет выключен")
                if let p = store.lastProbe, let ms = p.millis {
                    CheckRow(tone: .ok, title: "Прокси отвечает", detail: "До api.anthropic.com через прокси — \(ms) мс")
                }
            }
            .padding(.top, 20)
        } footer: {
            Spacer()
            if blocked != nil {
                Button(store.busy == "connect" ? "Включаю…" : "Включить туннель") { store.connect() }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(store.busy != nil)
            }
            Button("Открыть Lumen") { store.finishWizard() }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
        }
    }
}

struct RouteNode: View {
    var icon: String
    var label: String
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium))
                .foregroundStyle(Palette.accent)
                .frame(width: 38, height: 38)
                .background(Palette.surface2, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Palette.borderStrong))
            Text(label).font(.system(size: 12)).foregroundStyle(Palette.silver).lineLimit(1)
        }
        .frame(maxWidth: 140)
    }
}

struct RouteLine: View {
    var active: Bool
    var body: some View {
        Rectangle().fill(active ? Palette.accentDim : Palette.border)
            .frame(height: 2).frame(maxWidth: .infinity)
            .padding(.bottom, 20)
    }
}
