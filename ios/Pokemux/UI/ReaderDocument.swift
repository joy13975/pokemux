import SwiftUI

struct ReaderPosition {
    var searching = false
    let progress = ReadingProgress()
}

private struct Anchor {
    let id: String
    let offset: CGFloat
}

struct ReaderMatch: Equatable {
    let row: String
    let range: NSRange
}

private extension ReaderMessage {
    var toolGroupID: String { id + ":tools" }
    var toolDetailID: String { id + ":detail" }

    @MainActor var textRows: [(id: String, block: ReaderText)] {
        if role == "tool" { return [(toolDetailID, ReaderText(ReaderPart(kind: .text, body: AttributedString(text))))] }
        return ReaderText.prepare(text).enumerated().map { (id + ":part-\($0.offset)", $0.element) }
    }
}

@Observable final class ReadingProgress {
    @ObservationIgnored fileprivate var anchor: Anchor? {
        didSet { if (oldValue == nil) != (anchor == nil) { following = anchor == nil } }
    }
    private(set) var following = true
    fileprivate var back: Anchor?
    fileprivate var expandedTools = Set<String>()
    @ObservationIgnored var horizontal: [String: CGFloat] = [:]
    var query = ""
    var match = 0
    @ObservationIgnored fileprivate weak var table: ReaderTable?
}

struct ReaderDocument: View {
    let model: AppModel
    let messages: [ReaderMessage]
    @Binding var position: ReaderPosition
    let quote, openReference: (String) -> Void
    let loadOlder: (() -> Void)?
    @FocusState private var focused: Bool
    private var progress: ReadingProgress { position.progress }

    static func prepare(_ messages: [ReaderMessage], width: CGFloat) {
        for message in messages.suffix(3) where message.role != "tool" {
            for text in ReaderText.prepare(message.text) { _ = text.size(width: width) }
        }
    }

    var body: some View {
        let matches = matches
        return VStack(spacing: 0) {
            if position.searching { search(count: matches.count) }
            ReaderScroll(document: self, matches: matches)
            if !progress.following || progress.back != nil {
                let latest = !progress.following
                Button { progress.table?.jump() } label: {
                    Label(latest ? "Latest" : "Back to reading", systemImage: latest ? "arrow.down" : "arrow.uturn.backward")
                        .font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }.tint(Theme.blue).background(Theme.chrome)
            }
        }
        .onChange(of: position.searching) { _, shown in if !shown { progress.query = ""; progress.match = 0 } }
    }

    private func search(count: Int) -> some View {
        @Bindable var state = progress
        return HStack(spacing: 0) {
            TextField("Find in conversation", text: $state.query)
                .font(.system(size: 16)).foregroundStyle(Theme.ink)
                .focused($focused).autocorrectionDisabled().textInputAutocapitalization(.never)
                .onAppear { focused = true }
                .onChange(of: state.query) { _, _ in state.match = 0 }
                .submitLabel(.search)
            if !state.query.isEmpty {
                Text(count == 0 ? "0" : "\(state.match % max(count, 1) + 1)/\(count)")
                    .font(.footnote.monospacedDigit()).foregroundStyle(Theme.muted)
                if let loadOlder {
                    Button(action: loadOlder) { Image(systemName: "clock.arrow.circlepath") }
                        .buttonStyle(IconButtonStyle()).accessibilityLabel("Search earlier messages")
                }
                ForEach([-1, 1], id: \.self) { step in
                    Button { state.match = (state.match + step + count) % max(count, 1) } label: {
                        Image(systemName: step < 0 ? "chevron.up" : "chevron.down")
                    }
                    .buttonStyle(IconButtonStyle()).disabled(count == 0).opacity(count == 0 ? 0.45 : 1)
                    .accessibilityLabel(step < 0 ? "Previous result" : "Next result")
                }
            }
            Button { position.searching = false } label: { Image(systemName: "xmark") }
                .buttonStyle(IconButtonStyle()).accessibilityLabel("Close search")
        }
        .padding(.leading, ReaderText.margin).background(Theme.chrome)
    }

    var matches: [ReaderMatch] {
        guard position.searching, !progress.query.isEmpty else { return [] }
        return messages.flatMap { message in
            message.textRows.flatMap { row in
                row.block.ranges(matching: progress.query).map { ReaderMatch(row: row.id, range: $0) }
            }
        }
    }
}

private struct ReaderScroll: UIViewRepresentable {
    let document: ReaderDocument
    let matches: [ReaderMatch]
    func makeUIView(context: Context) -> ReaderTable { ReaderTable(document) }
    func updateUIView(_ table: ReaderTable, context: Context) { table.show(document, matches: matches) }
}

final class ReaderTable: UITableView, UITableViewDataSource, UITableViewDelegate {
    enum Item {
        case earlier, author(String), text(ReaderText), photo(UIImage), tools([ReaderMessage], expanded: Bool)
    }
    struct Row { let id: String, message: String, item: Item }
    private var rows = [Row]()
    private var toolGroupRows = [String: (index: Int, keepsOffset: Bool)]()
    private var document: ReaderDocument
    private var progress: ReadingProgress { document.position.progress }
    private var lastSize = CGSize.zero
    private var query = ""
    private var result: ReaderMatch?
    private var matches = [String: [ReaderMatch]]()
    private weak var selectingCell: ReaderCell?
    private var pending: (document: ReaderDocument, matches: [ReaderMatch])?
    private var restoring = false

    init(_ value: ReaderDocument) {
        document = value
        super.init(frame: .zero, style: .plain)
        backgroundColor = UIColor(Theme.paper)
        accessibilityIdentifier = "reader-document"
        separatorStyle = .none
        estimatedRowHeight = 0
        contentInsetAdjustmentBehavior = .never
        keyboardDismissMode = .onDrag
        delegate = self
        dataSource = self
        let swipe = ReaderSwipe(model: value.model)
        addGestureRecognizer(swipe)
        panGestureRecognizer.require(toFail: swipe)
        progress.table = self
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ value: ReaderDocument, matches: [ReaderMatch]) {
        if selectingCell?.hasSelection == true {
            pending = (value, matches)
            return
        }
        pending = nil
        let nextQuery = value.position.searching ? value.position.progress.query : ""
        let found = matches.isEmpty ? nil : matches[value.position.progress.match % matches.count]
        let searchChanged = found != result || query != nextQuery
        let changed = rows.isEmpty || value.messages != document.messages || (value.loadOlder == nil) != (document.loadOlder == nil)
        document = value
        guard changed || searchChanged else { return }
        let retainedDetail = nextQuery.isEmpty && result?.row == progress.anchor?.id ? result?.row : nil
        query = nextQuery
        result = found
        self.matches = Dictionary(grouping: matches, by: \.row)
        rebuild(retaining: retainedDetail)
        if searchChanged, let found {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.result == found, self.selectingCell?.hasSelection != true,
                      let index = self.rows.firstIndex(where: { $0.id == found.row }) else { return }
                self.progress.anchor = Anchor(id: found.row, offset: 0)
                self.restore()
                self.layoutIfNeeded()
                let path = IndexPath(row: index, section: 0)
                if let offset = (self.cellForRow(at: path) as? ReaderCell)?.reveal(found.range) {
                    self.progress.anchor = Anchor(id: found.row, offset: offset)
                    self.restore()
                }
            }
        }
    }

    private func rebuild(retaining detail: String? = nil) {
        rows.removeAll(keepingCapacity: true)
        toolGroupRows.removeAll(keepingCapacity: true)
        if document.loadOlder != nil { rows.append(Row(id: "earlier", message: "", item: .earlier)) }
        var remaining = document.messages[...]
        while let message = remaining.popFirst() {
            let id = message.id
            func add(_ name: String, _ item: Item) { rows.append(Row(id: "\(id):\(name)", message: id, item: item)) }
            if message.role == "tool" {
                var tools = [message]
                while remaining.first?.role == "tool" { tools.append(remaining.removeFirst()) }
                if let detail, let tool = tools.first(where: { $0.toolDetailID == detail }) {
                    progress.expandedTools.insert(tool.id)
                }
                let expanded = !query.isEmpty || !progress.expandedTools.isDisjoint(with: tools.lazy.map(\.id))
                let groupIndex = rows.count
                rows.append(Row(id: message.toolGroupID, message: id, item: .tools(tools, expanded: expanded)))
                for tool in tools {
                    toolGroupRows[tool.toolGroupID] = (groupIndex, true)
                    if expanded {
                        for row in tool.textRows { rows.append(Row(id: row.id, message: tool.id, item: .text(row.block))) }
                    } else {
                        toolGroupRows[tool.toolDetailID] = (groupIndex, false)
                    }
                }
                continue
            }
            add("author", .author(message.role == "user" ? "You" : "Assistant"))
            for row in message.textRows { rows.append(Row(id: row.id, message: id, item: .text(row.block))) }
            for (i, source) in (message.images ?? []).enumerated() {
                if let encoded = source.split(separator: ",", maxSplits: 1).last,
                   let data = Data(base64Encoded: String(encoded)), let image = UIImage(data: data) {
                    add("image-\(i)", .photo(image))
                } else {
                    add("image-\(i)", .text(ReaderText(ReaderPart(kind: .quote, body: "Image unavailable"))))
                }
            }
        }
        reloadData()
        setNeedsLayout()
        lastSize.height = 0
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != lastSize, !bounds.isEmpty else { return }
        let resize = lastSize.width != bounds.width
        lastSize = bounds.size
        if resize { reloadData() }
        restore()
    }

    private var bottom: CGFloat { max(0, contentSize.height - bounds.height) }

    private func restore() {
        guard !restoring, !rows.isEmpty else { return }
        restoring = true
        defer { restoring = false }
        if let anchor = progress.anchor {
            let exact = rows.firstIndex(where: { $0.id == anchor.id })
            let group = toolGroupRows[anchor.id]
            guard let index = exact ?? group?.index else { return }
            let offset = exact != nil || group?.keepsOffset == true ? anchor.offset : 0
            contentOffset.y = max(0, min(bottom, rectForRow(at: IndexPath(row: index, section: 0)).minY + offset))
        } else { contentOffset.y = bottom }
    }

    func jump() {
        if let anchor = progress.anchor { progress.back = anchor; progress.anchor = nil }
        else { progress.anchor = progress.back; progress.back = nil }
        restore()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !restoring, !rows.isEmpty, isDragging || isDecelerating else { return }
        if contentOffset.y >= bottom - 1 { progress.anchor = nil }
        else if let path = indexPathsForVisibleRows?.first(where: { rows.indices.contains($0.row) && !rows[$0.row].message.isEmpty }) {
            progress.anchor = Anchor(id: rows[path.row].id, offset: contentOffset.y - rectForRow(at: path).minY)
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

    private func endSelection(in cell: ReaderCell) {
        guard selectingCell === cell else { return }
        selectingCell = nil
        DispatchQueue.main.async { [weak self] in
            guard let self, self.selectingCell?.hasSelection != true, let pending = self.pending else { return }
            self.show(pending.document, matches: pending.matches)
        }
    }

    func tableView(_ tableView: UITableView, didEndDisplaying cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        if let cell = cell as? ReaderCell { endSelection(in: cell) }
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        switch rows[indexPath.row].item {
        case .text(let text): return text.size(width: bounds.width).height + ReaderText.margin + (text.wide ? 2 * ReaderText.inset : 0)
        case .photo(let image): return max(0, bounds.width - 2 * ReaderText.margin) * image.size.height / image.size.width + ReaderText.margin
        default: return 44
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = rows[indexPath.row]
        if case .text(let text) = row.item {
            let cell = (dequeueReusableCell(withIdentifier: "text") as? ReaderCell) ?? ReaderCell(style: .default, reuseIdentifier: "text")
            cell.show(text, width: bounds.width, id: row.id, document: document, matches: matches[row.id] ?? [], selected: result)
            cell.selectionChanged = { [weak self] cell in
                if cell.hasSelection { self?.selectingCell = cell }
                else { self?.endSelection(in: cell) }
            }
            return cell
        }
        let cell = dequeueReusableCell(withIdentifier: "label") ?? UITableViewCell(style: .default, reuseIdentifier: "label")
        cell.backgroundColor = .clear
        cell.selectionStyle = .none
        cell.contentConfiguration = UIHostingConfiguration {
            switch row.item {
            case .earlier:
                Button("Load earlier messages") { [weak self] in self?.document.loadOlder?() }.tint(Theme.blue)
            case .author(let role):
                HStack(spacing: ReaderText.inset) {
                    Text(role).font(.subheadline.weight(.semibold)).foregroundStyle(role == "You" ? Theme.blue : Theme.muted)
                    Theme.line.frame(height: 1)
                }
            case .tools(let tools, let expanded):
                Button { [weak self] in
                    guard let self else { return }
                    if expanded { self.progress.expandedTools.subtract(tools.lazy.map(\.id)) }
                    else { self.progress.expandedTools.insert(row.message) }
                    self.rebuild()
                } label: {
                    HStack {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        Text("\(tools.count) tool \(tools.count == 1 ? "call" : "calls")")
                        Spacer()
                    }.font(.subheadline).frame(minHeight: 44).contentShape(Rectangle())
                }.tint(Theme.muted).disabled(!query.isEmpty)
            case .photo(let image):
                Image(uiImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: ReaderText.inset))
            case .text: EmptyView()
            }
        }.margins(.horizontal, ReaderText.margin).margins(.vertical, 0)
        return cell
    }
}

private final class ReaderCell: UITableViewCell, UITextViewDelegate {
    private let scroller = UIScrollView(), text = UITextView()
    private var quote: ((String) -> Void)?
    private var open: ((String) -> Void)?
    private var onPan: ((CGFloat) -> Void)?
    var selectionChanged: ((ReaderCell) -> Void)?
    var hasSelection: Bool { text.selectedRange.length > 0 }

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        text.isEditable = false
        text.isScrollEnabled = false
        text.backgroundColor = .clear
        text.textContainerInset = .zero
        text.textContainer.lineFragmentPadding = 0
        text.tintColor = UIColor(Theme.blue)
        text.linkTextAttributes = [.foregroundColor: UIColor(Theme.blue), .underlineStyle: NSUnderlineStyle.single.rawValue]
        text.delegate = self
        scroller.delegate = self
        scroller.layer.cornerRadius = ReaderText.inset
        scroller.addSubview(text)
        contentView.addSubview(scroller)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ block: ReaderText, width: CGFloat, id: String, document: ReaderDocument, matches: [ReaderMatch], selected: ReaderMatch?) {
        selectionChanged = nil
        quote = document.quote
        open = document.openReference
        let progress = document.position.progress
        let size = block.size(width: width)
        let padding = block.wide ? ReaderText.inset : 0
        text.selectedRange = NSRange(location: 0, length: 0)
        scroller.backgroundColor = block.wide ? UIColor(Theme.raised) : .clear
        scroller.frame = CGRect(x: ReaderText.margin, y: ReaderText.inset, width: max(0, width - 2 * ReaderText.margin), height: size.height + 2 * padding)
        text.frame = CGRect(origin: CGPoint(x: padding, y: padding), size: size)
        text.attributedText = block.value
        for match in matches {
            text.textStorage.addAttribute(.backgroundColor, value: UIColor(match == selected ? Theme.blue.opacity(0.4) : Theme.action), range: match.range)
        }
        onPan = nil
        scroller.contentSize = CGSize(width: size.width + 2 * padding, height: scroller.bounds.height)
        scroller.isScrollEnabled = size.width + 2 * padding > scroller.bounds.width
        scroller.contentOffset.x = min(progress.horizontal[id] ?? 0, max(0, scroller.contentSize.width - scroller.bounds.width))
        onPan = { progress.horizontal[id] = $0 }
    }

    func reveal(_ range: NSRange) -> CGFloat? {
        guard let start = text.position(from: text.beginningOfDocument, offset: range.location),
              let end = text.position(from: start, offset: range.length),
              let selection = text.textRange(from: start, to: end) else { return nil }
        let rect = text.firstRect(for: selection)
        scroller.scrollRectToVisible(text.convert(rect, to: scroller), animated: false)
        return text.convert(rect, to: self).minY
    }

    func textViewDidChangeSelection(_ textView: UITextView) { selectionChanged?(self) }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if scrollView === scroller { onPan?(max(0, scrollView.contentOffset.x)) }
    }

    func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
        guard range.length > 0 else { return nil }
        let selected = (textView.text as NSString).substring(with: range)
        var actions = [UIAction(title: "Quote", image: UIImage(systemName: "text.quote")) { [quote, weak textView] _ in
            textView?.selectedTextRange = nil
            quote?(selected)
        }]
        if TerminalReference.parse(selected) != nil {
            actions.append(UIAction(title: "Open reference") { [open] _ in open?(selected) })
        }
        return UIMenu(children: actions + suggestedActions)
    }

    func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
        guard case .link(let url) = textItem.content else { return defaultAction }
        return UIAction { [open] _ in open?(url.absoluteString) }
    }
}
