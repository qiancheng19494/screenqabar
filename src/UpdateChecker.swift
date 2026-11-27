import AppKit

/// Checks GitHub Releases for a newer Screen QABar build.
enum UpdateChecker {
    static let repository = "qiancheng19494/screenqabar"

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    static func check() {
        guard let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest") else { return }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("ScreenQABar/macOS", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                guard error == nil,
                      let data = data,
                      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tag = object["tag_name"] as? String else {
                    showAlert(title: "检查更新失败", message: "无法获取最新版本信息，请稍后再试。")
                    return
                }
                let latest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                let page = (object["html_url"] as? String) ?? "https://github.com/\(repository)/releases"
                if compare(latest, currentVersion) > 0 {
                    let alert = NSAlert()
                    alert.messageText = "发现新版本 \(latest)"
                    alert.informativeText = "当前版本 \(currentVersion)。"
                    alert.alertStyle = .informational
                    alert.addButton(withTitle: "前往下载")
                    alert.addButton(withTitle: "稍后")
                    if alert.runModal() == .alertFirstButtonReturn, let url = URL(string: page) {
                        NSWorkspace.shared.open(url)
                    }
                } else {
                    showAlert(title: "已是最新版本", message: "当前版本 \(currentVersion) 已是最新。")
                }
            }
        }.resume()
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

    private static func showAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .informational
        alert.addButton(withTitle: "好")
        alert.runModal()
    }
}
