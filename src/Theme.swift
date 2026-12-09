import AppKit

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255
        let g = CGFloat((hex >> 8) & 0xFF) / 255
        let b = CGFloat(hex & 0xFF) / 255
        self.init(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}

/// Shared dark "glass" design tokens, matching the web login card style.
enum Theme {
    static let bg = NSColor(hex: 0x0B0F16)
    static let bgSoft = NSColor(hex: 0x0E1520)
    static let card = NSColor(hex: 0x121A26)
    static let cardHi = NSColor(hex: 0x182232)
    static let line = NSColor(hex: 0x253246)
    static let text = NSColor(hex: 0xEAF1FB)
    static let dim = NSColor(hex: 0x8B97A9)
    static let faint = NSColor(hex: 0x5F6E82)
    static let accent = NSColor(hex: 0x4D9DFF)
    static let accentDeep = NSColor(hex: 0x2F7DF6)
    static let violet = NSColor(hex: 0x7C6BFF)
    static let green = NSColor(hex: 0x35C98B)
    static let orange = NSColor(hex: 0xF5A94B)
    static let red = NSColor(hex: 0xFF6B6B)

    static func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        .systemFont(ofSize: size, weight: weight)
    }

    static func mono(_ size: CGFloat, _ weight: NSFont.Weight = .medium) -> NSFont {
        .monospacedSystemFont(ofSize: size, weight: weight)
    }

    /// Dark title bar + app background for a titled panel.
    static func style(panel: NSPanel, title: String) {
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.title = title
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.backgroundColor = bg
        panel.isOpaque = true
    }

    /// Centers a window on the main screen using its final frame size.
    static func center(_ window: NSWindow?) {
        guard let window = window, let screen = NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        let size = window.frame.size
        window.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2,
                                      y: visible.midY - size.height / 2))
    }

    static func textField(_ placeholder: String = "", mono: Bool = false,
                          secure: Bool = false) -> NSTextField {
        let field: NSTextField = secure ? NSSecureTextField() : NSTextField()
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.drawsBackground = true
        field.backgroundColor = bgSoft
        field.textColor = text
        field.font = mono ? Theme.mono(13, .medium) : Theme.font(13)
        field.focusRingType = .none
        field.placeholderAttributedString = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: Theme.faint, .font: field.font as Any]
        )
        return field
    }

    static func label(_ text: String, size: CGFloat = 12, weight: NSFont.Weight = .regular,
                      color: NSColor = Theme.text) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = Theme.font(size, weight)
        label.textColor = color
        label.lineBreakMode = .byTruncatingTail
        return label
    }

    /// A soft label, used for field captions.
    static func caption(_ text: String) -> NSTextField {
        label(text, size: 11, weight: .medium, color: dim)
    }
}

/// Rounded card with a subtle vertical gradient and hairline border.
final class CardView: NSView {
    private let gradient = CAGradientLayer()

    init(colors: [NSColor] = [Theme.card, Theme.card], radius: CGFloat = 14,
         border: NSColor = Theme.line) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.borderWidth = 1
        gradient.startPoint = CGPoint(x: 0.5, y: 1)
        gradient.endPoint = CGPoint(x: 0.5, y: 0)
        gradient.cornerRadius = radius
        layer?.insertSublayer(gradient, at: 0)
        layer?.cornerRadius = radius
        layer?.borderColor = border.cgColor
        gradient.colors = colors.map { $0.cgColor }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        gradient.frame = bounds
        gradient.cornerRadius = layer?.cornerRadius ?? 0
    }
}

/// Filled gradient primary button / ghost secondary button.
final class GradientButton: NSButton {
    enum Style { case primary, ghost }

    private let style: Style
    private let gradient = CAGradientLayer()

    init(title: String, style: Style = .primary, target: AnyObject? = nil, action: Selector?) {
        self.style = style
        super.init(frame: .zero)
        self.title = title
        self.target = target
        self.action = action
        isBordered = false
        bezelStyle = .recessed
        focusRingType = .none
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.masksToBounds = true
        if style == .primary {
            gradient.colors = [Theme.accent.cgColor, Theme.accentDeep.cgColor]
            gradient.startPoint = CGPoint(x: 0, y: 0.5)
            gradient.endPoint = CGPoint(x: 1, y: 0.5)
            layer?.insertSublayer(gradient, at: 0)
        } else {
            layer?.backgroundColor = Theme.cardHi.cgColor
            layer?.borderWidth = 1
            layer?.borderColor = Theme.line.cgColor
        }
        attributedTitle = NSAttributedString(string: title, attributes: [
            .foregroundColor: style == .primary ? NSColor.white : Theme.text,
            .font: Theme.font(12.5, .semibold),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        gradient.frame = bounds
    }
}

/// Small colored status pill (e.g. "试用中 · 剩 7 天").
final class PillView: NSView {
    private let label = NSTextField(labelWithString: "")

    init(text: String = "", color: NSColor = Theme.accent) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 9
        layer?.borderWidth = 1
        label.isEditable = false
        label.isBordered = false
        label.drawsBackground = false
        label.font = Theme.font(11, .semibold)
        label.alignment = .center
        addSubview(label)
        set(text: text, color: color)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        let size = label.intrinsicContentSize
        return NSSize(width: size.width + 22, height: 20)
    }

    func set(text: String, color: NSColor) {
        label.stringValue = text
        label.textColor = color
        layer?.backgroundColor = color.withAlphaComponent(0.14).cgColor
        layer?.borderColor = color.withAlphaComponent(0.45).cgColor
        needsLayout = true
    }

    override func layout() {
        super.layout()
        label.frame = bounds.insetBy(dx: 0, dy: 2)
    }
}

/// Gradient header strip used at the top of each panel.
final class HeaderCard: NSView {
    private let gradient = CAGradientLayer()
    private let iconBox = NSView()

    init(icon: String, title: String, subtitle: String) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.masksToBounds = true
        gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 1)
        gradient.colors = [
            Theme.accent.withAlphaComponent(0.30).cgColor,
            Theme.violet.withAlphaComponent(0.16).cgColor,
            Theme.card.cgColor,
        ]
        gradient.locations = [0, 0.55, 1]
        layer?.insertSublayer(gradient, at: 0)
        layer?.borderWidth = 1
        layer?.borderColor = Theme.line.cgColor

        iconBox.wantsLayer = true
        iconBox.layer?.cornerRadius = 11
        iconBox.layer?.backgroundColor = Theme.accent.withAlphaComponent(0.22).cgColor
        iconBox.layer?.borderWidth = 1
        iconBox.layer?.borderColor = Theme.accent.withAlphaComponent(0.5).cgColor
        addSubview(iconBox)

        let image = NSImageView()
        image.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
        image.contentTintColor = Theme.text
        image.imageScaling = .scaleProportionallyUpOrDown
        iconBox.addSubview(image)

        let titleLabel = Theme.label(title, size: 16, weight: .bold)
        addSubview(titleLabel)
        let subtitleLabel = Theme.label(subtitle, size: 11.5, color: Theme.dim)
        addSubview(subtitleLabel)

        self.titleLabel = titleLabel
        self.subtitleLabel = subtitleLabel
        self.iconView = image
    }

    required init?(coder: NSCoder) { fatalError() }

    private(set) var titleLabel: NSTextField!
    private(set) var subtitleLabel: NSTextField!
    private var iconView: NSImageView!

    override func layout() {
        super.layout()
        gradient.frame = bounds
        iconBox.frame = NSRect(x: 16, y: bounds.height - 52, width: 40, height: 40)
        iconView.frame = NSRect(x: 10, y: 10, width: 20, height: 20)
        let textX = iconBox.frame.maxX + 12
        titleLabel.frame = NSRect(x: textX, y: bounds.height - 34, width: bounds.width - textX - 16, height: 20)
        subtitleLabel.frame = NSRect(x: textX, y: bounds.height - 52, width: bounds.width - textX - 16, height: 16)
    }
}
