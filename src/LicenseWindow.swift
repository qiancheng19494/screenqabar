import AppKit

/// Activation / status panel for the one-machine-one-key license.
final class LicenseWindowController: NSObject, NSWindowDelegate {
    static let shared = LicenseWindowController()

    var onStatusChange: (() -> Void)?

    private var panel: NSPanel?
    private var machineField: NSTextField!
    private var statusLabel: NSTextField!
    private var keyField: NSTextField!
    private var serverField: NSTextField!
    private var activateButton: NSButton!
    private var deactivateButton: NSButton!
    private var spinner: NSProgressIndicator!

    func show() {
        if panel == nil { build() }
        refresh()
        panel?.center()
        panel?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func refresh() {
        guard panel != nil else { return }
        let manager = LicenseManager.shared
        let status = manager.status()
        machineField.stringValue = manager.machineCode
        statusLabel.stringValue = status.summary
        switch status {
        case .licensed:
            statusLabel.textColor = .systemGreen
        case .trial:
            statusLabel.textColor = .systemOrange
        case .blocked:
            statusLabel.textColor = .systemRed
        }
        if !manager.state.key.isEmpty && keyField.stringValue.isEmpty {
            keyField.stringValue = manager.state.key
        }
        if serverField.stringValue.isEmpty {
            serverField.stringValue = manager.serverAddress()
        }
        deactivateButton.isEnabled = !manager.state.key.isEmpty
    }

    // MARK: - UI

    private func build() {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 396),
                            styleMask: [.titled, .closable],
                            backing: .buffered,
                            defer: false)
        panel.title = "Screen Q&A 授权"
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.level = .floating
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 560, height: 396))
        panel.contentView = content

        var y: CGFloat = 352
        content.addSubview(textLabel("授权（一机一码）", frame: NSRect(x: 24, y: y, width: 400, height: 26),
                                    font: .systemFont(ofSize: 18, weight: .semibold)))
        y -= 34
        content.addSubview(textLabel("首次打开享 7 天试用。购买授权码后填写并激活，授权码与本机绑定；激活后可离线使用 7 天，之后自动联网续验。",
                                     frame: NSRect(x: 24, y: y - 22, width: 512, height: 42),
                                     font: .systemFont(ofSize: 12),
                                     color: .secondaryLabelColor))

        y -= 66
        content.addSubview(textLabel("机器码", frame: NSRect(x: 24, y: y + 24, width: 80, height: 18),
                                     font: .systemFont(ofSize: 12), color: .secondaryLabelColor))
        machineField = textField(frame: NSRect(x: 24, y: y - 4, width: 300, height: 24))
        machineField.isEditable = false
        machineField.isSelectable = true
        machineField.font = .monospacedSystemFont(ofSize: 14, weight: .medium)
        content.addSubview(machineField)
        let copyButton = button("复制", action: #selector(copyMachineCode), frame: NSRect(x: 332, y: y - 4, width: 72, height: 26))
        content.addSubview(copyButton)

        y -= 46
        content.addSubview(textLabel("当前状态", frame: NSRect(x: 24, y: y + 24, width: 80, height: 18),
                                     font: .systemFont(ofSize: 12), color: .secondaryLabelColor))
        statusLabel = textLabel("", frame: NSRect(x: 24, y: y - 4, width: 512, height: 24),
                                font: .systemFont(ofSize: 13, weight: .medium))
        content.addSubview(statusLabel)

        y -= 56
        content.addSubview(textLabel("授权码", frame: NSRect(x: 24, y: y + 22, width: 80, height: 18),
                                     font: .systemFont(ofSize: 12), color: .secondaryLabelColor))
        keyField = textField(frame: NSRect(x: 24, y: y, width: 300, height: 26))
        keyField.placeholderString = "SQA-XXXX-XXXX-XXXX"
        keyField.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        content.addSubview(keyField)
        activateButton = button("激活", action: #selector(activateLicense), frame: NSRect(x: 332, y: y, width: 80, height: 26))
        activateButton.keyEquivalent = "\r"
        content.addSubview(activateButton)
        deactivateButton = button("停用授权", action: #selector(deactivateLicense), frame: NSRect(x: 420, y: y, width: 88, height: 26))
        content.addSubview(deactivateButton)

        y -= 44
        content.addSubview(textLabel("授权服务器", frame: NSRect(x: 24, y: y + 22, width: 80, height: 18),
                                     font: .systemFont(ofSize: 12), color: .secondaryLabelColor))
        serverField = textField(frame: NSRect(x: 24, y: y, width: 300, height: 24))
        serverField.font = .systemFont(ofSize: 12)
        content.addSubview(serverField)
        spinner = NSProgressIndicator(frame: NSRect(x: 336, y: y + 2, width: 18, height: 18))
        spinner.style = .spinning
        spinner.isDisplayedWhenStopped = false
        content.addSubview(spinner)

        let closeButton = button("关闭", action: #selector(closePanel), frame: NSRect(x: 448, y: 18, width: 88, height: 28))
        content.addSubview(closeButton)

        self.panel = panel
    }

    private func textLabel(_ text: String, frame: NSRect,
                           font: NSFont, color: NSColor = .labelColor) -> NSTextField {
        let label = NSTextField(frame: frame)
        label.stringValue = text
        label.isEditable = false
        label.isBordered = false
        label.drawsBackground = false
        label.font = font
        label.textColor = color
        label.lineBreakMode = .byWordWrapping
        label.maximumNumberOfLines = 2
        return label
    }

    private func textField(frame: NSRect) -> NSTextField {
        let field = NSTextField(frame: frame)
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.isEditable = true
        return field
    }

    private func button(_ title: String, action: Selector, frame: NSRect) -> NSButton {
        let button = NSButton(frame: frame)
        button.title = title
        button.bezelStyle = .rounded
        button.target = self
        button.action = action
        return button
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
        statusLabel.textColor = .secondaryLabelColor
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
                    self.statusLabel.textColor = .systemRed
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
