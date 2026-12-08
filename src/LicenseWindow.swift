import AppKit

/// Activation / status panel for the one-machine-one-key license.
/// Dark glass design: gradient header, cards, pills and gradient buttons.
final class LicenseWindowController: NSObject, NSWindowDelegate {
    static let shared = LicenseWindowController()

    var onStatusChange: (() -> Void)?

    private var panel: NSPanel?
    private var machineField: NSTextField!
    private var statusPill: PillView!
    private var statusLabel: NSTextField!
    private var keyField: NSTextField!
    private var serverField: NSTextField!
    private var activateButton: GradientButton!
    private var deactivateButton: GradientButton!
    private var spinner: NSProgressIndicator!

    private let width: CGFloat = 580
    private let height: CGFloat = 478

    func show() {
        if panel == nil { build() }
        refresh()
        Theme.center(panel)
        panel?.makeKeyAndOrderFront(nil)
        panel?.makeFirstResponder(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func hide() {
        panel?.orderOut(nil)
    }

    func refresh() {
        guard panel != nil else { return }
        let manager = LicenseManager.shared
        let status = manager.status()
        machineField.stringValue = manager.machineCode
        switch status {
        case .licensed(let days, let offline):
            statusPill.set(text: offline ? "离线授权" : "已授权 · 剩 \(days) 天", color: Theme.green)
            statusLabel.stringValue = manager.state.expiresAt > 0
                ? "到期时间 \(Self.format(manager.state.expiresAt))"
                : "本机已绑定授权码"
        case .trial(let days):
            statusPill.set(text: "试用中 · 剩 \(days) 天", color: Theme.orange)
            statusLabel.stringValue = "试用期结束后需要授权码才能继续答题"
        case .blocked(let reason):
            statusPill.set(text: "未授权", color: Theme.red)
            statusLabel.stringValue = reason
        }
        if !manager.state.key.isEmpty && keyField.stringValue.isEmpty {
            keyField.stringValue = manager.state.key
        }
        if serverField.stringValue.isEmpty {
            serverField.stringValue = manager.serverAddress()
        }
        deactivateButton.isEnabled = !manager.state.key.isEmpty
        deactivateButton.alphaValue = deactivateButton.isEnabled ? 1 : 0.45
    }

    private static func format(_ timestamp: Double) -> String {
        let date = Date(timeIntervalSince1970: timestamp)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    // MARK: - UI

    private func build() {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                            styleMask: [.titled, .closable],
                            backing: .buffered,
                            defer: false)
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.level = .floating
        Theme.style(panel: panel, title: "Screen Q&A 授权")
        self.panel = panel

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        content.wantsLayer = true
        content.layer?.backgroundColor = Theme.bg.cgColor
        panel.contentView = content

        let header = HeaderCard(icon: "checkmark.seal.fill", title: "Screen Q&A 授权",
                                subtitle: "一机一码 · 首次打开享 7 天试用")
        header.frame = NSRect(x: 20, y: height - 96, width: width - 40, height: 76)
        content.addSubview(header)

        // 机器码
        let machineCard = CardView(colors: [Theme.card, Theme.cardHi])
        machineCard.frame = NSRect(x: 20, y: height - 180, width: width - 40, height: 68)
        content.addSubview(machineCard)
        let machineCaption = Theme.caption("机器码")
        machineCaption.frame = NSRect(x: 16, y: 44, width: 200, height: 16)
        machineCard.addSubview(machineCaption)
        machineField = Theme.textField(mono: true)
        machineField.isEditable = false
        machineField.isSelectable = true
        machineField.frame = NSRect(x: 16, y: 10, width: 360, height: 26)
        machineCard.addSubview(machineField)
        let copyButton = GradientButton(title: "复制", style: .ghost, target: self,
                                        action: #selector(copyMachineCode))
        copyButton.frame = NSRect(x: machineCard.bounds.width - 92, y: 10, width: 76, height: 26)
        machineCard.addSubview(copyButton)

        // 当前状态
        let statusCard = CardView(colors: [Theme.card, Theme.card])
        statusCard.frame = NSRect(x: 20, y: height - 240, width: width - 40, height: 48)
        content.addSubview(statusCard)
        let statusCaption = Theme.caption("当前状态")
        statusCaption.frame = NSRect(x: 16, y: 26, width: 66, height: 16)
        statusCard.addSubview(statusCaption)
        statusPill = PillView(text: "", color: Theme.orange)
        statusPill.frame = NSRect(x: 92, y: 11, width: 150, height: 24)
        statusCard.addSubview(statusPill)
        statusLabel = Theme.label("", size: 11.5, color: Theme.dim)
        statusLabel.frame = NSRect(x: 250, y: 15, width: 260, height: 16)
        statusCard.addSubview(statusLabel)

        // 授权码
        let keyCard = CardView(colors: [Theme.card, Theme.cardHi])
        keyCard.frame = NSRect(x: 20, y: height - 330, width: width - 40, height: 74)
        content.addSubview(keyCard)
        let keyCaption = Theme.caption("授权码")
        keyCaption.frame = NSRect(x: 16, y: 50, width: 200, height: 16)
        keyCard.addSubview(keyCaption)
        keyField = Theme.textField("SQA-XXXX-XXXX-XXXX", mono: true)
        keyField.frame = NSRect(x: 16, y: 12, width: 330, height: 28)
        keyCard.addSubview(keyField)
        activateButton = GradientButton(title: "激活", style: .primary, target: self,
                                        action: #selector(activateLicense))
        activateButton.frame = NSRect(x: 356, y: 12, width: 84, height: 28)
        activateButton.keyEquivalent = "\r"
        keyCard.addSubview(activateButton)
        deactivateButton = GradientButton(title: "停用授权", style: .ghost, target: self,
                                          action: #selector(deactivateLicense))
        deactivateButton.frame = NSRect(x: 448, y: 12, width: 88, height: 28)
        keyCard.addSubview(deactivateButton)

        // 授权服务器
        let serverCard = CardView(colors: [Theme.card, Theme.card])
        serverCard.frame = NSRect(x: 20, y: 76, width: width - 40, height: 56)
        content.addSubview(serverCard)
        let serverCaption = Theme.caption("授权服务器")
        serverCaption.frame = NSRect(x: 16, y: 32, width: 200, height: 16)
        serverCard.addSubview(serverCaption)
        serverField = Theme.textField("https://q.wuyolo.com")
        serverField.frame = NSRect(x: 16, y: 8, width: 440, height: 26)
        serverCard.addSubview(serverField)
        spinner = NSProgressIndicator(frame: NSRect(x: 468, y: 12, width: 18, height: 18))
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        serverCard.addSubview(spinner)

        let hint = Theme.label("激活后与本机绑定；可离线使用 7 天，之后自动联网续验。",
                               size: 11, color: Theme.faint)
        hint.frame = NSRect(x: 22, y: 46, width: width - 140, height: 16)
        content.addSubview(hint)

        let closeButton = GradientButton(title: "关闭", style: .ghost, target: self,
                                         action: #selector(closePanel))
        closeButton.frame = NSRect(x: width - 108, y: 20, width: 88, height: 28)
        content.addSubview(closeButton)
    }

    // MARK: - Actions

    @objc private func copyMachineCode() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(LicenseManager.shared.machineCode, forType: .string)
    }

    @objc private func activateLicense() {
        let key = keyField.stringValue
        let server = serverField.stringValue
        activateButton.isEnabled = false
        deactivateButton.isEnabled = false
        statusLabel.stringValue = "激活中…"
        spinner.startAnimation(nil)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = LicenseManager.shared.activate(key: key, server: server)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.spinner.stopAnimation(nil)
                self.activateButton.isEnabled = true
                switch result {
                case .success:
                    self.keyField.stringValue = ""
                    self.refresh()
                case .failure(let error):
                    self.statusLabel.stringValue = error.description
                    self.statusPill.set(text: "激活失败", color: Theme.red)
                    self.deactivateButton.isEnabled = !LicenseManager.shared.state.key.isEmpty
                }
                self.onStatusChange?()
            }
        }
    }

    @objc private func deactivateLicense() {
        let alert = NSAlert()
        alert.messageText = "停用本机授权？"
        alert.informativeText = "停用后本机将回到试用状态，可随时用同一授权码重新激活。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "停用")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        LicenseManager.shared.deactivate()
        keyField.stringValue = ""
        refresh()
        onStatusChange?()
    }

    @objc private func closePanel() {
        panel?.orderOut(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }
}
