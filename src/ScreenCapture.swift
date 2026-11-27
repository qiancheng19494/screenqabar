import Foundation
import AppKit

enum CaptureFailure: LocalizedError {
    case toolFailed(Int32, String)
    case missingFile(String)

    var errorDescription: String? {
        switch self {
        case .toolFailed(let code, let message):
            return "系统截图失败（screencapture 退出码 \(code)）\(message.isEmpty ? "" : "：\(message)")"
        case .missingFile(let path):
            return "截图文件没有生成：\(path)"
        }
    }
}

/// Wraps `/usr/sbin/screencapture`.
enum ScreenCapture {
    static func temporaryPath() -> String {
        let name = "screenqabar-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(6)).png"
        return FileManager.default.temporaryDirectory.appendingPathComponent(name).path
    }

    /// - Parameter region: rect in global screen coordinates (origin at the top-left of the main screen), or nil for the full screen.
    @discardableResult
    static func capture(region: CGRect?, to path: String) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        var arguments = ["-x", "-t", "png"]
        if let region = region, region.width >= 4, region.height >= 4 {
            let x = Int(region.origin.x.rounded())
            let y = Int(region.origin.y.rounded())
            let w = Int(region.width.rounded())
            let h = Int(region.height.rounded())
            arguments += ["-R", "\(x),\(y),\(w),\(h)"]
        }
        arguments.append(path)
        process.arguments = arguments

        let errorPipe = Pipe()
        process.standardError = errorPipe
        process.standardOutput = Pipe()

        do {
            try process.run()
        } catch {
            throw CaptureFailure.toolFailed(-1, error.localizedDescription)
        }
        process.waitUntilExit()

        let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        let errorText = String(data: errorData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard process.terminationStatus == 0 else {
            throw CaptureFailure.toolFailed(process.terminationStatus, errorText)
        }
        guard FileManager.default.fileExists(atPath: path) else {
            throw CaptureFailure.missingFile(path)
        }
        return path
    }
}
