import AppKit

/// Preferences panel: answer backend, credentials, model options.
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()

    private var panel: NSPanel?
    private var backendControl: NSSegmentedControl!
    private var backendHint: NSTextField!
    private var keyField: NSSecureTextField!
    private var portField: NSTextField!
    private var modelField: NSTextField!
    private var samplesField: NSTextField!
    private var autoCopyCheck: NSButton!
    private var autoUpdateCheck: NSButton!
    private var statusLabel: NSTextField!

    private let width: CGFloat = 560
    private let height: CGFloat = 640

    func show() {
        if panel == nil { build() }
        loadSettings()
        Theme.center(panel)
        panel?.makeKeyAndOrderFront(nil)
        panel?.makeFirstResponder(nil)
        NSApp.activate(ignoringOtherApps: true)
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
        Theme.style(panel: panel, title: "Screen Q&A 设置")
        self.panel = panel

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        content.wantsLayer = true
        content.layer?.backgroundColor = Theme.bg.cgColor
        panel.contentView = content

        let header = HeaderCard(icon: "slider.horizontal.3", title: "设置",
                                subtitle: "答题方式、模型参数与体验选项")
        header.frame = NSRect(x: 20, y: height - 104, width: width - 40, height: 80)
        content.addSubview(header)

        // 答题方式
        let backendCard = CardView(colors: [Theme.card, Theme.cardHi])
        backendCard.frame = NSRect(x: 20, y: height - 226, width: width - 40, height: 106)
        content.addSubview(backendCard)
        let backendCaption = Theme.caption("答题方式")
        backendCaption.frame = NSRect(x: 16, y: 82, width: 200, height: 16)
        backendCard.addSubview(backendCaption)
        let segmentTitles = ["云端额度", "DSH 桥", "API Key"]
        backendControl = NSSegmentedControl(labels: segmentTitles,
                                            trackingMode: .selectOne,
                                            target: self,
                                            action: #selector(backendChanged))
        backendControl.segmentStyle = .rounded
        backendControl.appearance = NSAppearance(named: .darkAqua)
        backendControl.font = Theme.font(11.5, .medium)
        backendControl.frame = NSRect(x: 16, y: 48, width: backendCard.bounds.width - 32, height: 28)
        backendCard.addSubview(backendControl)
        backendHint = Theme.label("", size: 11, color: Theme.dim)
        backendHint.frame = NSRect(x: 16, y: 20, width: backendCard.bounds.width - 32, height: 18)
        backendCard.addSubview(backendHint)

        // API Key
        let keyCard = CardView(colors: [Theme.card, Theme.card])
        keyCard.frame = NSRect(x: 20, y: height - 318, width: width - 40, height: 82)
        content.addSubview(keyCard)
        let keyCaption = Theme.caption("DeepSeek API Key")
        keyCaption.frame = NSRect(x: 16, y: 58, width: 300, height: 16)
        keyCard.addSubview(keyCaption)
        keyField = Theme.textField("sk-…", secure: true) as? NSSecureTextField
        keyField.frame = NSRect(x: 16, y: 14, width: keyCard.bounds.width - 32, height: 26)
        keyCard.addSubview(keyField)

        // 本地桥端口
        let bridgeCard = CardView(colors: [Theme.card, Theme.card])
        bridgeCard.frame = NSRect(x: 20, y: height - 396, width: width - 40, height: 70)
        content.addSubview(bridgeCard)
        let portCaption = Theme.caption("DSH 本地桥端口")
        portCaption.frame = NSRect(x: 16, y: 46, width: 300, height: 16)
        bridgeCard.addSubview(portCaption)
        portField = Theme.textField("53410")
        portField.frame = NSRect(x: 16, y: 12, width: 120, height: 26)
        bridgeCard.addSubview(portField)
        let portHint = Theme.label("由 dsh-screen-qa 插件提供，默认 53410", size: 11, color: Theme.faint)
        portHint.frame = NSRect(x: 148, y: 17, width: bridgeCard.bounds.width - 164, height: 16)
        bridgeCard.addSubview(portHint)

        // 模型与采样
        let modelCard = CardView(colors: [Theme.card, Theme.cardHi])
        modelCard.frame = NSRect(x: 20, y: height - 476, width: width - 40, height: 72)
        content.addSubview(modelCard)
        let modelCaption = Theme.caption("模型")
        modelCaption.frame = NSRect(x: 16, y: 50, width: 120, height: 16)
        modelCard.addSubview(modelCaption)
        modelField = Theme.textField("deepseek-chat")
        modelField.frame = NSRect(x: 16, y: 14, width: 260, height: 26)
        modelCard.addSubview(modelField)
        let samplesCaption = Theme.caption("采样次数")
        samplesCaption.frame = NSRect(x: 296, y: 50, width: 120, height: 16)
        modelCard.addSubview(samplesCaption)
        samplesField = Theme.textField("3")
        samplesField.frame = NSRect(x: 296, y: 14, width: 80, height: 26)
        modelCard.addSubview(samplesField)
        let samplesHint = Theme.label("1–9，多次采样投票更稳", size: 11, color: Theme.faint)
        samplesHint.frame = NSRect(x: 388, y: 19, width: modelCard.bounds.width - 404, height: 16)
        modelCard.addSubview(samplesHint)

        // 体验
        let optionsCard = CardView(colors: [Theme.card, Theme.card])
        optionsCard.frame = NSRect(x: 20, y: height - 560, width: width - 40, height: 78)
        content.addSubview(optionsCard)
        autoCopyCheck = NSButton(checkboxWithTitle: "答完自动复制答案到剪贴板",
                                 target: nil, action: nil)
        autoCopyCheck.font = Theme.font(12, .regular)
        autoCopyCheck.contentTintColor = Theme.accent
        autoCopyCheck.frame = NSRect(x: 16, y: 44, width: 340, height: 20)
        optionsCard.addSubview(autoCopyCheck)

        autoUpdateCheck = NSButton(checkboxWithTitle: "每天自动检查更新（有新版时提示）",
                                   target: nil, action: nil)
        autoUpdateCheck.font = Theme.font(12, .regular)
        autoUpdateCheck.contentTintColor = Theme.accent
        autoUpdateCheck.frame = NSRect(x: 16, y: 16, width: 340, height: 20)
        optionsCard.addSubview(autoUpdateCheck)

        statusLabel = Theme.label("", size: 11, color: Theme.dim)
        statusLabel.frame = NSRect(x: 22, y: 44, width: width - 200, height: 18)
        content.addSubview(statusLabel)

        let testButton = GradientButton(title: "测试连接", style: .ghost, target: self,
                                        action: #selector(testConnection))
        testButton.frame = NSRect(x: width - 300, y: 16, width: 92, height: 30)
        content.addSubview(testButton)
        let saveButton = GradientButton(title: "保存", style: .primary, target: self,
                                        action: #selector(saveSettings))
        saveButton.frame = NSRect(x: width - 200, y: 16, width: 84, height: 30)
        saveButton.keyEquivalent = "\r"
        content.addSubview(saveButton)
        let closeButton = GradientButton(title: "关闭", style: .ghost, target: self,
                                         action: #selector(closePanel))
        closeButton.frame = NSRect(x: width - 108, y: 16, width: 84, height: 30)
        content.addSubview(closeButton)
    }

    // MARK: - State

    private var selectedBackend: QABackend {
        let index = max(0, min(QABackend.ordered.count - 1, backendControl.selectedSegment))
        return QABackend.ordered[index]
    }

    private func loadSettings() {
        let store = SettingsStore.shared
        backendControl.selectedSegment = QABackend.ordered.firstIndex(of: store.backend) ?? 0
        keyField.stringValue = store.apiKey
        portField.stringValue = String(store.bridgePort)
        modelField.stringValue = store.model
        samplesField.stringValue = String(store.samples)
        autoCopyCheck.state = store.autoCopy ? .on : .off
        autoUpdateCheck.state = UpdateChecker.autoCheckEnabled ? .on : .off
        statusLabel.stringValue = ""
        refreshBackendFields()
    }

    private func applySettings() {
        let store = SettingsStore.shared
        store.backend = selectedBackend
        store.apiKey = keyField.stringValue
        if let port = Int(portField.stringValue), (1024...65535).contains(port) {
            store.bridgePort = port
        }
        if let samples = Int(samplesField.stringValue) {
            store.samples = max(1, min(9, samples))
        }
        if !modelField.stringValue.isEmpty {
            store.model = modelField.stringValue
        }
        store.autoCopy = autoCopyCheck.state == .on
        UpdateChecker.autoCheckEnabled = autoUpdateCheck.state == .on
    }

    @objc private func backendChanged() {
        refreshBackendFields()
    }

    private func refreshBackendFields() {
        switch selectedBackend {
        case .cloud:
            backendHint.stringValue = "免 Key：自动用本机匿名账号走云端额度（每日 30 万 tokens）。"
            keyField.isEnabled = false
            portField.isEnabled = false
        case .bridge:
            backendHint.stringValue = "复用 DSH 里 dsh-screen-qa 插件的本地桥，零配置、走 DSH 账号模型。"
            keyField.isEnabled = false
            portField.isEnabled = true
        case .apiKey:
            backendHint.stringValue = "直连 DeepSeek 官方接口，需要有效 API Key（仅存本机钥匙串）。"
            keyField.isEnabled = true
            portField.isEnabled = false
        }
        keyField.alphaValue = keyField.isEnabled ? 1 : 0.5
        portField.alphaValue = portField.isEnabled ? 1 : 0.5
    }

    @objc private func saveSettings() {
        applySettings()
        statusLabel.stringValue = "已保存 · 下次答题生效"
        statusLabel.textColor = Theme.green
    }

    @objc private func testConnection() {
        applySettings()
        statusLabel.stringValue = "正在测试…"
        statusLabel.textColor = Theme.dim
        AnswerClient.shared.testCurrentBackend { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .success(let message):
                    self.statusLabel.stringValue = message
                    self.statusLabel.textColor = Theme.green
                case .failure(let error):
                    self.statusLabel.stringValue = error.localizedDescription
                    self.statusLabel.textColor = Theme.red
                }
            }
        }
    }

    @objc private func closePanel() {
        panel?.orderOut(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }
}
