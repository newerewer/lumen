import Foundation

/// Подписка у провайдера: https-ссылка, по которой лежит список серверов (обычно base64 из строк
/// vless://, trojan://, ss://…). Lumen скачивает её сам, показывает серверы и обновляет по расписанию:
/// если провайдер заменил выбранный сервер (новый адрес или ключ под тем же именем), Lumen подхватит.
/// На другой сервер сам не переключается — другой сервер значит другой IP посреди сессии.
struct SubscriptionNode: Codable, Equatable, Identifiable {
    var id: Int
    var name: String
    var proxy: ProxySettings?
    /// Почему сервер не подходит (XHTTP, VMess…) — показывается в списке.
    var problem: String?
}

struct SubscriptionData: Codable, Equatable {
    var url: String
    var fetched: Date
    var title: String?
    var nodes: [SubscriptionNode]
    var upload: Int64?
    var download: Int64?
    var total: Int64?
    var expire: Date?
    /// Как часто обновлять, ч (заголовок profile-update-interval); по умолчанию 12.
    var updateHours: Int?

    var usable: [SubscriptionNode] { nodes.filter { $0.proxy != nil } }
    func node(named name: String?) -> SubscriptionNode? {
        guard let name else { return nil }
        return nodes.first { $0.name == name && $0.proxy != nil }
    }
}

enum Subscription {
    struct Failure: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    /// https-ссылка с путём — подписка; https://логин:пароль@хост:порт — это HTTP-прокси.
    static func looksLikeSubscription(_ raw: String) -> Bool {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let u = URL(string: s), let scheme = u.scheme?.lowercased(), scheme == "https" || scheme == "http",
              u.host != nil, u.user == nil else { return false }
        return u.path.count > 1 || u.query != nil
    }

    static func fetch(_ raw: String) async throws -> SubscriptionData {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: s), url.scheme?.lowercased() == "https", url.host != nil else {
            throw Failure(message: "Нужна ссылка https:// — по http логины серверов шли бы открытым текстом")
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        // Нейтральное имя: часть панелей по User-Agent отдаёт формат Clash или sing-box, а нужен обычный список ссылок.
        req.setValue("Lumen/\(Updater.currentVersion)", forHTTPHeaderField: "User-Agent")
        req.setValue("*/*", forHTTPHeaderField: "Accept")
        let session = URLSession(configuration: .ephemeral)
        let (data, resp): (Data, URLResponse)
        do { (data, resp) = try await session.data(for: req) } catch {
            throw Failure(message: "Подписка не скачалась: \(error.localizedDescription)")
        }
        guard let http = resp as? HTTPURLResponse else { throw Failure(message: "Подписка не ответила") }
        guard (200..<300).contains(http.statusCode) else { throw Failure(message: "Подписка ответила кодом \(http.statusCode)") }
        guard data.count <= 2_000_000 else { throw Failure(message: "Подписка слишком большая") }
        let body = String(decoding: data, as: UTF8.self)
        let nodes = try parse(body: body)
        var d = SubscriptionData(url: s, fetched: Date(), nodes: nodes)
        d.title = header(http, "profile-title").map(decodeTitle)
        if let h = header(http, "profile-update-interval"), let n = Int(h.trimmingCharacters(in: .whitespaces)), (1...168).contains(n) {
            d.updateHours = n
        }
        if let info = header(http, "subscription-userinfo") {
            for part in info.split(separator: ";") {
                let kv = part.split(separator: "=").map { $0.trimmingCharacters(in: .whitespaces) }
                guard kv.count == 2, let v = Int64(kv[1]) else { continue }
                switch kv[0] {
                case "upload": d.upload = v
                case "download": d.download = v
                case "total": d.total = v > 0 ? v : nil
                case "expire": d.expire = v > 0 ? Date(timeIntervalSince1970: TimeInterval(v)) : nil
                default: break
                }
            }
        }
        return d
    }

    /// Тело подписки: base64 или открытый список строк-ссылок.
    static func parse(body raw: String) throws -> [SubscriptionNode] {
        let body = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var text = body
        if !body.contains("://") {
            guard let d = ProxyLink.base64(body), d.contains("://") else {
                if body.hasPrefix("{") || body.hasPrefix("proxies:") || body.contains("\nproxies:") {
                    throw Failure(message: "Это подписка в формате Clash или sing-box. Нужна обычная (список ссылок) — у провайдера она обычно называется «для v2rayN» или «base64»")
                }
                throw Failure(message: "В подписке не нашлось ссылок на серверы")
            }
            text = d
        }
        var seen: [String: Int] = [:]
        var nodes: [SubscriptionNode] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let l = line.trimmingCharacters(in: .whitespaces)
            guard l.contains("://"), nodes.count < 500 else { continue }
            let r = ProxyParser.parseOrExplain(l)
            var p = try? r.get()
            var problem: String?
            if case .failure(let e) = r { problem = e.message }
            var name = (p?.name ?? Parts.name(l)) ?? p.map(\.endpoint) ?? "Сервер \(nodes.count + 1)"
            if let n = seen[name] { seen[name] = n + 1; name += " (\(n + 1))" } else { seen[name] = 1 }
            p?.name = name
            nodes.append(SubscriptionNode(id: nodes.count, name: name, proxy: p, problem: problem))
        }
        guard !nodes.isEmpty else { throw Failure(message: "В подписке не нашлось ссылок на серверы") }
        return nodes
    }

    private enum Parts {
        static func name(_ link: String) -> String? {
            guard let h = link.firstIndex(of: "#") else { return nil }
            let f = String(link[link.index(after: h)...])
            let n = (f.removingPercentEncoding ?? f).trimmingCharacters(in: .whitespaces)
            return n.isEmpty ? nil : n
        }
    }

    private static func header(_ r: HTTPURLResponse, _ name: String) -> String? {
        r.value(forHTTPHeaderField: name)
    }

    private static func decodeTitle(_ t: String) -> String {
        guard t.hasPrefix("base64:") else { return t }
        return ProxyLink.base64(String(t.dropFirst(7))) ?? t
    }

    // MARK: кэш (только для владельца: в ссылках — ключи серверов)

    static var cacheURL: URL { TunnelSettings.directory.appendingPathComponent("subscription.json") }

    static func loadCache() -> SubscriptionData? {
        guard let d = try? Data(contentsOf: cacheURL) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .secondsSince1970
        return try? dec.decode(SubscriptionData.self, from: d)
    }

    static func saveCache(_ s: SubscriptionData?) {
        let fm = FileManager.default
        guard let s else { try? fm.removeItem(at: cacheURL); return }
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .secondsSince1970
        guard let data = try? enc.encode(s) else { return }
        try? fm.createDirectory(at: TunnelSettings.directory, withIntermediateDirectories: true,
                                attributes: [.posixPermissions: 0o700])
        let tmp = TunnelSettings.directory.appendingPathComponent(".subscription.json.tmp")
        fm.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600])
        _ = try? fm.replaceItemAt(cacheURL, withItemAt: tmp)
    }
}
