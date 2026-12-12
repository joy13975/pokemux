import SwiftUI

/// "Settings": every control applies and saves at once (navigation.md NAV-100, NAV-102; styling.md STYLE-86).
struct SettingsDialog: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: Settings

    /// The terminal keys a Function slot can send, as the web client lists them (FLOAT-61).
    private static let keys = ["Esc", "Tab", "Enter", "←", "↓", "↑", "→", "Home", "End", "PgUp", "PgDn", "Ins", "Del", "Backspace", "Space",
                               "1", "2", "3", "4", "5", "6", "Ctrl-C", "Ctrl-A", "Ctrl-E", "Ctrl-W", "Ctrl-U", "Ctrl-K", "Ctrl-D", "Ctrl-L", "Ctrl-R", "Ctrl-Z"]
        + (1...12).map { "F\($0)" } + ["/", "|", "~", "-", "_", "`"]
    private static let functions: [(value: String, title: String)] =
        [("zoom", "Zoom toggle"), ("recent", "Last-used shortcut"), ("paste", "Paste"), ("keyboard", "Toggle keyboard"), ("selection", "Toggle selection mode")]
        + keys.map { ("key:\($0)", $0) }

    private var record: Customizations { settings.record }

    var body: some View {
        DialogFrame(title: "Settings", close: { model.dialog = nil }) {
            VStack(alignment: .leading, spacing: 0) {
                select("Shortcut rows", value: String(record.shortcutRows), options: [("1", "1"), ("2", "2"), ("3", "3")]) { value in
                    settings.update { $0.shortcutRows = Int(value) ?? 2 }
                }
                slider("Text size", value: Double(record.typingSize), range: 10...22, step: 1, shown: "\(record.typingSize)px") { value in
                    settings.update { $0.typingSize = Int(value) }
                }
                CheckboxRow(title: "Block text selection", isOn: record.blockSelection) { value in settings.update { $0.blockSelection = value } }
                CheckboxRow(title: "Reset to text size when keyboard closes", isOn: record.restoreOverview) { value in settings.update { $0.restoreOverview = value } }
                CheckboxRow(title: "Confirm Ctrl-C", isOn: record.confirmInterrupt) { value in settings.update { $0.confirmInterrupt = value } }

                heading("TUI scrolling")
                slider("Sensitivity", value: record.scrollSensitivity, range: 0.5...4, step: 0.25, shown: "\(record.scrollSensitivity.formatted())×") { value in
                    settings.update { $0.scrollSensitivity = value }
                }
                slider("Inertia", value: Double(record.scrollInertia), range: 0...100, step: 5, shown: "\(record.scrollInertia)%") { value in
                    settings.update { $0.scrollInertia = Int(value) }
                }

                heading("Desktop")
                slider("Cursor size", value: record.desktopCursorSize, range: 6...36, step: 1, shown: "\(Int(record.desktopCursorSize))px") { value in
                    settings.update { $0.desktopCursorSize = value }
                }
                slider("Pan sensitivity", value: record.desktopPanSensitivity, range: 0.25...3, step: 0.05, shown: "\(record.desktopPanSensitivity.formatted())×") { value in
                    settings.update { $0.desktopPanSensitivity = value }
                }
                slider("Pinch sensitivity", value: record.desktopPinchSensitivity, range: 0.25...3, step: 0.25, shown: "\(record.desktopPinchSensitivity.formatted())×") { value in
                    settings.update { $0.desktopPinchSensitivity = value }
                }

                heading("Floating controls")
                slider("Floating handles transparency", value: Double(min(record.floatingTransparency ?? 0, 70)), range: 0...70, step: 5, shown: "\(min(record.floatingTransparency ?? 0, 70))%") { value in
                    settings.update { $0.floatingTransparency = Int(value) }
                }
                let buttons = min(record.floatingButtonsTransparency ?? record.floatingTransparency ?? 0, 70)
                slider("Expanded buttons transparency", value: Double(buttons), range: 0...70, step: 5, shown: "\(buttons)%") { value in
                    settings.update { $0.floatingButtonsTransparency = Int(value) }
                }
                ForEach(0..<5, id: \.self) { slot in
                    let current = record.floatingFunctionList[slot]
                    let custom = record.customShortcuts.map { shortcut in
                        switch shortcut.content {
                        case .key(let key): ("key:\(key)", "\(shortcut.name) · \(key)")
                        case .text: ("snippet:\(shortcut.id)", "Text · \(shortcut.name)")
                        }
                    }
                    let options = Self.functions.map { ($0.value, $0.title) } + custom
                    select("Function \(slot + 1)", value: current, options: options + (options.contains { $0.0 == current } ? [] : [(current, "Removed action")])) { value in
                        settings.update {
                            var list = $0.floatingFunctionList
                            list[slot] = value
                            $0.floatingFunctions = list
                        }
                    }
                }
            }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.system(size: 11)).foregroundStyle(Theme.muted).padding(.top, 20).padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private func slider(_ title: String, value: Double, range: ClosedRange<Double>, step: Double, shown: String, set: @escaping (Double) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.system(size: 13)).foregroundStyle(Theme.ink)
                Spacer()
                Text(shown).font(.system(size: 13)).foregroundStyle(Theme.muted)
            }
            Slider(value: Binding(get: { value }, set: set), in: range, step: step).tint(Theme.blue)
                .accessibilityLabel(title).accessibilityValue(shown)
        }
        .padding(.top, 16)
    }

    /// A select at least 44 tall on paper with a hairline border, radius 6, 16 pt text.
    private func select(_ title: String, value: String, options: [(String, String)], set: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 13)).foregroundStyle(Theme.ink)
            Menu {
                ForEach(options, id: \.0) { option in Button(option.1) { set(option.0) } }
            } label: {
                HStack {
                    Text(options.first { $0.0 == value }?.1 ?? value).font(.system(size: 16)).foregroundStyle(Theme.ink)
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 12)).foregroundStyle(Theme.muted)
                }
                .padding(.horizontal, 11).frame(minHeight: 44)
                .background(Theme.paper, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.line, lineWidth: 1))
            }
            .accessibilityLabel(title).accessibilityValue(options.first { $0.0 == value }?.1 ?? value)
        }
        .padding(.top, 16)
    }
}

/// A label that fills the row and a 24 × 24 checkbox 12 to its right, 16 above (STYLE-86).
struct CheckboxRow: View {
    let title: String
    let isOn: Bool
    let set: (Bool) -> Void

    var body: some View {
        Button { set(!isOn) } label: {
            HStack(spacing: 12) {
                Text(title).font(.system(size: 13)).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                RoundedRectangle(cornerRadius: 5).fill(isOn ? Theme.action : Theme.paper).frame(width: 24, height: 24)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(isOn ? Theme.blue : Theme.line, lineWidth: 1))
                    .overlay { if isOn { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.white) } }
            }
            .frame(minHeight: 44)
        }
        .padding(.top, 16)
        .accessibilityElement(children: .ignore).accessibilityLabel(title)
        .accessibilityValue(isOn ? "On" : "Off").accessibilityAddTraits(.isButton)
    }
}
