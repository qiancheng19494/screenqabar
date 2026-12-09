import AppKit
import ApplicationServices

/// 直接在浏览器页面上作答：点选择题选项、把答案填进输入框、点「Check answer / 提交」。
/// 依赖「辅助功能」权限；只对 Safari / Chrome / Edge / Firefox 生效。
final class WebAuto {
    static let shared = WebAuto()

    private let browserIDs: Set<String> = [
        "com.apple.Safari",
        "com.apple.SafariTechnologyPreview",
        "com.google.Chrome",
        "com.microsoft.edgemac",
        "org.mozilla.firefox",
    ]

    private let submitTitles = [
        "check answer", "submit", "final check", "check",
        "提交答案", "提交", "交卷", "确定",
    ]

    /// 尝试在网页上作答。回调 handled = 是否已点击提交（或至少点中选项）。
    func engage(fill: String, answer: String, completion: @escaping (Bool) -> Void) {
        let trusted = AXIsProcessTrusted()
        let front = NSWorkspace.shared.frontmostApplication
        let win = focusedWindow()
        log("web: engage trusted=\(trusted) front=\(front?.bundleIdentifier ?? "nil") window=\(win != nil)")
        guard trusted else { completion(false); return }
        guard let app = front,
              let bid = app.bundleIdentifier,
              browserIDs.contains(bid),
              let window = win else {
            completion(false)
            return
        }

        let letter = Self.choiceLetter(answer) ?? Self.choiceLetter(fill)
        let choiceOnly = Self.isChoiceOnly(fill) || Self.isChoiceOnly(answer)

        if let letter = letter, pressRadio(in: window, letter: letter) {
            log("web: 选中选项 \(letter)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                let submitted = self.pressSubmit(in: window)
                self.log(submitted ? "web: 已点提交" : "web: 已选项，未找到提交按钮")
                completion(submitted)
            }
            return
        }

        if choiceOnly {
            completion(false)
            return
        }

        guard !fill.isEmpty, let field = firstEditable(in: window) else {
            completion(false)
            return
        }
        focus(field)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            self.paste(fill)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                let submitted = self.pressSubmit(in: window)
                self.log(submitted ? "web: 已填入并提交" : "web: 已填入，未找到提交按钮")
                completion(submitted || true)
            }
        }
    }

    // MARK: - Choice parsing

    static func isChoiceOnly(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.range(of: #"^[A-Ea-e]$"#, options: .regularExpression) != nil
    }

    static func choiceLetter(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = t.range(of: #"^[A-Ea-e]"#, options: .regularExpression) {
            return String(t[r]).uppercased()
        }
        // “选项 E”“答案是 E”“Answer: E”
        if let r = t.range(of: #"(选项|答案|answer)\s*[:：]?\s*([A-Ea-e])\b"#,
                           options: [.regularExpression, .caseInsensitive]) {
            let sub = String(t[r])
            if let last = sub.last { return String(last).uppercased() }
        }
        return nil
    }

    // MARK: - AX helpers

    private func focusedWindow() -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let raw = value else { return nil }
        return (raw as! AXUIElement)
    }

    private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private func children(_ element: AXUIElement) -> [AXUIElement] {
        (attribute(element, kAXChildrenAttribute) as? [AXUIElement]) ?? []
    }

    private func walk(_ element: AXUIElement, depth: Int, _ visit: (AXUIElement) -> Bool) -> Bool {
        guard depth < 16 else { return false }
        if visit(element) { return true }
        for child in children(element) where walk(child, depth: depth + 1, visit) {
            return true
        }
        return false
    }

    private func pressRadio(in window: AXUIElement, letter: String) -> Bool {
        let target = letter.uppercased()
        return walk(window, depth: 0) { element in
            let role = self.attribute(element, kAXRoleAttribute) as? String ?? ""
            guard role == (kAXRadioButtonRole as String) else { return false }
            let title = (self.attribute(element, kAXTitleAttribute) as? String)
                ?? (self.attribute(element, kAXDescriptionAttribute) as? String) ?? ""
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard trimmed.hasPrefix(target) else { return false }
            return AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
        }
    }

    private func firstEditable(in window: AXUIElement) -> AXUIElement? {
        var found: AXUIElement?
        _ = walk(window, depth: 0) { element in
            let role = self.attribute(element, kAXRoleAttribute) as? String ?? ""
            guard role == (kAXTextFieldRole as String) || role == (kAXTextAreaRole as String) else { return false }
            let desc = (self.attribute(element, kAXDescriptionAttribute) as? String) ?? ""
            if desc.contains("搜索") || desc.contains("Search") || desc.contains("地址") { return false }
            let value = (self.attribute(element, kAXValueAttribute) as? String) ?? ""
            // 优先空输入框，避免把答案填进“搜索”
            if value.isEmpty {
                found = element
                return true
            }
            return false
        }
        return found
    }

    private func focus(_ element: AXUIElement) {
        AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue as CFTypeRef)
        AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, "" as CFTypeRef)
    }

    private func paste(_ text: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: false) else { return }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private func pressSubmit(in window: AXUIElement) -> Bool {
        let titles = submitTitles
        return walk(window, depth: 0) { element in
            let role = self.attribute(element, kAXRoleAttribute) as? String ?? ""
            guard role == (kAXButtonRole as String) else { return false }
            let title = (self.attribute(element, kAXTitleAttribute) as? String ?? "").lowercased()
            guard titles.contains(where: { title.contains($0) }) else { return false }
            return AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
        }
    }

    private func log(_ message: String) {
        let line = "[\(ISO8601DateFormatter().string(from: Date()))] \(message)\n"
        let path = "/tmp/screenqabar.log"
        if let data = line.data(using: .utf8) {
            if let h = FileHandle(forWritingAtPath: path) {
                h.seekToEndOfFile(); h.write(data); h.closeFile()
            } else {
                try? data.write(to: URL(fileURLWithPath: path))
            }
        }
    }
}
