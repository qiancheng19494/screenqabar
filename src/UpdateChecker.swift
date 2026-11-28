import AppKit

/// Checks GitHub Releases for a newer Screen QABar build and installs it in place.
enum UpdateChecker {
    static let repository = "qiancheng19494/screenqabar"

    struct ReleaseInfo {
        let version: String
        let pageURL: URL?
        let dmgURL: URL?
        let notes: String
    }

    enum UpdateError: LocalizedError {
        case network(String)
        case badResponse
        case noAsset
        case installFailed(String)

        var errorDescription: String? {
            switch self {
            case .network(let message): return message
            case .badResponse: return "无法解析最新版本信息"
            case .noAsset: return "最新版本没有提供 macOS 安装包"
            case .installFailed(let message): return message
            }
        }
    }

    /// Daily automatic update checks can be turned off from Settings.
    static var autoCheckEnabled: Bool {
        get {
            let defaults = UserDefaults.standard
            if defaults.object(forKey: "autoUpdateCheck") == nil { return true }
            return defaults.bool(forKey: "autoUpdateCheck")
        }
        set {
            UserDefaults.standard.set(newValue, forKey: "autoUpdateCheck")
        }
    }

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    // MARK: - Check

    static func checkForUpdate(callbacksOnMain: Bool = true,
                               completion: @escaping (Result<ReleaseInfo?, UpdateError>) -> Void) {
        let finish: (Result<ReleaseInfo?, UpdateError>) -> Void = { result in
            if callbacksOnMain {
                DispatchQueue.main.async { completion(result) }
            } else {
                completion(result)
            }
        }
        guard let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest") else {
            finish(.failure(.badResponse))
            return
        }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("ScreenQABar/macOS", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        URLSession.shared.dataTask(with: request) { data, _, error in
            if let error = error {
                finish(.failure(.network(error.localizedDescription)))
                return
            }
            guard let data = data,
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = object["tag_name"] as? String else {
                finish(.failure(.badResponse))
                return
            }
            let latest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            let pageURL = (object["html_url"] as? String).flatMap { URL(string: $0) }
            var dmgURL: URL?
            if let assets = object["assets"] as? [[String: Any]] {
                for asset in assets {
                    guard let name = asset["name"] as? String, name.hasSuffix(".dmg"),
                          let link = asset["browser_download_url"] as? String,
                          let assetURL = URL(string: link) else { continue }
                    dmgURL = assetURL
                    break
                }
            }
            let info = ReleaseInfo(version: latest, pageURL: pageURL, dmgURL: dmgURL,
                                   notes: (object["body"] as? String) ?? "")
            finish(.success(compare(latest, currentVersion) > 0 ? info : nil))
        }.resume()
    }

    // MARK: - Install

    /// Downloads the given release dmg (http(s) URL) — or uses a local file URL —
    /// then replaces `/Applications/ScreenQABar.app` and optionally relaunches.
    static func install(dmg source: URL,
                        expectedVersion: String,
                        relaunch: Bool,
                        statusOnMain: Bool = true,
                        status: @escaping (String) -> Void,
                        completion: @escaping (Result<Void, UpdateError>) -> Void) {
        let emitStatus: (String) -> Void = { text in
            if statusOnMain { DispatchQueue.main.async { status(text) } } else { status(text) }
        }
        let finish: (Result<Void, UpdateError>) -> Void = { result in
            if statusOnMain { DispatchQueue.main.async { completion(result) } } else { completion(result) }
        }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let tempDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("ScreenQABarUpdate-\(UUID().uuidString)", isDirectory: true)
                try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: tempDir) }

                let dmgPath = tempDir.appendingPathComponent("ScreenQABar-\(expectedVersion).dmg")
                if source.isFileURL {
                    emitStatus("正在校验安装包…")
                    try FileManager.default.copyItem(at: source, to: dmgPath)
                } else {
                    emitStatus("正在下载 \(expectedVersion)…")
                    try download(source, to: dmgPath)
                }

                emitStatus("正在挂载安装包…")
                let mountPoint = tempDir.appendingPathComponent("mnt", isDirectory: true)
                try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
                try run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-quiet", "-mountpoint", mountPoint.path, dmgPath.path])
                defer { try? run("/usr/bin/hdiutil", ["detach", "-quiet", mountPoint.path]) }

                let contents = try FileManager.default.contentsOfDirectory(at: mountPoint,
                                                                           includingPropertiesForKeys: nil)
                guard let newApp = contents.first(where: { $0.pathExtension == "app" }) else {
                    throw UpdateError.installFailed("安装包里没有找到 App")
                }
                let plistURL = newApp.appendingPathComponent("Contents/Info.plist")
                let plistData = try Data(contentsOf: plistURL)
                let plist = try PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any]
                let bundleVersion = plist?["CFBundleShortVersionString"] as? String ?? ""
                guard !bundleVersion.isEmpty else {
                    throw UpdateError.installFailed("安装包缺少版本信息")
                }
                guard compare(bundleVersion, expectedVersion) == 0 else {
                    throw UpdateError.installFailed("安装包版本 \(bundleVersion) 与期望版本 \(expectedVersion) 不一致")
                }

                emitStatus("正在安装到「应用程序」…")
                let destination = URL(fileURLWithPath: "/Applications/ScreenQABar.app")
                let staging = URL(fileURLWithPath: "/Applications/.ScreenQABar.app.staging")
                try? FileManager.default.removeItem(at: staging)
                try run("/usr/bin/ditto", [newApp.path, staging.path])

                do {
                    if FileManager.default.fileExists(atPath: destination.path) {
                        _ = try FileManager.default.replaceItemAt(destination, withItemAt: staging)
                    } else {
                        try FileManager.default.moveItem(at: staging, to: destination)
                    }
                } catch {
                    try? FileManager.default.removeItem(at: staging)
                    throw UpdateError.installFailed("无法写入 /Applications（\(error.localizedDescription)）。可以手动下载安装包。")
                }

                if relaunch {
                    DispatchQueue.main.async {
                        status("安装完成，正在重启…")
                        launchInstalledApp()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { NSApp.terminate(nil) }
                    }
                } else {
                    emitStatus("安装完成")
                }
                finish(.success(()))
            } catch let error as UpdateError {
                finish(.failure(error))
            } catch {
                finish(.failure(.installFailed(error.localizedDescription)))
            }
        }
    }

    private static func download(_ url: URL, to destination: URL) throws {
        let semaphore = DispatchSemaphore(value: 0)
        var resultError: Error?
        var request = URLRequest(url: url, timeoutInterval: 180)
        request.setValue("ScreenQABar/macOS", forHTTPHeaderField: "User-Agent")
        URLSession.shared.downloadTask(with: request) { temp, response, error in
            defer { semaphore.signal() }
            if let error = error { resultError = error; return }
            guard let temp = temp,
                  let http = response as? HTTPURLResponse,
                  http.statusCode == 200 else {
                resultError = UpdateError.network("下载失败（HTTP 状态异常）")
                return
            }
            do { try FileManager.default.moveItem(at: temp, to: destination) } catch { resultError = error }
        }.resume()
        semaphore.wait()
        if let resultError = resultError { throw resultError }
    }

    private static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let errorPipe = Pipe()
        process.standardError = errorPipe
        process.standardOutput = Pipe()
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let message = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw UpdateError.installFailed(message.isEmpty
                ? "\(tool) 退出码 \(process.terminationStatus)"
                : message)
        }
    }

    private static func launchInstalledApp() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-n", "/Applications/ScreenQABar.app"]
        try? process.run()
    }

    static func compare(_ lhs: String, _ rhs: String) -> Int {
        let left = lhs.split(separator: ".").map { Int($0) ?? 0 }
        let right = rhs.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(left.count, right.count) {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a != b { return a > b ? 1 : -1 }
        }
        return 0
    }
}
