import SwiftUI

/// Счётчики sing-box из `ctl status` (его Clash API): всего с запуска и по открытым соединениям.
struct CoreStats: Codable, Equatable {
    struct Conn: Codable, Equatable {
        var i: String
        var u: Int64
        var d: Int64
        var p: Bool
    }
    var started: Double
    var up: Int64
    var down: Int64
    var conns: [Conn]
}

/// То, что показывает «Обзор». Через прокси считаем по соединениям (разница между опросами раз в 3 с),
/// напрямую — всё остальное от общих счётчиков. Очень короткие соединения могут попасть в «напрямую»,
/// поэтому разделение приблизительное, а итог — точный.
struct Traffic: Equatable {
    var startedAt: Date?
    var proxyUp: Int64 = 0, proxyDown: Int64 = 0
    var totalUp: Int64 = 0, totalDown: Int64 = 0
    var proxyUpSpeed: Double = 0, proxyDownSpeed: Double = 0
    var directUpSpeed: Double = 0, directDownSpeed: Double = 0
    var directUp: Int64 { max(0, totalUp - proxyUp) }
    var directDown: Int64 { max(0, totalDown - proxyDown) }
}

/// Накопитель между опросами: переживает перезапуск sing-box (переход на запасной прокси),
/// обнуляется, когда туннель включили заново.
struct TrafficMeter {
    private var last: [String: CoreStats.Conn] = [:]
    private var lastUp: Int64 = 0, lastDown: Int64 = 0
    private var lastAt: Date?
    private var started: Double = -1
    private(set) var value = Traffic()

    mutating func feed(_ s: CoreStats, at now: Date = Date()) {
        if s.started != started {
            self = TrafficMeter()
            started = s.started
            value.startedAt = s.started > 0 ? Date(timeIntervalSince1970: s.started) : nil
        }
        // sing-box перезапустился — его счётчики начались с нуля.
        if s.up < lastUp || s.down < lastDown { lastUp = 0; lastDown = 0; last = [:] }
        var pu: Int64 = 0, pd: Int64 = 0
        var next: [String: CoreStats.Conn] = [:]
        for c in s.conns {
            let prev = last[c.i]
            if c.p {
                pu += max(0, c.u - (prev?.u ?? 0))
                pd += max(0, c.d - (prev?.d ?? 0))
            }
            next[c.i] = c
        }
        let tu = max(0, s.up - lastUp), td = max(0, s.down - lastDown)
        value.proxyUp += pu; value.proxyDown += pd
        value.totalUp += tu; value.totalDown += td
        if let t = lastAt {
            let dt = max(0.5, now.timeIntervalSince(t))
            value.proxyUpSpeed = Double(pu) / dt
            value.proxyDownSpeed = Double(pd) / dt
            value.directUpSpeed = Double(max(0, tu - pu)) / dt
            value.directDownSpeed = Double(max(0, td - pd)) / dt
        }
        last = next; lastUp = s.up; lastDown = s.down; lastAt = now
    }
}

enum Bytes {
    /// «4,5 МБ», «108 КБ», «512 Б» — по-русски, с запятой.
    static func size(_ b: Int64) -> String {
        let units = ["Б", "КБ", "МБ", "ГБ", "ТБ"]
        var v = Double(max(0, b)), i = 0
        while v >= 1024 && i < units.count - 1 { v /= 1024; i += 1 }
        let num = (i == 0 || v >= 100) ? String(Int(v.rounded())) : String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")
        return num + " " + units[i]
    }
    static func speed(_ bps: Double) -> String { size(Int64(bps)) + "/с" }
}

/// «Статистика» на «Обзоре», пока туннель включён.
struct StatsCard: View {
    @Environment(Store.self) private var store

    var body: some View {
        let t = store.traffic
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Статистика").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.fg)
                    Spacer()
                    if let s = t.startedAt {
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            Text("в сети \(Self.duration(ctx.date.timeIntervalSince(s))) · с \(Fmt.time(s))")
                                .font(.system(size: 12.5, design: .monospaced)).foregroundStyle(Palette.silverDim)
                        }
                    }
                }
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 10) {
                    GridRow {
                        Text("").gridColumnAlignment(.leading)
                        head("↓ загрузка"); head("↑ выгрузка")
                    }
                    row("Скорость через прокси", Bytes.speed(t.proxyDownSpeed), Bytes.speed(t.proxyUpSpeed), accent: true)
                    row("Через прокси", Bytes.size(t.proxyDown), Bytes.size(t.proxyUp))
                    row("Напрямую", Bytes.size(t.directDown), Bytes.size(t.directUp))
                }
            }
        }
    }

    private func head(_ s: String) -> some View {
        Text(s).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Palette.silverFaint)
            .gridColumnAlignment(.trailing)
    }

    private func row(_ title: String, _ down: String, _ up: String, accent: Bool = false) -> some View {
        GridRow {
            Text(title).font(.system(size: 13)).foregroundStyle(Palette.silver)
            Text(down).font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundStyle(accent ? Palette.accent : Palette.fg)
            Text(up).font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundStyle(accent ? Palette.accent : Palette.fg)
        }
    }

    static func duration(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        return String(format: "%02d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60)
    }
}
