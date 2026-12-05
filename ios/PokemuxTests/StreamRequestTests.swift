import XCTest
@testable import Pokemux

final class StreamRequestTests: XCTestCase {
    func testTheEventStreamOffersBrotliSoTheServerCompressesItAsTheWebGets() {
        let request = PokemuxClient(origin: URL(string: "http://localhost:1")!).eventsRequest(workspace: "w", surface: "s", fit: [], lastEventId: nil)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept-Encoding"), "gzip, deflate, br")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "text/event-stream")
    }
}
