import Foundation

/// The identity one app launch uses for every phone-size request: one client id, and a generation that only goes up (terminal.md TERM-129).
@MainActor
final class PhoneSizing {
    let clientId = UUID().uuidString
    private var generation = 0
    /// The phone size the layout last asked for, which later streams and new tabs carry (TERM-141, TERM-143).
    var known: StreamFit?
    /// The size of the terminal area when nothing covers it, which a tab opened under the keyboard or the Scratchpad fits to (TERM-126).
    var resting: CGSize?

    func next() -> Int { generation += 1; return generation }

    /// The server may be ahead; later requests stay above anything it returned.
    func raise(to value: Int) { generation = max(generation, value) }
}

/// The answer to a `viewport` action.
struct ViewportAnswer: Decodable {
    var columns: Int?, rows: Int?, viewportGeneration: Int?
    var pending: Bool?, claimed: Bool?, released: Bool?
}

/// What a viewport answer or failure means for the lease (TERM-129 to TERM-133).
enum LeaseStep: Equatable {
    case fitted(columns: Int?, rows: Int?), pending, released, waiting, cancelled, failed(String)

    init(_ answer: ViewportAnswer) {
        if answer.released == true { self = .released }
        else if answer.pending == true { self = .pending }
        else { self = .fitted(columns: answer.columns, rows: answer.rows) }
    }

    /// A request this app cancelled ends the lease run quietly; any other network failure or a gateway error keeps the fit and retries;
    /// anything else pauses it with the server's message.
    init(error: Error) {
        switch error {
        case let error as URLError where error.code == .cancelled: self = .cancelled
        case is URLError: self = .waiting
        case PokemuxError.server(let status, _) where [502, 503, 504].contains(status): self = .waiting
        default: self = .failed(error.localizedDescription)
        }
    }

    /// A pending answer retries after 200 ms, and every 2000 ms once 4 s have passed since the fit's deadline was set.
    static func pendingDelay(sinceDeadline elapsed: TimeInterval) -> Duration { elapsed >= 4 ? .milliseconds(2000) : .milliseconds(200) }
}

/// The phone size a stream request or a new-tab request carries (TERM-4, TERM-143).
struct StreamFit: Equatable {
    var columns: Int, rows: Int

    func query(clientId: String, generation: Int) -> [URLQueryItem] {
        [.init(name: "fit", value: "\(columns)x\(rows)"), .init(name: "client", value: clientId), .init(name: "generation", value: String(generation))]
    }
}

/// Whether a frame of another size than the fit is held back (TERM-135).
enum FrameHold {
    /// How long after a fit becomes known, or the phone asks for another size, a mismatched frame is held; the resize that follows lands well inside it.
    static let grace: TimeInterval = 3

    static func holds(columns: Int, rows: Int, fitted: StreamFit?, fittedFor: TimeInterval) -> Bool {
        guard let fitted else { return false }
        return (columns != fitted.columns || rows != fitted.rows) && fittedFor < grace
    }
}
