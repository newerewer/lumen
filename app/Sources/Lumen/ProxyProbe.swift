import Foundation
import Network

/// Проверка SOCKS5-прокси без сторонних сервисов: рукопожатие, вход и CONNECT к api.anthropic.com:443.
/// Подключение идёт прямо к прокси; приложение не входит в список туннеля, так что туннель его не трогает.
enum ProxyProbe {
    struct Result { var ok: Bool; var message: String; var millis: Int? }

    static let target = "api.anthropic.com"

    static func check(_ p: ProxySettings) async -> Result {
        guard !p.server.isEmpty, (1...65535).contains(p.port),
              let port = NWEndpoint.Port(rawValue: UInt16(p.port)) else {
            return Result(ok: false, message: "Укажите адрес и порт прокси", millis: nil)
        }
        let conn = NWConnection(host: NWEndpoint.Host(p.server), port: port, using: .tcp)
        let io = ConnIO(conn)
        defer { conn.cancel() }
        let started = Date()
        do {
            try await io.start(timeout: 8)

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
            return fail(e.message)
        } catch {
            return fail(error.localizedDescription)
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

/// Минимальная async-обёртка над NWConnection.
final class ConnIO: @unchecked Sendable {
    struct Failure: Error { var message: String }

    private let conn: NWConnection
    private let queue = DispatchQueue(label: "lumen.probe")

    init(_ conn: NWConnection) { self.conn = conn }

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
                case .failed(let e): finish(.failure(Failure(message: "Нет соединения с прокси: \(e.localizedDescription)")))
                case .waiting(let e): finish(.failure(Failure(message: "Прокси недоступен: \(e.localizedDescription)")))
                default: break
                }
            }
            queue.asyncAfter(deadline: .now() + timeout) {
                finish(.failure(Failure(message: "Прокси не ответил за \(Int(timeout)) с")))
            }
            conn.start(queue: queue)
        }
    }

    func send(_ bytes: [UInt8]) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            conn.send(content: Data(bytes), completion: .contentProcessed { err in
                if let err { cont.resume(throwing: Failure(message: err.localizedDescription)) }
                else { cont.resume() }
            })
        }
    }

    func read(_ n: Int) async throws -> [UInt8] {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<[UInt8], Error>) in
            conn.receive(minimumIncompleteLength: n, maximumLength: n) { data, _, _, err in
                if let err { cont.resume(throwing: Failure(message: err.localizedDescription)); return }
                guard let data, data.count == n else {
                    cont.resume(throwing: Failure(message: "Прокси закрыл соединение"))
                    return
                }
                cont.resume(returning: [UInt8](data))
            }
        }
    }
}
