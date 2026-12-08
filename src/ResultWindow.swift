import AppKit

/// Floating answer panel: big answer, confidence metadata and the model reasoning.
final class ResultWindowController: NSObject, NSWindowDelegate {
    static let shared = ResultWindowController()

    private var panel: NSPanel?
    private var questionLabel: NSTextField?
    private var answerLabel: NSTextField?
    private var confidencePill: PillView?
    private var metaLabel: NSTextField?
    private var reasoningView: NSTextView?
    private var sourceLabel: NSTextField?
    private var currentAnswer: String = ""
    private var currentQuestion: String = ""
    /// Called after the panel closes when the user wants to solve another question.
    var onNextQuestion: (() -> Void)?

    private let width: CGFloat = 620
    private let height: CGFloat = 580

    func show(question: String, result: AnswerResult) {
        if panel == nil { build() }
        currentQuestion = question
        questionLabel?.stringValue = question.isEmpty ? "（未提供题目）" : question
        answerLabel?.stringValue = result.answer.isEmpty ? "—" : result.answer
        currentAnswer = result.answer
        sourceLabel?.stringValue = result.source
        reasoningView?.string = result.reasoning.isEmpty ? "（无额外推理）" : result.reasoning
        reasoningView?.scrollToBeginningOfDocument(nil)

        let confidence = result.confidence.isEmpty ? "未知" : result.confidence
        let meta = String(format: "一致度 %.0f%% · 用时 %.1f 秒", result.agreement * 100, result.elapsed)
        metaLabel?.stringValue = meta
        let color: NSColor
        if confidence.contains("高") {
            color = Theme.green
        } else if confidence.contains("中") {
            color = Theme.orange
        } else if confidence.contains("低") || confidence.contains("存疑") {
            color = Theme.red
        } else {
            color = Theme.accent
        }
        confidencePill?.set(text: "\(confidence)置信度", color: color)

        Theme.center(panel)
        panel?.makeKeyAndOrderFront(nil)
        panel?.makeFirstResponder(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "答题失败"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.runModal()
    }

    // MARK: - UI

    private func build() {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                            styleMask: [.titled, .closable, .resizable],
                            backing: .buffered,
                            defer: false)
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.level = .floating
        panel.minSize = NSSize(width: 520, height: 460)
        Theme.style(panel: panel, title: "Screen Q&A 结果")
        self.panel = panel

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        content.wantsLayer = true
        content.layer?.backgroundColor = Theme.bg.cgColor
        panel.contentView = content

        let header = HeaderCard(icon: "sparkles", title: "答案", subtitle: "屏幕问答 · 多采样投票结果")
        header.frame = NSRect(x: 20, y: height - 100, width: width - 40, height: 80)
        header.autoresizingMask = [.width, .minYMargin]
        content.addSubview(header)

        // 题目
        let questionCard = CardView(colors: [Theme.card, Theme.card])
        questionCard.frame = NSRect(x: 20, y: height - 178, width: width - 40, height: 66)
        questionCard.autoresizingMask = [.width, .minYMargin]
        content.addSubview(questionCard)
        let questionCaption = Theme.caption("题目")
        questionCaption.frame = NSRect(x: 16, y: 44, width: 100, height: 14)
        questionCard.addSubview(questionCaption)
        let questionLabel = Theme.label("", size: 12, color: Theme.dim)
        questionLabel.frame = NSRect(x: 16, y: 12, width: questionCard.bounds.width - 32, height: 30)
        questionLabel.maximumNumberOfLines = 2
        questionLabel.lineBreakMode = .byTruncatingTail
        questionCard.addSubview(questionLabel)
        self.questionLabel = questionLabel

        // 大答案
        let answerLabel = Theme.label("—", size: 54, weight: .bold, color: Theme.text)
        answerLabel.frame = NSRect(x: 26, y: height - 292, width: width - 52, height: 70)
        answerLabel.autoresizingMask = [.width, .minYMargin]
        content.addSubview(answerLabel)
        self.answerLabel = answerLabel

        // 置信度 + 元信息
        let pill = PillView(text: "", color: Theme.green)
        pill.frame = NSRect(x: 26, y: height - 324, width: 128, height: 26)
        pill.autoresizingMask = [.maxXMargin, .minYMargin]
        content.addSubview(pill)
        self.confidencePill = pill

        let metaLabel = Theme.label("", size: 11.5, color: Theme.dim)
        metaLabel.frame = NSRect(x: 168, y: height - 320, width: 280, height: 18)
        metaLabel.autoresizingMask = [.width, .minYMargin]
        content.addSubview(metaLabel)
        self.metaLabel = metaLabel

        let sourceLabel = Theme.label("", size: 11, color: Theme.faint)
        sourceLabel.alignment = .right
        sourceLabel.frame = NSRect(x: width - 300, y: height - 320, width: 274, height: 18)
        sourceLabel.autoresizingMask = [.minXMargin, .minYMargin]
        content.addSubview(sourceLabel)
        self.sourceLabel = sourceLabel

        // 推理
        let reasoningCard = CardView(colors: [Theme.card, Theme.cardHi])
        reasoningCard.frame = NSRect(x: 20, y: 76, width: width - 40, height: height - 420)
        reasoningCard.autoresizingMask = [.width, .height]
        content.addSubview(reasoningCard)
        let reasoningCaption = Theme.caption("推理过程")
        reasoningCaption.frame = NSRect(x: 16, y: reasoningCard.bounds.height - 28,
                                        width: 200, height: 16)
        reasoningCaption.autoresizingMask = [.minYMargin]
        reasoningCard.addSubview(reasoningCaption)

        let scroll = NSScrollView(frame: NSRect(x: 12, y: 12,
                                                width: reasoningCard.bounds.width - 24,
                                                height: reasoningCard.bounds.height - 48))
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        let textView = NSTextView(frame: scroll.bounds)
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textColor = Theme.dim
        textView.font = Theme.mono(11.5, .regular)
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.autoresizingMask = [.width]
        scroll.documentView = textView
        reasoningCard.addSubview(scroll)
        self.reasoningView = textView

        // 按钮
        let nextButton = GradientButton(title: "再截一题", style: .ghost, target: self,
                                        action: #selector(nextQuestion))
        nextButton.frame = NSRect(x: 26, y: 22, width: 100, height: 32)
        content.addSubview(nextButton)

        let followButton = GradientButton(title: "追问", style: .ghost, target: self,
                                          action: #selector(openFollowUp))
        followButton.frame = NSRect(x: width - 336, y: 22, width: 88, height: 32)
        followButton.autoresizingMask = [.minXMargin]
        content.addSubview(followButton)

        let copyButton = GradientButton(title: "复制答案", style: .primary, target: self,
                                        action: #selector(copyAnswer))
        copyButton.frame = NSRect(x: width - 240, y: 22, width: 96, height: 32)
        copyButton.autoresizingMask = [.minXMargin]
        content.addSubview(copyButton)
        let closeButton = GradientButton(title: "关闭", style: .ghost, target: self,
                                         action: #selector(closePanel))
        closeButton.frame = NSRect(x: width - 132, y: 22, width: 88, height: 32)
        closeButton.autoresizingMask = [.minXMargin]
        content.addSubview(closeButton)
    }

    // MARK: - Actions

    @objc private func nextQuestion() {
        panel?.orderOut(nil)
        onNextQuestion?()
    }

    @objc private func openFollowUp() {
        FollowUpWindowController.shared.show(question: currentQuestion, answer: currentAnswer)
    }

    @objc private func copyAnswer() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(currentAnswer, forType: .string)
    }

    @objc private func closePanel() {
        panel?.orderOut(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }
}
