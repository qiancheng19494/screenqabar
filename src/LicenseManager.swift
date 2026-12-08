import Foundation

/// One-machine-one-key licensing, ported from the Windows client
/// (`screen-qa/licensing.py`).
///
/// - 7 day trial from first launch.
/// - A valid, locally verified ticket unlocks the app.
/// - Offline use is allowed for up to 7 days since the last successful server
///   check, then the server is consulted again.
/// - Activation and periodic checks POST to `https://q.wuyolo.com` by default.
struct LicenseState: Codable {
    var ticket: String = ""
    var key: String = ""
    var machine: String = ""
    var expiresAt: Double = 0
    var lastOK: Double = 0
    var server: String = LicenseManager.defaultServer
    var trialStart: Double = 0
}

enum LicenseActivationError: Error, CustomStringConvertible {
    case message(String)
    var description: String {
        switch self { case .message(let text): return text }
    }
}

enum LicenseStatus {
    case licensed(daysLeft: Int, offline: Bool)
    case trial(daysLeft: Int)
    case blocked(reason: String)

    var isUsable: Bool {
        if case .blocked = self { return false }
        return true
    }

    var summary: String {
        switch self {
        case .licensed(let days, let offline):
            let base = days > 0 ? "已授权 · 剩 \(days) 天" : "已授权"
            return offline ? base + "（离线验证）" : base
        case .trial(let days):
            return "试用中 · 剩 \(days) 天"
        case .blocked(let reason):
            return "未授权：\(reason)"
        }
    }

    var serialized: [String: Any] {
        var payload: [String: Any] = ["message": summary]
        switch self {
        case .licensed(let days, let offline):
            payload["status"] = "licensed"
            payload["daysLeft"] = days
            payload["offline"] = offline
        case .trial(let days):
            payload["status"] = "trial"
            payload["daysLeft"] = days
        case .blocked(let reason):
            payload["status"] = "blocked"
            payload["reason"] = reason
        }
        return payload
    }
}

final class LicenseManager {
    static let shared = LicenseManager()
    static let defaultServer = "https://q.wuyolo.com"
    static let trialDays: Double = 7
    static let graceDays: Double = 7
    static let requestTimeout: TimeInterval = 20

    private let stateURL: URL
    private(set) var state: LicenseState

    var machineCode: String { MachineCode.current }

    init() {
        let environment = ProcessInfo.processInfo.environment
        if let override = environment["SQA_LICENSE_STATE"], !override.isEmpty {
            stateURL = URL(fileURLWithPath: override)
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            stateURL = base.appendingPathComponent("ScreenQABar/license.json")
        }
        state = LicenseState()
        load()
        // Test hook: `SQA_LICENSE_SERVER` points the whole client (license
        // checks and the cloud-answer proxy) at a local server.
        if let override = environment["SQA_LICENSE_SERVER"], !override.isEmpty {
            state.server = override
        }
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: stateURL),
              let decoded = try? JSONDecoder().decode(LicenseState.self, from: data) else { return }
        state = decoded
    }

    private func save() {
        do {
            let directory = stateURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(state)
            try data.write(to: stateURL, options: [.atomic])
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stateURL.path)
        } catch {
            NSLog("ScreenQABar: failed to save license state: \(error)")
        }
    }

    /// Installs a server-issued owner ticket after local signature + machine checks.
    @discardableResult
    func adoptOwnerTicket(_ ticket: String, machine: String) -> Bool {
        guard let verified = try? LicenseTicket.verify(ticket, machine: machine) else { return false }
        state.key = "owner"
        state.machine = machine
        state.ticket = ticket
        state.expiresAt = verified.expiresAt
        state.lastOK = Date().timeIntervalSince1970
        save()
        return true
    }

    // MARK: - Status

    /// Offline-first status, same ordering as the Windows client.
    func status(reachServer: Bool = true) -> LicenseStatus {
        let now = Date().timeIntervalSince1970
        let machine = machineCode

        if state.trialStart <= 0 {
            state.trialStart = now
            save()
        }

        if !state.key.isEmpty {
            guard state.machine == machine else {
                return .blocked(reason: "授权码已绑定其他机器（当前机器码 \(machine)）")
            }
            do {
                let ticket = try LicenseTicket.verify(state.ticket, machine: machine)
                // Owner tickets carry no expiry: perpetual local pass, no server re-check.
                if ticket.expiresAt <= 0 {
                    return .licensed(daysLeft: 0, offline: false)
                }
                if ticket.expiresAt > 0 && ticket.expiresAt < now {
                    return .blocked(reason: "授权已到期（机器码 \(machine)）")
                }
                let daysLeft = ticket.expiresAt > 0 ? max(0, Int((ticket.expiresAt - now) / 86400)) : 0
                if state.lastOK > 0 && now - state.lastOK < LicenseManager.graceDays * 86400 {
                    return .licensed(daysLeft: daysLeft, offline: true)
                }
                if !reachServer {
                    return .licensed(daysLeft: daysLeft, offline: true)
                }
                if let refreshed = checkOnline(key: state.key, machine: machine) {
                    return refreshed
                }
                return .blocked(reason: "离线超过 \(Int(LicenseManager.graceDays)) 天且无法连接授权服务器")
            } catch let error as LicenseTicketError {
                return .blocked(reason: "\(error.description)（机器码 \(machine)）")
            } catch {
                return .blocked(reason: "授权票据无效（机器码 \(machine)）")
            }
        }

        let elapsed = now - state.trialStart
        let remaining = LicenseManager.trialDays - elapsed / 86400
        if remaining > 0 {
            return .trial(daysLeft: max(1, Int(remaining.rounded(.up))))
        }
        return .blocked(reason: "试用已到期（机器码 \(machine)），请输入授权码激活")
    }

    // MARK: - Activation

    func activate(key rawKey: String, server: String? = nil) -> Result<LicenseStatus, LicenseActivationError> {
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !key.isEmpty else { return .failure(.message("请输入授权码")) }
        let machine = machineCode
        let server = normalizedServer(server ?? state.server)
        guard let response = post(server + "/api/license/activate", ["key": key, "machine": machine]) else {
            return .failure(.message("无法连接授权服务器 \(server)"))
        }
        guard (response["ok"] as? Bool) == true else {
            return .failure(.message(message(for: (response["error"] as? String) ?? "激活失败")))
        }
        let ticket = (response["ticket"] as? String) ?? ""
        do {
            let verified = try LicenseTicket.verify(ticket, machine: machine)
            state.key = key
            state.machine = machine
            state.ticket = ticket
            state.expiresAt = verified.expiresAt
            state.lastOK = Date().timeIntervalSince1970
            state.server = server
            if state.trialStart <= 0 { state.trialStart = state.lastOK }
            save()
            return .success(status(reachServer: false))
        } catch {
            return .failure(.message("服务器返回的授权票据无效：\(error)"))
        }
    }

    func deactivate() {
        state.key = ""
        state.machine = ""
        state.ticket = ""
        state.expiresAt = 0
        state.lastOK = 0
        save()
    }

    func serverAddress() -> String { normalizedServer(state.server) }

    // MARK: - Networking

    private func checkOnline(key: String, machine: String) -> LicenseStatus? {
        let server = normalizedServer(state.server)
        guard let response = post(server + "/api/license/check", ["key": key, "machine": machine]) else {
            return nil
        }
        guard (response["ok"] as? Bool) == true else {
            let reason = message(for: (response["error"] as? String) ?? "校验失败")
            return .blocked(reason: "\(reason)（机器码 \(machine)）")
        }
        let now = Date().timeIntervalSince1970
        if let ticket = response["ticket"] as? String, let verified = try? LicenseTicket.verify(ticket, machine: machine) {
            state.ticket = ticket
            state.expiresAt = verified.expiresAt
        }
        state.lastOK = now
        save()
        let daysLeft = state.expiresAt > 0 ? max(0, Int((state.expiresAt - now) / 86400)) : 0
        return .licensed(daysLeft: daysLeft, offline: false)
    }

    private func post(_ urlString: String, _ body: [String: Any]) -> [String: Any]? {
        guard let url = URL(string: urlString) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: LicenseManager.requestTimeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("ScreenQABar/macOS", forHTTPHeaderField: "User-Agent")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        let semaphore = DispatchSemaphore(value: 0)
        var payload: [String: Any]?
        let task = URLSession.shared.dataTask(with: request) { data, _, _ in
            if let data = data,
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                payload = object
            }
            semaphore.signal()
        }
        task.resume()
        _ = semaphore.wait(timeout: .now() + LicenseManager.requestTimeout + 5)
        task.cancel()
        return payload
    }

    private func normalizedServer(_ server: String?) -> String {
        var value = (server ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { value = LicenseManager.defaultServer }
        while value.hasSuffix("/") { value.removeLast() }
        return value
    }

    private func message(for code: String) -> String {
        switch code {
        case "unknown key": return "授权码不存在"
        case "revoked": return "授权码已被吊销"
        case "expired": return "授权码已过期"
        case "machine mismatch": return "授权码与当前机器不匹配"
        case "this key is bound to another machine": return "该授权码已绑定其他机器"
        case "missing key or machine": return "缺少授权码或机器码"
        default: return code
        }
    }
}
