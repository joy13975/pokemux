import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// `.scratchpad`: the dock's bottom row. Stowed, a box between the Shortcuts button and the action button shows the draft's first line;
/// open, the box grows up into the grip and the editor, and the buttons either side grow with it (scratchpad.md "Layout").
struct ScratchpadLayer<Shortcuts: View>: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: Settings
    @ObservedObject var keyboard: KeyboardState
    @ObservedObject var scratchpad: Scratchpad
    let space: CGFloat
    /// The shortcut dock's height above the Scratchpad.
    let dockAbove: CGFloat
    /// The Shortcuts button, given the height from the row's bottom that holds its icon.
    let shortcuts: (_ iconZone: CGFloat) -> Shortcuts
    @State private var pull: CGFloat?
    @State private var editorLink = EditorLink()
    @State private var catalogTab: String?
    private var completionTab: String? {
        scratchpad.editing && model.desktop == nil ? model.surfaceId : nil
    }
    private var matches: [CompletionCatalog.Match] {
        guard let tab = completionTab, tab == catalogTab,
              !scratchpad.menuOpen, !scratchpad.sending else { return [] }
        return editorLink.matches
    }
    @State private var choosingPhotos = false
    @State private var choosingFiles = false
    @GestureState private var gripTouch = false
    @State private var gripDone = false

    /// The Scratchpad uses the saved Text size (SCRATCH-26).
    private var fontSize: CGFloat { CGFloat(model.settings.record.typingSize) }
    private var line: CGFloat { fontSize * TerminalCanvasView.leading }
    /// The dock's height around the editor: the strip above, the grip, and the row's padding.
    private var around: CGFloat { dockAbove + (matches.isEmpty ? 0 : DockMetrics.keyHeight + DockMetrics.gap) + DockMetrics.gripHeight + 2 * DockMetrics.padding }
    /// SCRATCH-24 and SCRATCH-25: three lines, and the most that still leaves the top bar and two terminal lines above.
    private var compact: CGFloat { max(0, min(3 * line + 16 + (scratchpad.attachments.isEmpty ? 0 : AttachmentStrip.height), space - around)) }
    /// The buttons keep their icons within the compact box's height from the bottom, where the thumb is.
    private var thumbZone: CGFloat { DockMetrics.gripHeight + compact }
    private var maximized: CGFloat { max(compact, space - around - 2 * (TerminalCanvasView.blockPadding + line)) }
    private var restingHeight: CGFloat {
        switch scratchpad.size { case .stowed: 0; case .compact: compact; case .maximized: maximized }
    }

    private var editorHeight: CGFloat { pull ?? scratchpad.pushedHeight ?? restingHeight }
    /// The editor shows while the Scratchpad is open or being pulled; stowed, the box is the bar's height and shows the draft's first line.
    private var showsEditor: Bool { scratchpad.isOpen || pull != nil || scratchpad.pushedHeight != nil }
    private var boxHeight: CGFloat { showsEditor ? max(DockMetrics.barHeight, DockMetrics.gripHeight + editorHeight) : DockMetrics.barHeight }

    var body: some View {
        let _ = scratchpad.stops = (compact, maximized)
        VStack(spacing: DockMetrics.gap) {
            if !matches.isEmpty { completionStrip }
            HStack(alignment: .bottom, spacing: DockMetrics.gap) {
                shortcuts(thumbZone).frame(height: boxHeight)
                box
                // The open options rise above the action button's top and over the box (SCRATCH-31).
                actionButton.zIndex(1)
            }
        }
        .task(id: completionTab) {
            editorLink.catalog = nil
            guard let tab = completionTab, let workspace = model.workspaceId else { return }
            do {
                let result = try await model.client.action("completions", workspace: workspace, surface: tab, as: CompletionCatalog.self)
                guard !Task.isCancelled, tab == completionTab else { return }
                catalogTab = tab
                editorLink.catalog = result
            } catch {
                if !Task.isCancelled { model.toast("Autocomplete unavailable. " + error.localizedDescription) }
            }
        }
        .padding(DockMetrics.padding)
        .background(Theme.chrome)
    }

    private var completionStrip: some View {
        let draft = scratchpad.text
        let caret = editorLink.cursor
        let tab = completionTab
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DockMetrics.gap) {
                ForEach(matches, id: \.name) { match in
                    Button {
                        guard let view = editorLink.view, view.isFirstResponder, view.markedTextRange == nil,
                              tab == completionTab, view.text == draft, view.selectedRange == caret,
                              let start = view.position(from: view.beginningOfDocument, offset: match.range.location),
                              let end = view.position(from: start, offset: match.range.length),
                              let range = view.textRange(from: start, to: end) else { return }
                        view.replace(range, withText: match.insert)
                        view.selectedRange = NSRange(location: match.range.location + match.insert.utf16.count, length: 0)
                        view.scrollRangeToVisible(view.selectedRange)
                    } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(match.name).font(.mono(fontSize)).foregroundStyle(Theme.blue).truncationMode(.middle)
                            if !match.detail.isEmpty {
                                Text(match.detail).font(.caption2).foregroundStyle(Theme.muted)
                            }
                        }
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .frame(minWidth: DockMetrics.minKeyWidth, maxWidth: editorLink.view?.window.map { $0.bounds.width - DockMetrics.actionWidth })
                        .frame(height: DockMetrics.keyHeight)
                        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("complete-" + match.name)
                }
            }
        }
        .frame(height: DockMetrics.keyHeight)
        .id(matches.first?.name)
    }

    private var box: some View {
        VStack(spacing: 0) {
            handle
            ScratchEditorRow(model: model, keyboard: keyboard, scratchpad: scratchpad, fontSize: fontSize, link: editorLink,
                             choosingPhotos: $choosingPhotos, choosingFiles: $choosingFiles,
                             onSwipe: { switch $0 { case .moved(let up): pulled(up: up, vertical: true); case .ended(let up): released(up: up) } })
                .frame(height: showsEditor ? boxHeight - DockMetrics.gripHeight : 0, alignment: .top)
                .clipped()
                // A layer takes the touches while pulling. Turning hit testing off would disable the text view, and a disabled first responder hides the keyboard.
                .overlay { if pull != nil || scratchpad.pushedHeight != nil { Color.clear.contentShape(Rectangle()) } }
        }
        .frame(height: boxHeight, alignment: .top)
        .background(Theme.paper, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(scratchpad.editing ? Theme.blue : Theme.line, lineWidth: 1))
    }

    /// The box's top: stowed, the Scratchpad icon and the draft's first line across the bar; open, the grip row with a grab bar. Both
    /// pull the Scratchpad (SCRATCH-9 to SCRATCH-19); a tap opens a stowed one to write in and stows an open one.
    private var handle: some View {
        // A container, not a Group: a Group would hand the gesture to each branch, and the swap a pull makes would cancel it.
        ZStack {
            if showsEditor {
                // A grab bar, as on a system sheet: the row is a handle, and an icon there told nothing.
                Capsule().fill(Theme.muted).frame(width: 36, height: 5).frame(maxWidth: .infinity)
            } else {
                HStack(spacing: 8) {
                    WebIcon(name: .scratchpad, size: 16).foregroundStyle(Theme.muted)
                    Text(preview ?? "Write here…").font(.mono(fontSize)).foregroundStyle(preview == nil ? Theme.muted : Theme.ink).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 9)
            }
        }
        .frame(height: showsEditor ? DockMetrics.gripHeight : DockMetrics.barHeight)
        .contentShape(Rectangle())
        .onTapGesture { if scratchpad.isOpen { scratchpad.stow(keyboard: keyboard) } else { scratchpad.compose(keyboard: keyboard) } }
        .gesture(gripDrag.trackingTouch($gripTouch, completed: $gripDone))
        .onTouchCancelled(gripTouch, completed: $gripDone) { withAnimation(Motion.settle) { pull = nil } }
        .accessibilityElement()
        .accessibilityLabel("Scratchpad")
        .accessibilityValue(scratchpad.isOpen ? "Expanded" : "Collapsed")
        .accessibilityHint(["Pull up or press Up to open", "Pull up or press Up to maximize, or down to stow", "Pull down or press Down to shrink"][scratchpad.size == .stowed ? 0 : scratchpad.size == .compact ? 1 : 2])
        .accessibilityAddTraits(.isButton)
    }

    /// What the stowed box shows of the draft: its first non-empty line, or how many images wait to be sent.
    private var preview: String? {
        if let first = scratchpad.text.split(whereSeparator: \.isNewline).first { return String(first) }
        let images = scratchpad.attachments.count
        return images == 0 ? nil : images == 1 ? "1 image" : "\(images) images"
    }

    private var actionButton: some View {
        ActionButton(model: model, keyboard: keyboard, scratchpad: scratchpad, itemHeight: min(40, (space - 69) / 5), thumbZone: thumbZone,
                     pastes: { editorLink.view?.paste(nil) }, choosesPhotos: { choosingPhotos = true }, choosesFiles: { choosingFiles = true },
                     pulled: { pulled(up: $0, vertical: $1) }, released: { released(up: $0) })
            .frame(width: DockMetrics.actionWidth, height: boxHeight)
    }

    /// SCRATCH-9 to SCRATCH-14: the editor follows the finger within its start state's range and moves one step on a 40 release. The
    /// text's own vertical swipe past its edge does the same through `onSwipe` (SCRATCH-14a).
    private var gripDrag: some Gesture {
        // Measured on screen: the grip moves up with the editor, so its own coordinates would shrink the pull as it grows.
        DragGesture(minimumDistance: DockMetrics.slop, coordinateSpace: .global)
            .onChanged { value in pulled(up: -value.translation.height, vertical: abs(value.translation.height) >= abs(value.translation.width)) }
            .onEnded { value in released(up: -value.translation.height) }
    }

    /// `vertical` says the gesture started more up or down than sideways, which only matters before the pull has begun.
    private func pulled(up: CGFloat, vertical: Bool) {
        guard pull != nil || vertical, up > 0 ? scratchpad.size != .maximized : scratchpad.isOpen else { return }
        let range: ClosedRange<CGFloat> = switch scratchpad.size { case .stowed: 0...maximized; case .compact: 0...maximized; case .maximized: compact...maximized }
        pull = min(max(restingHeight + up, range.lowerBound), range.upperBound)
    }

    private func released(up: CGFloat) {
        if let pull { scratchpad.release(up: up, height: pull, compact: compact, maximized: maximized, keyboard: keyboard) }
        withAnimation(Motion.settle) { pull = nil }
    }
}

/// Clips a drawer to its frame while it is pulled. A shape, not a conditional modifier, so the content keeps its identity and focus.
struct PullClip: Shape {
    let clips: Bool
    func path(in rect: CGRect) -> Path { Path(clips ? rect : rect.insetBy(dx: -1000, dy: -1000)) }
}

/// `.scratch-editor`: the attachments and the text, under the grip in the Scratchpad's box.
private struct ScratchEditorRow: View {
    @ObservedObject var model: AppModel
    @ObservedObject var keyboard: KeyboardState
    @ObservedObject var scratchpad: Scratchpad
    let fontSize: CGFloat
    let link: EditorLink
    @Binding var choosingPhotos: Bool
    @Binding var choosingFiles: Bool
    let onSwipe: (EditorSwipe.Phase) -> Void

    @State private var photos = [PhotosPickerItem]()

    var body: some View {
        VStack(spacing: 0) {
            // The action button stands over this column, so the strip stops short of it.
            if !scratchpad.attachments.isEmpty {
                AttachmentStrip(scratchpad: scratchpad, onFailure: { model.toast($0) })
            }
            ScratchEditor(model: model, keyboard: keyboard, scratchpad: scratchpad, fontSize: fontSize, link: link, onSwipe: onSwipe)
                .overlay(alignment: .topLeading) {
                    if scratchpad.text.isEmpty {
                        Text("Write here…").font(.mono(fontSize)).foregroundStyle(Theme.muted)
                            .padding(.vertical, 3 + fontSize * (TerminalCanvasView.leading - 1) / 2).padding(.horizontal, 9).allowsHitTesting(false)
                    }
                }
                .padding(.bottom, DockMetrics.padding)
        }
        .photosPicker(isPresented: $choosingPhotos, selection: $photos, maxSelectionCount: 10, matching: .images)
        .onChange(of: photos) { _, items in
            guard !items.isEmpty else { return }
            photos = []
            Task {
                for item in items {
                    guard let data = try? await item.loadTransferable(type: Data.self) else { model.toast("Could not read that photo"); continue }
                    attach(data)
                }
            }
        }
        .fileImporter(isPresented: $choosingFiles, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            do {
                for url in try result.get() {
                    guard url.startAccessingSecurityScopedResource() else { model.toast("Could not open \(url.lastPathComponent)"); continue }
                    defer { url.stopAccessingSecurityScopedResource() }
                    attach(try Data(contentsOf: url))
                }
            } catch { model.toast(error.localizedDescription) }
        }
    }

    private func attach(_ data: Data) {
        if !scratchpad.attach(data) { model.toast("That is not an image") }
    }
}

/// The images waiting to be sent, one thumbnail each: a tap shows it larger, × removes, a held thumbnail drags to reorder, and the row scrolls sideways.
private struct AttachmentStrip: View {
    static let height: CGFloat = 72
    static let tile: CGFloat = 56
    @ObservedObject var scratchpad: Scratchpad
    let onFailure: (String) -> Void
    @State private var dragging: UUID?
    @State private var preview: AttachmentPreview.Item?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Array(scratchpad.attachments.enumerated()), id: \.element.id) { index, attachment in
                    thumbnail(attachment, number: index + 1)
                }
            }
            .padding(.horizontal, 9).padding(.vertical, 8)
            .animation(Motion.settle, value: scratchpad.attachments.map(\.id))
        }
        .frame(height: Self.height)
        .fullScreenCover(item: $preview) { item in AttachmentPreview(image: item.image) { preview = nil } }
        .accessibilityIdentifier("scratch-attachments")
    }

    private func show(_ attachment: ScratchpadAttachment) {
        guard let image = UIImage(data: attachment.data) else { onFailure("Could not open the attachment"); return }
        preview = AttachmentPreview.Item(id: attachment.id, image: image)
    }

    private func thumbnail(_ attachment: ScratchpadAttachment, number: Int) -> some View {
        Image(uiImage: attachment.thumbnail).resizable().interpolation(.high).scaledToFill()
            .frame(width: Self.tile, height: Self.tile).clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.line, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .onTapGesture { show(attachment) }
            .overlay(alignment: .topTrailing) {
                Button { scratchpad.remove(attachment.id) } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.ink)
                        .frame(width: 20, height: 20).background(Theme.chrome, in: Circle()).overlay(Circle().stroke(Theme.line, lineWidth: 1))
                        .frame(width: 28, height: 28)
                }
                .offset(x: 10, y: -10)
                .accessibilityLabel("Remove attachment \(number)").accessibilityIdentifier("attachment-remove-\(number)")
            }
            .onDrag { dragging = attachment.id; return NSItemProvider(object: attachment.id.uuidString as NSString) }
            .onDrop(of: [.plainText], delegate: AttachmentDrop(scratchpad: scratchpad, target: attachment.id, dragging: $dragging))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Attachment \(number)").accessibilityHint("Shows it larger").accessibilityIdentifier("attachment-\(number)")
            .accessibilityAction { show(attachment) }
    }
}

/// An attachment shown at the size of the screen (SCRATCH-77f). A tap anywhere closes it. It is not Quick Look: for a picture that viewer
/// shows no bar to close it with.
private struct AttachmentPreview: View {
    struct Item: Identifiable { let id: UUID; let image: UIImage }
    let image: UIImage
    let close: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity).padding(12)
                .accessibilityLabel("Attachment preview")
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.ink)
                    .frame(width: 36, height: 36).background(Theme.chrome, in: Circle()).overlay(Circle().stroke(Theme.line, lineWidth: 1))
                    .frame(width: 44, height: 44)
            }
            .padding(8)
            .accessibilityLabel("Close preview")
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: close)
    }
}

/// A thumbnail dragged over another takes its place at once, so the row shows the order Send will use.
private struct AttachmentDrop: DropDelegate {
    let scratchpad: Scratchpad
    let target: UUID
    @Binding var dragging: UUID?

    func dropEntered(info: DropInfo) {
        let items = scratchpad.attachments
        guard let dragging, dragging != target, let from = items.firstIndex(where: { $0.id == dragging }), let to = items.firstIndex(where: { $0.id == target }) else { return }
        scratchpad.move(dragging, before: from < to ? (items.indices.contains(to + 1) ? items[to + 1].id : nil) : target)
    }

    func validateDrop(info: DropInfo) -> Bool { dragging != nil }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool { dragging = nil; return true }
}

/// The dock's action button (`DockAction`): a tap sends and enters read mode, hides the keyboard or shows it, whichever the moment calls for.
/// With the Scratchpad open, a pull up sends and keeps it open, a pull left sends and enters read mode, and holding 0.3 s opens the options,
/// whose release picks one (SCRATCH-57 to SCRATCH-68); with it stowed, a pull left sends its draft the same way, or presses Enter. The options are icon-only cells in a grid of three columns left of the button, so the finger on it hides none.
private struct ActionButton: View {
    @ObservedObject var model: AppModel
    @ObservedObject var keyboard: KeyboardState
    @ObservedObject var scratchpad: Scratchpad
    let itemHeight: CGFloat
    /// The button's height when the Scratchpad is compact. A taller button keeps its icon or label inside this much of its bottom, within the thumb's reach.
    let thumbZone: CGFloat
    let pastes: () -> Void
    let choosesPhotos: () -> Void
    let choosesFiles: () -> Void
    /// The Scratchpad grip's pull, which a drag up from the stowed button carries on (SCRATCH-39a).
    let pulled: (_ up: CGFloat, _ vertical: Bool) -> Void
    let released: (_ up: CGFloat) -> Void
    /// The option under the finger, enabled or not: its tag names it, and only an enabled one is armed and runs on release.
    @State private var hovered: Int?
    @State private var holding: Task<Void, Never>?
    @State private var pressed = false
    /// The press stayed still for 0.3 s, which opens the options.
    @State private var held = false
    /// The pull in progress and where the contact began and is, in the button's space; drawn as the pull arrow (SCRATCH-61c).
    @State private var pull: SendPull.State?
    @State private var touchStart = CGPoint.zero
    @State private var touchNow = CGPoint.zero
    /// A drag up from the stowed button is pulling the Scratchpad open. It ends with that drag, so the next drag never starts from it.
    @State private var pulledUp = false
    /// The drag that pulled the Scratchpad up ends without a tap, whichever of the two gestures sees the release first.
    @State private var swallowsTap = false
    @GestureState private var sendTouch = false
    @State private var sendDone = false
    @State private var itemFrames = [Int: CGRect]()
    @State private var menuFrame = CGRect.zero
    @State private var sendFrame = CGRect.zero
    @State private var buttonTop: CGFloat = 0
    @StateObject private var coveredArrow = CoveredArrow()

    private static let columns = 3, gap: CGFloat = 4, clearance: CGFloat = 6

    private enum Icon { case symbol(String), send(pressesEnter: Bool) }
    private struct Item { let title: String, label: String, icon: Icon, enabled: Bool, run: () -> Void }

    /// Row by row from the top; the last row, the sends, is the one nearest the finger.
    private var items: [Item] {
        let canSend = scratchpad.canSend(to: model.inputTarget), idle = !scratchpad.sending
        let maximized = scratchpad.size == .maximized
        let clipboard = UIPasteboard.general.hasStrings || UIPasteboard.general.hasImages
        return [
            Item(title: "Prev scratch", label: "Prev scratch", icon: .symbol("arrow.uturn.backward"), enabled: idle && scratchpad.history.canBrowse(by: -1)) { scratchpad.browse(by: -1) },
            Item(title: "Next scratch", label: "Next scratch", icon: .symbol("arrow.uturn.forward"), enabled: idle && scratchpad.history.canBrowse(by: 1)) { scratchpad.browse(by: 1) },
            Item(title: "Stash", label: "Stash", icon: .symbol("tray.and.arrow.down"), enabled: idle && !scratchpad.text.isEmpty) {
                scratchpad.stash(); model.toast("Stashed. Prev scratch brings it back.")
            },
            Item(title: "Photos", label: "Photo library", icon: .symbol("photo"), enabled: idle) { choosesPhotos() },
            Item(title: "Files", label: "Files", icon: .symbol("folder"), enabled: idle) { choosesFiles() },
            Item(title: "Paste", label: "Paste", icon: .symbol("doc.on.clipboard"), enabled: idle && clipboard) { pastes() },
            Item(title: maximized ? "Shrink" : "Expand", label: maximized ? "Shrink scratchpad" : "Expand scratchpad",
                 icon: .symbol(maximized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"), enabled: true) {
                scratchpad.size = maximized ? .compact : .maximized
            },
            Item(title: "Send without Enter", label: "Send without Enter", icon: .send(pressesEnter: false), enabled: canSend) { send(pressEnter: false) },
            Item(title: "Send and press Enter", label: "Send and press Enter", icon: .send(pressesEnter: true), enabled: canSend) { send(pressEnter: true) },
        ]
    }

    private var action: DockAction {
        DockAction.current(hasInput: !scratchpad.text.isEmpty || !scratchpad.attachments.isEmpty, scratchpadOpen: scratchpad.isOpen, keyboardActive: keyboard.active)
    }

    private var label: String {
        switch action { case .send: "Send"; case .hideKeyboard: "Hide keyboard"; case .showKeyboard: "Show keyboard" }
    }

    private var drawing: PullArrowDrawing? {
        pull.map { PullArrowDrawing(state: $0, button: sendFrame.size, start: touchStart, finger: touchNow) }
    }

    var body: some View {
        let canSend = scratchpad.canSend(to: model.inputTarget), send = action == .send, shown = action == .hideKeyboard
        Color.clear
            .overlay(alignment: .bottom) { content(send: send, canSend: canSend, keyboardShown: shown).frame(maxWidth: .infinity, maxHeight: thumbZone) }
            .background(send ? (canSend ? Theme.action : Theme.wash) : shown ? Theme.wash : Theme.raised, in: RoundedRectangle(cornerRadius: 8))
            .overlay { if !send { RoundedRectangle(cornerRadius: 8).stroke(Theme.line, lineWidth: 1) } }
            // Behind the button, so the arrow comes out from under its edge.
            .background(alignment: .topLeading) { if let drawing { PullArrowView(drawing: drawing) } }
            .onChange(of: drawing) { _, new in coveredArrow.drawing = new }
            .animation(Motion.settle, value: action)
            .onChange(of: pull != nil) { _, pulling in scratchpad.sendPulling = pulling }
            .opacity(!model.connected && !send && !scratchpad.sending ? 0.45 : 1)
            .contentShape(Rectangle())
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("scratch-send")) } action: { sendFrame = $0 }
            .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { buttonTop = $0.y; coveredArrow.buttonOrigin = $0 }
            .overlay(alignment: .topTrailing) { if scratchpad.menuOpen && roomAbove { menu.frame(height: 0, alignment: .bottomTrailing).offset(x: -(sendFrame.width + Self.clearance), y: -Self.clearance) } }
            .overlay(alignment: .bottomLeading) {
                if scratchpad.menuOpen && !roomAbove { menu.offset(x: -(menuWidth + Self.clearance), y: -Self.clearance) }
            }
            .gesture(press.trackingTouch($sendTouch, completed: $sendDone))
            .simultaneousGesture(stowedPull)
            .onTouchCancelled(sendTouch, completed: $sendDone) {
                // A cancelled press closes the menu and acts on nothing, and a later release over the button does nothing either (SCRATCH-64).
                holding?.cancel(); scratchpad.menuOpen = false; hovered = nil; pressed = false; held = false; pull = nil
                keyboard.uncoverKeys(resign: false)
                if pulledUp { pulledUp = false; released(0) }
            }
            .coordinateSpace(name: "scratch-send")
            .accessibilityElement()
            .accessibilityLabel(scratchpad.sending ? "Sending" : label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { perform() }
            .accessibilityActions { ForEach(items.indices, id: \.self) { index in Button(items[index].label) { if items[index].enabled { items[index].run() } } } }
            .accessibilityIdentifier("dock-action")
            .disabled(scratchpad.sending || (!model.connected && !scratchpad.isOpen))
    }

    @ViewBuilder private func content(send: Bool, canSend: Bool, keyboardShown: Bool) -> some View {
        if scratchpad.sending {
            ProgressView().controlSize(.small).tint(Theme.ink)
        } else if send {
            Text("Send").font(.system(size: 12, weight: .semibold)).foregroundStyle(canSend ? Color.white : Theme.muted)
        } else {
            if keyboardShown {
                Image(systemName: "keyboard.chevron.compact.down").font(.system(size: 21)).foregroundStyle(Theme.blue)
            } else {
                WebIcon(name: .keyboard, size: 21).foregroundStyle(Theme.ink)
            }
        }
    }

    private var menuWidth: CGFloat { CGFloat(Self.columns) * itemHeight + CGFloat(Self.columns - 1) * Self.gap + 8 }

    private var menuHeight: CGFloat {
        let rows = CGFloat((items.count + Self.columns - 1) / Self.columns)
        return rows * itemHeight + (rows - 1) * Self.gap + 8
    }

    /// Whether the options fit above the button's top edge. A maximized Scratchpad leaves no room there, so they stand over its editor, beside
    /// the button, still clear of the finger on it.
    private var roomAbove: Bool {
        let topLimit = (UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.safeAreaInsets.top ?? 0) + 44
        return buttonTop - Self.clearance - menuHeight >= topLimit
    }

    private var menu: some View {
        Grid(horizontalSpacing: Self.gap, verticalSpacing: Self.gap) {
            ForEach(0..<(items.count / Self.columns), id: \.self) { row in
                GridRow {
                    ForEach(0..<Self.columns, id: \.self) { column in cell(row * Self.columns + column) }
                }
            }
        }
        .padding(4)
        .menuSurface()
        .overlay(alignment: .topLeading) { tag }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("scratch-send")) } action: { menuFrame = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Scratchpad options")
    }

    /// The name of the option under the finger, left of the options and level with it, so the finger covers neither.
    @ViewBuilder private var tag: some View {
        if let hovered, let frame = itemFrames[hovered] {
            Text(items[hovered].title).font(.system(size: 12)).foregroundStyle(items[hovered].enabled ? Theme.ink : Theme.muted).fixedSize().padding(.horizontal, 10).padding(.vertical, 6)
                .menuSurface()
                .accessibilityIdentifier("option-tag")
                .frame(width: 0, height: 0, alignment: .trailing)
                .offset(x: -Self.clearance, y: frame.midY - menuFrame.minY)
        }
    }

    /// An icon alone; the option under the finger is named by `tag`.
    private func cell(_ index: Int) -> some View {
        let item = items[index], on = hovered == index && item.enabled
        return Group {
            switch item.icon {
            case .symbol(let name): Image(systemName: name).font(.system(size: 16, weight: .semibold))
            case .send(let enter): SendIcon(pressesEnter: enter, size: 16, weight: .semibold)
            }
        }
            .foregroundStyle(on ? Color.white : item.enabled ? Theme.ink : Theme.ink.opacity(0.45))
            .frame(width: itemHeight, height: itemHeight)
            .background(on ? Theme.action : Theme.paper, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(on ? Theme.blue : Theme.line, lineWidth: 1))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("scratch-send")) } action: { itemFrames[index] = $0 }
            .accessibilityElement()
            .accessibilityLabel(item.label)
    }

    private var press: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("scratch-send"))
            .onChanged { value in
                if !pressed {
                    pressed = true; swallowsTap = false; held = false; touchStart = value.startLocation
                    holding = Task { try? await Task.sleep(for: .milliseconds(300)); if !Task.isCancelled { held = true; follow() } }
                }
                touchNow = value.location
                follow()
            }
            .onEnded { value in
                holding?.cancel()
                // A drag that is pulling the Scratchpad up is that pull to the end; its own gesture settles it.
                guard !pulledUp else { pressed = false; held = false; scratchpad.menuOpen = false; return }
                let ended = pull, wasOpen = scratchpad.menuOpen, chosen = item(at: value.location)
                pull = nil; scratchpad.menuOpen = false; hovered = nil; pressed = false; held = false
                if let ended, ended.armed {
                    switch ended.action {
                    case .send: keyboard.uncoverKeys(resign: false); send(pressEnter: true)
                    case .sendAndRead: sendAndRead()
                    case .enter: model.inputTarget?.send(.key(InputRouting.key("Enter", modifiers: keyboard.modifiers.consume())))
                    case .readMode: enterReadMode()
                    case .openScratchpad: break  // only the stowed pull, which returned above, opens it
                    }
                    return
                }
                keyboard.uncoverKeys(resign: false)
                if ended == nil, wasOpen, let chosen, items[chosen].enabled { items[chosen].run() } else if ended == nil, !swallowsTap, sendFrame.contains(value.location) { perform() }
            }
    }

    /// Shows the options or the pull the finger now calls for (SCRATCH-61c). The keys, once covered, stay covered until the touch ends.
    private func follow() {
        guard !pulledUp else { scratchpad.menuOpen = false; return }
        let drag = CGSize(width: touchNow.x - touchStart.x, height: touchNow.y - touchStart.y)
        if hypot(drag.width, drag.height) >= 6 { holding?.cancel() }
        switch SendPull.mode(drag, from: touchStart, options: scratchpad.menuOpen ? menuFrame : nil, held: held, menuAvailable: scratchpad.isOpen, action: pullAction) {
        case .none:
            pull = nil; scratchpad.menuOpen = false; hovered = nil
        case .menu:
            pull = nil; scratchpad.menuOpen = true; hovered = item(at: touchNow)
        case .pull(let zone, let action):
            scratchpad.menuOpen = false; hovered = nil
            if zone == .down { coverKeys() }
            pull = SendPull.state(drag, zone: zone, action: action)
        }
    }

    /// With the Scratchpad stowed, the grip's pull continues from the button: measured on screen, because the button moves up with the editor.
    private var stowedPull: some Gesture {
        DragGesture(minimumDistance: DockMetrics.slop, coordinateSpace: .global)
            .onChanged { value in
                guard scratchpad.size == .stowed || pulledUp else { return }
                if !pulledUp, pull == nil, SendPull.zone(value.translation) == .up { pulledUp = true; swallowsTap = true; holding?.cancel() }
                // The button follows the finger up, so the contact stays where it began in the button's space.
                if pulledUp { pulled(-value.translation.height, true); pull = SendPull.state(value.translation, zone: .up, action: .openScratchpad); touchNow = touchStart }
            }
            .onEnded { value in
                guard pulledUp else { return }
                pulledUp = false; pull = nil
                released(-value.translation.height)
            }
    }

    private func item(at point: CGPoint) -> Int? {
        itemFrames.first { $0.value.contains(point) }?.key
    }

    /// A tap, or the accessibility default action.
    private func perform() {
        switch action {
        case .send: sendAndRead()
        case .hideKeyboard, .showKeyboard:
            if model.showingReader, !scratchpad.isOpen { scratchpad.size = .compact; scratchpad.editing = true }
            else if model.connected { keyboard.toggle(scratchpad: scratchpad) }
        }
    }

    /// What a pull each way does. Down enters read mode while the keyboard is out. Up sends and keeps the Scratchpad open when there is
    /// something to send. Left sends and enters read mode as a tap does, or with nothing to send only enters it; with the Scratchpad
    /// stowed and empty it presses Enter.
    private func pullAction(_ zone: SendPull.Zone) -> SendPull.Action? {
        let sends = action == .send && scratchpad.canSend(to: model.inputTarget)
        switch zone {
        case .down: return keyboard.visible ? .readMode : nil
        case .up: return sends ? .send : nil
        case .left:
            // A stowed Scratchpad's draft is sent as an open one's is; with none, the pull presses Enter.
            if !scratchpad.isOpen { return scratchpad.canSend(to: model.inputTarget) ? .sendAndRead : model.connected ? .enter : nil }
            return sends ? .sendAndRead : keyboard.visible ? .readMode : nil
        }
    }

    /// A pull down with the keyboard out draws its arrow where the keys were (SCRATCH-61c).
    private func coverKeys() { if keyboard.visible, !keyboard.keysCovered { keyboard.coverKeys(with: CoverArrowPanel(coveredArrow)) } }

    /// The keys stay covered until the keyboard goes, so they never show again on the way out.
    private func enterReadMode() {
        keyboard.uncoverKeys(resign: true)
        withAnimation(Motion.settle) { keyboard.enterReadMode(scratchpad: scratchpad) }
    }

    /// Sends with Enter; once every part has reached the terminal, enters read mode. A send that fails leaves the Scratchpad open with its draft.
    private func sendAndRead() {
        Task { if await scratchpad.send(to: model.inputTarget, pressEnter: true, keyboard: keyboard) { enterReadMode() } }
    }

    private func send(pressEnter: Bool) {
        Task { await scratchpad.send(to: model.inputTarget, pressEnter: pressEnter, keyboard: keyboard) }
    }
}

private extension View {
    /// The look of the Send options and of the tag that names one (SCRATCH-60).
    func menuSurface() -> some View {
        background(Theme.chrome, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.line, lineWidth: 1))
            .shadow(color: .black.opacity(0.53), radius: 8, y: 4)
    }
}

/// Reaches the editor from the Send options, which live outside the text view.
@Observable private final class EditorLink {
    private(set) var cursor: NSRange?
    private(set) var matches: [CompletionCatalog.Match] = []
    var catalog: CompletionCatalog? { didSet { refresh() } }

    func refresh() {
        guard let view, view.isFirstResponder, view.markedTextRange == nil, let catalog else {
            cursor = nil
            matches = []
            return
        }
        cursor = view.selectedRange
        matches = catalog.matches(view.text, caret: view.selectedRange)
    }

    weak var view: ScratchEditor.TextView?
}

/// The Scratchpad's native text editor (SCRATCH-40, SCRATCH-41): it keeps text on the phone, except Backspace at the very start, which
/// goes to the terminal. An image paste is held as an attachment until Send.
private struct ScratchEditor: UIViewRepresentable {
    @ObservedObject var model: AppModel
    @ObservedObject var keyboard: KeyboardState
    @ObservedObject var scratchpad: Scratchpad
    let fontSize: CGFloat
    let link: EditorLink
    let onSwipe: (EditorSwipe.Phase) -> Void

    final class TextView: UITextView, UIGestureRecognizerDelegate, KeyCoverHost {
        var keyCover: UIView? { get { inputView } set { inputView = newValue } }
        var onBackspaceAtStart: () -> Void = {}
        var onEscape: () -> Void = {}
        var onImages: ([TerminalSession.Input]) -> Void = { _ in }
        var onUnreadableImage: () -> Void = {}
        var onSwipe: (EditorSwipe.Phase) -> Void = { _ in }
        private var resizing = false, deciding = false
        private var startOffset: CGFloat = 0
        private var touchDown = CGPoint.zero

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            if let first = touches.first, touches.count == event?.allTouches?.count { touchDown = first.location(in: nil) }
            super.touchesBegan(touches, with: event)
        }

        override init(frame: CGRect, textContainer: NSTextContainer?) {
            super.init(frame: frame, textContainer: textContainer)
            let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
            pan.delegate = self
            addGestureRecognizer(pan)
        }

        required init?(coder: NSCoder) { fatalError("TextView is made in code") }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        /// A vertical swipe that starts at the text's edge, in the direction past it, resizes the Scratchpad and stops the text scrolling
        /// (SCRATCH-14a); any other swipe is left to the text. The pan reports no travel when it begins, so the first movement decides,
        /// against where the text stood when the finger touched down.
        @objc private func panned(_ pan: UIPanGestureRecognizer) {
            // From where the finger touched down, as the grip measures: the pan itself leaves out the slop it waited through.
            let here = pan.location(in: nil), travel = CGPoint(x: here.x - touchDown.x, y: here.y - touchDown.y)
            switch pan.state {
            case .began:
                startOffset = contentOffset.y; deciding = true; resizing = false
            case .changed:
                if deciding, max(abs(travel.x), abs(travel.y)) >= DockMetrics.slop {
                    deciding = false
                    resizing = abs(travel.y) > abs(travel.x) && EditorSwipe.resizes(dy: travel.y, offsetY: startOffset, contentHeight: contentSize.height, viewHeight: bounds.height)
                    // Turning the scroll recognizer off and on ends the scroll it has begun.
                    if resizing { panGestureRecognizer.isEnabled = false; panGestureRecognizer.isEnabled = true }
                }
                if resizing { onSwipe(.moved(up: -travel.y)) }
            case .ended, .cancelled, .failed:
                if resizing { onSwipe(.ended(up: -travel.y)) }
                resizing = false; deciding = false
            default: break
            }
        }

        /// Image items become attachments; every other item, and an image item that cannot be read, is pasted into the draft as text at the
        /// cursor when it has any.
        override func paste(itemProviders: [NSItemProvider]) {
            let images = itemProviders.filter { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }
            let others = itemProviders.filter { !images.contains($0) }
            if !others.isEmpty { super.paste(itemProviders: others) }
            guard !images.isEmpty else { return }
            Task { @MainActor in
                var held = [TerminalSession.Input](), texts = [NSItemProvider]()
                for provider in images {
                    if let image = await Clipboard.image(from: provider) { held.append(image) }
                    else if provider.canLoadObject(ofClass: NSString.self) { texts.append(provider) }
                    else { onUnreadableImage() }
                }
                if !held.isEmpty { onImages(held) }
                if !texts.isEmpty { super.paste(itemProviders: texts) }
            }
        }

        override func deleteBackward() {
            if selectedRange == NSRange(location: 0, length: 0), markedTextRange == nil { onBackspaceAtStart() } else { super.deleteBackward() }
        }

        override var keyCommands: [UIKeyCommand]? {
            let escape = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(escapePressed))
            escape.wantsPriorityOverSystemBehavior = true
            return [escape]
        }

        @objc private func escapePressed() { onEscape() }

        /// A clipboard holding only images still offers Paste: the text view alone would not.
        override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
            action == #selector(paste(_:)) ? UIPasteboard.general.hasImages || super.canPerformAction(action, withSender: sender) : super.canPerformAction(action, withSender: sender)
        }

        override func paste(_ sender: Any?) {
            var images = [TerminalSession.Input](), texts = [String]()
            for input in Clipboard.inputs(from: .general) {
                switch input {
                case .image: images.append(input)
                case .paste(let text): texts.append(text)
                default: break
                }
            }
            if !images.isEmpty { onImages(images) }
            if !texts.isEmpty { insertText(texts.joined(separator: "\n")) }
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ScratchEditor
        init(_ parent: ScratchEditor) { self.parent = parent }
        func textViewDidChangeSelection(_ view: UITextView) {
            if view.text == parent.scratchpad.text {
                parent.scratchpad.caret = view.selectedRange
                parent.link.refresh()
            }
        }
        func textViewDidChange(_ view: UITextView) { parent.scratchpad.text = view.text; textViewDidChangeSelection(view) }
        func textViewDidBeginEditing(_ view: UITextView) { parent.scratchpad.editing = true; textViewDidChangeSelection(view) }
        func textViewDidEndEditing(_ view: UITextView) { parent.scratchpad.editing = false }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> TextView {
        let view = TextView()
        view.delegate = context.coordinator
        view.backgroundColor = UIColor(Theme.paper)
        view.textColor = UIColor(Theme.ink)
        view.tintColor = UIColor(Theme.blue)
        view.keyboardAppearance = .dark
        view.autocorrectionType = .yes
        view.autocapitalizationType = .sentences
        view.spellCheckingType = .yes
        view.textContainerInset = UIEdgeInsets(top: 3, left: 9, bottom: 3, right: 9)
        view.textContainer.lineFragmentPadding = 0
        view.alwaysBounceVertical = false
        view.accessibilityLabel = "Scratchpad text"
        view.accessibilityIdentifier = "scratch-text"
        link.view = view
        return view
    }

    func updateUIView(_ view: TextView, context: Context) {
        context.coordinator.parent = self
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = fontSize * TerminalCanvasView.leading
        style.maximumLineHeight = style.minimumLineHeight
        let attributes: [NSAttributedString.Key: Any] = [.font: MonoFont.regular(fontSize), .foregroundColor: UIColor(Theme.ink), .paragraphStyle: style]
        view.typingAttributes = attributes
        if view.text != scratchpad.text {
            let caret = scratchpad.caret
            view.attributedText = NSAttributedString(string: scratchpad.text, attributes: attributes)
            if let caret, NSMaxRange(caret) <= scratchpad.text.utf16.count { view.selectedRange = caret }
        }
        view.onBackspaceAtStart = { [model, keyboard] in model.inputTarget?.send(.key(InputRouting.key("Backspace", modifiers: keyboard.modifiers.consume()))) }
        view.onEscape = { [scratchpad, keyboard] in scratchpad.stow(keyboard: keyboard) }
        view.onSwipe = onSwipe
        view.onUnreadableImage = { [model] in model.toast("Could not read the image on the clipboard") }
        view.onImages = { [model, keyboard, scratchpad] images in
            _ = keyboard.modifiers.consume()
            for case .image(let data, _) in images where !scratchpad.attach(data) { model.toast("That is not an image") }
        }
        // Focus follows the model; a stow that hands the keyboard to the terminal leaves the terminal to take first responder.
        if scratchpad.editing, !view.isFirstResponder, view.window != nil { view.becomeFirstResponder() }
        if !scratchpad.editing, view.isFirstResponder, !keyboard.wanted { view.resignFirstResponder() }
    }
}

/// The send icon: a paper plane, with a small return sign at its lower right when the send presses Enter (SCRATCH-77f).
struct SendIcon: View {
    let pressesEnter: Bool
    let size: CGFloat
    var weight = Font.Weight.regular

    var body: some View {
        Image(systemName: "paperplane").font(.system(size: size, weight: weight))
            .overlay(alignment: .bottomTrailing) {
                if pressesEnter { Image(systemName: "return").font(.system(size: size * 0.5, weight: .bold)).offset(x: size * 0.35, y: size * 0.2) }
            }
    }
}
