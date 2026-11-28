import CryptoKit
import Foundation
import ServiceManagement

// MARK: - Настройки (тот же формат, что читает core/render.jq)

/// Тип прокси: SOCKS5 или HTTP. «HTTPS-прокси» у продавцов — это обычный HTTP-прокси,
/// через который открываются https-сайты (метод CONNECT), поэтому https:// читается как HTTP.
enum ProxyType: String, Codable, CaseIterable, Identifiable {
    case socks5, http
    var id: String { rawValue }
    var title: String {
        switch self {
        case .socks5: "SOCKS5"
        case .http: "HTTP"
        }
    }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self).lowercased()
        self = raw.hasPrefix("http") ? .http : .socks5
    }
}

struct ProxySettings: Codable, Equatable {
    var type: ProxyType = .socks5
    var server: String = ""
    var port: Int = 1080
    var username: String = ""
    var password: String = ""

    init(type: ProxyType = .socks5, server: String = "", port: Int = 1080, username: String = "", password: String = "") {
        self.type = type; self.server = server; self.port = port; self.username = username; self.password = password
    }

    // Настройки, сохранённые до появления типа, читаются как SOCKS5.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decodeIfPresent(ProxyType.self, forKey: .type) ?? .socks5
        server = try c.decodeIfPresent(String.self, forKey: .server) ?? ""
        port = try c.decodeIfPresent(Int.self, forKey: .port) ?? 1080
        username = try c.decodeIfPresent(String.self, forKey: .username) ?? ""
        password = try c.decodeIfPresent(String.self, forKey: .password) ?? ""
    }
}

struct AppToggles: Codable, Equatable {
    var vscode = true
    var claude_code_vscode = true
    var claude_desktop = true
    var claude_code_cli = true
    var terminal = true
}

struct TunnelSettings: Codable, Equatable {
    var proxy = ProxySettings()
    var apps = AppToggles()
    var extra_process_paths: [String] = []
    var direct_domains: [String] = []
    var exclude_addresses: [String] = []
    /// false — не узнавать IP и страну выхода (по умолчанию узнаём).
    var exit_check: Bool?

    static var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Lumen", isDirectory: true)
    }
    static var fileURL: URL { directory.appendingPathComponent("settings.json") }

    static func load() -> TunnelSettings? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(TunnelSettings.self, from: data)
    }

    func save() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: Self.directory, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(self)
        // Пароль прокси лежит здесь: файл только для владельца.
        let tmp = Self.directory.appendingPathComponent(".settings.json.tmp")
        fm.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600])
        _ = try fm.replaceItemAt(Self.fileURL, withItemAt: tmp)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.fileURL.path)
    }
}

// MARK: - Состояние ядра (вывод `ctl status`)

struct KillSwitchState: Codable, Equatable {
    var pf_enabled: Bool
    var rules_loaded: Bool
    var anchor_hooked: Bool
    /// Выбор пользователя; старое ядро это поле не присылает — значит, включён.
    var wanted: Bool?
    var active: Bool { pf_enabled && rules_loaded && anchor_hooked }
    var isWanted: Bool { wanted ?? true }
}

/// IP и страна выхода, как их видят сайты (служба узнаёт через сам прокси).
struct ExitInfo: Codable, Equatable {
    var ip: String
    var country: String
    var city: String
    var org: String
    var t: Double
}

struct CoreStatus: Codable, Equatable {
    var running: Bool
    var tun_up: Bool
    var active: Bool
    var tun_if: String
    var term_port: Int
    var egress_if: String
    var other_vpn_if: String
    var killswitch: KillSwitchState
    // Старое ядро этих полей не присылает.
    /// Новые маршруты сохранены, но ждут переподключения туннеля (`ctl apply --defer`).
    var pending: Bool?
    var proxy_state: String?
    var exit: ExitInfo?
    var trust: IPTrust?
    var stats: CoreStats?
}

/// Ответ `ctl apply`: применено ли, перезапускался ли туннель, ждёт ли конфиг переподключения.
struct ApplyResult: Codable {
    var applied: Bool?
    var restarted: Bool?
    var pending: Bool?
}

// MARK: - Вызов ctl

enum Core {
    static let ctlPath = "/Library/PrivilegedHelperTools/local.lumen.ctl"
    static let dataDir = "/Library/Application Support/Lumen"

    static var isInstalled: Bool {
        FileManager.default.isExecutableFile(atPath: ctlPath)
            && FileManager.default.fileExists(atPath: dataDir + "/sing-box")
    }

    struct Failure: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    struct Output { var status: Int32; var stdout: String; var stderr: String }

    static func run(_ launchPath: String, _ args: [String], env: [String: String]? = nil) async -> Output {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: launchPath)
                p.arguments = args
                if let env { p.environment = env }
                let out = Pipe(), err = Pipe()
                p.standardOutput = out
                p.standardError = err
                p.standardInput = FileHandle.nullDevice
                do { try p.run() } catch {
                    cont.resume(returning: Output(status: -1, stdout: "", stderr: error.localizedDescription))
                    return
                }
                let o = out.fileHandleForReading.readDataToEndOfFile()
                let e = err.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                cont.resume(returning: Output(status: p.terminationStatus,
                                              stdout: String(decoding: o, as: UTF8.self),
                                              stderr: String(decoding: e, as: UTF8.self)))
            }
        }
    }

    /// Проверка текущего IP без прокси: ctl из самого приложения, без root и без установленного ядра.
    static func ipCheckDirect() async throws -> IPTrust {
        guard let core = bundledCore else { throw Failure(message: "В приложении нет файлов ядра (Resources/core)") }
        let r = await run("/bin/bash", [core.appendingPathComponent("ctl").path, "ip-check-direct"])
        guard r.status == 0, let data = r.stdout.data(using: .utf8),
              let t = try? JSONDecoder().decode(IPTrust.self, from: data) else {
            let msg = r.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw Failure(message: msg.isEmpty ? "Сервисы проверки не ответили" : msg)
        }
        return t
    }

    /// `sudo -n ctl <cmd>`: без пароля, правило в /etc/sudoers.d ставит install.sh.
    @discardableResult
    static func ctl(_ command: String, _ args: String...) async throws -> String {
        let r = await run("/usr/bin/sudo", ["-n", ctlPath, command] + args)
        guard r.status == 0 else {
            let msg = r.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if msg.contains("password is required") {
                throw Failure(message: "Нет доступа к ядру без пароля. Переустановите ядро в настройках.")
            }
            throw Failure(message: msg.isEmpty ? "ctl \(command): код \(r.status)" : lastLines(msg))
        }
        return r.stdout
    }

    static func status() async throws -> CoreStatus {
        let out = try await ctl("status")
        guard let line = out.split(separator: "\n").last(where: { $0.hasPrefix("{") }),
              let st = try? JSONDecoder().decode(CoreStatus.self, from: Data(line.utf8)) else {
            throw Failure(message: "Не удалось разобрать ответ ядра")
        }
        return st
    }

    static var bundledCore: URL? { Bundle.main.resourceURL?.appendingPathComponent("core") }

    /// Установка ядра из ресурсов приложения (sing-box лежит там же): один запрос пароля администратора.
    static func install() async throws {
        guard let core = bundledCore,
              FileManager.default.fileExists(atPath: core.appendingPathComponent("install.sh").path),
              FileManager.default.fileExists(atPath: core.appendingPathComponent("sing-box").path) else {
            throw Failure(message: "В приложении нет файлов ядра (Resources/core)")
        }
        let cmd = [core.appendingPathComponent("install.sh").path, "--user", NSUserName(),
                   core.appendingPathComponent("sing-box").path]
            .map(shellQuote).joined(separator: " ")
        try await admin(cmd)
    }

    /// Установленное ядро совпадает с тем, что внутри приложения (иначе его нужно переустановить).
    static var isUpToDate: Bool {
        guard isInstalled, let core = bundledCore else { return false }
        let pairs = [
            (core.appendingPathComponent("ctl").path, ctlPath),
            (core.appendingPathComponent("render.jq").path, dataDir + "/render.jq"),
            (core.appendingPathComponent("sing-box").path, dataDir + "/sing-box"),
        ]
        return pairs.allSatisfy { a, b in
            guard let da = FileManager.default.contents(atPath: a),
                  let db = FileManager.default.contents(atPath: b) else { return false }
            return SHA256.hash(data: da) == SHA256.hash(data: db)
        }
    }

    /// Работает ли sudo без пароля для ctl (правило sudoers на месте).
    static func canControl() async -> Bool {
        let r = await run("/usr/bin/sudo", ["-n", ctlPath, "status"])
        return r.status == 0
    }

    /// Серверы VPN из системных настроек (IPSec, IKEv2, L2TP): их трафик не должен попадать в туннель,
    /// иначе корпоративный VPN может оборваться. Возвращает адреса в формате CIDR.
    static func systemVPNServerAddresses() async -> [String] {
        let list = await run("/usr/sbin/scutil", ["--nc", "list"])
        let ids = list.stdout.split(separator: "\n").compactMap { line -> String? in
            guard line.contains("IPSec") || line.contains("IKEv2") || line.contains("L2TP") || line.contains("PPP") else { return nil }
            return line.split(separator: " ").first { $0.count == 36 && $0.filter { $0 == "-" }.count == 4 }.map(String.init)
        }
        var result: [String] = []
        for id in ids {
            let show = await run("/usr/sbin/scutil", ["--nc", "show", id])
            guard let line = show.stdout.split(separator: "\n").first(where: { $0.contains("RemoteAddress") }),
                  let host = line.split(separator: ":", maxSplits: 1).last?.trimmingCharacters(in: .whitespaces),
                  !host.isEmpty else { continue }
            for ip in await resolve(host) where !result.contains(ip) { result.append(ip) }
        }
        return result
    }

    private static func resolve(_ host: String) async -> [String] {
        if host.range(of: #"^\d+\.\d+\.\d+\.\d+$"#, options: .regularExpression) != nil { return [host + "/32"] }
        let r = await run("/usr/bin/dscacheutil", ["-q", "host", "-a", "name", host])
        return r.stdout.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: " ")
            guard parts.count == 2 else { return nil }
            if parts[0] == "ip_address:" { return parts[1] + "/32" }
            if parts[0] == "ipv6_address:" { return parts[1] + "/128" }
            return nil
        }
    }

    static func uninstall() async throws {
        guard let core = Bundle.main.resourceURL?.appendingPathComponent("core/uninstall.sh") else { return }
        try await admin(shellQuote(core.path))
    }

    private static func admin(_ shellCommand: String) async throws {
        let script = "do shell script \"\(appleScriptEscape(shellCommand))\" with administrator privileges"
        let r = await run("/usr/bin/osascript", ["-e", script])
        guard r.status == 0 else {
            if r.stderr.contains("-128") { throw Failure(message: "Отменено") }
            throw Failure(message: lastLines(r.stderr))
        }
    }

    // MARK: Терминал (~/.zshenv)

    static var terminalEnvEnabled: Bool {
        let rc = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".zshenv")
        guard let text = try? String(contentsOf: rc, encoding: .utf8) else { return false }
        return text.contains("# >>> lumen >>>")
    }

    static func setTerminalEnv(_ on: Bool, directDomains: [String]) async throws {
        guard let script = Bundle.main.resourceURL?.appendingPathComponent("core/terminal-env.sh").path else { return }
        let r = await run("/bin/bash", [script] + (on ? ["on"] + directDomains : ["off"]))
        guard r.status == 0 else { throw Failure(message: lastLines(r.stderr)) }
    }

    // MARK: Автозапуск при входе

    static var launchAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    static func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("lumen: launch at login: \(error.localizedDescription)")
        }
    }

    // MARK: helpers

    static func shellQuote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    static func appleScriptEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
    static func lastLines(_ s: String, _ n: Int = 3) -> String {
        s.split(separator: "\n").suffix(n).joined(separator: "\n")
    }
}

// MARK: - Разбор строки прокси

enum ProxyParser {
    /// socks5://, http://, https:// (= HTTP) — или без схемы: user:pass@host:port, host:port:user:pass, host:port.
    /// Без схемы тип берётся из defaultType (то, что выбрано в интерфейсе).
    static func parse(_ raw: String, defaultType: ProxyType = .socks5) -> ProxySettings? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var type = defaultType
        if let r = s.range(of: "://") {
            switch s[..<r.lowerBound].lowercased() {
            case "socks5", "socks5h", "socks": type = .socks5
            case "http", "https": type = .http
            default: return nil
            }
            s = String(s[r.upperBound...])
        }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var p = ProxySettings(type: type)
        if let at = s.lastIndex(of: "@") {
            let cred = s[..<at], host = s[s.index(after: at)...]
            let parts = cred.split(separator: ":", maxSplits: 1).map { String($0).removingPercentEncoding ?? String($0) }
            p.username = parts.first ?? ""
            p.password = parts.count > 1 ? parts[1] : ""
            guard let hp = hostPort(String(host)) else { return nil }
            (p.server, p.port) = hp
            return p
        }
        let parts = s.split(separator: ":").map(String.init)
        if parts.count == 4, let port = Int(parts[1]) {
            p.server = parts[0]; p.port = port; p.username = parts[2]; p.password = parts[3]
            return p
        }
        guard let hp = hostPort(s) else { return nil }
        (p.server, p.port) = hp
        return p
    }

    private static func hostPort(_ s: String) -> (String, Int)? {
        guard let colon = s.lastIndex(of: ":"), let port = Int(s[s.index(after: colon)...]),
              (1...65535).contains(port) else { return nil }
        let host = String(s[..<colon]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        return host.isEmpty ? nil : (host, port)
    }
}
