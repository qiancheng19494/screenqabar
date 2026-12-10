import AppKit
import Carbon.HIToolbox

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var hotKeyRef: EventHotKeyRef?
    private var hotKeyHandler: EventHandlerRef?
    private let overlay = CaptureOverlayController()
    private var licenseInfoItem: NSMenuItem?
    private var accountInfoItem: NSMenuItem?
    private var updateMenuItem: NSMenuItem?
    private var updateTimer: Timer?
    private var autoMenuItem: NSMenuItem?

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        registerHotKey()
        appLog("launched; screenRecordingPermission=\(CGPreflightScreenCaptureAccess())")
        requestScreenRecordingPermissionIfNeeded()

        ResultWindowController.shared.onNextQuestion = { [weak self] in self?.captureAndAnswer() }
        AutoSolver.shared.onStatus = { [weak self] message in
            self?.statusItem?.button?.toolTip = "Screen Q&A · \(message)"
        }
        if AutoSolver.shared.isEnabled { AutoSolver.shared.start() }
        LicenseWindowController.shared.onStatusChange = { [weak self] in self?.refreshLicenseMenu() }
        refreshLicenseMenu()
        AccountWindowController.shared.onStatusChange = { [weak self] in
            self?.refreshAccountMenu()
            self?.refreshAccountQuota()
        }
        refreshAccountMenu()
        refreshAccountQuota()
        DashboardWindowController.shared.onCapture = { [weak self] in self?.captureAndAnswer() }
        DashboardWindowController.shared.onClipboard = { [weak self] in self?.answerFromClipboard() }
        DashboardWindowController.shared.show()
        NotificationCenter.default.addObserver(forName: .sqaCheckUpdate, object: nil, queue: .main) { [weak self] _ in
            self?.checkForUpdates()
        }
        scheduleAutoUpdateChecks()
        let license = LicenseManager.shared.status()
        appLog("license: \(license.summary)")
        if !license.isUsable {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                LicenseWindowController.shared.show()
            }
        }
        refreshOwnerLicense(wasBlocked: !license.isUsable)
    }

    private func appLog(_ message: String) {
        let formatter = ISO8601DateFormatter()
        let line = "[\(formatter.string(from: Date()))] \(message)\n"
        let path = "/tmp/screenqabar.log"
        if let data = line.data(using: .utf8) {
            if let handle = FileHandle(forWritingAtPath: path) {
                handle.seekToEndOfFile()
                handle.write(data)
                handle.closeFile()
            } else {
                try? data.write(to: URL(fileURLWithPath: path))
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        updateTimer?.invalidate()
        AutoSolver.shared.stop()
        if let hotKeyRef = hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let hotKeyHandler = hotKeyHandler { RemoveEventHandler(hotKeyHandler) }
    }

    // MARK: - Menu bar

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "Screen Q&A")
            image?.isTemplate = true
            button.image = image
            button.imagePosition = .imageLeading
            button.title = " Q&A"
            button.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
            button.toolTip = "Screen Q&A · ⌃⌥Q 截屏答题"
        }

        let menu = NSMenu()
        menu.addItem(menuItem("主界面…", action: #selector(openDashboard), key: "0", modifiers: [.command]))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(menuItem("截屏答题", action: #selector(captureAndAnswer), key: "q", modifiers: [.control, .option]))
        let auto = menuItem("自动答题（全自动）", action: #selector(toggleAutoSolver), key: "", modifiers: [])
        auto.state = AutoSolver.shared.isEnabled ? .on : .off
        autoMenuItem = auto
        menu.addItem(auto)
        menu.addItem(menuItem("Pearson 全自动（WebJS 实验）", action: #selector(runPearsonAuto), key: "", modifiers: []))
        menu.addItem(menuItem("用剪贴板内容答题", action: #selector(answerFromClipboard), key: "", modifiers: []))
        menu.addItem(NSMenuItem.separator())
        let licenseInfo = menuItem("授权状态：加载中…", action: #selector(openLicense), key: "", modifiers: [])
        licenseInfo.isEnabled = true
        menu.addItem(licenseInfo)
        menu.addItem(menuItem("授权…", action: #selector(openLicense), key: "", modifiers: []))
        menu.addItem(NSMenuItem.separator())
        let accountInfo = menuItem("账号：本机匿名", action: #selector(openAccount), key: "", modifiers: [])
        accountInfoItem = accountInfo
        menu.addItem(accountInfo)
        menu.addItem(menuItem("答题历史…", action: #selector(openHistory), key: "", modifiers: []))
        licenseInfoItem = licenseInfo
        menu.addItem(NSMenuItem.separator())
        menu.addItem(menuItem("设置…", action: #selector(openSettings), key: ",", modifiers: [.command]))
        menu.addItem(menuItem("测试连接", action: #selector(testConnection), key: "", modifiers: []))
        let checkUpdate = menuItem("检查更新…", action: #selector(checkForUpdates), key: "", modifiers: [])
        updateMenuItem = checkUpdate
        menu.addItem(checkUpdate)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(menuItem("屏幕录制权限…", action: #selector(openScreenRecordingSettings), key: "", modifiers: []))
        menu.addItem(menuItem("关于 Screen Q&A", action: #selector(showAbout), key: "", modifiers: []))
        menu.addItem(menuItem("退出", action: #selector(quit), key: "", modifiers: []))
        item.menu = menu
        statusItem = item
    }

    private func menuItem(_ title: String, action: Selector, key: String, modifiers: NSEvent.ModifierFlags) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        if !modifiers.isEmpty { item.keyEquivalentModifierMask = modifiers }
        return item
    }

    // MARK: - Pearson WebJS autopilot

    @objc private func runPearsonAuto() {
        let fm = FileManager.default
        let candidates = [Bundle.main.path(forResource: "pearson_auto", ofType: "py"),
                          NSHomeDirectory() + "/Documents/deepseek-harness/default-workspace/screenqabar/scripts/pearson_auto.py"]
        guard let script = candidates.compactMap({ $0 }).first(where: { fm.fileExists(atPath: $0) }) else {
            notify("找不到 pearson_auto.py")
            return
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = ["python3", script]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        p.terminationHandler = { _ in
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let out = String(data: data, encoding: .utf8) ?? ""
            DispatchQueue.main.async { self.notify("Pearson 全自动结束\n\n" + String(out.suffix(500))) }
        }
        do {
            try p.run()
        } catch {
            notify("启动失败：\(error.localizedDescription)")
        }
    }

    private func notify(_ msg: String) {
        let a = NSAlert()
        a.messageText = "Screen Q&A"
        a.informativeText = msg
        a.addButton(withTitle: "好")
        a.runModal()
    }

    // MARK: - Global hotkey ⌃⌥Q

    private func registerHotKey() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        let selfPointer = Unmanaged.passUnretained(self).toOpaque()

        let handler: EventHandlerUPP = { _, _, userData -> OSStatus in
            guard let userData = userData else { return OSStatus(eventNotHandledErr) }
            let delegate = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { delegate.captureAndAnswer() }
            return noErr
        }

        InstallEventHandler(GetApplicationEventTarget(), handler, 1, &eventType, selfPointer, &hotKeyHandler)

        let hotKeyID = EventHotKeyID(signature: OSType(0x5351_4142), id: 1) // 'SQAB'
        RegisterEventHotKey(UInt32(kVK_ANSI_Q),
                            UInt32(controlKey | optionKey),
                            hotKeyID,
                            GetApplicationEventTarget(),
                            0,
                            &hotKeyRef)
    }

    // MARK: - Actions

    @objc func captureAndAnswer() {
        guard !overlay.isActive else { return }
        guard ensureLicense() else { return }
        guard ensureScreenRecordingPermission() else { return }
        NSApp.activate(ignoringOtherApps: true)
        overlay.begin { [weak self] region in
            guard let self = self else { return }
            guard let region = region else { return }
            DispatchQueue.main.async { self.runRegionFlow(region: region) }
        }
    }

    @objc func toggleAutoSolver() {
        let enable = !AutoSolver.shared.isEnabled
        AutoSolver.shared.setEnabled(enable)
        autoMenuItem?.state = enable ? .on : .off
        DashboardWindowController.shared.refresh()
        appLog("auto: enabled=\(enable)")
        guard enable else { return }
        _ = ensureScreenRecordingPermission()
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)
        appLog("auto: accessibility=\(trusted)")
        if !trusted {
            showAlert(title: "还需要「辅助功能」权限",
                      message: "自动填入和提交需要辅助功能权限：系统设置 → 隐私与安全性 → 辅助功能，把 Screen QABar 打开，然后回菜单重新开启自动答题。")
        }
    }

    @objc func answerFromClipboard() {
        guard ensureLicense() else { return }
        let text = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else {
            showAlert(title: "剪贴板为空", message: "先复制题目文字，再选择「用剪贴板内容答题」。")
            return
        }
        ProgressHUD.shared.show("正在作答…")
        AnswerClient.shared.answer(question: text) { [weak self] result in
            DispatchQueue.main.async {
                ProgressHUD.shared.hide()
                switch result {
                case .success(let answer):
                    self?.copyAnswerIfNeeded(answer)
                    DashboardWindowController.shared.update(question: text, result: answer)
                    ResultWindowController.shared.show(question: text, result: answer)
                case .failure(let error):
                    self?.showAlert(title: "答题失败", message: error.localizedDescription)
                }
            }
        }
    }

    @objc func openDashboard() {
        DashboardWindowController.shared.show()
    }

    @objc func openAccount() {
        AccountWindowController.shared.show()
    }

    @objc func openHistory() {
        HistoryWindowController.shared.show()
    }

    @objc func openSettings() {
        SettingsWindowController.shared.show()
    }

    @objc func testConnection() {
        ProgressHUD.shared.show("正在测试连接…")
        AnswerClient.shared.testCurrentBackend { [weak self] result in
            DispatchQueue.main.async {
                ProgressHUD.shared.hide()
                let backend = SettingsStore.shared.backend
                switch result {
                case .success(let info):
                    self?.showAlert(title: "连接正常",
                                    message: "\(info)\n\n当前答题方式：\(backend.title)")
                case .failure(let error):
                    self?.showAlert(title: "连接失败",
                                    message: "\(error.localizedDescription)\n\n当前答题方式：\(backend.title)")
                }
            }
        }
    }

    @objc func checkForUpdates() {
        performUpdateCheck(interactive: true)
    }

    /// Checks for a new release at most once a day in the background (when enabled in Settings).
    private func scheduleAutoUpdateChecks() {
        runAutoUpdateCheckIfDue()
        updateTimer = Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in
            self?.runAutoUpdateCheckIfDue()
        }
    }

    private func runAutoUpdateCheckIfDue() {
        guard UpdateChecker.autoCheckEnabled else { return }
        let last = UserDefaults.standard.object(forKey: "lastUpdateCheck") as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) >= 24 * 3600 else { return }
        performUpdateCheck(interactive: false)
    }

    private func performUpdateCheck(interactive: Bool) {
        UserDefaults.standard.set(Date(), forKey: "lastUpdateCheck")
        UpdateChecker.checkForUpdate { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure(let error):
                if interactive {
                    self.showAlert(title: "检查更新失败", message: error.localizedDescription)
                }
            case .success(nil):
                if interactive {
                    self.showAlert(title: "已是最新版本",
                                   message: "当前版本 \(UpdateChecker.currentVersion) 已是最新。")
                }
            case .success(let release?):
                self.updateMenuItem?.title = "检查更新…（\(release.version) 可用）"
                if !interactive {
                    let notified = UserDefaults.standard.string(forKey: "lastNotifiedVersion") ?? ""
                    guard notified != release.version else { return }
                    UserDefaults.standard.set(release.version, forKey: "lastNotifiedVersion")
                }
                self.offerUpdate(release)
            }
        }
    }

    /// Copies the final answer to the clipboard when auto-copy is enabled.
    private func copyAnswerIfNeeded(_ answer: AnswerResult) {
        guard SettingsStore.shared.autoCopy, !answer.answer.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(answer.answer, forType: .string)
    }

    private func offerUpdate(_ release: UpdateChecker.ReleaseInfo) {
        let alert = NSAlert()
        alert.messageText = "发现新版本 \(release.version)"
        alert.informativeText = "当前版本 \(UpdateChecker.currentVersion)。\n\n可以直接下载并安装：App 会替换「应用程序」里的旧版本并自动重启。也可以去 Release 页面手动下载。"
        alert.addButton(withTitle: "下载并安装")
        alert.addButton(withTitle: "查看发布说明")
        alert.addButton(withTitle: "稍后")
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            guard let dmg = release.dmgURL else {
                if let page = release.pageURL { NSWorkspace.shared.open(page) }
                return
            }
            ProgressHUD.shared.show("准备更新…")
            UpdateChecker.install(dmg: dmg, expectedVersion: release.version, relaunch: true,
                                  status: { text in ProgressHUD.shared.update(text) }) { [weak self] result in
                ProgressHUD.shared.hide()
                if case .failure(let error) = result {
                    self?.showAlert(title: "更新失败", message: error.localizedDescription)
                }
            }
        } else if response == .alertSecondButtonReturn {
            ReleaseNotesWindowController.shared.show(release)
        }
    }

    @objc func showAbout() {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.9.0"
        showAlert(title: "Screen Q&A \(version)",
                  message: "菜单栏截屏答题工具：⌃⌥Q 框选题目 → 屏幕 OCR → DeepSeek 多采样投票作答。\n\nOCR 使用 Apple Vision（本机，不上传图片）。默认答题方式为「云端额度」：App 自动创建一个与本机绑定的匿名账号，经 q.wuyolo.com 的代理调用 DeepSeek，无需 DSH、无需自己的 API Key，每日有免费额度；也可在「设置」里改用 DSH 本地桥或自己的 API Key。\n\n题目文本会发送到 DeepSeek 模型服务用于作答。\n\n授权：一机一码，首次打开享 7 天试用，可在菜单栏「授权…」中查看机器码并激活。菜单栏「账号…」可登录服务器账号（答题记录跨设备同步），「答题历史…」查看最近 50 条云端记录（支持搜索与导出 CSV）。每次更新后可在「检查更新…」里下载安装，默认每天自动检查一次新版本。提示词与答案仅在本机与 DeepSeek 服务之间传输。")
    }

    @objc func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - License

    @objc func openLicense() {
        LicenseWindowController.shared.show()
    }

    /// Signed-in owner/admin accounts get a server-signed ticket, so the gate never blocks them.
    private func refreshOwnerLicense(wasBlocked: Bool) {
        guard CloudAccount.shared.currentUserName != nil else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let machine = LicenseManager.shared.machineCode
            guard let ticket = try? CloudAccount.shared.ownerTicket(machine: machine) else { return }
            guard LicenseManager.shared.adoptOwnerTicket(ticket, machine: machine) else { return }
            DispatchQueue.main.async {
                self?.refreshLicenseMenu()
                if wasBlocked { LicenseWindowController.shared.hide() }
            }
        }
    }

    private func refreshLicenseMenu() {
        let status = LicenseManager.shared.status()
        licenseInfoItem?.title = "授权状态：" + status.summary
    }

    private func refreshAccountMenu() {
        if let name = CloudAccount.shared.currentUserName {
            accountInfoItem?.title = "账号：\(name)"
        } else {
            accountInfoItem?.title = "账号：本机匿名（未登录）"
        }
    }

    /// Fills in today's cloud usage next to the account entry, if the server answers.
    /// Only runs for signed-in accounts: the anonymous token lives in the Keychain and
    /// reading it during launch could show a system Keychain prompt on every re-sign.
    private func refreshAccountQuota() {
        guard CloudAccount.shared.currentUserName != nil else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let details = try? CloudAccount.shared.quotaDetails(),
                  let name = details["name"] as? String else { return }
            let used = details["used"] as? Int ?? 0
            let quota = details["quota"] as? Int ?? 0
            DispatchQueue.main.async {
                guard let self = self, CloudAccount.shared.currentUserName != nil else { return }
                self.accountInfoItem?.title = "账号：\(name) · 今日 \(used)/\(quota)"
            }
        }
    }

    /// Gate for every answering entry point: trial or a valid license is required.
    @discardableResult
    private func ensureLicense() -> Bool {
        let status = LicenseManager.shared.status()
        if status.isUsable {
            refreshLicenseMenu()
            return true
        }
        ProgressHUD.shared.hide()
        LicenseWindowController.shared.show()
        let alert = NSAlert()
        alert.messageText = "需要授权"
        alert.informativeText = status.summary + "\n\n在「授权」窗口中复制机器码并填写授权码，激活后即可继续使用。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "好")
        alert.runModal()
        return false
    }

    // MARK: - Screen recording permission

    private func requestScreenRecordingPermissionIfNeeded() {
        if CGPreflightScreenCaptureAccess() { return }
        // Shows the system prompt on first launch; later calls only return the current state.
        _ = CGRequestScreenCaptureAccess()
    }

    @discardableResult
    private func ensureScreenRecordingPermission() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        _ = CGRequestScreenCaptureAccess()
        let alert = NSAlert()
        alert.messageText = "需要「屏幕录制」权限"
        alert.informativeText = "Screen Q&A 用系统截图读取屏幕上的题目。请在「系统设置 → 隐私与安全性 → 屏幕录制」中勾选 Screen QABar，然后重新启动 App。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            openScreenRecordingSettings()
        }
        return false
    }

    @objc func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Flow

    private func runRegionFlow(region: CGRect) {
        ProgressHUD.shared.show("正在截屏…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let path = ScreenCapture.temporaryPath()
            do {
                try ScreenCapture.capture(region: region, to: path)
                DispatchQueue.main.async { ProgressHUD.shared.update("正在识别文字…") }
                let text = try ScreenOCR.recognize(imageAt: path)
                try? FileManager.default.removeItem(atPath: path)

                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw OCRFailure.emptyResult
                }
                DispatchQueue.main.async { ProgressHUD.shared.update("正在作答…") }
                AnswerClient.shared.answer(question: text) { result in
                    DispatchQueue.main.async {
                        ProgressHUD.shared.hide()
                        switch result {
                        case .success(let answer):
                            self.copyAnswerIfNeeded(answer)
                            DashboardWindowController.shared.update(question: text, result: answer)
                            ResultWindowController.shared.show(question: text, result: answer)
                        case .failure(let error):
                            self.showAlert(title: "答题失败", message: error.localizedDescription)
                        }
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    ProgressHUD.shared.hide()
                    self.showAlert(title: "处理失败", message: error.localizedDescription)
                }
            }
        }
    }

    private func showAlert(title: String, message: String) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = message
            alert.alertStyle = .informational
            alert.addButton(withTitle: "好")
            alert.runModal()
        }
    }
}
