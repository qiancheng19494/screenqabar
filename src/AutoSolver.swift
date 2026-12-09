import AppKit
import ApplicationServices
import UniformTypeIdentifiers

/// 全自动答题：定时看屏幕，检测到题目变化就识别、作答，并把答案填进当前输入框、提交。
final class AutoSolver {
    static let shared = AutoSolver()

    private let enabledKey = "autoSolverEnabled"
    private var timer: Timer?
    private var busy = false
    private var pendingHash: UInt64 = 0
    private var pendingTicks = 0
    private var answeredHash: UInt64 = 0
    private var lastActionAt = Date.distantPast
    private let cooldown: TimeInterval = 5
    private let tickInterval: TimeInterval = 1.5

    /// 状态栏提示回调（例如「自动答题：已提交」）。
    var onStatus: ((String) -> Void)?

    var isEnabled: Bool {
        if UserDefaults.standard.object(forKey: enabledKey) == nil { return true }  // 首次运行默认开启
        return UserDefaults.standard.bool(forKey: enabledKey)
    }

    func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: enabledKey)
        if on { start() } else { stop() }
    }

    func start() {
        guard timer == nil else { return }
        pendingHash = 0
        pendingTicks = 0
        answeredHash = 0
        let t = Timer(timeInterval: tickInterval, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        if !AXIsProcessTrusted() {
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }
        log("auto: started ax=\(AXIsProcessTrusted())")
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        log("auto: stopped")
    }

    private func log(_ message: String) {
        let line = "[\(ISO8601DateFormatter().string(from: Date()))] \(message)\n"
        if let data = line.data(using: .utf8) {
            let path = "/tmp/screenqabar.log"
            if let h = FileHandle(forWritingAtPath: path) {
                h.seekToEndOfFile(); h.write(data); h.closeFile()
            } else {
                try? data.write(to: URL(fileURLWithPath: path))
            }
        }
    }

    // MARK: - Polling

    private func tick() {
        guard !busy, Date().timeIntervalSince(lastActionAt) > cooldown else { return }
        // 只在浏览器窗口里作答：避免对着聊天/设置等窗口乱识别、乱粘贴
        let browsers: Set<String> = [
            "com.apple.Safari",
            "com.apple.SafariTechnologyPreview",
            "com.google.Chrome",
            "com.google.Chrome.canary",
            "com.microsoft.edgemac",
            "com.microsoft.edgemac.Dev",
            "org.mozilla.firefox",
        ]
        guard let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
              browsers.contains(front) else { return }

        guard let image = CGDisplayCreateImage(CGMainDisplayID()),
              let hash = signature(image) else { return }

        if hash == pendingHash {
            pendingTicks += 1
        } else {
            pendingHash = hash
            pendingTicks = 1
        }
        // 画面稳定 2 个采样点，且与上次作答时不同，才认为出现了新题
        guard pendingTicks >= 2, hash != answeredHash else { return }
        answeredHash = hash
        busy = true
        solve()
    }

    private func signature(_ image: CGImage) -> UInt64? {
        let w = 16, h = 16
        var pixels = [UInt8](repeating: 0, count: w * h)
        guard let ctx = CGContext(data: &pixels, width: w, height: h,
                                  bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.interpolationQuality = .low
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let avg = pixels.reduce(0) { $0 + Int($1) } / pixels.count
        var bits: UInt64 = 0
        for i in 0..<64 where Int(pixels[i]) > avg {
            bits |= (1 << UInt64(i))
        }
        return bits
    }

    // MARK: - Solve

    private func solve() {
        onStatus?("自动答题：识别中…")
        let path = ScreenCapture.temporaryPath()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            do {
                try ScreenCapture.capture(region: self.focusedWindowFrame(), to: path)
                let text = try ScreenOCR.recognize(imageAt: path)
                try? FileManager.default.removeItem(atPath: path)
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmed.count >= 8 else { throw OCRFailure.emptyResult }

                AnswerClient.shared.answer(question: trimmed) { result in
                    DispatchQueue.main.async {
                        switch result {
                        case .success(let answer):
                            self.deliver(answer)
                        case .failure(let error):
                            self.log("auto: answer failed \(error.localizedDescription)")
                            self.onStatus?("自动答题失败")
                            self.busy = false
                        }
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.log("auto: ocr/ capture failed \(error.localizedDescription)")
                    self.busy = false
                    self.answeredHash = 0
                }
            }
        }
    }

    private func deliver(_ answer: AnswerResult) {
        let fill = answer.fill.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? answer.answer.trimmingCharacters(in: .whitespacesAndNewlines) : answer.fill
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(fill, forType: .string)
        NSSound(named: "Glass")?.play()

        // 优先直接操作网页（点选项 / 填公式 / 点提交）
        WebAuto.shared.engage(fill: fill, answer: answer.answer) { [weak self] handled in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if handled {
                    self.finish(status: "自动答题：已在网页提交")
                    return
                }
                let filled = self.fillFocusedField(fill)
                if filled {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                        let submitted = self.pressSubmitButton()
                        if !submitted { self.pressReturn() }
                        self.finish(status: submitted ? "自动答题：已提交" : "自动答题：已填入")
                    }
                } else {
                    self.finish(status: "自动答题：答案已复制")
                }
            }
        }
    }

    private func finish(status: String) {
        log("auto: \(status)")
        onStatus?(status)
        lastActionAt = Date()
        busy = false
        pendingTicks = 0
    }

    // MARK: - Accessibility

    private func focusedElement() -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let raw = value else { return nil }
        return (raw as! AXUIElement)
    }

    private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private func isEditable(_ element: AXUIElement) -> Bool {
        let role = attribute(element, kAXRoleAttribute) as? String ?? ""
        return role == (kAXTextFieldRole as String) || role == (kAXTextAreaRole as String) || role == (kAXComboBoxRole as String)
    }

    private func fillFocusedField(_ text: String) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        var target = focusedElement()
        if target == nil || !isEditable(target!) {
            target = firstEditableInFocusedWindow()
        }
        guard let element = target else { return false }
        AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue as CFTypeRef)
        usleep(120_000)
        pasteViaKeyboard(text)
        return true
    }

    private func firstEditableInFocusedWindow() -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let raw = value else { return nil }
        return firstEditable(in: (raw as! AXUIElement), depth: 0)
    }

    private func firstEditable(in element: AXUIElement, depth: Int) -> AXUIElement? {
        guard depth < 14 else { return nil }
        if isEditable(element) { return element }
        if let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] {
            for child in children {
                if let found = firstEditable(in: child, depth: depth + 1) { return found }
            }
        }
        return nil
    }

    private func pasteViaKeyboard(_ text: String) {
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

    private func focusedWindowFrame() -> CGRect? {
        guard AXIsProcessTrusted() else { return nil }
        let system = AXUIElementCreateSystemWide()
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let raw = value else { return nil }
        let window = (raw as! AXUIElement)
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success else { return nil }
        var pos = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(posRef as! AXValue, .cgPoint, &pos)
        AXValueGetValue(sizeRef as! AXValue, .cgSize, &size)
        guard size.width > 200, size.height > 200 else { return nil }
        return CGRect(x: pos.x, y: pos.y, width: size.width, height: size.height)
    }

    private func pressSubmitButton() -> Bool {
        let system = AXUIElementCreateSystemWide()
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let raw = value else { return false }
        let window = (raw as! AXUIElement)
        let titles = ["提交", "交卷", "确定", "Submit", "Check", "提交答案"]
        return pressButton(in: window, titles: titles, depth: 0)
    }

    private func pressButton(in element: AXUIElement, titles: [String], depth: Int) -> Bool {
        guard depth < 8 else { return false }
        let role = attribute(element, kAXRoleAttribute) as? String ?? ""
        if role == (kAXButtonRole as String),
           let title = attribute(element, kAXTitleAttribute) as? String,
           titles.contains(where: { title.range(of: $0, options: .caseInsensitive) != nil }) {
            if AXUIElementPerformAction(element, kAXPressAction as CFString) == .success { return true }
        }
        if let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] {
            for child in children where pressButton(in: child, titles: titles, depth: depth + 1) { return true }
        }
        return false
    }

    private func pressReturn() {
        guard AXIsProcessTrusted() else { return }
        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: 0x24, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 0x24, keyDown: false) else { return }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}
