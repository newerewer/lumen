import Foundation

/// Ссылки на серверы: vless://, trojan://, ss://, hysteria2:// (hy2://), anytls://.
/// Формат — общепринятый у панелей (3x-ui, Marzban, Remnawave) и клиентов (v2rayN, Happ, Hiddify).
/// Всё, что sing-box в Lumen не умеет, отклоняется с понятной причиной, а не превращается
/// в нерабочий конфиг. Ядро всё равно перепроверяет каждое поле (core/render.jq).
enum ProxyLink {
    struct Problem: Error, Equatable {
        var message: String
        init(_ m: String) { message = m }
    }

    static let schemes: Set<String> = ["vless", "trojan", "ss", "hysteria2", "hy2", "anytls"]

    static func parse(_ raw: String) -> Result<ProxySettings, Problem> {
        guard let u = Parts(raw) else { return .failure(Problem("Не удалось разобрать ссылку")) }
        switch u.scheme {
        case "vless": return vless(u)
        case "trojan": return trojan(u)
        case "ss": return shadowsocks(u)
        case "hysteria2", "hy2": return hysteria2(u)
        case "anytls": return anytls(u)
        default: return .failure(Problem("Неизвестный тип ссылки"))
        }
    }

    // MARK: разбор URI вручную: имена после # бывают с пробелами и эмодзи, URLComponents на них спотыкается

    struct Parts {
        var scheme: String
        var userinfo: String?
        var host: String
        var port: Int
        var query: [String: String]
        var name: String?

        init?(_ raw: String) {
            var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let r = s.range(of: "://") else { return nil }
            scheme = s[..<r.lowerBound].lowercased()
            s = String(s[r.upperBound...])
            if let h = s.firstIndex(of: "#") {
                let frag = String(s[s.index(after: h)...])
                name = (frag.removingPercentEncoding ?? frag).trimmingCharacters(in: .whitespaces)
                if name?.isEmpty == true { name = nil }
                s = String(s[..<h])
            }
            var q: [String: String] = [:]
            if let qm = s.firstIndex(of: "?") {
                for pair in s[s.index(after: qm)...].split(separator: "&") {
                    let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
                    guard let k = kv.first, !k.isEmpty else { continue }
                    let v = kv.count > 1 ? kv[1] : ""
                    q[k] = v.removingPercentEncoding ?? v
                }
                s = String(s[..<qm])
            }
            query = q
            while s.hasSuffix("/") { s.removeLast() }
            if let at = s.lastIndex(of: "@") {
                userinfo = String(s[..<at])
                s = String(s[s.index(after: at)...])
            }
            guard let hp = ProxyParser.hostPort(s) else {
                // Старый формат ss://BASE64(метод:пароль@хост:порт) — без «@» до декодирования.
                host = ""; port = 0
                if scheme == "ss" { userinfo = s; return }
                return nil
            }
            (host, port) = hp
        }

        func q(_ k: String) -> String? {
            guard let v = query[k], !v.isEmpty else { return nil }
            return v
        }
        func flag(_ keys: String...) -> Bool {
            keys.contains { ["1", "true", "yes"].contains((query[$0] ?? "").lowercased()) }
        }
        var user: String? { userinfo.map { $0.removingPercentEncoding ?? $0 } }
    }

    // MARK: протоколы

    private static func vless(_ u: Parts) -> Result<ProxySettings, Problem> {
        guard let id = u.user, id.range(of: uuidPattern, options: .regularExpression) != nil else {
            return .failure(Problem("В ссылке VLESS нет UUID пользователя"))
        }
        if let enc = u.q("encryption"), enc != "none" {
            return .failure(Problem("VLESS Encryption пока не поддерживается — нужен сервер с encryption=none"))
        }
        var p = base(.vless, u)
        p.uuid = id.lowercased()
        if let flow = u.q("flow") {
            guard flow.hasPrefix("xtls-rprx-vision") else { return .failure(Problem("Режим flow «\(flow)» не поддерживается — только xtls-rprx-vision")) }
            p.flow = "xtls-rprx-vision"
        }
        switch transport(u) {
        case .failure(let e): return .failure(e)
        case .success(let t): p.transport = t
        }
        switch (u.q("security") ?? "none").lowercased() {
        case "reality":
            guard let pbk = u.q("pbk") else { return .failure(Problem("В ссылке Reality нет публичного ключа (pbk)")) }
            if p.transport != nil {
                return .failure(Problem("Reality поверх \(p.transport!.type) пока не поддерживается — нужен обычный TCP"))
            }
            p.tls = ProxyTLS(server_name: u.q("sni") ?? u.q("serverName"), fingerprint: fingerprint(u) ?? "chrome",
                             reality_public_key: pbk, reality_short_id: u.q("sid") ?? "")
        case "tls":
            p.tls = tls(u)
        case "none", "":
            break
        case let other:
            return .failure(Problem("Защита «\(other)» не поддерживается"))
        }
        return .success(p)
    }

    private static func trojan(_ u: Parts) -> Result<ProxySettings, Problem> {
        guard let pw = u.user, !pw.isEmpty else { return .failure(Problem("В ссылке Trojan нет пароля")) }
        var p = base(.trojan, u)
        p.password = pw
        switch transport(u) {
        case .failure(let e): return .failure(e)
        case .success(let t): p.transport = t
        }
        if (u.q("security") ?? "tls").lowercased() == "reality" {
            return .failure(Problem("Trojan с Reality пока не поддерживается"))
        }
        p.tls = tls(u)
        return .success(p)
    }

    private static func shadowsocks(_ u: Parts) -> Result<ProxySettings, Problem> {
        if u.q("plugin") != nil {
            return .failure(Problem("Плагины Shadowsocks (obfs, v2ray-plugin) не поддерживаются"))
        }
        var host = u.host, port = u.port
        guard var info = u.userinfo, !info.isEmpty else { return .failure(Problem("В ссылке Shadowsocks нет метода и пароля")) }
        // SIP002: метод:пароль в base64url или (для 2022) открытым текстом с %-кодированием.
        var decoded = info.removingPercentEncoding ?? info
        if !decoded.contains(":"), let d = base64(decoded) { decoded = d }
        if host.isEmpty {
            // Старый формат: всё — base64(метод:пароль@хост:порт).
            guard let at = decoded.lastIndex(of: "@"), let hp = ProxyParser.hostPort(String(decoded[decoded.index(after: at)...])) else {
                return .failure(Problem("Не удалось разобрать ссылку Shadowsocks"))
            }
            (host, port) = hp
            decoded = String(decoded[..<at])
        }
        info = decoded
        guard let colon = info.firstIndex(of: ":") else { return .failure(Problem("В ссылке Shadowsocks нет пароля")) }
        let method = String(info[..<colon]).lowercased(), pw = String(info[info.index(after: colon)...])
        guard ssMethods.contains(method) else {
            return .failure(Problem("Метод Shadowsocks «\(method)» не поддерживается — нужен 2022-blake3-* или AEAD (aes-gcm, chacha20)"))
        }
        var p = ProxySettings(type: .shadowsocks, server: host, port: port)
        p.method = method
        p.password = pw
        p.name = u.name
        return .success(p)
    }

    private static func hysteria2(_ u: Parts) -> Result<ProxySettings, Problem> {
        guard let auth = u.user, !auth.isEmpty else { return .failure(Problem("В ссылке Hysteria2 нет пароля")) }
        if let o = u.q("obfs"), o != "salamander" { return .failure(Problem("Маскировка Hysteria2 «\(o)» не поддерживается — только salamander")) }
        var p = base(.hysteria2, u)
        p.password = auth
        if u.q("obfs") != nil {
            guard let op = u.q("obfs-password") else { return .failure(Problem("Для salamander нужен obfs-password")) }
            p.obfs_password = op
        }
        p.tls = tls(u)
        return .success(p)
    }

    private static func anytls(_ u: Parts) -> Result<ProxySettings, Problem> {
        guard let pw = u.user, !pw.isEmpty else { return .failure(Problem("В ссылке AnyTLS нет пароля")) }
        var p = base(.anytls, u)
        p.password = pw
        p.tls = tls(u)
        return .success(p)
    }

    // MARK: общее

    private static func base(_ t: ProxyType, _ u: Parts) -> ProxySettings {
        var p = ProxySettings(type: t, server: u.host, port: u.port)
        p.name = u.name
        return p
    }

    private static func tls(_ u: Parts) -> ProxyTLS {
        var t = ProxyTLS()
        t.server_name = u.q("sni") ?? u.q("peer") ?? u.q("serverName")
        if u.flag("allowInsecure", "insecure", "allow_insecure") { t.insecure = true }
        if let a = u.q("alpn") {
            let list = a.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                .filter { ["h2", "http/1.1", "h3"].contains($0) }
            if !list.isEmpty { t.alpn = Array(list.prefix(3)) }
        }
        t.fingerprint = fingerprint(u)
        return t
    }

    private static func fingerprint(_ u: Parts) -> String? {
        guard let fp = u.q("fp")?.lowercased() else { return nil }
        return fingerprints.contains(fp) ? fp : "chrome"
    }

    private static func transport(_ u: Parts) -> Result<ProxyTransport?, Problem> {
        let type = (u.q("type") ?? "tcp").lowercased()
        let path = u.q("path").map { $0.hasPrefix("/") ? $0 : "/" + $0 }
        let host = u.q("host")?.split(separator: ",").first.map(String.init)
        switch type {
        case "tcp", "raw":
            if (u.q("headerType") ?? "none") != "none" {
                return .failure(Problem("Маскировка TCP под HTTP (headerType) не поддерживается"))
            }
            return .success(nil)
        case "ws": return .success(ProxyTransport(type: "ws", path: path, host: host))
        case "grpc": return .success(ProxyTransport(type: "grpc", service_name: u.q("serviceName") ?? u.q("service_name") ?? ""))
        case "http", "h2": return .success(ProxyTransport(type: "http", path: path, host: host))
        case "httpupgrade": return .success(ProxyTransport(type: "httpupgrade", path: path, host: host))
        case "xhttp", "splithttp":
            return .failure(Problem("XHTTP пока не поддерживается: его нет в sing-box. Попросите у провайдера сервер с TCP + Reality"))
        default:
            return .failure(Problem("Транспорт «\(type)» не поддерживается"))
        }
    }

    static func base64(_ s: String) -> String? {
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            .components(separatedBy: .whitespacesAndNewlines).joined()
        while t.count % 4 != 0 { t += "=" }
        guard let d = Data(base64Encoded: t) else { return nil }
        return String(data: d, encoding: .utf8)
    }

    private static let uuidPattern = "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
    static let ssMethods: Set<String> = [
        "2022-blake3-aes-128-gcm", "2022-blake3-aes-256-gcm", "2022-blake3-chacha20-poly1305",
        "aes-128-gcm", "aes-192-gcm", "aes-256-gcm", "chacha20-ietf-poly1305", "xchacha20-ietf-poly1305",
    ]
    private static let fingerprints: Set<String> = ["chrome", "firefox", "edge", "safari", "360", "qq", "ios", "android", "random", "randomized"]
}
