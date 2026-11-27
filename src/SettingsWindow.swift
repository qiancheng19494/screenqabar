import AppKit

final class SettingsWindowController {
    static let shared = SettingsWindowController()

    private var panel: NSPanel?
    private var backendPopup: NSPopUpButton?
    private var apiKeyField: NSSecureTextField?
    private var portField: NSTextField?
    private var modelField: NSTextField?
    private var samplesField: NSTextField?
    private var statusLabel: NSTextField?
    private var hintLabel: NSTextField?

    private let width: CGFloat = 520
    private let height: CGFloat = 430

    func show() {
        DispatchQueue.main.async {
            self.buildIfNeeded()
            let store = SettingsStore.shared
            self.backendPopup?.selectItem(at: store.backend == .bridge ? 0 : 1)
            self.apiKeyField?.stringValue = store.apiKey
            self.portField?.stringValue = String(store.bridgePort)
            self.modelField?.stringValue = store.model
            self.samplesField?.stringValue = String(store.samples)
            self.statusLabel?.stringValue = ""
            self.refreshBackendFields()
            self.panel?.center()
            self.panel?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    // MARK: - UI

    private func buildIfNeeded() {
        guard panel == nil else { return }

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        panel.title = "Screen Q&A 设置"
        panel.isFloatingPanel = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        self.panel = panel
        guard let content = panel.contentView else { return }

        let backendLabel = label("答题方式", at: NSRect(x: 20, y: height - 58, width: 96, height: 18))
        content.addSubview(backendLabel)

        let popup = NSPopUpButton(frame: NSRect(x: 124, y: height - 62, width: 370, height: 26))
        popup.addItems(withTitles: [QABackend.bridge.title, QABackend.apiKey.title])
        popup.target = self
        popup.action = #selector(backendChanged)
        content.addSubview(popup)
        self.backendPopup = popup

        content.addSubview(label("API Key", at: NSRect(x: 20, y: height - 108, width: 96, height: 18)))
        let secure = NSSecureTextField(frame: NSRect(x: 124, y: height - 112, width: 370, height: 24))
        secure.placeholderString = "sk-…（只用于直连 DeepSeek API 模式）"
        content.addSubview(secure)
        self.apiKeyField = secure

        content.addSubview(label("本地桥端口", at: NSRect(x: 20, y: height - 154, width: 96, height: 18)))
        let port = NSTextField(frame: NSRect(x: 124, y: height - 158, width: 120, height: 24))
        port.placeholderString = "53410"
        content.addSubview(port)
        self.portField = port

        content.addSubview(label("模型", at: NSRect(x: 20, y: height - 200, width: 96, height: 18)))
        let model = NSTextField(frame: NSRect(x: 124, y: height - 204, width: 220, height: 24))
        model.placeholderString = "deepseek-chat"
        content.addSubview(model)
        self.modelField = model

        content.addSubview(label("采样次数", at: NSRect(x: 20, y: height - 246, width: 96, height: 18)))
        let samples = NSTextField(frame: NSRect(x: 124, y: height - 250, width: 80, height: 24))
        content.addSubview(samples)
        self.samplesField = samples

        let hint = NSTextField(wrappingLabelWithString:
            "推荐使用 DSH 本地桥：只需在 DSH 中启用 screen-qa 插件，App 复用已登录的 DSH 账号模型，无需 API Key。\n直连模式会把题目直接发往 api.deepseek.com，并用多次采样多数投票。")
        hint.frame = NSRect(x: 20, y: height - 322, width: width - 40, height: 64)
        hint.font = NSFont.systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        content.addSubview(hint)
        self.hintLabel = hint

        let status = NSTextField(labelWithString: "")
        status.frame = NSRect(x: 20, y: 52, width: width - 40, height: 18)
        status.font = NSFont.systemFont(ofSize: 11)
        status.textColor = .secondaryLabelColor
        content.addSubview(status)
        self.statusLabel = status

        let testButton = NSButton(title: "测试连接", target: self, action: #selector(testConnection))
        testButton.frame = NSRect(x: width - 300, y: 18, width: 84, height: 30)
        testButton.bezelStyle = .rounded
        content.addSubview(testButton)

        let saveButton = NSButton(title: "保存", target: self, action: #selector(saveSettings))
        saveButton.frame = NSRect(x: width - 206, y: 18, width: 84, height: 30)
        saveButton.bezelStyle = .rounded
        saveButton.keyEquivalent = "\r"
        content.addSubview(saveButton)

        let closeButton = NSButton(title: "关闭", target: self, action: #selector(closePanel))
        closeButton.frame = NSRect(x: width - 112, y: 18, width: 84, height: 30)
        closeButton.bezelStyle = .rounded
        content.addSubview(closeButton)
    }

    private func label(_ text: String, at frame: NSRect) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.frame = frame
        field.alignment = .right
        field.font = NSFont.systemFont(ofSize: 12)
        return field
    }

    // MARK: - Actions

    @objc private func backendChanged() {
        refreshBackendFields()
    }

    private func refreshBackendFields() {
        let isBridge = (backendPopup?.indexOfSelectedItem ?? 0) == 0
        apiKeyField?.isEnabled = !isBridge
        portField?.isEnabled = isBridge
    }

    @objc private func saveSettings() {
        let store = SettingsStore.shared
        store.backend = (backendPopup?.indexOfSelectedItem ?? 0) == 0 ? .bridge : .apiKey
        if let portText = portField?.stringValue, let port = Int(portText), port > 0 {
            store.bridgePort = port
        }
        let model = modelField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !model.isEmpty { store.model = model }
        if let samplesText = samplesField?.stringValue, let samples = Int(samplesText) {
            store.samples = samples
        }
        store.apiKey = apiKeyField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        statusLabel?.stringValue = "已保存"
        statusLabel?.textColor = .secondaryLabelColor
    }

    @objc private func testConnection() {
        saveSettings()
        let store = SettingsStore.shared
        statusLabel?.stringValue = "正在测试…"
        statusLabel?.textColor = .secondaryLabelColor

        switch store.backend {
        case .bridge:
            AnswerClient.shared.bridgeHealth { result in
                DispatchQueue.main.async {
                    switch result {
                    case .success(let info):
                        self.statusLabel?.stringValue = "✓ 本地桥可用：\(info)"
                        self.statusLabel?.textColor = .systemGreen
                    case .failure(let error):
                        self.statusLabel?.stringValue = "✗ \(error.localizedDescription)"
                        self.statusLabel?.textColor = .systemRed
                    }
                }
            }
        case .apiKey:
            AnswerClient.shared.testApiKey { result in
                DispatchQueue.main.async {
                    switch result {
                    case .success:
                        self.statusLabel?.stringValue = "✓ API Key 可用"
                        self.statusLabel?.textColor = .systemGreen
                    case .failure(let error):
                        self.statusLabel?.stringValue = "✗ \(error.localizedDescription)"
                        self.statusLabel?.textColor = .systemRed
                    }
                }
            }
        }
    }

    @objc private func closePanel() {
        panel?.orderOut(nil)
    }
}
