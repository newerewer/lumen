import AppKit
import SwiftUI

// MARK: - Проверка обновлений

/// Новая версия на GitHub: раз в 12 часов спрашиваем последний релиз (пререлизы «dev» сюда не попадают).
/// Запрос идёт напрямую на api.github.com и ничего о вас не передаёт, кроме IP; выключается в «Настройках».
enum Updater {
    static let latestURL = URL(string: "https://api.github.com/repos/newerewer/lumen/releases/latest")!

    struct Release: Equatable {
        var version: String
        var page: URL
    }

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "updateCheck") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "updateCheck") }
    }

    static var skipped: String? {
        get { UserDefaults.standard.string(forKey: "updateSkipped") }
        set { UserDefaults.standard.set(newValue, forKey: "updateSkipped") }
    }

    static func latest() async -> Release? {
        var req = URLRequest(url: latestURL, timeoutInterval: 15)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Lumen/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        let session = URLSession(configuration: cfg)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = obj["tag_name"] as? String,
              let html = obj["html_url"] as? String,
              let page = URL(string: html), page.host == "github.com" else { return nil }
        let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard v.range(of: #"^\d+(\.\d+){0,3}$"#, options: .regularExpression) != nil else { return nil }
        return Release(version: v, page: page)
    }

    /// «0.10.0» новее «0.9.3»: сравниваем числа по частям.
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }
}

struct UpdateBanner: View {
    @Environment(Store.self) private var store
    var release: Updater.Release

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 20)).foregroundStyle(Palette.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("Доступна версия \(release.version)").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Palette.fg)
                Text("У вас \(Updater.currentVersion)").font(.system(size: 12)).foregroundStyle(Palette.silverFaint)
            }
            Spacer(minLength: 8)
            Button("Позже") { store.skipUpdate() }.buttonStyle(SecondaryButtonStyle(tint: Palette.silverDim))
            Button("Скачать") { NSWorkspace.shared.open(release.page) }.buttonStyle(PrimaryButtonStyle())
        }
        .padding(14)
        .background(Palette.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Palette.accent.opacity(0.35)))
    }
}

// MARK: - Страна выхода

enum Country {
    /// 🇳🇱 из «NL».
    static func flag(_ code: String) -> String {
        guard code.count == 2 else { return "" }
        return code.uppercased().unicodeScalars.compactMap { UnicodeScalar(127397 + $0.value) }
            .map { String($0) }.joined()
    }

    static func name(_ code: String) -> String {
        guard code.count == 2 else { return "" }
        return Locale(identifier: "ru_RU").localizedString(forRegionCode: code) ?? code
    }

    /// «🇳🇱 Нидерланды · 203.0.113.10»
    static func label(_ e: ExitInfo) -> String {
        let c = e.country.isEmpty ? "" : "\(flag(e.country)) \(name(e.country)) · "
        return c + e.ip
    }
}
