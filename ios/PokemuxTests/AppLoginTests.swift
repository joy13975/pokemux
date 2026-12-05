import XCTest
@testable import Pokemux

@MainActor
final class AppLoginTests: XCTestCase {
    private struct Refused: Error {}

    /// The system's session may call its completion handler from inside `start()` and then return false (no window to present in).
    func testASessionThatFailsInsideStartThrowsItsErrorOnce() async {
        do {
            _ = try await AppLogin.authenticate { completion in completion(nil, Refused()); return false }
            XCTFail("no callback URL exists")
        } catch is Refused {
        } catch { XCTFail("expected the session's own error, got \(error)") }
    }

    func testASessionThatCannotStartAndSaysNothingThrowsCannotStart() async {
        do {
            _ = try await AppLogin.authenticate { _ in false }
            XCTFail("no callback URL exists")
        } catch let error as AppLogin.LoginError { XCTAssertEqual(error.errorDescription, "Could not open the sign-in page") }
        catch { XCTFail("unexpected \(error)") }
    }

    func testTheCallbackURLComesBack() async throws {
        let url = URL(string: "pokemux://auth?code=1")!
        let result = try await AppLogin.authenticate { completion in completion(url, nil); return true }
        XCTAssertEqual(result, url)
    }
}
