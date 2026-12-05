import Foundation

struct SSEEvent: Equatable {
    var name: String
    var data: String
    /// The last event id the stream has sent, which a reconnect repeats as `Last-Event-ID`.
    var id: String?
}

/// Splits a byte stream into lines, keeping empty lines (they end an event; `AsyncBytes.lines` drops them).
struct SSELineSplitter {
    private var buffer = [UInt8]()

    mutating func feed(_ byte: UInt8) -> String? {
        guard byte == 0x0A else { buffer.append(byte); return nil }
        if buffer.last == 0x0D { buffer.removeLast() }
        defer { buffer.removeAll(keepingCapacity: true) }
        return String(decoding: buffer, as: UTF8.self)
    }
}

/// Server-sent events per the WHATWG parsing rules the Pokemux server relies on: `event:`, `data:`, comments, blank-line dispatch.
struct SSEParser {
    private var name = "message"
    private var data = [String]()
    private var id: String?

    mutating func feed(line: String) -> SSEEvent? {
        if line.isEmpty {
            defer { name = "message"; data.removeAll() }
            return data.isEmpty ? nil : SSEEvent(name: name, data: data.joined(separator: "\n"), id: id)
        }
        if line.hasPrefix(":") { return nil }
        let field: Substring, value: Substring
        if let colon = line.firstIndex(of: ":") {
            field = line[..<colon]
            let rest = line[line.index(after: colon)...]
            value = rest.hasPrefix(" ") ? rest.dropFirst() : rest
        } else {
            field = Substring(line); value = ""
        }
        switch field {
        case "event": name = String(value)
        case "data": data.append(String(value))
        case "id": id = String(value)
        default: break
        }
        return nil
    }
}
