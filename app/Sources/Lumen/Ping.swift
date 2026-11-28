import Foundation
import Network

/// Пинг для «Обзора»: два числа, медиана из трёх замеров.
///   до прокси  — время TCP-соединения с прокси-сервером (у Hysteria2 — нет: он по UDP);
///   до Claude  — время, за которое прокси открывает соединение с api.anthropic.com:443
///                (TCP + рукопожатие SOCKS5 / HTTP CONNECT — то же, что делает проверка прокси).
/// Ничего, кроме этого, не отправляется: к Anthropic идёт только CONNECT через прокси, без данных.
struct PingResult: Equatable {
    var proxyMs: Int?
    var claudeMs: Int?
    var error: String?
    var at: Date

    var tone: Tone {
        guard let c = claudeMs else { return .bad }
        return c < 300 ? .ok : (c < 800 ? .warn : .bad)
    }
}

enum Ping {
    static func measure(_ p: ProxySettings, rounds: Int = 3) async -> PingResult {
        guard !p.server.isEmpty, let port = NWEndpoint.Port(rawValue: UInt16(clamping: p.port)) else {
            return PingResult(error: "Прокси не указан", at: Date())
        }
        if !p.type.isManual {
            // Hysteria2 идёт по UDP — TCP до сервера не показателен.
            var tcp: [Int] = []
            if p.type != .hysteria2 {
                for _ in 0..<rounds { if let ms = await tcpConnect(host: p.server, port: port) { tcp.append(ms) } }
            }
            let r = await ProxyProbe.checkViaCore(p, rounds: rounds)
            return PingResult(proxyMs: median(tcp), claudeMs: r.ok ? r.millis : nil,
                              error: r.ok ? nil : r.message, at: Date())
        }
        var tcp: [Int] = [], full: [Int] = []
        var lastError: String?
        for _ in 0..<rounds {
            if let ms = await tcpConnect(host: p.server, port: port) { tcp.append(ms) }
            let r = await ProxyProbe.check(p)
            if r.ok, let ms = r.millis { full.append(ms) } else { lastError = r.message }
        }
        return PingResult(proxyMs: median(tcp), claudeMs: median(full),
                          error: full.isEmpty ? (lastError ?? "Нет ответа") : nil, at: Date())
    }

    private static func median(_ a: [Int]) -> Int? {
        guard !a.isEmpty else { return nil }
        let s = a.sorted()
        return s[s.count / 2]
    }

    /// Время до установления TCP-соединения, мс; nil — не удалось за 5 секунд.
    static func tcpConnect(host: String, port: NWEndpoint.Port) async -> Int? {
        let conn = NWConnection(host: NWEndpoint.Host(host), port: port, using: .tcp)
        let once = Once()
        let started = Date()
        return await withCheckedContinuation { cont in
            @Sendable func finish(_ ms: Int?) {
                guard once.take() else { return }
                conn.cancel()
                cont.resume(returning: ms)
            }
            conn.stateUpdateHandler = { st in
                switch st {
                case .ready: finish(Int(Date().timeIntervalSince(started) * 1000))
                case .failed, .waiting: finish(nil)
                default: break
                }
            }
            conn.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) { finish(nil) }
        }
    }
}
