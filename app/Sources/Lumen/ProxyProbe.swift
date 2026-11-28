import Foundation
import Network

/// Проверка прокси без сторонних сервисов: соединение с прокси, вход и CONNECT к api.anthropic.com:443.
/// SOCKS5 — своим рукопожатием, HTTP — запросом CONNECT.
/// Подключение идёт прямо к прокси; приложение не входит в список туннеля, так что туннель его не трогает.
enum ProxyProbe {
    struct Result { var ok: Bool; var message: String; var millis: Int? }

    static let target = "api.anthropic.com"

    static func check(_ p: ProxySettings) async -> Result {
        guard !p.server.isEmpty, (1...65535).contains(p.port),
              let port = NWEndpoint.Port(rawValue: UInt16(p.port)) else {
            return Result(ok: false, message: "Укажите адрес и порт прокси", millis: nil)
        }
        switch p.type {
        case .socks5: return await checkSocks(p, port: port)
        case .http: return await checkHTTP(p, port: port)
        default: return await checkViaCore(p)
        }
    }

    /// VLESS, Trojan, Shadowsocks, Hysteria2, AnyTLS: приложение их не умеет — проверяет ядро
    /// (временный sing-box без root, запрос к api.anthropic.com через сервер).
    static func checkViaCore(_ p: ProxySettings, rounds: Int = 1) async -> Result {
        var s = TunnelSettings()
        s.proxy = p
        let r = await Core.proxyTest(s, rounds: rounds)
        guard r.ok, !r.ms.isEmpty else { return Result(ok: false, message: r.error ?? "Сервер не отвечает", millis: nil) }
        let sorted = r.ms.sorted()
        return Result(ok: true, message: "Сервер работает, api.anthropic.com доступен", millis: sorted[sorted.count / 2])
    }

    /// HTTP-прокси: CONNECT api.anthropic.com:443, при логине — Proxy-Authorization: Basic.
    private static func checkHTTP(_ p: ProxySettings, port: NWEndpoint.Port) async -> Result {
        let conn = NWConnection(host: NWEndpoint.Host(p.server), port: port, using: .tcp)
        let io = ConnIO(conn)
        defer { conn.cancel() }
        let started = Date()
        do {
            try await io.start(timeout: 8)
            io.arm(10)
            var req = "CONNECT \(target):443 HTTP/1.1\r\nHost: \(target):443\r\nUser-Agent: Lumen\r\n"
            if !p.username.isEmpty {
                let token = Data("\(p.username):\(p.password)".utf8).base64EncodedString()
                req += "Proxy-Authorization: Basic \(token)\r\n"
            }
            req += "\r\n"
            try await io.send(Array(req.utf8))
            let head = try await io.readHeaders(limit: 8192)
            let statusLine = head.split(separator: "\r\n", maxSplits: 1).first.map(String.init) ?? ""
            let parts = statusLine.split(separator: " ")
            guard parts.count >= 2, parts[0].hasPrefix("HTTP/"), let code = Int(parts[1]) else {
                return fail("Это не HTTP-прокси — возможно, это SOCKS5")
            }
            switch code {
            case 200..<300:
                let ms = Int(Date().timeIntervalSince(started) * 1000)
                return Result(ok: true, message: "Прокси работает, \(target) доступен", millis: ms)
            case 407:
                return fail(p.username.isEmpty ? "Прокси требует логин и пароль" : "Прокси отклонил логин или пароль")
            case 403:
                return fail("Прокси не соединил с Anthropic: запрещено правилами прокси (403)")
            case 502, 503, 504:
                return fail("Прокси не соединил с Anthropic: сервер недоступен (\(code))")
            default:
                return fail("Прокси ответил \(code) на запрос соединения")
            }
        } catch let e as ConnIO.Failure {
            return fail(explain(e, p))
        } catch {
            return fail(error.localizedDescription)
        }
    }

    private static func checkSocks(_ p: ProxySettings, port: NWEndpoint.Port) async -> Result {
        let conn = NWConnection(host: NWEndpoint.Host(p.server), port: port, using: .tcp)
        let io = ConnIO(conn)
        defer { conn.cancel() }
        let started = Date()
        do {
            try await io.start(timeout: 8)
            io.arm(10)

            let auth = !p.username.isEmpty
            try await io.send(auth ? [5, 2, 0, 2] : [5, 1, 0])
            let method = try await io.read(2)
            guard method[0] == 5 else { return fail("Это не SOCKS5-прокси") }
            switch method[1] {
            case 0: break
            case 2:
                let u = Array(p.username.utf8), pw = Array(p.password.utf8)
                guard u.count <= 255, pw.count <= 255 else { return fail("Слишком длинный логин или пароль") }
                try await io.send([1, UInt8(u.count)] + u + [UInt8(pw.count)] + pw)
                let r = try await io.read(2)
                guard r[1] == 0 else { return fail("Прокси отклонил логин или пароль") }
            case 0xFF:
                return fail(auth ? "Прокси не принимает вход по логину и паролю"
                                 : "Прокси требует логин и пароль")
            default:
                return fail("Прокси предложил неподдерживаемый способ входа")
            }

            let host = Array(target.utf8)
            try await io.send([5, 1, 0, 3, UInt8(host.count)] + host + [0x01, 0xBB])
            let head = try await io.read(4)
            guard head[1] == 0 else { return fail("Прокси не соединил с Anthropic: \(replyText(head[1]))") }
            switch head[3] {
            case 1: _ = try await io.read(4 + 2)
            case 4: _ = try await io.read(16 + 2)
            case 3: let n = try await io.read(1); _ = try await io.read(Int(n[0]) + 2)
            default: break
            }
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            return Result(ok: true, message: "Прокси работает, \(target) доступен", millis: ms)
        } catch let e as ConnIO.Failure {
            return fail(explain(e, p))
        } catch {
            return fail(error.localizedDescription)
        }
    }

    /// Понятное объяснение сбоя с подсказкой, что проверить.
    private static func explain(_ e: ConnIO.Failure, _ p: ProxySettings) -> String {
        let other = p.type == .socks5 ? "HTTP" : "SOCKS5"
        switch e.kind {
        case .timeout:
            return "Прокси не ответил на запрос — проверьте тип прокси: возможно, это \(other), а не \(p.type.title)"
        case .reset, .closed:
            return "Прокси сбросил соединение — проверьте логин, пароль и тип прокси (\(p.type.title) или \(other))"
        case .tls:
            return "Ошибка TLS при соединении с прокси"
        case .other:
            return e.message
        }
    }

    private static func fail(_ m: String) -> Result { Result(ok: false, message: m, millis: nil) }

    private static func replyText(_ code: UInt8) -> String {
        switch code {
        case 1: "общая ошибка прокси"
        case 2: "запрещено правилами прокси"
        case 3: "сеть недоступна"
        case 4: "хост недоступен"
        case 5: "соединение отклонено"
        case 6: "истекло время"
        case 7: "команда не поддерживается"
        case 8: "тип адреса не поддерживается"
        default: "код \(code)"
        }
    }
}

/// Минимальная async-обёртка над NWConnection с общим таймаутом обмена и понятными ошибками.
final class ConnIO: @unchecked Sendable {
    enum Kind { case other, reset, closed, timeout, tls }
    struct Failure: Error { var message: String; var kind: Kind = .other }

    private let conn: NWConnection
    private let queue = DispatchQueue(label: "lumen.probe")
    private(set) var timedOut = false

    init(_ conn: NWConnection) { self.conn = conn }

    private static func failure(_ e: NWError, prefix: String = "") -> Failure {
        switch e {
        case .posix(let c) where [.ECONNRESET, .ECONNABORTED, .EPIPE].contains(c):
            return Failure(message: prefix + "соединение сброшено", kind: .reset)
        case .posix(.ECONNREFUSED):
            return Failure(message: prefix + "порт закрыт (соединение отклонено)")
        case .tls:
            return Failure(message: prefix + "ошибка TLS", kind: .tls)
        default:
            return Failure(message: prefix + e.localizedDescription)
        }
    }

    func start(timeout: TimeInterval) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            var done = false
            let finish: (Result<Void, Error>) -> Void = { r in
                guard !done else { return }
                done = true
                cont.resume(with: r)
            }
            conn.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(.success(()))
                case .failed(let e): finish(.failure(Self.failure(e, prefix: "Нет соединения с прокси: ")))
                case .waiting(let e): finish(.failure(Self.failure(e, prefix: "Прокси недоступен: ")))
                default: break
                }
            }
            queue.asyncAfter(deadline: .now() + timeout) {
                finish(.failure(Failure(message: "Прокси не ответил за \(Int(timeout)) с", kind: .timeout)))
            }
            conn.start(queue: queue)
        }
    }

    /// Ограничивает весь обмен после подключения: прокси «не того типа» часто молча ждёт свой формат.
    func arm(_ seconds: TimeInterval) {
        queue.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self else { return }
            self.timedOut = true
            self.conn.cancel()
        }
    }

    private func wrap(_ e: NWError) -> Failure {
        timedOut ? Failure(message: "Прокси не ответил на запрос", kind: .timeout) : Self.failure(e)
    }

    func send(_ bytes: [UInt8]) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            conn.send(content: Data(bytes), completion: .contentProcessed { [self] err in
                if let err { cont.resume(throwing: wrap(err)) } else { cont.resume() }
            })
        }
    }

    /// Читает ответ до пустой строки (конец заголовков HTTP), не больше limit байт.
    func readHeaders(limit: Int) async throws -> String {
        var buf = Data()
        while buf.count < limit {
            let chunk: Data = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
                conn.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [self] data, _, done, err in
                    if let data, !data.isEmpty { cont.resume(returning: data); return }
                    if let err { cont.resume(throwing: wrap(err)); return }
                    cont.resume(throwing: timedOut ? Failure(message: "Прокси не ответил на запрос", kind: .timeout)
                                                    : Failure(message: "Прокси закрыл соединение", kind: .closed))
                }
            }
            buf.append(chunk)
            if buf.range(of: Data("\r\n\r\n".utf8)) != nil { break }
        }
        return String(decoding: buf, as: UTF8.self)
    }

    func read(_ n: Int) async throws -> [UInt8] {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<[UInt8], Error>) in
            conn.receive(minimumIncompleteLength: n, maximumLength: n) { [self] data, _, _, err in
                if let data, data.count == n { cont.resume(returning: [UInt8](data)); return }
                if let err { cont.resume(throwing: wrap(err)); return }
                cont.resume(throwing: timedOut ? Failure(message: "Прокси не ответил на запрос", kind: .timeout)
                                                : Failure(message: "Прокси закрыл соединение", kind: .closed))
            }
        }
    }
}

/// Отладка: LUMEN_PROBE="http://user:pass@127.0.0.1:8080" ./Lumen → результат проверки в stdout и выход.
@MainActor
enum ProbeCLI {
    static func runIfRequested() {
        guard let raw = ProcessInfo.processInfo.environment["LUMEN_PROBE"] else { return }
        guard let p = ProxyParser.parse(raw) else { print("не разобрать: \(raw)"); exit(2) }
        Task.detached {
            let r = await ProxyProbe.check(p)
            print("\(p.type.title) \(p.server):\(p.port) → \(r.ok ? "OK" : "ОШИБКА"): \(r.message)\(r.millis.map { " (\($0) мс)" } ?? "")")
            exit(r.ok ? 0 : 1)
        }
        RunLoop.main.run()
    }
}
