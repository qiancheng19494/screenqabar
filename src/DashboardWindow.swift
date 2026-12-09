import AppKit

/// 新的主界面：授权/账号状态、自动答题开关、立即答题、最近答案、权限检查。
final class DashboardWindowController: NSObject, NSWindowDelegate {
    static let shared = DashboardWindowController()

    var onCapture: (() -> Void)?
    var onClipboard: (() -> Void)?

    private var window: NSPanel?
    private var licensePill: PillView?
    private var accountLabel: NSTextField?
    private var autoSwitch: NSButton?
    private var questionLabel: NSTextField?
    private var answerLabel: NSTextField?
    private var fillLabel: NSTextField?
    private var emptyLabel: NSTextField?
    private var screenDot: NSTextField?
    private var axDot: NSTextField?
    private var lastQuestion = ""
    private var lastAnswer = ""

    private let width: CGFloat = 460
    private let height: CGFloat = 660

    func show() {
        NSLog("SQA dashboard show begin")
        if window == nil { build() }
        refresh()
        Theme.center(window)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        NSLog("SQA dashboard visible=\(window?.isVisible ?? false) frame=\(window?.frame ?? .zero) level=\(window?.level.rawValue ?? 0)")
    }

    func hide() {
        window?.orderOut(nil)
    }

    // MARK: - Build

    private func build() {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                             styleMask: [.titled, .closable, .fullSizeContentView],
                             backing: .buffered, defer: false)
        Theme.style(panel: panel, title: "屏幕问答")
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.delegate = self
        panel.backgroundColor = Theme.bg
        Theme.center(panel)

        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        root.wantsLayer = true
        root.layer?.backgroundColor = Theme.bg.cgColor
        panel.contentView = root

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -22),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 30),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -20),
        ])

        stack.addArrangedSubview(header())
        stack.addArrangedSubview(statusCard())
        stack.addArrangedSubview(primaryActions())
        stack.addArrangedSubview(lastAnswerCard())
        stack.addArrangedSubview(permissionCard())
        stack.addArrangedSubview(footer())

        for view in stack.arrangedSubviews {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        self.window = panel
    }

    private func header() -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12

        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "viewfinder.circle.fill", accessibilityDescription: nil)
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 30, weight: .regular)
        icon.contentTintColor = Theme.accent
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 38).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 38).isActive = true

        let text = NSStackView()
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        text.addArrangedSubview(Theme.label("屏幕问答", size: 21, weight: .bold))
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.11.0"
        text.addArrangedSubview(Theme.label("Screen Q&A · v\(version)", size: 11, weight: .medium, color: Theme.dim))

        row.addArrangedSubview(icon)
        row.addArrangedSubview(text)
        row.addArrangedSubview(NSView())
        return row
    }

    private func statusCard() -> NSView {
        let card = CardView()
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
        ])

        let top = NSStackView()
        top.orientation = .horizontal
        top.alignment = .centerY
        top.spacing = 10
        let pill = PillView(text: "授权", color: Theme.green)
        pill.setContentHuggingPriority(.required, for: .horizontal)
        pill.setContentCompressionResistancePriority(.required, for: .horizontal)
        licensePill = pill
        top.addArrangedSubview(pill)
        let account = Theme.label("账号：本机匿名", size: 12, color: Theme.dim)
        account.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        accountLabel = account
        top.addArrangedSubview(account)
        top.addArrangedSubview(NSView())
        stack.addArrangedSubview(top)

        let autoRow = NSStackView()
        autoRow.orientation = .horizontal
        autoRow.alignment = .centerY
        autoRow.spacing = 8
        let sw = NSButton(checkboxWithTitle: "自动答题（自动提交）",
                          target: self, action: #selector(toggleAuto))
        sw.font = Theme.font(12)
        sw.lineBreakMode = .byTruncatingTail
        sw.widthAnchor.constraint(lessThanOrEqualToConstant: 388).isActive = true
        sw.contentTintColor = Theme.accent
        autoSwitch = sw
        autoRow.addArrangedSubview(sw)
        stack.addArrangedSubview(autoRow)
        return card
    }

    private func primaryActions() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.spacing = 8
        stack.alignment = .leading

        let primary = GradientButton(title: "立即答题", style: .primary, target: self, action: #selector(capture))
        primary.translatesAutoresizingMaskIntoConstraints = false
        primary.heightAnchor.constraint(equalToConstant: 50).isActive = true
        primary.widthAnchor.constraint(equalToConstant: 416).isActive = true
        stack.addArrangedSubview(primary)

        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 8
        let clip = GradientButton(title: "从剪贴板答题", style: .ghost, target: self, action: #selector(clipboard))
        clip.widthAnchor.constraint(equalToConstant: 150).isActive = true
        clip.heightAnchor.constraint(equalToConstant: 34).isActive = true
        let history = GradientButton(title: "答题历史", style: .ghost, target: self, action: #selector(openHistory))
        history.widthAnchor.constraint(equalToConstant: 110).isActive = true
        history.heightAnchor.constraint(equalToConstant: 34).isActive = true
        let hint = Theme.label("⌃⌥Q 框选题目", size: 10.5, color: Theme.faint)
        row.addArrangedSubview(clip)
        row.addArrangedSubview(history)
        row.addArrangedSubview(hint)
        stack.addArrangedSubview(row)
        return stack
    }

    private func lastAnswerCard() -> NSView {
        let card = CardView()
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
        ])

        stack.addArrangedSubview(Theme.label("最近一次", size: 11, weight: .semibold, color: Theme.dim))

        let empty = Theme.label("还没有作答记录。把题目放到屏幕上，点「立即答题」或按 ⌃⌥Q。",
                                size: 12, color: Theme.faint)
        empty.maximumNumberOfLines = 2
        empty.lineBreakMode = .byWordWrapping
        empty.preferredMaxLayoutWidth = 388
        emptyLabel = empty
        stack.addArrangedSubview(empty)

        let question = Theme.label("", size: 12, color: Theme.dim)
        question.maximumNumberOfLines = 2
        question.lineBreakMode = .byTruncatingTail
        question.preferredMaxLayoutWidth = 388
        question.isHidden = true
        questionLabel = question
        stack.addArrangedSubview(question)

        let answer = Theme.label("", size: 24, weight: .bold, color: Theme.text)
        answer.maximumNumberOfLines = 2
        answer.lineBreakMode = .byTruncatingTail
        answer.isHidden = true
        answerLabel = answer
        stack.addArrangedSubview(answer)

        let fill = Theme.label("", size: 12, weight: .medium, color: Theme.green)
        fill.isHidden = true
        fillLabel = fill
        stack.addArrangedSubview(fill)

        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = 8
        let copy = GradientButton(title: "复制答案", style: .ghost, target: self, action: #selector(copyLast))
        copy.widthAnchor.constraint(equalToConstant: 92).isActive = true
        copy.heightAnchor.constraint(equalToConstant: 30).isActive = true
        let follow = GradientButton(title: "追问讲解", style: .ghost, target: self, action: #selector(followUp))
        follow.widthAnchor.constraint(equalToConstant: 92).isActive = true
        follow.heightAnchor.constraint(equalToConstant: 30).isActive = true
        buttons.addArrangedSubview(copy)
        buttons.addArrangedSubview(follow)
        stack.addArrangedSubview(buttons)
        return card
    }

    private func permissionCard() -> NSView {
        let card = CardView()
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
        ])

        stack.addArrangedSubview(Theme.label("权限", size: 11, weight: .semibold, color: Theme.dim))
        stack.addArrangedSubview(permissionRow(title: "屏幕录制", dot: &screenDot, action: #selector(openScreenRecording)))
        stack.addArrangedSubview(permissionRow(title: "辅助功能", dot: &axDot, action: #selector(openAccessibility)))
        return card
    }

    private func permissionRow(title: String, dot: inout NSTextField?, action: Selector) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        let d = Theme.label("●", size: 11, color: Theme.red)
        dot = d
        row.addArrangedSubview(d)
        row.addArrangedSubview(Theme.label(title, size: 12, color: Theme.text))
        row.addArrangedSubview(NSView())
        let go = GradientButton(title: "去开启", style: .ghost, target: self, action: action)
        go.widthAnchor.constraint(equalToConstant: 64).isActive = true
        go.heightAnchor.constraint(equalToConstant: 26).isActive = true
        row.addArrangedSubview(go)
        return row
    }

    private func footer() -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 8
        let settings = GradientButton(title: "设置", style: .ghost, target: self, action: #selector(openSettings))
        let license = GradientButton(title: "授权", style: .ghost, target: self, action: #selector(openLicense))
        let update = GradientButton(title: "检查更新", style: .ghost, target: self, action: #selector(checkUpdate))
        for b in [settings, license, update] {
            b.widthAnchor.constraint(equalToConstant: 66).isActive = true
            b.heightAnchor.constraint(equalToConstant: 26).isActive = true
            row.addArrangedSubview(b)
        }
        row.addArrangedSubview(NSView())
        return row
    }

    // MARK: - Refresh

    func refresh() {
        let status = LicenseManager.shared.status()
        licensePill?.set(text: status.isUsable ? "已授权" : "未授权",
                         color: status.isUsable ? Theme.green : Theme.orange)
        accountLabel?.stringValue = "账号：\(CloudAccount.shared.currentUserName ?? "本机匿名")"
        autoSwitch?.state = AutoSolver.shared.isEnabled ? .on : .off
        screenDot?.textColor = CGPreflightScreenCaptureAccess() ? Theme.green : Theme.red
        axDot?.textColor = AXIsProcessTrusted() ? Theme.green : Theme.red
    }

    func update(question: String, result: AnswerResult) {
        lastQuestion = question
        lastAnswer = result.answer
        emptyLabel?.isHidden = true
        questionLabel?.isHidden = false
        answerLabel?.isHidden = false
        fillLabel?.isHidden = false
        questionLabel?.stringValue = question.replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        answerLabel?.stringValue = result.answer
        let fill = result.fill.trimmingCharacters(in: .whitespacesAndNewlines)
        fillLabel?.stringValue = fill.isEmpty || fill == result.answer ? "" : "填入：\(fill)"
    }

    // MARK: - Actions

    @objc private func capture() {
        hide()
        onCapture?()
    }

    @objc private func clipboard() { onClipboard?() }

    @objc private func toggleAuto() {
        let on = autoSwitch?.state == .on
        AutoSolver.shared.setEnabled(on)
        if on && !AXIsProcessTrusted() {
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }
    }

    @objc private func copyLast() {
        guard !lastAnswer.isEmpty else { return }
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(lastAnswer, forType: .string)
    }

    @objc private func followUp() {
        guard !lastAnswer.isEmpty else { return }
        FollowUpWindowController.shared.show(question: lastQuestion, answer: lastAnswer)
    }

    @objc private func openHistory() { HistoryWindowController.shared.show() }
    @objc private func openSettings() { SettingsWindowController.shared.show() }
    @objc private func openLicense() { LicenseWindowController.shared.show() }

    @objc private func checkUpdate() {
        NotificationCenter.default.post(name: .sqaCheckUpdate, object: nil)
    }

    @objc private func openScreenRecording() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openAccessibility() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

extension Notification.Name {
    static let sqaCheckUpdate = Notification.Name("SQACheckUpdate")
}
