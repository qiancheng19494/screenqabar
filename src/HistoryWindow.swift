import AppKit

/// Answer history window: recent records stored on the licensing/cloud server.
final class HistoryWindowController: NSObject, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    static let shared = HistoryWindowController()

    private var panel: NSPanel?
    private var tableView: NSTableView!
    private var statusLabel: NSTextField!
    private var spinner: NSProgressIndicator!
    private var items: [[String: Any]] = []
    private var isLoading = false

    private let width: CGFloat = 780
    private let height: CGFloat = 560
    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter
    }()

    func show() {
        if panel == nil { build() }
        Theme.center(panel)
        panel?.makeKeyAndOrderFront(nil)
        panel?.makeFirstResponder(nil)
        NSApp.activate(ignoringOtherApps: true)
        refresh()
    }

    // MARK: - Data

    @objc private func refresh() {
        guard !isLoading else { return }
        isLoading = true
        spinner.startAnimation(nil)
        statusLabel.stringValue = "正在读取云端记录…"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try CloudAccount.shared.fetchHistory(limit: 50) }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isLoading = false
                self.spinner.stopAnimation(nil)
                switch result {
                case .success(let records):
                    self.items = records
                    self.tableView.reloadData()
                    if records.isEmpty {
                        self.statusLabel.stringValue = "还没有云端记录 · 答题后会自动保存到这里"
                    } else {
                        self.statusLabel.stringValue = "共 \(records.count) 条 · 云端同步"
                    }
                case .failure(let error):
                    self.items = []
                    self.tableView.reloadData()
                    self.statusLabel.stringValue = error.localizedDescription
                }
            }
        }
    }

    private func text(of item: [String: Any], key: String) -> String {
        item[key] as? String ?? ""
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?,
                   row: Int) -> Any? {
        guard let column = tableColumn, row < items.count else { return nil }
        let item = items[row]
        switch column.identifier.rawValue {
        case "time":
            let timestamp = item["ts"] as? Double ?? 0
            return timestamp > 0 ? dateFormatter.string(from: Date(timeIntervalSince1970: timestamp)) : "—"
        case "question":
            return text(of: item, key: "text").replacingOccurrences(of: "\n", with: " ")
        default:
            let answer = text(of: item, key: "answer")
            let fill = text(of: item, key: "fill")
            return fill.isEmpty ? answer : "\(answer)  →  \(fill)"
        }
    }

    @objc private func copySelected() {
        let row = tableView.selectedRow
        guard row >= 0, row < items.count else {
            statusLabel.stringValue = "先选中一行再复制"
            return
        }
        let item = items[row]
        var lines: [String] = []
        if !text(of: item, key: "text").isEmpty { lines.append("题目：" + text(of: item, key: "text")) }
        if !text(of: item, key: "answer").isEmpty { lines.append("答案：" + text(of: item, key: "answer")) }
        if !text(of: item, key: "fill").isEmpty { lines.append("填入：" + text(of: item, key: "fill")) }
        let timestamp = item["ts"] as? Double ?? 0
        if timestamp > 0 {
            lines.append("时间：" + dateFormatter.string(from: Date(timeIntervalSince1970: timestamp)))
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(lines.joined(separator: "\n"), forType: .string)
        statusLabel.stringValue = "已复制第 \(row + 1) 条记录"
    }

    // MARK: - UI

    private func build() {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                            styleMask: [.titled, .closable, .resizable],
                            backing: .buffered,
                            defer: false)
        panel.minSize = NSSize(width: 640, height: 440)
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.level = .floating
        Theme.style(panel: panel, title: "Screen Q&A 答题历史")
        self.panel = panel

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        content.wantsLayer = true
        content.layer?.backgroundColor = Theme.bg.cgColor
        content.autoresizingMask = [.width, .height]
        panel.contentView = content

        let header = HeaderCard(icon: "clock.arrow.circlepath", title: "答题历史",
                                subtitle: "最近的云端记录 · 登录服务器账号后可跨设备同步")
        header.frame = NSRect(x: 20, y: height - 104, width: width - 40, height: 80)
        header.autoresizingMask = [.width, .minYMargin]
        content.addSubview(header)

        let card = CardView(colors: [Theme.card, Theme.cardHi])
        card.frame = NSRect(x: 20, y: 76, width: width - 40, height: height - 200)
        card.autoresizingMask = [.width, .height]
        content.addSubview(card)

        let scrollView = NSScrollView(frame: NSRect(x: 12, y: 44, width: card.bounds.width - 24,
                                                    height: card.bounds.height - 58))
        scrollView.autoresizingMask = [.width, .height]
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        card.addSubview(scrollView)

        let table = NSTableView()
        table.backgroundColor = .clear
        table.appearance = NSAppearance(named: .darkAqua)
        table.focusRingType = .none
        table.rowHeight = 30
        table.intercellSpacing = NSSize(width: 8, height: 2)
        table.gridStyleMask = []
        table.usesAlternatingRowBackgroundColors = false
        table.selectionHighlightStyle = .regular
        table.allowsEmptySelection = true

        let timeColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("time"))
        timeColumn.title = "时间"
        timeColumn.width = 96
        timeColumn.minWidth = 84
        let questionColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("question"))
        questionColumn.title = "题目"
        questionColumn.width = 372
        questionColumn.minWidth = 220
        let answerColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("answer"))
        answerColumn.title = "答案"
        answerColumn.width = 230
        answerColumn.minWidth = 140
        table.addTableColumn(timeColumn)
        table.addTableColumn(questionColumn)
        table.addTableColumn(answerColumn)
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(copySelected)
        table.frame = NSRect(x: 0, y: 0, width: scrollView.contentSize.width,
                             height: max(1, scrollView.contentSize.height))
        table.autoresizingMask = [.width]
        scrollView.documentView = table
        tableView = table

        statusLabel = Theme.label("", size: 11, color: Theme.dim)
        statusLabel.frame = NSRect(x: 32, y: 50, width: width - 200, height: 16)
        statusLabel.autoresizingMask = [.width, .maxYMargin]
        content.addSubview(statusLabel)

        spinner = NSProgressIndicator(frame: NSRect(x: width - 150, y: 50, width: 14, height: 14))
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.autoresizingMask = [.minXMargin, .maxYMargin]
        content.addSubview(spinner)

        let refreshButton = GradientButton(title: "刷新", style: .ghost, target: self,
                                           action: #selector(refresh))
        refreshButton.frame = NSRect(x: width - 356, y: 14, width: 84, height: 30)
        refreshButton.autoresizingMask = [.minXMargin, .maxYMargin]
        content.addSubview(refreshButton)

        let copyButton = GradientButton(title: "复制选中", style: .primary, target: self,
                                        action: #selector(copySelected))
        copyButton.frame = NSRect(x: width - 264, y: 14, width: 100, height: 30)
        copyButton.autoresizingMask = [.minXMargin, .maxYMargin]
        content.addSubview(copyButton)

        let closeButton = GradientButton(title: "关闭", style: .ghost, target: self,
                                         action: #selector(closePanel))
        closeButton.frame = NSRect(x: width - 156, y: 14, width: 86, height: 30)
        closeButton.autoresizingMask = [.minXMargin, .maxYMargin]
        content.addSubview(closeButton)
    }

    @objc private func closePanel() {
        panel?.orderOut(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }
}
