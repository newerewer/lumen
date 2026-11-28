import AppKit
import SwiftUI

/// Репутация IP выхода (`ctl ip-check`, файл iptrust.json): как адрес видит Claude и сервисы проверки.
struct IPTrust: Codable, Equatable {
    var t: Double
    var ip: String
    var via: String?          // "proxy" | "direct" (без прокси, с текущего IP)
    var country: String
    var seen_by_claude: Bool
    var type: String
    var provider: String
    var asn: String
    var risk: Int?
    var hosting: Bool
    var mobile: Bool
    var tor: Bool
    var proxy_proxycheck: Bool?
    var proxy_ipapi: Bool?
    var restricted: Bool
    var score: Int?
    var verdict: String
    var sources: [String]

    var tone: Tone {
        switch verdict {
        case "clean", "ok": .ok
        case "suspicious": .warn
        case "bad": .bad
        default: .idle
        }
    }

    var verdictTitle: String {
        switch verdict {
        case "clean": "Чистый"
        case "ok": "Нормальный"
        case "suspicious": "Подозрительный"
        case "bad": "Плохой"
        default: "Нет данных"
        }
    }

    var verdictDetail: String {
        if via == "direct", verdict == "suspicious" || verdict == "bad" {
            return "С этого адреса Claude лучше не пользоваться — укажите прокси во вкладке «Прокси»."
        }
        return switch verdict {
        case "clean": "Адрес выглядит как обычный пользователь — с ним проблем быть не должно."
        case "ok": "В целом нормально, но иногда возможны дополнительные проверки."
        case "suspicious": "Высокий шанс капчи, проверок и ограничений. Лучше сменить прокси."
        case "bad": "С таким адресом аккаунт под угрозой. Смените прокси."
        default: "Сервисы проверки не ответили. Попробуйте ещё раз позже."
        }
    }

    var typeTitle: String {
        switch type {
        case "residential": "Жилой (домашний)"
        case "mobile": "Мобильный"
        case "business": "Бизнес"
        case "hosting": "Датацентр / хостинг"
        case "other": "Другой"
        default: "Неизвестно"
        }
    }

    var proxyMarks: Int { [proxy_proxycheck, proxy_ipapi].filter { $0 == true }.count }
    var direct: Bool { via == "direct" }
}

struct IPPage: View {
    @Environment(Store.self) private var store

    /// С прокси — результат ядра (через прокси); без прокси — проверка текущего IP напрямую.
    private var trust: IPTrust? { proxySet ? store.status?.trust : store.directTrust }
    private var proxySet: Bool { !store.saved.proxy.server.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 18) {
                StatusOrb(tone: trust?.tone ?? .idle)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Репутация IP").font(.system(size: 28, weight: .bold)).foregroundStyle(Palette.fg)
                    Text(subtitle).font(.system(size: 14)).foregroundStyle(Palette.silverDim)
                }
                Spacer()
                Button { store.checkIP() } label: {
                    HStack(spacing: 6) {
                        if store.ipChecking { ProgressView().controlSize(.small).tint(.white) }
                        Text(store.ipChecking ? "Проверяю…" : "Проверить")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(store.ipChecking)
            }

            if !proxySet {
                Banner(tone: .idle, text: "Прокси не указан — проверяется ваш текущий IP, напрямую. claude.ai при этом не спрашиваем, чтобы Anthropic не увидел ваш адрес.")
            } else if let t = trust, let exit = store.status?.exit, exit.ip != t.ip {
                Banner(tone: .warn, text: "IP выхода сменился после проверки — нажмите «Проверить», чтобы оценить новый.")
            }

            if let t = trust {
                Columns {
                    Card { TrustGauge(trust: t) }
                } right: {
                    InfoList {
                        InfoRow(icon: "eye", title: t.direct ? "Ваш IP" : (t.seen_by_claude ? "Claude видит" : "IP выхода"),
                                value: (t.country.isEmpty ? "" : "\(Country.flag(t.country)) \(Country.name(t.country)) · ") + t.ip,
                                tone: t.restricted ? .bad : .ok)
                        RowDivider()
                        InfoRow(icon: "building.2", title: "Провайдер",
                                value: [t.provider, t.asn].filter { !$0.isEmpty }.joined(separator: " · ").ifEmpty("—"),
                                tone: .idle)
                        RowDivider()
                        InfoRow(icon: "house", title: "Тип адреса", value: t.typeTitle,
                                tone: t.hosting ? .warn : (t.type.isEmpty ? .idle : .ok))
                        RowDivider()
                        InfoRow(icon: "clock", title: "Проверено",
                                value: Fmt.relative(Date(timeIntervalSince1970: t.t)), tone: .idle)
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(Array(checks(t).enumerated()), id: \.offset) { _, c in
                            CheckRow(tone: c.0, title: c.1, detail: c.2)
                        }
                    }
                }
            } else {
                Card {
                    Text("Ещё не проверялся. Нажмите «Проверить».")
                        .font(.system(size: 13)).foregroundStyle(Palette.silverFaint)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Card {
                Toggle(isOn: Binding(get: { store.saved.exit_check != false },
                                     set: { v in store.commit { $0.exit_check = v ? nil : false } })) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Следить за IP выхода").font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.fg)
                        Text("Раз в 30 минут Lumen узнаёт IP и страну выхода через прокси (ipinfo.io видит только адрес прокси) и пишет в журнал, если они сменились. Репутация — только по кнопке «Проверить».")
                            .font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(BrandToggleStyle())
            }

            historyCard

            HStack(alignment: .top, spacing: 12) {
                Text("Источники: claude.ai (какой IP видит Claude), proxycheck.io и ip-api.com (репутация). Проверка — только по кнопке, с туннелем и без. Если прокси указан, запросы идут через него и сервисы видят только его адрес; если нет — проверяется ваш текущий IP.")
                    .font(.system(size: 12)).foregroundStyle(Palette.silverFaint)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Открыть на net.coffee") {
                    if let u = URL(string: "https://ip.net.coffee/claude/") { NSWorkspace.shared.open(u) }
                }
                .buttonStyle(SecondaryButtonStyle())
                .help("Сторонний сайт в браузере. Его запрос к claude.ai Lumen тоже пустит через прокси")
            }
        }
    }

    private var subtitle: String {
        guard let t = trust else { return "Как ваш IP выхода видят Claude и сервисы проверки" }
        guard let s = t.score else { return "Нет данных — сервисы проверки не ответили" }
        return "\(s) из 100 — \(t.verdictTitle.lowercased())"
    }

    private func checks(_ t: IPTrust) -> [(Tone, String, String?)] {
        var out: [(Tone, String, String?)] = []
        let country = t.country.isEmpty ? "" : Country.name(t.country)
        if t.restricted {
            out.append((.bad, "Claude недоступен в стране «\(country)»", "Выход из этой страны — прямой путь к блокировке аккаунта"))
        } else if !country.isEmpty {
            out.append((.ok, "Claude доступен в стране «\(country)»", nil))
        }
        if t.hosting {
            out.append((.warn, "Адрес датацентра", "Claude проверяет такие адреса строже, чем домашние и мобильные"))
        } else if !t.type.isEmpty {
            out.append((.ok, "Не датацентр", t.typeTitle))
        }
        switch t.proxyMarks {
        case 2: out.append((.bad, "Оба сервиса считают адрес прокси или VPN", nil))
        case 1: out.append((.warn, "Один из сервисов считает адрес прокси или VPN",
                            t.proxy_proxycheck == true ? "proxycheck.io" : "ip-api.com"))
        default:
            if t.proxy_proxycheck != nil || t.proxy_ipapi != nil {
                out.append((.ok, "Не помечен как прокси или VPN", nil))
            }
        }
        if t.tor { out.append((.bad, "Выход сети Tor", "Claude такие адреса не пропускает")) }
        if let r = t.risk {
            out.append((r < 34 ? .ok : (r < 67 ? .warn : .bad), "Риск по proxycheck.io: \(r) из 100", nil))
        }
        if t.direct {
            out.append((.idle, "Проверено без прокси", "Это ваш настоящий IP. claude.ai не спрашивали — страна по proxycheck.io и ip-api.com"))
        } else if !t.seen_by_claude {
            out.append((.idle, "claude.ai не ответил", "IP взят из ipinfo.io — обычно тот же, что видит Claude"))
        }
        return out
    }

    private var historyCard: some View {
        let list = store.events.filter { ["exit_ip", "exit_country", "ip_trust", "proxy_failover", "proxy_back"].contains($0.kind) }.prefix(8)
        return Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("История IP выхода").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.fg)
                if list.isEmpty {
                    Text("Пока пусто.").font(.system(size: 13)).foregroundStyle(Palette.silverFaint)
                } else {
                    ForEach(Array(list.enumerated()), id: \.offset) { i, e in
                        EventRow(group: EventGroup(id: i, event: e, count: 1))
                    }
                }
            }
        }
    }
}

/// Шкала 0–100: красный → оранжевый → зелёный, указатель на оценке.
struct TrustGauge: View {
    var trust: IPTrust

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(trust.score.map(String.init) ?? "—")
                    .font(.system(size: 52, weight: .bold, design: .rounded)).foregroundStyle(trust.tone.color)
                Text("/ 100").font(.system(size: 16, weight: .medium)).foregroundStyle(Palette.silverFaint)
                Spacer()
                Text(trust.verdictTitle)
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(trust.tone.color)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(trust.tone.color.opacity(0.12), in: Capsule())
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(LinearGradient(colors: [Palette.loss, Palette.warn, Palette.ok], startPoint: .leading, endPoint: .trailing))
                        .frame(height: 8)
                        .opacity(trust.score == nil ? 0.3 : 1)
                    if let s = trust.score {
                        Circle().fill(Color.white)
                            .overlay(Circle().strokeBorder(trust.tone.color, lineWidth: 3))
                            .frame(width: 18, height: 18)
                            .shadow(color: .black.opacity(0.25), radius: 3)
                            .offset(x: max(0, min(g.size.width - 18, g.size.width * CGFloat(s) / 100 - 9)))
                    }
                }
                .frame(height: 18)
            }
            .frame(height: 18)
            Text(trust.verdictDetail)
                .font(.system(size: 13)).foregroundStyle(Palette.silver)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension String {
    func ifEmpty(_ s: String) -> String { isEmpty ? s : self }
}
