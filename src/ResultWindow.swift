import AppKit

/// Floating result panel showing the recognized question, the answer, the confidence
/// level and the model's reasoning.
final class ResultWindowController {
    static let shared = ResultWindowController()

    private var panel: NSPanel?
    private var questionLabel: NSTextField?
    private var answerLabel: NSTextField?
    private var confidenceLabel: NSTextField?
    private var reasoningView: NSTextView?
    private var sourceLabel: NSTextField?
    private var currentAnswer: String = ""

    private let width: CGFloat = 580
    private let height: CGFloat = 500

    func show(question: String, result: AnswerResult) {
        DispatchQueue.main.async {
            self.buildIfNeeded()
            guard let panel = self.panel else { return }
            self.currentAnswer = result.answer
            self.questionLabel?.stringValue = Self.preview(question)
            self.answerLabel?.stringValue = result.answer.isEmpty ? "—" : result.answer
            var parts: [String] = []
            if !result.confidence.isEmpty { parts.append("置信度 \(result.confidence)") }
            if result.agreement > 0 { parts.append(String(format: "一致度 %.0f%%", result.agreement * 100)) }
            if result.elapsed > 0 { parts.append(String(format: "耗时 %.1fs", result.elapsed)) }
            self.confidenceLabel?.stringValue = parts.joined(separator: " · ")
            self.reasoningView?.string = result.reasoning
            self.sourceLabel?.stringValue = "来源：\(result.source)"
            panel.center()
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func showError(_ message: String) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = "答题失败"
            alert.informativeText = message
            alert.alertStyle = .warning
            alert.addButton(withTitle: "好")
            alert.runModal()
        }
    }

    // MARK: - UI

    private func buildIfNeeded() {
        guard panel == nil else { return }

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.title = "Screen Q&A"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        self.panel = panel

        guard let content = panel.contentView else { return }

        let question = NSTextField(wrappingLabelWithString: "")
        question.frame = NSRect(x: 18, y: height - 78, width: width - 36, height: 46)
        question.font = NSFont.systemFont(ofSize: 12)
        question.textColor = .secondaryLabelColor
        question.autoresizingMask = [.width, .minYMargin]
        content.addSubview(question)
        self.questionLabel = question

        let answer = NSTextField(labelWithString: "")
        answer.frame = NSRect(x: 18, y: height - 142, width: width - 36, height: 50)
        answer.font = NSFont.systemFont(ofSize: 34, weight: .bold)
        answer.lineBreakMode = .byTruncatingTail
        answer.autoresizingMask = [.width, .minYMargin]
        content.addSubview(answer)
        self.answerLabel = answer

        let confidence = NSTextField(labelWithString: "")
        confidence.frame = NSRect(x: 20, y: height - 172, width: width - 40, height: 18)
        confidence.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        confidence.textColor = .secondaryLabelColor
        confidence.autoresizingMask = [.width, .minYMargin]
        content.addSubview(confidence)
        self.confidenceLabel = confidence

        let scroll = NSScrollView(frame: NSRect(x: 18, y: 58, width: width - 36, height: height - 240))
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.drawsBackground = true

        let textView = NSTextView(frame: NSRect(origin: .zero, size: scroll.contentSize))
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.textContainer?.widthTracksTextView = true
        textView.drawsBackground = true
        scroll.documentView = textView
        content.addSubview(scroll)
        self.reasoningView = textView

        let source = NSTextField(labelWithString: "")
        source.frame = NSRect(x: 18, y: 36, width: width - 260, height: 16)
        source.font = NSFont.systemFont(ofSize: 11)
        source.textColor = .tertiaryLabelColor
        source.autoresizingMask = [.width, .maxYMargin]
        content.addSubview(source)
        self.sourceLabel = source

        let copyButton = NSButton(title: "复制答案", target: self, action: #selector(copyAnswer))
        copyButton.frame = NSRect(x: width - 194, y: 18, width: 90, height: 30)
        copyButton.bezelStyle = .rounded
        copyButton.autoresizingMask = [.minXMargin, .maxYMargin]
        content.addSubview(copyButton)

        let closeButton = NSButton(title: "关闭", target: self, action: #selector(closePanel))
        closeButton.frame = NSRect(x: width - 96, y: 18, width: 78, height: 30)
        closeButton.bezelStyle = .rounded
        closeButton.keyEquivalent = "\u{1b}"
        closeButton.autoresizingMask = [.minXMargin, .maxYMargin]
        content.addSubview(closeButton)
    }

    @objc private func copyAnswer() {
        guard !currentAnswer.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(currentAnswer, forType: .string)
    }

    @objc private func closePanel() {
        panel?.orderOut(nil)
    }

    private static func preview(_ text: String) -> String {
        let flattened = text
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if flattened.count <= 160 { return "题目：" + flattened }
        let end = flattened.index(flattened.startIndex, offsetBy: 160)
        return "题目：" + String(flattened[..<end]) + "…"
    }
}
