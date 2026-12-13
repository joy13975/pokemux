import SwiftUI

struct ReaderPane: View {
    let model: AppModel
    let terminal: TerminalSession
    @ObservedObject var reader: ReaderState
    @Environment(\.scenePhase) private var phase
    @State private var retry = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button { model.toggleReader() } label: { Label("Terminal", systemImage: "terminal") }
                    .accessibilityLabel("Return to terminal")
                    .font(.subheadline.weight(.medium)).tint(Theme.blue)
                    .frame(minHeight: 44)
                Spacer()
                if (reader.loading && reader.page == nil || reader.checking) && reader.problem == nil {
                    ProgressView().controlSize(.small)
                }
                Text(reader.page?.agent ?? "Reader").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.muted)
                if reader.page != nil {
                    Button { reader.position.searching.toggle() } label: { Image(systemName: "magnifyingglass") }
                        .buttonStyle(IconButtonStyle()).accessibilityLabel("Search conversation")
                }
            }
            .padding(.leading, 14).padding(.trailing, 8)
            .background(Theme.chrome)
            Theme.line.frame(height: 1)
            if let problem = reader.problem {
                HStack {
                    Text(problem).font(.footnote).foregroundStyle(Theme.amber)
                    Spacer()
                    Button("Retry") { retry += 1 }.tint(Theme.blue)
                }.padding(14).background(Theme.raised)
            }
            if let page = reader.page {
                ReaderDocument(model: model, messages: page.displayMessages, position: $reader.position,
                               quote: { model.composition = .quote($0) },
                               openReference: { value in
                    if let reference = TerminalReference.parse(value) { terminal.open(reference) }
                    else if URL(string: value)?.scheme == nil { terminal.openTapped(path: value) { model.toast("File not found") } }
                    else { model.toast("Cannot open this reference") }
                }, loadOlder: page.before == nil ? nil : { Task { await reader.load(terminal, earlier: true) } })
                .id(page.session)
            } else {
                Spacer()
                Image(systemName: "book").font(.largeTitle).foregroundStyle(Theme.muted)
                Text(reader.problem == nil ? "Opening conversation…" : "Reader unavailable")
                    .font(.headline).foregroundStyle(Theme.ink).padding()
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.paper)
        .task(id: phase == .active ? retry : -1) {
            if phase == .active { await reader.follow(terminal) }
        }
    }
}
