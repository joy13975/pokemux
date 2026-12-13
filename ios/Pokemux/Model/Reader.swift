import SwiftUI

struct ReaderMessage: Decodable, Identifiable, Equatable {
    let id, role, text: String
    let images: [String]?
}

struct ReaderPage: Decodable, Equatable {
    let session, agent: String
    var messages: [ReaderMessage]
    var before: String?
    var revision: String?
    var unchanged: Bool?

    func refresh(with latest: Self) throws -> Self {
        guard latest.session == session else { throw PokemuxError.server(status: 409, message: "Agent changed. Reopen Reader.") }
        guard latest.before != nil, let first = latest.messages.first,
              let overlap = messages.firstIndex(where: { $0.id == first.id }) else { return latest }
        var merged = self
        merged.revision = latest.revision
        merged.messages.replaceSubrange(overlap..., with: latest.messages)
        return merged
    }
}

@MainActor final class ReaderState: ObservableObject {
    @Published var position = ReaderPosition()
    @Published private(set) var page: ReaderPage?
    @Published private(set) var problem: String?
    @Published private(set) var loading = false
    @Published private(set) var checking = true
    var binding: String? { problem == nil && !checking ? page?.session : nil }

    func load(_ terminal: TerminalSession, earlier: Bool = false) async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            var fields = [String: String]()
            if let page { fields["reader_session"] = page.session }
            if earlier { fields["before"] = page?.before }
            else { fields["reader_revision"] = page?.revision }
            let result: ReaderPage = try await terminal.readerPage(fields)
            try Task.checkCancellation()
            let updated: ReaderPage
            if let page {
                if result.unchanged == true {
                    guard result.session == page.session else { throw PokemuxError.badResponse }
                    updated = page
                } else if earlier {
                    guard result.session == page.session else { throw PokemuxError.badResponse }
                    var combined = page
                    let known = Set(page.messages.map(\.id))
                    combined.messages.insert(contentsOf: result.messages.filter { !known.contains($0.id) }, at: 0)
                    combined.before = result.before
                    updated = combined
                } else { updated = try page.refresh(with: result) }
            } else { updated = result }
            if updated != page { page = updated }
            problem = nil
            checking = false
        } catch {
            guard !Task.isCancelled else { return }
            if case PokemuxError.server(409, _) = error { page = nil; position = ReaderPosition() }
            problem = error.localizedDescription
        }
    }

    func follow(_ terminal: TerminalSession) async {
        checking = true
        while !Task.isCancelled {
            await load(terminal)
            if problem != nil { return }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
        }
    }
}
