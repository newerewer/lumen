import SwiftUI

// MARK: - Прокси: одна карточка — один прокси

/// Ссылку можно вставить в верхнюю строку или прямо в поле «Сервер» — она разберётся сама.
/// Сохранение — одной кнопкой «Проверить и сохранить»: сначала проверка, при неудаче — вопрос.
struct ProxyPage: View {
    @Environment(Store.self) private var store
    @State private var link = ""
    @State private var linkNote: (ok: Bool, text: String)?
    @State private var showPassword = false

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Прокси", subtitle: "SOCKS5 или HTTP. Через него идут Anthropic и программы из «Маршрутов»")

            Card {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        InputField("Вставьте ссылку: socks5://логин:пароль@хост:порт", text: $link)
                            .field(mono: true)
                            .onChange(of: link) { old, new in
                                // Вставка — разбираем сразу; посимвольный ввод ждёт Enter.
                                if new.count - old.count > 3 { parseLink(new) }
                            }
                            .onSubmit { parseLink(link) }
                            .help("Подходят socks5://, http://, https:// (это тот же HTTP-прокси), а также логин:пароль@хост:порт и хост:порт:логин:пароль")
                        if let n = linkNote {
                            Label(n.text, systemImage: n.ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                .font(.system(size: 12)).foregroundStyle(n.ok ? Palette.ok : Palette.warn)
                        } else {
                            Text("…или заполните поля ниже").font(.system(size: 12)).foregroundStyle(Palette.silverFaint)
                        }
                    }

                    CardDivider()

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

                    CardDivider()

                    HStack(spacing: 10) {
                        probeStatus
                        Spacer()
                        if store.isDirty {
                            Button("Отменить") { store.revert(); linkNote = nil }
                                .buttonStyle(SecondaryButtonStyle(tint: Palette.silverDim))
                                .disabled(store.busy != nil)
                            Button(saveTitle) { store.save() }
                                .buttonStyle(PrimaryButtonStyle())
                                .disabled(store.busy != nil || store.draft.proxy.server.isEmpty)
                        } else {
                            Button(store.busy == "probe" ? "Проверяю…" : "Проверить") { store.probe() }
                                .buttonStyle(SecondaryButtonStyle())
                                .disabled(store.busy != nil || store.draft.proxy.server.isEmpty)
                        }
                    }
                }
            }

            Text("Проверка: Lumen просит у прокси соединение с api.anthropic.com:443, сторонние сервисы не нужны. Если прокси перестанет отвечать, трафик Claude и программ из «Маршрутов» блокируется — ваш настоящий IP не используется. Пароль хранится в файле настроек, доступном только вам.")
                .font(.system(size: 12)).foregroundStyle(Palette.silverFaint)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
        .confirmationDialog("Прокси не отвечает", isPresented: Binding(
            get: { store.confirmSaveUnchecked != nil },
            set: { if !$0 { store.confirmSaveUnchecked = nil } }
        )) {
            Button("Сохранить всё равно") { store.save(force: true) }
            Button("Отмена", role: .cancel) { store.confirmSaveUnchecked = nil }
        } message: {
            Text((store.confirmSaveUnchecked ?? "") + "\n\nПока прокси не отвечает, Claude и программы из «Маршрутов» работать не будут.")
        }
    }

    private var saveTitle: String {
        switch store.busy {
        case "save": "Проверяю и сохраняю…"
        default: "Проверить и сохранить"
        }
    }

    @ViewBuilder private var probeStatus: some View {
        if let p = store.lastProbe {
            Image(systemName: p.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(p.ok ? Palette.ok : Palette.loss)
            Text(p.ok ? "Прокси отвечает" + (p.millis.map { " · \($0) мс" } ?? "") : p.message)
                .font(.system(size: 13)).foregroundStyle(Palette.silver).lineLimit(2)
        } else {
            Text(store.draft.proxy.server.isEmpty ? "Прокси не указан" : "Ещё не проверялся")
                .font(.system(size: 13)).foregroundStyle(Palette.silverFaint)
        }
    }

    private func fieldRow<C: View>(_ label: String, @ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 10) {
            Text(label).font(.system(size: 13)).foregroundStyle(Palette.silver)
                .frame(width: 64, alignment: .leading)
            content()
        }
    }

    private func parseLink(_ raw: String) {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { linkNote = nil; return }
        guard let p = ProxyParser.parse(s, defaultType: store.draft.proxy.type) else {
            linkNote = (false, "Не похоже на ссылку прокси. Пример: socks5://логин:пароль@хост:порт")
            return
        }
        store.draft.proxy = p
        link = ""
        linkNote = (true, "Поля заполнены: \(p.type.title) · \(p.server):\(p.port)" + (p.username.isEmpty ? "" : " · с логином"))
    }

    /// В поле «Сервер» вставили целую ссылку или хост:порт — раскладываем по полям.
    private func serverChanged(_ v: String) {
        let looksLikeLink = v.contains("://") || v.contains("@")
            || (v.filter { $0 == ":" }.count == 1 && v.split(separator: ":").last.map { Int($0) != nil } == true)
        guard looksLikeLink, let p = ProxyParser.parse(v, defaultType: store.draft.proxy.type) else { return }
        var next = p
        if p.username.isEmpty && !v.contains("@") {   // «хост:порт» — логин и пароль не трогаем
            next.username = store.draft.proxy.username
            next.password = store.draft.proxy.password
        }
        store.draft.proxy = next
        linkNote = (true, "Разложено по полям: \(p.type.title) · \(p.server):\(p.port)")
    }
}
