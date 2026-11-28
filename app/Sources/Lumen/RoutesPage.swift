import AppKit
import SwiftUI

// MARK: - Маршруты: что идёт через прокси, а что напрямую

/// Всё на этой вкладке применяется сразу (Store.commit). Если для изменения нужно перезапустить
/// работающий туннель, ядро его не трогает, а сверху появляется «Переподключить».
struct RoutesPage: View {
    @Environment(Store.self) private var store
    @State private var newDomain = ""
    @State private var newAddress = ""
    @State private var exceptionsOpen = false

    private var s: TunnelSettings { store.saved }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Маршруты", subtitle: "Что идёт через прокси, а что — напрямую")

            ReconnectBanner()

            Card(padding: 0) {
                HStack(spacing: 14) {
                    ProgramIcon(icon: .symbol("lock.shield")).frame(width: 30, height: 30)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Anthropic и Claude").font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.fg)
                        Text("claude.ai, api.anthropic.com и другие домены Anthropic — из любой программы")
                            .font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint)
                    }
                    Spacer()
                    Label("всегда через прокси", systemImage: "lock.fill")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ok)
                }
                .padding(.horizontal, 20).padding(.vertical, 14)
            }

            Columns {
                FormSection(title: "Программы через прокси") {
                    AppRow(icon: .app("/Applications/Visual Studio Code.app"), title: "Visual Studio Code",
                           detail: "Всё приложение, включая расширения и Copilot", isOn: app(\.vscode))
                    CardDivider()
                    AppRow(icon: .app("/Applications/Visual Studio Code.app"), title: "Claude Code для VS Code",
                           detail: "Только расширение Anthropic", isOn: app(\.claude_code_vscode))
                    CardDivider()
                    AppRow(icon: .app("/Applications/Claude.app"), title: "Claude Desktop",
                           detail: "Включая режим Code (claude-code-vm)", isOn: app(\.claude_desktop))
                    CardDivider()
                    AppRow(icon: .symbol("chevron.left.forwardslash.chevron.right"), title: "Claude Code CLI",
                           detail: "~/.local/share/claude", isOn: app(\.claude_code_cli))
                    CardDivider()
                    AppRow(icon: .app("/System/Applications/Utilities/Terminal.app"), title: "Терминал",
                           detail: "Всё, что запущено из zsh: git, curl, node, claude", isOn: app(\.terminal))
                }
            } right: {
                FormSection(title: "Другие программы") {
                    VStack(alignment: .leading, spacing: 12) {
                        if s.extra_process_paths.isEmpty {
                            Text("Добавьте .app или исполняемый файл — его процессы пойдут через прокси.")
                                .font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        ForEach(s.extra_process_paths, id: \.self) { path in
                            HStack(spacing: 10) {
                                ProgramIcon(icon: .app(path)).frame(width: 22, height: 22)
                                Text(path).font(.system(size: 12.5, design: .monospaced)).foregroundStyle(Palette.silver)
                                    .lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Button { store.commit { $0.extra_process_paths.removeAll { $0 == path } } } label: {
                                    Image(systemName: "xmark")
                                }
                                .buttonStyle(IconButtonStyle())
                                .help("Убрать — программа пойдёт напрямую")
                            }
                        }
                        Button("Добавить программу…", action: pickApp).buttonStyle(SecondaryButtonStyle())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                }
            }

            exceptions

            Text("Изменения применяются сразу. Если туннель включён и для изменения его нужно перезапустить, Lumen спросит: открытые соединения при этом на секунду оборвутся.")
                .font(.system(size: 12)).foregroundStyle(Palette.silverFaint)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
    }

    private var exceptions: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { withAnimation(.easeOut(duration: 0.15)) { exceptionsOpen.toggle() } } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .rotationEffect(.degrees(exceptionsOpen ? 90 : 0))
                    Text("Исключения").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.fg)
                    Text(exceptionsSummary).font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.silverDim)

            if exceptionsOpen {
                Columns {
                    Card {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Напрямую, мимо прокси").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.fg)
                            Text("Домены (с поддоменами), например корпоративные — даже из программ выше. Anthropic сюда не добавить: он всегда через прокси.")
                                .font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint).fixedSize(horizontal: false, vertical: true)
                            ListEditor(items: Binding(get: { s.direct_domains },
                                                      set: { v in store.commit { $0.direct_domains = v } }),
                                       input: $newDomain, placeholder: "corp.example.com", validate: Self.checkDomain)
                        }
                    }
                } right: {
                    Card {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Не заворачивать в туннель").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.fg)
                            Text("Адреса в формате CIDR, например сервер корпоративного IPSec, чтобы его VPN не обрывался.")
                                .font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint).fixedSize(horizontal: false, vertical: true)
                            ListEditor(items: Binding(get: { s.exclude_addresses },
                                                      set: { v in store.commit { $0.exclude_addresses = v } }),
                                       input: $newAddress, placeholder: "203.0.113.5/32", validate: Self.checkCIDR)
                        }
                    }
                }
            }
        }
    }

    private var exceptionsSummary: String {
        let d = s.direct_domains.count, a = s.exclude_addresses.count
        if d == 0 && a == 0 { return "для корпоративной сети · нет" }
        return [d > 0 ? "доменов: \(d)" : nil, a > 0 ? "адресов: \(a)" : nil].compactMap { $0 }.joined(separator: " · ")
    }

    private func app(_ kp: WritableKeyPath<AppToggles, Bool>) -> Binding<Bool> {
        Binding(get: { store.saved.apps[keyPath: kp] }, set: { v in store.commit { $0.apps[keyPath: kp] = v } })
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
        guard !store.saved.extra_process_paths.contains(path) else { return }
        store.commit { $0.extra_process_paths.append(path) }
    }

    // Те же правила, что в render.jq: неверная строка не должна попасть в настройки — иначе ядро
    // откажется собирать конфиг целиком.
    static func checkDomain(_ v: String) -> String? {
        v.range(of: #"^[a-z0-9.-]{1,253}$"#, options: .regularExpression) != nil && v.contains(".")
            ? nil : "Нужно имя домена, например corp.example.com"
    }

    static func checkCIDR(_ v: String) -> String? {
        guard v.range(of: #"^[0-9a-f.:]{2,39}/[0-9]{1,3}$"#, options: .regularExpression) != nil else {
            return "Нужен адрес с маской, например 203.0.113.5/32"
        }
        let parts = v.split(separator: "/")
        let bits = Int(parts[1]) ?? 999
        return bits <= (parts[0].contains(":") ? 128 : 32) ? nil : "Маска слишком большая"
    }
}

/// «Новые маршруты ждут переподключения»: показывается, пока ядро держит отложенный конфиг.
struct ReconnectBanner: View {
    @Environment(Store.self) private var store

    var body: some View {
        if store.status?.pending == true {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(Palette.warn)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Новые маршруты сохранены, но ещё не действуют")
                        .font(.system(size: 13.5, weight: .medium)).foregroundStyle(Palette.fg)
                    Text("Нужно переподключить туннель. Открытые соединения, например ответ Claude, на секунду оборвутся. Иначе применится при следующем включении.")
                        .font(.system(size: 12.5)).foregroundStyle(Palette.silverDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button(store.busy == "reconnect" ? "Переподключаю…" : "Переподключить") { store.reconnect() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(store.busy != nil)
            }
            .padding(14)
            .background(Palette.warn.opacity(0.08), in: RoundedRectangle(cornerRadius: Radius.card))
            .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Palette.warn.opacity(0.35)))
        }
    }
}

struct ListEditor: View {
    @Binding var items: [String]
    @Binding var input: String
    var placeholder: String
    var validate: (String) -> String? = { _ in nil }
    @State private var problem: String?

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
                    .onChange(of: input) { _, _ in problem = nil }
                Button("Добавить", action: add).buttonStyle(SecondaryButtonStyle()).disabled(input.isEmpty)
            }
            if let problem {
                Text(problem).font(.system(size: 12)).foregroundStyle(Palette.warn)
            }
        }
    }

    private func add() {
        let v = input.trimmingCharacters(in: .whitespaces).lowercased()
        guard !v.isEmpty else { return }
        if let p = validate(v) { problem = p; return }
        if !items.contains(v) { items.append(v) }
        input = ""
    }
}
