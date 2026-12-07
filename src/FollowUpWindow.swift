import AppKit

/// 追问讲解窗口：围绕上一次的题目和答案，继续问老师没看懂的地方。
final class FollowUpWindowController: NSObject, NSWindowDelegate {
    static let shared = FollowUpWindowController()

    private var panel: NSPanel?
    private var transcript: NSTextView?
    private var input: NSTextField!
    private var sendButton: GradientButton?
    private var statusLabel: NSTextField?
    private var contextLabel: NSTextField?
    private var question = ""
    private var answer = ""
    private var pending = false

    private let width: CGFloat = 560
    private let height: CGFloat = 520

    func show(question: String, answer: String) {
        self.question = question
        self.answer = answer
        if panel == nil { build() }

        let short = question.isEmpty ? "（未提供题目）" : question
        let trimmed = short.count > 60 ? String(short.prefix(60)) + "…" : short
        contextLabel?.stringValue = "题目：\(trimmed)"
        transcript?.string = ""
        append(speaker: "我", text: question.isEmpty ? "（未提供题目）" : question, highlight: false)
        append(speaker: "老师", text: "已经看过答案啦。哪一步没看懂就直接问，比如「为什么要先移项？」或「这个公式怎么来的？」", highlight: true)
        statusLabel?.stringValue = ""
        input.stringValue = ""

        Theme.center(panel)
        panel?.makeKeyAndOrderFront(nil)
        panel?.makeFirstResponder(input)
        NSApp.activate(ignoringOtherApps: true)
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
        panel.minSize = NSSize(width: 460, height: 380)
        Theme.style(panel: panel, title: "追问讲解")
        self.panel = panel

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        content.wantsLayer = true
        content.layer?.backgroundColor = Theme.bg.cgColor
        panel.contentView = content

        let header = HeaderCard(icon: "bubble.left.and.text.bubble.right",
                                title: "追问讲解",
                                subtitle: "针对没看懂的地方，让老师再讲一遍")
        header.frame = NSRect(x: 20, y: height - 92, width: width - 40, height: 76)
        header.autoresizingMask = [.width, .minYMargin]
        content.addSubview(header)

        let context = Theme.label("", size: 11, color: Theme.faint)
        context.frame = NSRect(x: 24, y: height - 116, width: width - 48, height: 16)
        context.autoresizingMask = [.width, .minYMargin]
        content.addSubview(context)
        self.contextLabel = context

        let card = CardView(colors: [Theme.card, Theme.cardHi])
        card.frame = NSRect(x: 20, y: 86, width: width - 40, height: height - 214)
        card.autoresizingMask = [.width, .height]
        content.addSubview(card)

        let scroll = NSScrollView(frame: NSRect(x: 10, y: 10, width: card.bounds.width - 20,
                                                height: card.bounds.height - 20))
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        let textView = NSTextView(frame: scroll.bounds)
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.autoresizingMask = [.width]
        scroll.documentView = textView
        card.addSubview(scroll)
        self.transcript = textView

        input = Theme.textField("哪里没看懂？例如：为什么两边要先减 6？")
        input.frame = NSRect(x: 20, y: 44, width: width - 200, height: 32)
        input.autoresizingMask = [.width]
        input.target = self
        input.action = #selector(sendFollowUp)
        content.addSubview(input)

        let send = GradientButton(title: "追问", style: .primary, target: self,
                                  action: #selector(sendFollowUp))
        send.frame = NSRect(x: width - 168, y: 44, width: 148, height: 32)
        send.autoresizingMask = [.minXMargin]
        content.addSubview(send)
        self.sendButton = send

        let status = Theme.label("", size: 11, color: Theme.dim)
        status.frame = NSRect(x: 22, y: 16, width: width - 44, height: 18)
        status.autoresizingMask = [.width]
        content.addSubview(status)
        self.statusLabel = status
    }

    // MARK: - Actions

    @objc private func sendFollowUp() {
        guard !pending else { return }
        let text = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            statusLabel?.stringValue = "先写下你的问题"
            return
        }
        pending = true
        sendButton?.isEnabled = false
        input.stringValue = ""
        statusLabel?.stringValue = "老师正在想…"
        append(speaker: "我", text: text, highlight: false)

        let question = self.question
        let answer = self.answer
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try CloudAccount.shared.followUp(question: question, answer: answer, text: text) }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.pending = false
                self.sendButton?.isEnabled = true
                switch result {
                case .success(let reply):
                    self.statusLabel?.stringValue = ""
                    self.append(speaker: "老师", text: reply, highlight: true)
                case .failure(let error):
                    let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    self.statusLabel?.stringValue = message
                    self.append(speaker: "老师", text: "（这次没答上来：\(message)）", highlight: true)
                }
                self.panel?.makeFirstResponder(self.input)
            }
        }
    }

    private func append(speaker: String, text: String, highlight: Bool) {
        guard let transcript = transcript, let storage = transcript.textStorage else { return }
        let speakerColor = speaker == "我" ? Theme.accent : Theme.green
        let paragraph = NSMutableParagraphStyle()
        paragraph.paragraphSpacing = 10
        paragraph.lineSpacing = 3
        let head = NSAttributedString(string: "\(speaker)\n", attributes: [
            .font: Theme.font(11.5, .semibold),
            .foregroundColor: speakerColor,
            .paragraphStyle: paragraph,
        ])
        let body = NSAttributedString(string: text + "\n\n", attributes: [
            .font: Theme.font(13, .regular),
            .foregroundColor: highlight ? Theme.text : Theme.dim,
            .paragraphStyle: paragraph,
        ])
        storage.append(head)
        storage.append(body)
        transcript.scrollToEndOfDocument(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }
}
