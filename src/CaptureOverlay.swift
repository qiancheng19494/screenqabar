import AppKit

/// Borderless full-screen window that can take key focus so Esc works.
final class SelectionWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Dimmed overlay view with drag-to-select.
final class SelectionView: NSView {
    var onSelect: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?

    private var startPoint: CGPoint?
    private var selectionRect: CGRect = .zero
    private let hint = "拖拽框选题目区域 · Esc 取消"

    override var acceptsFirstResponder: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func draw(_ dirtyRect: NSRect) {
        let dim = NSColor.black.withAlphaComponent(0.35)
        dim.setFill()
        if selectionRect.isEmpty {
            NSBezierPath(rect: bounds).fill()
        } else {
            let r = selectionRect
            NSBezierPath(rect: NSRect(x: bounds.minX, y: r.maxY, width: bounds.width, height: bounds.maxY - r.maxY)).fill()
            NSBezierPath(rect: NSRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: r.minY - bounds.minY)).fill()
            NSBezierPath(rect: NSRect(x: bounds.minX, y: r.minY, width: r.minX - bounds.minX, height: r.height)).fill()
            NSBezierPath(rect: NSRect(x: r.maxX, y: r.minY, width: bounds.maxX - r.maxX, height: r.height)).fill()

            let border = NSBezierPath(rect: r)
            border.lineWidth = 2
            NSColor.systemBlue.setStroke()
            border.stroke()

            let sizeText = "\(Int(r.width)) × \(Int(r.height))"
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
                .foregroundColor: NSColor.white
            ]
            let textSize = sizeText.size(withAttributes: attrs)
            let origin = CGPoint(x: min(r.maxX + 6, bounds.maxX - textSize.width - 6),
                                 y: min(r.maxY + 6, bounds.maxY - textSize.height - 6))
            sizeText.draw(at: origin, withAttributes: attrs)
        }

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white
        ]
        let hintSize = hint.size(withAttributes: attrs)
        let hintPoint = CGPoint(x: (bounds.width - hintSize.width) / 2,
                                y: bounds.height - hintSize.height - 48)
        hint.draw(at: hintPoint, withAttributes: attrs)
    }

    override func mouseDown(with event: NSEvent) {
        startPoint = convert(event.locationInWindow, from: nil)
        selectionRect = .zero
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = startPoint else { return }
        let current = convert(event.locationInWindow, from: nil)
        selectionRect = CGRect(x: min(start.x, current.x),
                               y: min(start.y, current.y),
                               width: abs(current.x - start.x),
                               height: abs(current.y - start.y))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let rect = selectionRect
        startPoint = nil
        if rect.width >= 8 && rect.height >= 8 {
            onSelect?(rect)
        } else {
            onCancel?()
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            onCancel?()
        } else {
            super.keyDown(with: event)
        }
    }
}

/// Shows the selection overlay on every screen and reports a rect in global
/// screen coordinates (origin = top-left of the main screen) suitable for screencapture -R.
final class CaptureOverlayController {
    private var windows: [SelectionWindow] = []

    var isActive: Bool { !windows.isEmpty }

    func begin(completion: @escaping (CGRect?) -> Void) {
        guard windows.isEmpty else { return }
        NSApp.activate(ignoringOtherApps: true)
        let mainMaxY = NSScreen.screens.first?.frame.maxY ?? 0

        for screen in NSScreen.screens {
            let window = SelectionWindow(contentRect: screen.frame,
                                         styleMask: .borderless,
                                         backing: .buffered,
                                         defer: false)
            window.level = .screenSaver
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

            let view = SelectionView(frame: CGRect(origin: .zero, size: screen.frame.size))
            let screenOrigin = screen.frame.origin

            view.onSelect = { [weak self] rectInView in
                guard let self = self else { return }
                let global = CGRect(x: screenOrigin.x + rectInView.origin.x,
                                    y: screenOrigin.y + rectInView.origin.y,
                                    width: rectInView.width,
                                    height: rectInView.height)
                // AppKit global coordinates are bottom-left based; screencapture -R expects
                // top-left of the main display, so flip vertically around the main screen's top edge.
                let flipped = CGRect(x: global.origin.x,
                                     y: mainMaxY - (global.origin.y + global.height),
                                     width: global.width,
                                     height: global.height)
                self.dismiss()
                completion(flipped)
            }
            view.onCancel = { [weak self] in
                self?.dismiss()
                completion(nil)
            }

            window.contentView = view
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(view)
            windows.append(window)
        }
    }

    func dismiss() {
        for window in windows { window.orderOut(nil) }
        windows.removeAll()
    }
}
