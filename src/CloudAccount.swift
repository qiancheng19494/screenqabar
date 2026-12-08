import Foundation
import Security

/// Anonymous per-machine cloud account on the Screen Q&A license server.
///
/// The account name is derived from the machine code plus a random suffix and
/// the password lives only in the Keychain, so users never see or type it. The
/// account grants quota-limited access to the server's DeepSeek proxy
/// (`/v1/chat/completions`), which means answering works without a DSH install
/// and without the user's own DeepSeek API key.
final class CloudAccount {
    static let shared = CloudAccount()

    enum CloudError: LocalizedError {
        case serverUnavailable(String)
        case registerFailed(String)
        case invalidResponse
        case accountExpired(String)
        case followUpFailed(String)

        var errorDescription: String? {
            switch self {
            case .serverUnavailable(let server):
                return "连不上云端服务器 \(server)。请检查网络，或在「设置」里改用其它答题方式。"
            case .registerFailed(let reason):
                return "无法创建本机云端账号：\(reason)"
            case .invalidResponse:
                return "云端服务器返回了无法解析的内容"
            case .accountExpired(let reason):
                return reason
            case .followUpFailed(let reason):
                return reason
            }
        }
    }

    private let service = "com.qiancheng.screenqabar"
    private let tokenAccount = "cloud-token"
    private let passwordAccount = "cloud-password"
    private let nameDefaultsKey = "cloudAccountName"
    private let userTokenAccount = "user-token"
    private let userPasswordAccount = "user-password"
    private let userNameDefaultsKey = "cloudUserName"

    // Preview hooks: the UI preview harness injects a token/name so the
    // account and history windows can be rendered without real Keychain items.
    static var previewToken: String?
    static var previewUserName: String?
    private let defaults = UserDefaults.standard

    var serverAddress: String { LicenseManager.shared.serverAddress() }

    // MARK: - Public API

    /// Returns a bearer token for the cloud proxy. Registers the machine account
    /// on first use; call from a background thread.
    func token(forceRefresh: Bool = false) throws -> String {
        if let preview = Self.previewToken { return preview }
        if let userName = currentUserName {
            if !forceRefresh, let cached = readUserTokenFile(), !cached.isEmpty {
                return cached
            }
            if !forceRefresh, let cached = readKeychain(userTokenAccount), !cached.isEmpty {
                writeUserTokenFile(cached)
                return cached
            }
            if let password = readKeychain(userPasswordAccount),
               let token = authToken(server: serverAddress, path: "/api/login",
                                     name: userName, password: password) {
                writeKeychain(token, account: userTokenAccount)
                return token
            }
            throw CloudError.accountExpired("登录已过期，请在「账号」里重新登录")
        }
        if !forceRefresh, let cached = readKeychain(tokenAccount), !cached.isEmpty {
            return cached
        }
        let server = serverAddress
        var name = accountName()
        var password = readKeychain(passwordAccount) ?? Self.randomHex(32)

        if let token = authToken(server: server, path: "/api/login", name: name, password: password) {
            writeKeychain(password, account: passwordAccount)
            writeKeychain(token, account: tokenAccount)
            return token
        }
        if let token = authToken(server: server, path: "/api/register", name: name, password: password) {
            writeKeychain(password, account: passwordAccount)
            writeKeychain(token, account: tokenAccount)
            return token
        }
        // The stored name may exist on the server with another password (for
        // example after the Keychain was reset). Start a fresh identity.
        name = newIdentityName()
        password = Self.randomHex(32)
        if let token = authToken(server: server, path: "/api/register", name: name, password: password) {
            writeKeychain(password, account: passwordAccount)
            writeKeychain(token, account: tokenAccount)
            return token
        }
        throw CloudError.registerFailed("\(server) 拒绝登录或注册，请稍后再试")
    }

    func invalidateToken() {
        deleteKeychain(tokenAccount)
        if currentUserName != nil {
            deleteKeychain(userTokenAccount)
            deleteUserTokenFile()
        }
    }

    // MARK: - Server account (optional, for cross-device sync)

    var currentUserName: String? {
        if let preview = Self.previewUserName { return preview }
        let name = defaults.string(forKey: userNameDefaultsKey) ?? ""
        return name.isEmpty ? nil : name
    }

    var isSignedIn: Bool {
        currentUserName != nil && (Self.previewToken != nil || readUserTokenFile() != nil || readKeychain(userTokenAccount) != nil)
    }

    enum SignInMode: String {
        case login = "登录"
        case register = "注册"
    }

    /// Logs into (or creates) a server account. Throws with the server's message.
    @discardableResult
    func signIn(mode: SignInMode, name: String, password: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { throw CloudError.accountExpired("用户名至少 2 位") }
        guard password.count >= 6 else { throw CloudError.accountExpired("密码至少 6 位") }
        let path = mode == .login ? "/api/login" : "/api/register"
        let (code, object) = httpJSON(method: "POST", path: path, bearer: nil,
                                      body: ["name": trimmed, "password": password])
        if code == 200, let token = object?["token"] as? String, !token.isEmpty {
            writeKeychain(password, account: userPasswordAccount)
            writeKeychain(token, account: userTokenAccount)
            writeUserTokenFile(token)
            defaults.set(trimmed, forKey: userNameDefaultsKey)
            return trimmed
        }
        let message = (object?["error"] as? String) ?? "服务器返回 HTTP \(code)"
        throw CloudError.accountExpired(message)
    }

    func signOut() {
        defaults.removeObject(forKey: userNameDefaultsKey)
        deleteKeychain(userTokenAccount)
        deleteKeychain(userPasswordAccount)
        deleteUserTokenFile()
    }

    /// Recent answer history stored on the server (works for both account types).
    func fetchHistory(limit: Int = 50) throws -> [[String: Any]] {
        let token = try self.token()
        let (code, object) = httpJSON(method: "GET", path: "/api/history?limit=\(limit)",
                                      bearer: token, body: nil)
        guard code == 200, let items = object?["items"] as? [[String: Any]] else {
            if code == 401 { throw CloudError.accountExpired("登录已过期，请重试") }
            throw CloudError.invalidResponse
        }
        return items
    }

    /// 追问讲解：把学生的追加问题发给服务端，返回老师的补充解释。
    func followUp(question: String, answer: String, text: String,
                  model: String = "deepseek-chat") throws -> String {
        let token = try self.token()
        let body: [String: Any] = [
            "question": question,
            "answer": answer,
            "text": text,
            "model": model,
        ]
        let (code, object) = httpJSON(method: "POST", path: "/api/followup", bearer: token, body: body)
        guard code == 200 else {
            if code == 401 { throw CloudError.accountExpired("登录已过期，请重试") }
            let reason = object?["error"] as? String ?? "追问失败（HTTP \(code)）"
            throw CloudError.followUpFailed(reason)
        }
        let reply = (object?["answer"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reply.isEmpty else { throw CloudError.followUpFailed("老师这次没有给出内容，再问一次试试") }
        return reply
    }

    /// Owner/admin accounts can obtain a machine-bound license ticket without a key.
    /// Returns nil when the signed-in account is not an owner/admin (HTTP 403).
    func ownerTicket(machine: String) throws -> String? {
        let token = try self.token()
        let (code, object) = httpJSON(method: "POST", path: "/api/owner/ticket",
                                      bearer: token, body: ["machine": machine])
        if code == 403 { return nil }
        guard code == 200 else { throw CloudError.invalidResponse }
        return object?["ticket"] as? String
    }

    /// Human readable quota summary for the settings window / CLI tests.
    func quotaSummary(forceRefresh: Bool = true) throws -> String {
        let details = try quotaDetails(forceRefresh: forceRefresh)
        let name = details["name"] as? String ?? "?"
        let quota = details["quota"] as? Int ?? 300_000
        let used = details["used"] as? Int ?? 0
        return "\(name) · 今日已用 \(used) tokens / 每日额度 \(quota)"
    }

    /// Structured quota info (server-backed anonymous account).
    func quotaDetails(forceRefresh: Bool = true) throws -> [String: Any] {
        let token = try self.token(forceRefresh: forceRefresh)
        let server = serverAddress
        guard let url = URL(string: server + "/api/me") else {
            throw CloudError.serverUnavailable(server)
        }
        var request = URLRequest(url: url, timeoutInterval: LicenseManager.requestTimeout)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("ScreenQABar/macOS", forHTTPHeaderField: "User-Agent")

        let semaphore = DispatchSemaphore(value: 0)
        var payload: [String: Any]?
        var statusCode = 0
        let task = URLSession.shared.dataTask(with: request) { data, response, _ in
            statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            if let data = data,
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                payload = object
            }
            semaphore.signal()
        }
        task.resume()
        _ = semaphore.wait(timeout: .now() + LicenseManager.requestTimeout + 5)
        task.cancel()

        guard statusCode == 200, let object = payload else {
            throw CloudError.invalidResponse
        }
        let user = object["user"] as? [String: Any] ?? [:]
        let stats = object["stats"] as? [String: Any] ?? [:]
        let today = stats["today"] as? [String: Any] ?? [:]
        return [
            "name": user["name"] as? String ?? "?",
            "quota": user["quota_day"] as? Int ?? 300_000,
            "used": today["t"] as? Int ?? 0,
            "server": server
        ]
    }

    // MARK: - Account identity

    private func accountName() -> String {
        if let stored = defaults.string(forKey: nameDefaultsKey), !stored.isEmpty {
            return stored
        }
        let name = newIdentityName()
        defaults.set(name, forKey: nameDefaultsKey)
        return name
    }

    /// `mac-<machine code prefix>-<random 4 hex>` (19 characters, matches the
    /// server's 2–20 character user name rule).
    private func newIdentityName() -> String {
        let base = MachineCode.current.replacingOccurrences(of: "-", with: "").lowercased()
        let name = "mac-" + String(base.prefix(10)) + "-" + Self.randomHex(4)
        defaults.set(name, forKey: nameDefaultsKey)
        return name
    }

    private static func randomHex(_ length: Int) -> String {
        let alphabet = Array("0123456789abcdef")
        var bytes = [UInt8](repeating: 0, count: length)
        _ = SecRandomCopyBytes(kSecRandomDefault, length, &bytes)
        return String(bytes.map { alphabet[Int($0) % alphabet.count] })
    }

    // MARK: - Networking

    private func httpJSON(method: String, path: String, bearer: String?,
                          body: [String: Any]?) -> (Int, [String: Any]?) {
        guard let url = URL(string: serverAddress + path) else { return (0, nil) }
        var request = URLRequest(url: url, timeoutInterval: LicenseManager.requestTimeout)
        request.httpMethod = method
        request.setValue("ScreenQABar/macOS", forHTTPHeaderField: "User-Agent")
        if let bearer = bearer {
            request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        }
        if let body = body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        let semaphore = DispatchSemaphore(value: 0)
        var result: (Int, [String: Any]?) = (0, nil)
        let task = URLSession.shared.dataTask(with: request) { data, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            let object = data.flatMap {
                try? JSONSerialization.jsonObject(with: $0) as? [String: Any]
            } ?? nil
            result = (code, object)
            semaphore.signal()
        }
        task.resume()
        _ = semaphore.wait(timeout: .now() + LicenseManager.requestTimeout + 5)
        task.cancel()
        return result
    }

    private func authToken(server: String, path: String, name: String,
                           password: String) -> String? {
        guard let url = URL(string: server + path) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: LicenseManager.requestTimeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("ScreenQABar/macOS", forHTTPHeaderField: "User-Agent")
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "name": name, "password": password
        ])

        let semaphore = DispatchSemaphore(value: 0)
        var token: String?
        let task = URLSession.shared.dataTask(with: request) { data, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 200, let data = data,
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let value = object["token"] as? String, !value.isEmpty {
                token = value
            }
            semaphore.signal()
        }
        task.resume()
        _ = semaphore.wait(timeout: .now() + LicenseManager.requestTimeout + 5)
        task.cancel()
        return token
    }

    // MARK: - Keychain

    private func baseQuery(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    // MARK: - Token file (avoids Keychain prompts after ad-hoc re-signing)

    private var userTokenURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("ScreenQABar/user-token")
    }

    private func readUserTokenFile() -> String? {
        guard let text = try? String(contentsOf: userTokenURL, encoding: .utf8) else { return nil }
        let token = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return token.isEmpty ? nil : token
    }

    private func writeUserTokenFile(_ token: String) {
        do {
            try FileManager.default.createDirectory(at: userTokenURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try token.write(to: userTokenURL, atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: userTokenURL.path)
        } catch {
            NSLog("ScreenQABar: failed to save user token: \(error)")
        }
    }

    private func deleteUserTokenFile() {
        try? FileManager.default.removeItem(at: userTokenURL)
    }

    private func readKeychain(_ account: String) -> String? {
        var query = baseQuery(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8), !value.isEmpty else {
            return nil
        }
        return value
    }

    private func writeKeychain(_ value: String, account: String) {
        deleteKeychain(account)
        var query = baseQuery(account)
        query[kSecValueData as String] = Data(value.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        _ = SecItemAdd(query as CFDictionary, nil)
    }

    private func deleteKeychain(_ account: String) {
        _ = SecItemDelete(baseQuery(account) as CFDictionary)
    }
}
