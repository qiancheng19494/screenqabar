import AppKit

/// Small floating HUD with a spinner and a status line.
final class ProgressHUD {
    static let shared = ProgressHUD()

    private var panel: NSPanel?
    private var label: NSTextField?
    private var spinner: NSProgressIndicator?

    func show(_ text: String) {
        DispatchQueue.main.async {
            self.buildIfNeeded()
            self.label?.stringValue = text
            self.spinner?.startAnimation(nil)
            self.panel?.center()
            self.panel?.orderFrontRegardless()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func update(_ text: String) {
        DispatchQueue.main.async { self.label?.stringValue = text }
    }

    func hide() {
        DispatchQueue.main.async {
            self.spinner?.stopAnimation(nil)
            self.panel?.orderOut(nil)
        }
    }

    private func buildIfNeeded() {
        guard panel == nil else { return }

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 118),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.backgroundColor = .windowBackgroundColor
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        self.panel = panel

        guard let content = panel.contentView else { return }
        content.wantsLayer = true
        content.layer?.cornerRadius = 14
        content.layer?.masksToBounds = true

        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.frame = NSRect(x: 24, y: 46, width: 24, height: 24)
        spinner.controlSize = .regular
        content.addSubview(spinner)
        self.spinner = spinner

        let title = NSTextField(labelWithString: "Screen Q&A")
        title.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        title.textColor = .secondaryLabelColor
        title.frame = NSRect(x: 58, y: 74, width: 240, height: 16)
        content.addSubview(title)

        let label = NSTextField(labelWithString: "")
        label.font = NSFont.systemFont(ofSize: 13)
        label.lineBreakMode = .byTruncatingTail
        label.frame = NSRect(x: 58, y: 40, width: 240, height: 20)
        content.addSubview(label)
        self.label = label
    }
}
