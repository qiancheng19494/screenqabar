import AppKit

/// Server account panel: sign in / register / sign out and show today's quota.
final class AccountWindowController: NSObject, NSWindowDelegate {
    static let shared = AccountWindowController()

    var onStatusChange: (() -> Void)?

    private var panel: NSPanel?
    private var signedOutView: NSView!
    private var signedInView: NSView!
    private var modeControl: NSSegmentedControl!
    private var nameField: NSTextField!
    private var passwordField: NSSecureTextField!
    private var submitButton: GradientButton!
    private var messageLabel: NSTextField!
    private var avatarLabel: NSTextField!
    private var accountNameLabel: NSTextField!
    private var usageLabel: NSTextField!
    private var spinner: NSProgressIndicator!

    private let width: CGFloat = 560
    private let height: CGFloat = 520

    func show() {
        if panel == nil { build() }
        refresh()
        Theme.center(panel)
        panel?.makeKeyAndOrderFront(nil)
        panel?.makeFirstResponder(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private var mode: CloudAccount.SignInMode {
        modeControl.selectedSegment == 1 ? .register : .login
    }

    private func refresh() {
        let account = CloudAccount.shared
        if let name = account.currentUserName {
            signedOutView.isHidden = true
            signedInView.isHidden = false
            accountNameLabel.stringValue = name
            avatarLabel.stringValue = String(name.uppercased().prefix(1))
            usageLabel.stringValue = "正在读取今日用量…"
            loadUsage()
        } else {
            signedOutView.isHidden = false
            signedInView.isHidden = true
            messageLabel.stringValue = "不登录也能用：默认使用本机匿名账号，记录只跟着这台设备。"
            messageLabel.textColor = Theme.dim
        }
        onStatusChange?()
    }

    private func loadUsage() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try CloudAccount.shared.quotaDetails() }
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .success(let details):
                    let name = details["name"] as? String ?? "?"
                    let quota = details["quota"] as? Int ?? 300_000
                    let used = details["used"] as? Int ?? 0
                    self.accountNameLabel.stringValue = name
                    self.avatarLabel.stringValue = String(name.uppercased().prefix(1))
                    self.usageLabel.stringValue = "云端额度 · 今日已用 \(used.formatted()) / \(quota.formatted()) tokens"
                case .failure(let error):
                    self.usageLabel.stringValue = error.localizedDescription
                }
            }
        }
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
        Theme.style(panel: panel, title: "Screen Q&A 账号")
        self.panel = panel

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        content.wantsLayer = true
        content.layer?.backgroundColor = Theme.bg.cgColor
        panel.contentView = content

        let header = HeaderCard(icon: "person.crop.circle.fill", title: "账号",
                                subtitle: "登录后可跨设备同步答题记录与用量")
        header.frame = NSRect(x: 20, y: height - 104, width: width - 40, height: 80)
        content.addSubview(header)

        buildSignedOut(in: content)
        buildSignedIn(in: content)

        let hint = Theme.label("没有账号？切到「注册」即可创建；密码只保存在本机钥匙串与服务器。",
                               size: 11, color: Theme.faint)
        hint.frame = NSRect(x: 24, y: 54, width: width - 48, height: 16)
        content.addSubview(hint)

        let closeButton = GradientButton(title: "关闭", style: .ghost, target: self,
                                         action: #selector(closePanel))
        closeButton.frame = NSRect(x: width - 110, y: 16, width: 86, height: 30)
        content.addSubview(closeButton)
    }

    private func buildSignedOut(in content: NSView) {
        let view = NSView(frame: NSRect(x: 20, y: 90, width: width - 40, height: 300))
        content.addSubview(view)
        signedOutView = view

        let card = CardView(colors: [Theme.card, Theme.cardHi])
        card.frame = NSRect(x: 0, y: 0, width: view.bounds.width, height: 300)
        view.addSubview(card)

        let modeCaption = Theme.caption("登录或注册")
        modeCaption.frame = NSRect(x: 16, y: 262, width: 200, height: 16)
        card.addSubview(modeCaption)

        modeControl = NSSegmentedControl(labels: ["登录", "注册"], trackingMode: .selectOne,
                                         target: self, action: #selector(modeChanged))
        modeControl.segmentStyle = .rounded
        modeControl.appearance = NSAppearance(named: .darkAqua)
        modeControl.font = Theme.font(11.5, .medium)
        modeControl.selectedSegment = 0
        modeControl.frame = NSRect(x: 16, y: 224, width: card.bounds.width - 32, height: 28)
        card.addSubview(modeControl)

        let nameCaption = Theme.caption("用户名")
        nameCaption.frame = NSRect(x: 16, y: 190, width: 200, height: 16)
        card.addSubview(nameCaption)
        nameField = Theme.textField("2–20 位，例如 wuyou")
        nameField.frame = NSRect(x: 16, y: 152, width: card.bounds.width - 32, height: 28)
        card.addSubview(nameField)

        let passwordCaption = Theme.caption("密码")
        passwordCaption.frame = NSRect(x: 16, y: 118, width: 200, height: 16)
        card.addSubview(passwordCaption)
        passwordField = Theme.textField("至少 6 位", secure: true) as? NSSecureTextField
        passwordField.frame = NSRect(x: 16, y: 80, width: card.bounds.width - 32, height: 28)
        card.addSubview(passwordField)

        submitButton = GradientButton(title: "登录", style: .primary, target: self,
                                      action: #selector(submit))
        submitButton.frame = NSRect(x: 16, y: 28, width: card.bounds.width - 32, height: 32)
        card.addSubview(submitButton)

        messageLabel = Theme.label("", size: 11, color: Theme.dim)
        messageLabel.frame = NSRect(x: 16, y: 8, width: card.bounds.width - 32, height: 16)
        card.addSubview(messageLabel)

        spinner = NSProgressIndicator(frame: NSRect(x: card.bounds.width - 40, y: 34, width: 16, height: 16))
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        card.addSubview(spinner)
    }

    private func buildSignedIn(in content: NSView) {
        let view = NSView(frame: NSRect(x: 20, y: 150, width: width - 40, height: 240))
        content.addSubview(view)
        signedInView = view

        let card = CardView(colors: [Theme.card, Theme.cardHi])
        card.frame = NSRect(x: 0, y: 0, width: view.bounds.width, height: 240)
        view.addSubview(card)

        let avatar = NSView(frame: NSRect(x: 16, y: 172, width: 52, height: 52))
        avatar.wantsLayer = true
        avatar.layer?.cornerRadius = 26
        avatar.layer?.backgroundColor = Theme.accent.withAlphaComponent(0.25).cgColor
        avatar.layer?.borderWidth = 1
        avatar.layer?.borderColor = Theme.accent.withAlphaComponent(0.55).cgColor
        card.addSubview(avatar)
        avatarLabel = Theme.label("W", size: 22, weight: .bold, color: Theme.text)
        avatarLabel.alignment = .center
        avatarLabel.frame = NSRect(x: 0, y: 13, width: 52, height: 26)
        avatar.addSubview(avatarLabel)

        accountNameLabel = Theme.label("", size: 16, weight: .bold, color: Theme.text)
        accountNameLabel.frame = NSRect(x: 80, y: 192, width: 320, height: 22)
        card.addSubview(accountNameLabel)

        let badge = PillView(text: "已登录", color: Theme.green)
        badge.frame = NSRect(x: 80, y: 166, width: 74, height: 22)
        card.addSubview(badge)

        usageLabel = Theme.label("", size: 12, color: Theme.dim)
        usageLabel.frame = NSRect(x: 16, y: 122, width: card.bounds.width - 32, height: 20)
        card.addSubview(usageLabel)

        let refreshButton = GradientButton(title: "刷新用量", style: .ghost, target: self,
                                           action: #selector(refreshUsage))
        refreshButton.frame = NSRect(x: 16, y: 68, width: 110, height: 30)
        card.addSubview(refreshButton)

        let signOutButton = GradientButton(title: "退出登录", style: .ghost, target: self,
                                           action: #selector(signOut))
        signOutButton.frame = NSRect(x: 134, y: 68, width: 100, height: 30)
        card.addSubview(signOutButton)

        let note = Theme.label("退出后回到本机匿名账号，答题记录不会丢失。", size: 11, color: Theme.faint)
        note.frame = NSRect(x: 16, y: 34, width: card.bounds.width - 32, height: 16)
        card.addSubview(note)
    }

    // MARK: - Actions

    @objc private func modeChanged() {
        submitButton.title = mode == .login ? "登录" : "创建账号"
        submitButton.attributedTitle = NSAttributedString(string: submitButton.title, attributes: [
            .foregroundColor: NSColor.white, .font: Theme.font(12.5, .semibold),
        ])
        messageLabel.stringValue = mode == .login
            ? "登录已有账号，跨设备同步记录。"
            : "创建一个新账号，注册后自动登录。"
        messageLabel.textColor = Theme.dim
    }

    @objc private func submit() {
        let name = nameField.stringValue
        let password = passwordField.stringValue
        messageLabel.stringValue = "正在连接服务器…"
        messageLabel.textColor = Theme.dim
        submitButton.isEnabled = false
        spinner.startAnimation(nil)
        let selectedMode = mode
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try CloudAccount.shared.signIn(mode: selectedMode,
                                                                 name: name, password: password) }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.spinner.stopAnimation(nil)
                self.submitButton.isEnabled = true
                switch result {
                case .success(let userName):
                    self.messageLabel.stringValue = "欢迎，\(userName)"
                    self.messageLabel.textColor = Theme.green
                    self.passwordField.stringValue = ""
                    self.refresh()
                case .failure(let error):
                    self.messageLabel.stringValue = error.localizedDescription
                    self.messageLabel.textColor = Theme.red
                }
            }
        }
    }

    @objc private func refreshUsage() {
        usageLabel.stringValue = "正在读取今日用量…"
        loadUsage()
    }

    @objc private func signOut() {
        CloudAccount.shared.signOut()
        messageLabel.stringValue = "已退出登录，回到本机匿名账号。"
        messageLabel.textColor = Theme.dim
        refresh()
    }

    @objc private func closePanel() {
        panel?.orderOut(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }
}
