import Foundation

/// Самопроверка разбора ссылок и подписок: `LUMEN_SELFTEST=links Lumen.app/Contents/MacOS/Lumen`.
/// Каждая разобранная ссылка ещё и проходит через render.jq и `sing-box check` из приложения —
/// так проверяется вся цепочка «ссылка → настройки → конфиг ядра». Код выхода — число провалов.
enum LinkSelfTest {
    static func runIfRequested() {
        guard ProcessInfo.processInfo.environment["LUMEN_SELFTEST"] == "links" else { return }
        var fails = 0, total = 0
        func check(_ name: String, _ ok: Bool) {
            total += 1
            if !ok { fails += 1; print("✗ \(name)") }
        }
        func parsed(_ link: String) -> ProxySettings? { try? ProxyParser.parseOrExplain(link).get() }
        func problem(_ link: String) -> String? {
            if case .failure(let e) = ProxyParser.parseOrExplain(link) { return e.message }
            return nil
        }

        let pbk = "jNXHt1yRo0vDuchQlIP6Z0ZvjT3KtzVI-T4E7RoLJS0"
        let reality = "vless://0B7C3C5E-1111-4222-8333-123456789ABC@203.0.113.7:443?encryption=none&flow=xtls-rprx-vision&security=reality&sni=www.microsoft.com&fp=firefox&pbk=\(pbk)&sid=6ba85179e30d4fc2&type=tcp&headerType=none#%F0%9F%87%B3%F0%9F%87%B1%20Netherlands"
        if let p = parsed(reality) {
            check("vless reality: поля", p.type == .vless && p.uuid == "0b7c3c5e-1111-4222-8333-123456789abc" && p.flow == "xtls-rprx-vision"
                  && p.tls?.reality_public_key == pbk && p.tls?.reality_short_id == "6ba85179e30d4fc2"
                  && p.tls?.server_name == "www.microsoft.com" && p.tls?.fingerprint == "firefox" && p.transport == nil)
            check("vless reality: имя с эмодзи", p.name == "🇳🇱 Netherlands")
            check("vless reality: описание", p.summary == "VLESS · Reality · Vision")
        } else { check("vless reality разбирается", false) }

        let ws = "vless://0b7c3c5e-1111-4222-8333-123456789abc@vpn.example.com:443?security=tls&sni=vpn.example.com&type=ws&path=%2Fray%3Fed%3D2048&host=cdn.example.com&alpn=h2%2Chttp%2F1.1#ws"
        if let p = parsed(ws) {
            check("vless ws: транспорт", p.transport == ProxyTransport(type: "ws", path: "/ray?ed=2048", host: "cdn.example.com")
                  && p.tls?.alpn == ["h2", "http/1.1"])
        } else { check("vless ws разбирается", false) }

        check("vless xhttp — понятный отказ", problem("vless://0b7c3c5e-1111-4222-8333-123456789abc@h.example.com:443?security=reality&pbk=\(pbk)&type=xhttp#x")?.contains("XHTTP") == true)
        check("vless encryption — отказ", problem("vless://0b7c3c5e-1111-4222-8333-123456789abc@h.example.com:443?encryption=mlkem768x25519plus.native.0rtt.abc&security=tls#x")?.contains("Encryption") == true)
        check("vless без uuid — отказ", problem("vless://nope@h.example.com:443?security=tls") != nil)

        if let p = parsed("trojan://p%40ss@t.example.com:443?security=tls&sni=t.example.com&type=grpc&serviceName=tr#t") {
            check("trojan grpc", p.type == .trojan && p.password == "p@ss" && p.transport?.type == "grpc" && p.transport?.service_name == "tr")
        } else { check("trojan разбирается", false) }

        if let p = parsed("ss://YWVzLTI1Ni1nY206cGFzcw@198.51.100.4:8388#ss1") {
            check("ss SIP002 base64", p.method == "aes-256-gcm" && p.password == "pass" && p.server == "198.51.100.4" && p.port == 8388)
        } else { check("ss SIP002 разбирается", false) }
        if let p = parsed("ss://2022-blake3-aes-128-gcm:AAAAAAAAAAAAAAAAAAAAAA%3D%3D@s.example.com:443#ss2022") {
            check("ss 2022 открытым текстом", p.method == "2022-blake3-aes-128-gcm" && p.password == "AAAAAAAAAAAAAAAAAAAAAA==")
        } else { check("ss 2022 разбирается", false) }
        let legacy = "ss://" + Data("chacha20-ietf-poly1305:pw@203.0.113.8:443".utf8).base64EncodedString() + "#old"
        if let p = parsed(legacy) {
            check("ss старый формат", p.method == "chacha20-ietf-poly1305" && p.password == "pw" && p.server == "203.0.113.8" && p.name == "old")
        } else { check("ss старый формат разбирается", false) }
        check("ss с плагином — отказ", problem("ss://YWVzLTI1Ni1nY206cGFzcw@198.51.100.4:8388?plugin=obfs-local%3Bobfs%3Dhttp#x")?.contains("Плагин") == true)
        check("ss rc4 — отказ", problem("ss://" + Data("rc4-md5:pw".utf8).base64EncodedString() + "@198.51.100.4:8388") != nil)

        if let p = parsed("hy2://secret@h.example.com:8443?sni=h.example.com&insecure=1&obfs=salamander&obfs-password=ob#hy") {
            check("hysteria2", p.type == .hysteria2 && p.password == "secret" && p.obfs_password == "ob" && p.tls?.insecure == true)
        } else { check("hysteria2 разбирается", false) }
        if let p = parsed("anytls://pw@a.example.com:443?sni=a.example.com#a") {
            check("anytls", p.type == .anytls && p.password == "pw" && p.tls?.server_name == "a.example.com")
        } else { check("anytls разбирается", false) }

        check("socks5 по-прежнему", parsed("socks5://u:p@203.0.113.10:1080")?.type == .socks5)
        check("хост:порт:логин:пароль по-прежнему", parsed("203.0.113.10:1080:u:p")?.username == "u")
        check("vmess — понятный отказ", problem("vmess://eyJ2IjoiMiJ9")?.contains("VMess") == true)

        // Подписка
        let lines = [reality, ws.replacingOccurrences(of: "#ws", with: "#🇳🇱 Netherlands"), "vmess://eyJ2IjoiMiJ9", "trojan://pw@t.example.com:443#Trojan"]
        let body = Data(lines.joined(separator: "\n").utf8).base64EncodedString()
        if let nodes = try? Subscription.parse(body: body) {
            check("подписка: 4 строки", nodes.count == 4)
            check("подписка: одинаковые имена различаются", nodes[0].name == "🇳🇱 Netherlands" && nodes[1].name == "🇳🇱 Netherlands (2)")
            check("подписка: vmess помечен", nodes[2].proxy == nil && nodes[2].problem != nil)
            check("подписка: имя пишется в прокси", nodes[3].proxy?.name == "Trojan")
        } else { check("подписка base64 разбирается", false) }
        check("подписка открытым списком", (try? Subscription.parse(body: lines.joined(separator: "\r\n")))?.count == 4)
        check("подписка Clash — понятный отказ", {
            do { _ = try Subscription.parse(body: "proxies:\n  - name: x"); return false } catch { return "\(error.localizedDescription)".contains("Clash") }
        }())
        check("ссылка подписки", Subscription.looksLikeSubscription("https://sub.example.com/api/v1/client/abc?flag=1"))
        check("https-прокси — не подписка", !Subscription.looksLikeSubscription("https://u:p@203.0.113.10:8080"))
        check("http-прокси без пути — не подписка", !Subscription.looksLikeSubscription("http://203.0.113.10:8080"))

        // Разобранное принимает ядро: render.jq + sing-box check.
        if let core = Core.bundledCore {
            let links = [reality, ws, "trojan://p%40ss@t.example.com:443?security=tls&type=grpc&serviceName=tr",
                         "ss://YWVzLTI1Ni1nY206cGFzcw@198.51.100.4:8388", legacy,
                         "ss://2022-blake3-aes-128-gcm:AAAAAAAAAAAAAAAAAAAAAA%3D%3D@s.example.com:443",
                         "hy2://secret@h.example.com:8443?obfs=salamander&obfs-password=ob", "anytls://pw@a.example.com:443"]
            for l in links {
                guard let p = parsed(l) else { check("ядро: \(l.prefix(12)) не разобрана", false); continue }
                var s = TunnelSettings(); s.proxy = p
                check("ядро принимает \(p.summary)", acceptedByCore(s, core: core))
            }
        }
        print(fails == 0 ? "links: всё в порядке (\(total) проверок)" : "links: провалов \(fails) из \(total)")
        exit(Int32(fails))
    }

    private static func acceptedByCore(_ s: TunnelSettings, core: URL) -> Bool {
        guard let data = try? JSONEncoder().encode(s) else { return false }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("lumen-selftest-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let jq = Process()
        jq.executableURL = URL(fileURLWithPath: "/usr/bin/jq")
        jq.arguments = ["-f", core.appendingPathComponent("render.jq").path, "--arg", "home", "/nonexistent",
                        "--argjson", "port", "20807", "--arg", "data", core.path]
        let inP = Pipe(), outP = Pipe(), errP = Pipe()
        jq.standardInput = inP; jq.standardOutput = outP; jq.standardError = errP
        guard (try? jq.run()) != nil else { return false }
        inP.fileHandleForWriting.write(data); try? inP.fileHandleForWriting.close()
        let out = outP.fileHandleForReading.readDataToEndOfFile()
        let err = errP.fileHandleForReading.readDataToEndOfFile()
        jq.waitUntilExit()
        guard jq.terminationStatus == 0 else { print("  render.jq: \(String(decoding: err, as: UTF8.self))"); return false }
        FileManager.default.createFile(atPath: tmp.path, contents: out)
        let sb = Process()
        sb.executableURL = core.appendingPathComponent("sing-box")
        sb.arguments = ["check", "-c", tmp.path]
        let sbErr = Pipe()
        sb.standardError = sbErr; sb.standardOutput = FileHandle.nullDevice
        guard (try? sb.run()) != nil else { return false }
        let e = sbErr.fileHandleForReading.readDataToEndOfFile()
        sb.waitUntilExit()
        if sb.terminationStatus != 0 { print("  sing-box: \(String(decoding: e, as: UTF8.self))") }
        return sb.terminationStatus == 0
    }
}
