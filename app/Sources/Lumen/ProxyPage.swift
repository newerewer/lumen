import AppKit
import SwiftUI

// MARK: - Прокси: сервер (ссылка или поля) или подписка

/// Две формы в одной карточке:
///   «Сервер»   — ссылка vless:// trojan:// ss:// hy2:// anytls:// socks5:// http:// или поля SOCKS5/HTTP;
///   «Подписка» — https-ссылка провайдера: список серверов, выбор, автообновление.
/// Ссылку можно вставить в верхнюю строку в любой форме — Lumen сам поймёт, сервер это или подписка.
/// Сохранение — одной кнопкой «Проверить и сохранить»: сначала проверка, при неудаче — вопрос.
struct ProxyPage: View {
    @Environment(Store.self) private var store
    @State private var link = ""
    @State private var linkNote: (ok: Bool, text: String)?
    @State private var showPassword = false

    private enum Mode: Hashable { case server, subscription }

    private var mode: Mode { store.draft.subscription != nil ? .subscription : .server }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Прокси", subtitle: "Сервер или подписка. Через него идут Anthropic и программы из «Маршрутов»")

            Card {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        SegmentPicker(options: [(Mode.server, "Сервер"), (Mode.subscription, "Подписка")],
                                      selection: Binding(get: { mode }, set: setMode))
                        Spacer()
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            InputField(mode == .server ? "Вставьте ссылку: vless://…, ss://…, socks5://логин:пароль@хост:порт"
                                                       : "Вставьте ссылку подписки: https://…", text: $link)
                                .field(mono: true)
                                .onChange(of: link) { old, new in
                                    // Вставка — разбираем сразу; посимвольный ввод ждёт Enter.
                                    if new.count - old.count > 3 { take(new) }
                                }
                                .onSubmit { take(link) }
                                .help("Сервер: vless://, trojan://, ss://, hysteria2://, anytls://, socks5://, http://, а также хост:порт:логин:пароль. Подписка: https-ссылка провайдера")
                            PasteButton { take($0) }
                        }
                        if let n = linkNote {
                            Label(n.text, systemImage: n.ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                .font(.system(size: 12)).foregroundStyle(n.ok ? Palette.ok : Palette.warn)
                                .fixedSize(horizontal: false, vertical: true)
                        } else if mode == .server && store.draft.proxy.type.isManual {
                            Text("…или заполните поля ниже").font(.system(size: 12)).foregroundStyle(Palette.silverFaint)
                        }
                    }

                    CardDivider()

                    if mode == .server { serverForm } else { subscriptionForm }

                    CardDivider()
                    bottomBar
                }
            }

            Text("Проверка: Lumen просит у сервера соединение с api.anthropic.com:443, сторонние сервисы не нужны. Если сервер перестанет отвечать, трафик Claude и программ из «Маршрутов» блокируется — ваш настоящий IP не используется. Настройки хранятся в файле, доступном только вам.")
                .font(.system(size: 12)).foregroundStyle(Palette.silverFaint)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
        .confirmationDialog("Сервер не отвечает", isPresented: Binding(
            get: { store.confirmSaveUnchecked != nil },
            set: { if !$0 { store.confirmSaveUnchecked = nil } }
        )) {
            Button("Сохранить всё равно") { store.save(force: true) }
            Button("Отмена", role: .cancel) { store.confirmSaveUnchecked = nil }
        } message: {
            Text((store.confirmSaveUnchecked ?? "") + "\n\nПока сервер не отвечает, Claude и программы из «Маршрутов» работать не будут.")
        }
    }

    // MARK: сервер

    @ViewBuilder private var serverForm: some View {
        @Bindable var store = store
        if store.draft.proxy.type.isManual {
            fieldRow("Тип") {
                ProxyTypePicker(selection: $store.draft.proxy.type)
                Spacer()
            }
            fieldRow("Сервер") {
                InputField("203.0.113.10 или proxy.example.com", text: $store.draft.proxy.server)
                    .field(mono: true)
                    .onChange(of: store.draft.proxy.server) { _, v in serverChanged(v) }
                Text(":").foregroundStyle(Palette.silverFaint)
                TextField("", value: $store.draft.proxy.port, format: .number.grouping(.never))
                    .field(mono: true).frame(width: 90)
            }
            fieldRow("Логин") {
                InputField("необязательно", text: $store.draft.proxy.username).field(mono: true)
                Text("Пароль").font(.system(size: 13)).foregroundStyle(Palette.silver).padding(.leading, 6)
                Group {
                    if showPassword { TextField("", text: $store.draft.proxy.password) }
                    else { SecureField("", text: $store.draft.proxy.password) }
                }
                .field(mono: true)
                Button { showPassword.toggle() } label: { Image(systemName: showPassword ? "eye.slash" : "eye") }
                    .buttonStyle(IconButtonStyle())
                    .help(showPassword ? "Скрыть пароль" : "Показать пароль")
            }
        } else {
            let p = store.draft.proxy
            fieldRow("Протокол") { value(p.summary); Spacer() }
            fieldRow("Сервер") { value(p.endpoint, mono: true); Spacer() }
            if let n = p.name { fieldRow("Имя") { value(n); Spacer() } }
            HStack(spacing: 8) {
                Text("Чтобы изменить — вставьте новую ссылку.").font(.system(size: 12)).foregroundStyle(Palette.silverFaint)
                Spacer()
                Button("Ввести SOCKS5 или HTTP вручную") {
                    store.draft.proxy = ProxySettings()
                    linkNote = nil
                }
                .buttonStyle(SecondaryButtonStyle(tint: Palette.silverDim))
            }
        }
    }

    // MARK: подписка

    @ViewBuilder private var subscriptionForm: some View {
        let url = store.draft.subscription?.url ?? ""
        let data = store.subscription.flatMap { $0.url == url ? $0 : nil }
        fieldRow("Ссылка") {
            value(url.isEmpty ? "вставьте ссылку подписки выше" : url, mono: true, faint: url.isEmpty)
                .lineLimit(1).truncationMode(.middle)
            Spacer()
            Button(store.subscriptionBusy ? "Обновляю…" : "Обновить") { Task { await store.refreshSubscription(url) } }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(url.isEmpty || store.subscriptionBusy)
        }
        if let e = store.subscriptionError, data == nil || store.subscription?.url == url {
            Label(e, systemImage: "exclamationmark.circle.fill").font(.system(size: 12)).foregroundStyle(Palette.warn)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let d = data {
            Text(subscriptionInfo(d)).font(.system(size: 12)).foregroundStyle(Palette.silverDim)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                ForEach(d.nodes) { node in
                    NodeRow(node: node, selected: store.draft.subscription?.selected == node.name && node.proxy != nil) {
                        guard let p = node.proxy else { return }
                        store.draft.proxy = p
                        store.draft.subscription?.selected = node.name
                    }
                    if node.id != d.nodes.last?.id { RowDivider(inset: 40) }
                }
            }
            .background(Palette.surface2.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            Toggle(isOn: Binding(get: { store.draft.subscription?.auto_update != false },
                                 set: { store.draft.subscription?.auto_update = $0 ? nil : false })) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Обновлять подписку автоматически").font(.system(size: 13.5, weight: .medium)).foregroundStyle(Palette.fg)
                    Text("Раз в \(d.updateHours ?? 12) ч и сразу, если сервер перестал отвечать. Если провайдер заменил выбранный сервер, Lumen подхватит новый адрес. На другой сервер сам не переключается — это сменило бы IP.")
                        .font(.system(size: 12)).foregroundStyle(Palette.silverFaint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(BrandToggleStyle())
        } else if !url.isEmpty && !store.subscriptionBusy && store.subscriptionError == nil {
            Text("Нажмите «Обновить», чтобы загрузить список серверов.").font(.system(size: 12)).foregroundStyle(Palette.silverFaint)
        }
    }

    private func subscriptionInfo(_ d: SubscriptionData) -> String {
        var parts: [String] = []
        if let t = d.title, !t.isEmpty { parts.append(t) }
        parts.append("серверов: \(d.usable.count)" + (d.usable.count < d.nodes.count ? " из \(d.nodes.count)" : ""))
        if let total = d.total {
            let used = (d.upload ?? 0) + (d.download ?? 0)
            parts.append("осталось \(Bytes.size(max(0, total - used))) из \(Bytes.size(total))")
        }
        if let e = d.expire { parts.append("до " + e.formatted(.dateTime.day().month(.wide).year())) }
        parts.append("обновлено " + Fmt.relative(d.fetched))
        return parts.joined(separator: " · ")
    }

    // MARK: низ карточки

    private var bottomBar: some View {
        HStack(spacing: 10) {
            probeStatus
            Spacer()
            if store.isDirty {
                Button("Отменить") { store.revert(); linkNote = nil }
                    .buttonStyle(SecondaryButtonStyle(tint: Palette.silverDim))
                    .disabled(store.busy != nil)
                Button(store.busy == "save" ? "Проверяю и сохраняю…" : "Проверить и сохранить") { store.save() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(store.busy != nil || store.draft.proxy.server.isEmpty)
            } else {
                Button(store.busy == "probe" ? "Проверяю…" : "Проверить") { store.probe() }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(store.busy != nil || store.draft.proxy.server.isEmpty)
            }
        }
    }

    @ViewBuilder private var probeStatus: some View {
        if let p = store.lastProbe {
            Image(systemName: p.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(p.ok ? Palette.ok : Palette.loss)
            Text(p.ok ? "Работает" + (p.millis.map { " · \($0) мс" } ?? "") : p.message)
                .font(.system(size: 13)).foregroundStyle(Palette.silver).lineLimit(2)
        } else {
            Text(store.draft.proxy.server.isEmpty ? (mode == .subscription ? "Сервер не выбран" : "Прокси не указан") : "Ещё не проверялся")
                .font(.system(size: 13)).foregroundStyle(Palette.silverFaint)
        }
    }

    // MARK: помощники

    private func fieldRow<C: View>(_ label: String, @ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 10) {
            Text(label).font(.system(size: 13)).foregroundStyle(Palette.silver)
                .frame(width: 76, alignment: .leading)
            content()
        }
    }

    private func value(_ s: String, mono: Bool = false, faint: Bool = false) -> some View {
        Text(s).font(mono ? .system(size: 13, design: .monospaced) : .system(size: 13.5, weight: .medium))
            .foregroundStyle(faint ? Palette.silverFaint : Palette.fg)
            .textSelection(.enabled)
    }

    private func setMode(_ m: Mode) {
        linkNote = nil
        switch m {
        case .server:
            store.draft.subscription = nil
            if store.saved.subscription != nil { store.draft.proxy = ProxySettings() }
        case .subscription:
            guard store.draft.subscription == nil else { return }
            store.draft.subscription = store.saved.subscription ?? SubscriptionSettings(url: "")
        }
    }

    /// Вставили что угодно: подписку, ссылку на сервер или SOCKS5/HTTP строкой.
    private func take(_ raw: String) {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { linkNote = nil; return }
        if Subscription.looksLikeSubscription(s) {
            store.draft.subscription = SubscriptionSettings(url: s, selected: nil, auto_update: store.draft.subscription?.auto_update)
            link = ""
            Task {
                await store.refreshSubscription(s)
                if let d = store.subscription, d.url == s {
                    // Сервер выбираем сами только если он один; иначе выбор за пользователем.
                    if d.usable.count == 1, let n = d.usable.first, let p = n.proxy {
                        store.draft.proxy = p
                        store.draft.subscription?.selected = n.name
                    }
                    linkNote = (true, "Подписка загружена: серверов \(d.usable.count). Выберите сервер в списке")
                } else {
                    linkNote = (false, store.subscriptionError ?? "Подписка не загрузилась")
                }
            }
            return
        }
        switch ProxyParser.parseOrExplain(s, defaultType: store.draft.proxy.type) {
        case .success(let p):
            store.draft.subscription = nil
            store.draft.proxy = p
            link = ""
            linkNote = (true, "Разобрано: \(p.summary) · \(p.endpoint)" + (p.name.map { " · \($0)" } ?? ""))
        case .failure(let e):
            linkNote = (false, e.message)
        }
    }

    /// В поле «Сервер» вставили целую ссылку или хост:порт — раскладываем по полям.
    private func serverChanged(_ v: String) {
        let looksLikeLink = v.contains("://") || v.contains("@")
            || (v.filter { $0 == ":" }.count == 1 && v.split(separator: ":").last.map { Int($0) != nil } == true)
        guard looksLikeLink, let p = ProxyParser.parse(v, defaultType: store.draft.proxy.type) else { return }
        var next = p
        if p.type.isManual && p.username.isEmpty && !v.contains("@") {   // «хост:порт» — логин и пароль не трогаем
            next.username = store.draft.proxy.username
            next.password = store.draft.proxy.password
        }
        store.draft.proxy = next
        linkNote = (true, "Разложено: \(p.summary) · \(p.endpoint)")
    }
}

/// Строка сервера в подписке: выбор кружком; неподдерживаемые — серым с причиной.
private struct NodeRow: View {
    var node: SubscriptionNode
    var selected: Bool
    var pick: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 12) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(selected ? Palette.accent : Palette.silverFaint)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(node.name).font(.system(size: 13.5, weight: selected ? .semibold : .medium))
                        .foregroundStyle(node.proxy == nil ? Palette.silverFaint : Palette.fg)
                        .lineLimit(1)
                    Text(node.proxy.map { "\($0.summary) · \($0.endpoint)" } ?? (node.problem ?? "не поддерживается"))
                        .font(.system(size: 12)).foregroundStyle(Palette.silverFaint)
                        .lineLimit(node.proxy == nil ? 2 : 1).truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(hover && node.proxy != nil ? Palette.surface2 : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(node.proxy == nil)
        .onHover { hover = $0 }
        .help(node.problem ?? "")
    }
}

/// «Вставить из буфера», как в VPN-клиентах: берёт текст из буфера обмена и сразу отдаёт на разбор.
/// Пустой буфер — подсказка, а не молчание.
struct PasteButton: View {
    var onPaste: (String) -> Void
    @State private var empty = false

    var body: some View {
        Button {
            let text = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if text.isEmpty {
                empty = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { empty = false }
            } else {
                onPaste(text)
            }
        } label: {
            Label(empty ? "Буфер пуст" : "Вставить", systemImage: empty ? "clipboard" : "doc.on.clipboard")
                .fixedSize()
        }
        .buttonStyle(SecondaryButtonStyle())
        .keyboardShortcut("v", modifiers: [.command, .shift])
        .help("Вставить ссылку из буфера обмена (⇧⌘V)")
    }
}
