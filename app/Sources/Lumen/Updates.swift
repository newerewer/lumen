import AppKit
import CryptoKit
import SwiftUI

// MARK: - Проверка и установка обновлений

/// Новая версия на GitHub: раз в 12 часов (или по кнопке) спрашиваем последний релиз — пререлизы «dev» сюда не
/// попадают. Запрос идёт напрямую на api.github.com и ничего о вас не передаёт, кроме IP; выключается в «Настройках».
/// Установка: DMG из релиза → сверка SHA-256 с файлом .sha256 того же релиза → внутри тот же Lumen нужной версии
/// и его подпись цела → программа заменяется на месте и перезапускается.
enum Updater {
    static let latestURL = URL(string: "https://api.github.com/repos/newerewer/lumen/releases/latest")!
    static let releasesPage = URL(string: "https://github.com/newerewer/lumen/releases")!

    struct Release: Equatable {
        var version: String
        var page: URL
        var dmg: URL?
        var sha: URL?
        var notes: String
    }

    struct Failure: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    static var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    }

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "updateCheck") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "updateCheck") }
    }

    /// Ставить найденную версию самой, без кнопки (по умолчанию — да).
    static var autoInstall: Bool {
        get { UserDefaults.standard.object(forKey: "updateAutoInstall") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "updateAutoInstall") }
    }

    static var skipped: String? {
        get { UserDefaults.standard.string(forKey: "updateSkipped") }
        set { UserDefaults.standard.set(newValue, forKey: "updateSkipped") }
    }

    static var checkedAt: Date? {
        get { (UserDefaults.standard.object(forKey: "updateCheckedAt") as? Double).map { Date(timeIntervalSince1970: $0) } }
        set { UserDefaults.standard.set(newValue?.timeIntervalSince1970, forKey: "updateCheckedAt") }
    }

    private static func session() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        cfg.timeoutIntervalForRequest = 30
        return URLSession(configuration: cfg)
    }

    /// Адреса скачивания — только с GitHub (файлы релизов он отдаёт с objects.githubusercontent.com).
    private static func trusted(_ u: URL?) -> URL? {
        guard let u, u.scheme == "https", let h = u.host else { return nil }
        return (h == "github.com" || h.hasSuffix(".githubusercontent.com")) ? u : nil
    }

    static func latest() async -> Release? {
        var req = URLRequest(url: latestURL, timeoutInterval: 15)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Lumen/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let s = session()
        defer { s.finishTasksAndInvalidate() }
        guard let (data, resp) = try? await s.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = obj["tag_name"] as? String,
              let page = trusted(URL(string: obj["html_url"] as? String ?? "")) else { return nil }
        let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard v.range(of: #"^\d+(\.\d+){0,3}$"#, options: .regularExpression) != nil else { return nil }
        let assets = (obj["assets"] as? [[String: Any]]) ?? []
        func asset(_ name: String) -> URL? {
            trusted(assets.first { $0["name"] as? String == name }.flatMap { URL(string: $0["browser_download_url"] as? String ?? "") })
        }
        let dmgName = "Lumen-\(v)-arm64.dmg"
        return Release(version: v, page: page, dmg: asset(dmgName), sha: asset(dmgName + ".sha256"),
                       notes: String((obj["body"] as? String ?? "").prefix(2000)))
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

    /// Заменить программу на месте можно, если она лежит в «Программах» и папка доступна на запись.
    static var canInstallInPlace: Bool {
        let app = Bundle.main.bundleURL.standardizedFileURL
        let parent = app.deletingLastPathComponent().path
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let inApplications = parent == "/Applications" || parent == home + "/Applications"
        return inApplications && app.pathExtension == "app"
            && FileManager.default.isWritableFile(atPath: parent)
            && FileManager.default.isWritableFile(atPath: app.path)
    }

    /// Скачать, проверить и поставить релиз вместо текущей программы. После успеха — `relaunch()`.
    static func install(_ r: Release, step: @escaping @MainActor (String) -> Void) async throws {
        guard let dmgURL = r.dmg, let shaURL = r.sha else {
            throw Failure(message: "В релизе \(r.version) нет DMG или контрольной суммы")
        }
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("lumen-update-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: work) }
        let s = session()
        defer { s.finishTasksAndInvalidate() }

        await step("Скачиваю \(r.version)…")
        let (shaData, shaResp) = try await s.data(from: shaURL)
        guard (shaResp as? HTTPURLResponse)?.statusCode == 200,
              let expected = String(decoding: shaData, as: UTF8.self).split(whereSeparator: \.isWhitespace).first
                .map({ $0.lowercased() }), expected.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil else {
            throw Failure(message: "Не удалось получить контрольную сумму")
        }
        let (tmpDMG, dmgResp) = try await s.download(from: dmgURL)
        guard (dmgResp as? HTTPURLResponse)?.statusCode == 200 else { throw Failure(message: "Не удалось скачать DMG") }
        let dmg = work.appendingPathComponent("Lumen.dmg")
        try fm.moveItem(at: tmpDMG, to: dmg)

        await step("Проверяю…")
        let digest = SHA256.hash(data: try Data(contentsOf: dmg, options: .mappedIfSafe))
            .map { String(format: "%02x", $0) }.joined()
        guard digest == expected else { throw Failure(message: "Контрольная сумма не совпала — файл повреждён или подменён") }

        let mnt = work.appendingPathComponent("mnt", isDirectory: true)
        try fm.createDirectory(at: mnt, withIntermediateDirectories: true)
        let attach = await Core.run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-quiet",
                                                         "-mountpoint", mnt.path, dmg.path])
        guard attach.status == 0 else { throw Failure(message: "Не удалось открыть DMG") }
        defer { _ = Process.run("/usr/bin/hdiutil", ["detach", mnt.path, "-force", "-quiet"]) }

        let newApp = mnt.appendingPathComponent("Lumen.app")
        guard let b = Bundle(url: newApp),
              b.bundleIdentifier == Bundle.main.bundleIdentifier,
              b.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == r.version else {
            throw Failure(message: "В DMG не тот Lumen или не та версия")
        }
        let verify = await Core.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", newApp.path])
        guard verify.status == 0 else { throw Failure(message: "Подпись новой версии повреждена") }

        await step("Устанавливаю…")
        let current = Bundle.main.bundleURL.standardizedFileURL
        let staged = current.deletingLastPathComponent().appendingPathComponent(".Lumen-update-\(UUID().uuidString).app")
        let copy = await Core.run("/usr/bin/ditto", [newApp.path, staged.path])
        guard copy.status == 0 else {
            try? fm.removeItem(at: staged)
            throw Failure(message: "Не удалось скопировать новую версию")
        }
        _ = await Core.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", staged.path])
        do {
            _ = try fm.replaceItemAt(current, withItemAt: staged)
        } catch {
            try? fm.removeItem(at: staged)
            throw Failure(message: "Не удалось заменить программу: \(error.localizedDescription)")
        }
    }

    /// Запустить новую версию после выхода из текущей.
    @MainActor static func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$1\"", "sh", Bundle.main.bundleURL.path]
        try? p.run()
        NSApp.terminate(nil)
    }

    /// Версия sing-box внутри программы («1.14.4»).
    static func bundledSingBoxVersion() async -> String? {
        guard let sb = Core.bundledCore?.appendingPathComponent("sing-box").path,
              FileManager.default.isExecutableFile(atPath: sb) else { return nil }
        let r = await Core.run(sb, ["version"])
        return r.stdout.split(separator: "\n").first?.split(separator: " ").last.map(String.init)
    }
}

private extension Process {
    /// Запуск без ожидания результата (для `defer`, где нельзя `await`).
    @discardableResult
    static func run(_ path: String, _ args: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run(); p.waitUntilExit(); return p.terminationStatus == 0 } catch { return false }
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
                Text(store.updateStep ?? "У вас \(Updater.currentVersion)").font(.system(size: 12)).foregroundStyle(Palette.silverFaint)
            }
            Spacer(minLength: 8)
            if store.updateStep == nil {
                Button("Позже") { store.skipUpdate() }.buttonStyle(SecondaryButtonStyle(tint: Palette.silverDim))
            }
            UpdateActionButton(release: release)
        }
        .padding(14)
        .background(Palette.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Palette.accent.opacity(0.35)))
    }
}

/// «Установить и перезапустить», если программу можно заменить на месте, иначе — «Скачать» (страница релиза).
struct UpdateActionButton: View {
    @Environment(Store.self) private var store
    var release: Updater.Release

    var body: some View {
        if Updater.canInstallInPlace && release.dmg != nil {
            Button {
                store.installUpdate()
            } label: {
                HStack(spacing: 6) {
                    if store.updateStep != nil { ProgressView().controlSize(.small).tint(.white) }
                    Text(store.updateStep != nil ? "Обновляю…" : "Установить и перезапустить")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(store.updateStep != nil)
        } else {
            Button("Скачать") { NSWorkspace.shared.open(release.page) }
                .buttonStyle(PrimaryButtonStyle())
                .help("Lumen не в папке «Программы» — замените его вручную")
        }
    }
}

/// «О программе»: версии, обновления, ядро.
struct AboutCard: View {
    @Environment(Store.self) private var store

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high)
                        .frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("Lumen").font(.system(size: 20, weight: .bold)).foregroundStyle(Palette.fg)
                            Text(Updater.currentVersion).font(.system(size: 15, weight: .semibold, design: .rounded))
                                .foregroundStyle(Palette.accent)
                        }
                        Text(versionLine).font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint)
                    }
                    Spacer()
                    Button { NSWorkspace.shared.open(Updater.releasesPage) } label: { Image(systemName: "arrow.up.right.square") }
                        .buttonStyle(IconButtonStyle())
                        .help("Все версии на GitHub")
                }

                CardDivider()
                updateRow

                if let e = store.updateError {
                    Text(e).font(.system(size: 12.5)).foregroundStyle(Palette.loss)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if store.coreInstalled && !store.coreUpToDate {
                    CardDivider()
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.warn)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ядро старее программы").font(.system(size: 13.5, weight: .medium)).foregroundStyle(Palette.fg)
                            Text("Новые функции заработают после обновления ядра — macOS спросит пароль")
                                .font(.system(size: 12)).foregroundStyle(Palette.silverFaint)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Button(store.busy == "install" ? "Обновляю…" : "Обновить ядро") { store.reinstallCore() }
                            .buttonStyle(SecondaryButtonStyle())
                            .disabled(store.busy != nil)
                    }
                }

                CardDivider()
                Toggle(isOn: Binding(get: { store.updateCheckOn }, set: { store.setUpdateCheck($0) })) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Проверять обновления автоматически").font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.fg)
                        Text("Раз в 12 часов — последний релиз на GitHub. Новая версия появится на «Обзоре», ставится одной кнопкой")
                            .font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(BrandToggleStyle())
                Toggle(isOn: Binding(get: { store.updateAutoInstall }, set: { store.setAutoInstall($0) })) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Устанавливать автоматически").font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.fg)
                        Text(Updater.canInstallInPlace
                             ? "Новая версия скачается, пройдёт проверку контрольной суммы и подписи, и Lumen перезапустится сам. Туннель и kill switch при этом не прерываются"
                             : "Работает, когда Lumen лежит в папке «Программы». Сейчас он запущен из другого места")
                            .font(.system(size: 12.5)).foregroundStyle(Palette.silverFaint).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(BrandToggleStyle())
                .disabled(!store.updateCheckOn)
            }
        }
    }

    private var versionLine: String {
        var parts = ["сборка \(Updater.buildNumber)"]
        if let sb = store.singboxVersion { parts.append("sing-box \(sb)") }
        parts.append(store.coreInstalled ? (store.coreUpToDate ? "ядро актуально" : "ядро устарело") : "ядро не установлено")
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var updateRow: some View {
        if let r = store.update {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle.fill").font(.system(size: 18)).foregroundStyle(Palette.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Доступна версия \(r.version)").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.fg)
                        Text(store.updateStep ?? "Скачивание, проверка контрольной суммы и замена — автоматически")
                            .font(.system(size: 12)).foregroundStyle(Palette.silverFaint)
                    }
                    Spacer()
                    UpdateActionButton(release: r)
                }
                HStack(spacing: 14) {
                    Button("Что нового") { NSWorkspace.shared.open(r.page) }.buttonStyle(.link)
                    if store.updateStep == nil {
                        Button("Пропустить эту версию") { store.skipUpdate() }.buttonStyle(.link)
                    }
                }
                .font(.system(size: 12.5))
            }
        } else {
            HStack(spacing: 10) {
                Image(systemName: store.updateChecking ? "arrow.triangle.2.circlepath" : "checkmark.seal.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(store.updateChecking || Updater.checkedAt == nil ? Palette.silverDim : Palette.ok)
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.updateChecking ? "Проверяю…" : (Updater.checkedAt == nil ? "Обновления ещё не проверялись" : "У вас последняя версия"))
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.fg)
                    if let at = Updater.checkedAt {
                        Text("Проверено \(Fmt.relative(at))").font(.system(size: 12)).foregroundStyle(Palette.silverFaint)
                    }
                }
                Spacer()
                Button("Проверить сейчас") { Task { await store.checkUpdates(manual: true) } }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(store.updateChecking)
            }
        }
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

/// Отладка установки обновления без GitHub:
///   LUMEN_UPDATE_TEST=http://127.0.0.1:8000/ LUMEN_UPDATE_VERSION=9.9.9 Lumen.app/Contents/MacOS/Lumen
/// Берёт <адрес>/Lumen-<версия>-arm64.dmg и .sha256, ставит вместо этой копии программы и выходит (без перезапуска).
enum UpdateCLI {
    static func runIfRequested() {
        let env = ProcessInfo.processInfo.environment
        guard let base = env["LUMEN_UPDATE_TEST"].flatMap(URL.init(string:)),
              let v = env["LUMEN_UPDATE_VERSION"] else { return }
        let name = "Lumen-\(v)-arm64.dmg"
        let r = Updater.Release(version: v, page: base, dmg: base.appendingPathComponent(name),
                                sha: base.appendingPathComponent(name + ".sha256"), notes: "")
        Task.detached {
            do {
                try await Updater.install(r) { print("· \($0)") }
                print("OK: установлена \(v) в \(Bundle.main.bundleURL.path)")
                exit(0)
            } catch {
                print("ОШИБКА: \(error.localizedDescription)")
                exit(1)
            }
        }
        RunLoop.main.run()
    }
}
