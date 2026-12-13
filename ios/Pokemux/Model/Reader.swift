import SwiftUI

struct ReaderMessage: Decodable, Identifiable, Equatable {
    let id, role, text: String
    let images: [String]?
    var calls: [String]?
}

struct ReaderPage: Decodable, Equatable {
    let session, agent: String
    var messages: [ReaderMessage]
    var before: String?
    var revision: String?
    var unchanged: Bool?

    var displayMessages: [ReaderMessage] {
        messages.flatMap { message in
            guard let calls = message.calls, !calls.isEmpty else { return [message] }
            let tools = calls.enumerated().map { index, name in
                let id = message.role == "tool" && index == 0 ? message.id : message.id + ":call-\(index)"
                return ReaderMessage(id: id, role: "tool", text: name, images: nil)
            }
            return message.role == "tool" ? tools : [message] + tools
        }
    }

    func refresh(with latest: Self) throws -> Self {
        guard latest.session == session else { throw PokemuxError.server(status: 409, message: "Agent changed. Reopen Reader.") }
        if let anchor = messages.last?.id, !latest.messages.contains(where: { $0.id == anchor }) {
            throw PokemuxError.server(status: 409, message: "Conversation changed. Reopen Reader.")
        }
        guard latest.before != nil, let first = latest.messages.first,
              let overlap = messages.firstIndex(where: { $0.id == first.id }) else { return latest }
        var merged = self
        merged.revision = latest.revision
        merged.messages.replaceSubrange(overlap..., with: latest.messages)
        return merged
    }

    func refresh(with latest: Self, loadBefore: (String) async throws -> Self) async throws -> Self {
        guard latest.session == session else { return try refresh(with: latest) }
        guard let anchor = messages.last?.id else { return latest }
        var oldest = latest
        var pages = [[ReaderMessage]]()
        while !oldest.messages.contains(where: { $0.id == anchor }), let cursor = oldest.before {
            oldest = try await loadBefore(cursor)
            try Task.checkCancellation()
            guard oldest.session == session, oldest.before != cursor else { throw PokemuxError.badResponse }
            pages.append(oldest.messages)
        }
        var complete = latest
        complete.before = oldest.before
        complete.messages = pages.reversed().flatMap { $0 } + latest.messages
        return try refresh(with: complete)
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
            fields["reader_revision"] = page?.revision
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
                } else {
                    updated = try await page.refresh(with: result) { cursor in
                        var previous = ["reader_session": result.session, "before": cursor]
                        previous["reader_revision"] = result.revision
                        return try await terminal.readerPage(previous)
                    }
                }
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
