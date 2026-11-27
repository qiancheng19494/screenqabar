import Foundation
import Security

enum QABackend: String {
    case bridge = "bridge"
    case cloud = "cloud"
    case apiKey = "apiKey"

    var title: String {
        switch self {
        case .bridge: return "DSH 本地桥（需装 DSH 插件）"
        case .cloud: return "云端额度（免 Key，自动账号，推荐）"
        case .apiKey: return "DeepSeek API Key（自己的 Key）"
        }
    }

    /// Display order in the settings popup.
    static let ordered: [QABackend] = [.cloud, .bridge, .apiKey]
}

/// Persistent app settings: non-secret values in UserDefaults, the API key in the Keychain.
final class SettingsStore {
    static let shared = SettingsStore()

    private let defaults = UserDefaults.standard
    private let service = "com.qiancheng.screenqabar"
    private let account = "deepseek-api-key"

    private enum Key {
        static let backend = "backend"
        static let bridgePort = "bridgePort"
        static let samples = "samples"
        static let model = "model"
        static let autoCopy = "autoCopy"
    }

    var backend: QABackend {
        get {
            // Test hook: `SQA_BACKEND=cloud` forces a backend for one process
            // without touching the user's saved settings.
            if let env = ProcessInfo.processInfo.environment["SQA_BACKEND"],
               let value = QABackend(rawValue: env) {
                return value
            }
            return QABackend(rawValue: defaults.string(forKey: Key.backend) ?? "") ?? .cloud
        }
        set { defaults.set(newValue.rawValue, forKey: Key.backend) }
    }

    /// Copy the answer to the clipboard automatically when a result is shown.
    var autoCopy: Bool {
        get { (defaults.object(forKey: Key.autoCopy) as? Bool) ?? true }
        set { defaults.set(newValue, forKey: Key.autoCopy) }
    }

    var bridgePort: Int {
        get {
            let v = defaults.integer(forKey: Key.bridgePort)
            return v > 0 ? v : 53410
        }
        set { defaults.set(newValue, forKey: Key.bridgePort) }
    }

    var samples: Int {
        get {
            let v = defaults.integer(forKey: Key.samples)
            return v > 0 ? min(max(v, 1), 9) : 3
        }
        set { defaults.set(min(max(newValue, 1), 9), forKey: Key.samples) }
    }

    var model: String {
        get {
            let v = defaults.string(forKey: Key.model) ?? ""
            return v.isEmpty ? "deepseek-chat" : v
        }
        set { defaults.set(newValue, forKey: Key.model) }
    }

    var apiKey: String {
        get { (try? keychainRead()) ?? "" }
        set {
            if newValue.isEmpty { try? keychainDelete() } else { try? keychainWrite(newValue) }
        }
    }

    var hasApiKey: Bool { !apiKey.isEmpty }

    // MARK: - Keychain

    private func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    private func keychainRead() throws -> String {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return "" }
        guard status == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8) else {
            throw NSError(domain: "screenqabar.keychain", code: Int(status),
                          userInfo: [NSLocalizedDescriptionKey: "读取 Keychain 失败（\(status)）"])
        }
        return value
    }

    private func keychainWrite(_ value: String) throws {
        try? keychainDelete()
        var query = baseQuery()
        query[kSecValueData as String] = Data(value.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: "screenqabar.keychain", code: Int(status),
                          userInfo: [NSLocalizedDescriptionKey: "写入 Keychain 失败（\(status)）"])
        }
    }

    private func keychainDelete() throws {
        let status = SecItemDelete(baseQuery() as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            throw NSError(domain: "screenqabar.keychain", code: Int(status),
                          userInfo: [NSLocalizedDescriptionKey: "删除 Keychain 条目失败（\(status)）"])
        }
    }
}
