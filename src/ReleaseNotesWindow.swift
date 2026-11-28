import AppKit

/// Shows the GitHub release notes for a newly discovered version in the dark glass style.
final class ReleaseNotesWindowController: NSObject, NSWindowDelegate {
    static let shared = ReleaseNotesWindowController()

    private var panel: NSPanel?
    private var release: UpdateChecker.ReleaseInfo?

    private var titleLabel: NSTextField!
    private var subtitleLabel: NSTextField!
    private var notesView: NSTextView!
    private var openButton: GradientButton!

    private let width: CGFloat = 640
    private let height: CGFloat = 560

    func show(_ release: UpdateChecker.ReleaseInfo) {
        self.release = release
        if panel == nil { build() }
        refresh()
        Theme.center(panel)
        panel?.makeKeyAndOrderFront(nil)
        panel?.makeFirstResponder(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - UI

    private func build() {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                            styleMask: [.titled, .closable, .resizable],
                            backing: .buffered,
                            defer: false)
        panel.minSize = NSSize(width: 520, height: 420)
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.level = .floating
        Theme.style(panel: panel, title: "Screen Q&A 发布说明")
        self.panel = panel

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        content.wantsLayer = true
        content.layer?.backgroundColor = Theme.bg.cgColor
        content.autoresizingMask = [.width, .height]
        panel.contentView = content

        let header = HeaderCard(icon: "sparkles", title: "新版本",
                                subtitle: "以下是 GitHub Releases 上的更新说明")
        header.frame = NSRect(x: 20, y: height - 104, width: width - 40, height: 80)
        header.autoresizingMask = [.width, .minYMargin]
        content.addSubview(header)
        titleLabel = header.titleLabel
        subtitleLabel = header.subtitleLabel

        let card = CardView(colors: [Theme.card, Theme.cardHi])
        card.frame = NSRect(x: 20, y: 70, width: width - 40, height: height - 194)
        card.autoresizingMask = [.width, .height]
        content.addSubview(card)

        let scrollView = NSScrollView(frame: NSRect(x: 12, y: 12, width: card.bounds.width - 24,
                                                    height: card.bounds.height - 24))
        scrollView.autoresizingMask = [.width, .height]
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        card.addSubview(scrollView)

        let textView = NSTextView(frame: NSRect(origin: .zero, size: scrollView.contentSize))
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textColor = Theme.text
        textView.font = Theme.mono(12)
        textView.textContainerInset = NSSize(width: 10, height: 10)
        textView.isRichText = false
        textView.minSize = NSSize(width: 0, height: scrollView.contentSize.height)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.textContainer?.containerSize = NSSize(width: scrollView.contentSize.width,
                                                       height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        scrollView.documentView = textView
        notesView = textView

        let openButton = GradientButton(title: "前往下载页面", style: .primary, target: self,
                                        action: #selector(openReleasePage))
        openButton.frame = NSRect(x: width - 316, y: 20, width: 140, height: 32)
        openButton.autoresizingMask = [.minXMargin, .maxYMargin]
        content.addSubview(openButton)
        self.openButton = openButton

        let closeButton = GradientButton(title: "关闭", style: .ghost, target: self,
                                         action: #selector(closePanel))
        closeButton.frame = NSRect(x: width - 160, y: 20, width: 88, height: 32)
        closeButton.autoresizingMask = [.minXMargin, .maxYMargin]
        content.addSubview(closeButton)
    }

    private func refresh() {
        guard let release = release else { return }
        titleLabel?.stringValue = "新版本 \(release.version)"
        subtitleLabel?.stringValue = "更新说明来自 GitHub Releases · 安装后自动重启 App"
        let raw = release.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = raw.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            if line.hasPrefix("## ") { return String(line.dropFirst(3)) }
            if line.hasPrefix("# ") { return String(line.dropFirst(2)) }
            return String(line)
        }.joined(separator: "\n")
        notesView?.string = text.isEmpty ? "这个版本没有填写发布说明。\n\n可以点「前往下载页面」查看 GitHub 上的 Release。" : text
        openButton?.isHidden = (release.pageURL == nil)
    }

    @objc private func openReleasePage() {
        if let page = release?.pageURL { NSWorkspace.shared.open(page) }
    }

    @objc private func closePanel() {
        panel?.orderOut(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }
}
