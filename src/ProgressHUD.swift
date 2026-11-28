import AppKit

/// Small floating dark HUD with a spinner and a status line.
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
            Theme.center(self.panel)
            self.panel?.orderFrontRegardless()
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

        let width: CGFloat = 330
        let height: CGFloat = 124
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.backgroundColor = Theme.bg
        panel.isOpaque = true
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        self.panel = panel

        guard let content = panel.contentView else { return }
        content.wantsLayer = true
        content.layer?.backgroundColor = Theme.bg.cgColor
        content.layer?.cornerRadius = 16
        content.layer?.masksToBounds = true
        content.layer?.borderWidth = 1
        content.layer?.borderColor = Theme.line.cgColor

        // subtle gradient wash
        let gradient = CAGradientLayer()
        gradient.frame = NSRect(x: 0, y: 0, width: width, height: height)
        gradient.colors = [
            Theme.accent.withAlphaComponent(0.18).cgColor,
            Theme.violet.withAlphaComponent(0.08).cgColor,
            NSColor.clear.cgColor,
        ]
        gradient.locations = [0, 0.6, 1]
        gradient.startPoint = CGPoint(x: 0, y: 1)
        gradient.endPoint = CGPoint(x: 1, y: 0)
        content.layer?.insertSublayer(gradient, at: 0)

        let iconBox = NSView(frame: NSRect(x: 20, y: 28, width: 40, height: 40))
        iconBox.wantsLayer = true
        iconBox.layer?.cornerRadius = 11
        iconBox.layer?.backgroundColor = Theme.accent.withAlphaComponent(0.22).cgColor
        iconBox.layer?.borderWidth = 1
        iconBox.layer?.borderColor = Theme.accent.withAlphaComponent(0.5).cgColor
        content.addSubview(iconBox)

        let spinner = NSProgressIndicator(frame: NSRect(x: 10, y: 10, width: 20, height: 20))
        spinner.style = .spinning
        spinner.controlSize = .small
        iconBox.addSubview(spinner)
        self.spinner = spinner

        let title = Theme.label("Screen Q&A", size: 10.5, weight: .semibold, color: Theme.faint)
        title.frame = NSRect(x: 74, y: 78, width: 230, height: 14)
        content.addSubview(title)

        let label = Theme.label("", size: 13, weight: .medium, color: Theme.text)
        label.frame = NSRect(x: 74, y: 42, width: 230, height: 20)
        content.addSubview(label)
        self.label = label
    }
}
