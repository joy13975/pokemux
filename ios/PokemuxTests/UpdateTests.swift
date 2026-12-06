import XCTest
@testable import Pokemux

/// navigation.md NAV-104 to NAV-108: the update status the Mac pushes, and what the notice and dialog say about it.
final class UpdateTests: XCTestCase {
    private func status(_ json: String) throws -> UpdateStatus? {
        let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(UpdateStatus?.self, from: Data(json.utf8))
    }

    private let sha = "0123456789abcdef", other = "fedcba9876543210"

    func testNoGitCheckoutHasNoKindSoNoNotice() throws {
        let result = UpdateResult(try status("null"))
        XCTAssertEqual(result.title, "Git checkout unavailable")
        XCTAssertEqual(result.body, "Install Pokemux from a Git clone to check for updates.")
        XCTAssertNil(result.kind)
    }

    func testACheckedOutCommitThatIsNotRunningNeedsARestartAndWinsOverTheOriginState() throws {
        let result = UpdateResult(try status(#"{"running":"\#(other)","local":"\#(sha)","origin":{"state":"ahead","ref":"main","revision":"r","commits":2}}"#))
        XCTAssertEqual(result.kind, .restart)
        XCTAssertEqual(result.title, "Restart on the Mac")
        XCTAssertEqual(result.body, "Commit 01234567 is checked out. Run npm ci in the Pokemux checkout if you haven’t already. Restart Pokemux on your Mac, then reload this page.")
        XCTAssertEqual(result.dismissKey, "restart:\(sha)")
    }

    func testAnAheadOriginListsTheCommandsAndPluralizesTheCommits() throws {
        let one = UpdateResult(try status(#"{"running":"\#(sha)","local":"\#(sha)","origin":{"state":"ahead","ref":"feat/it's","revision":"rev1","commits":1}}"#))
        XCTAssertEqual(one.kind, .origin)
        XCTAssertEqual(one.body, "1 new commit is available from origin. Run these in the Pokemux checkout on your Mac.")
        XCTAssertEqual(one.commands, "git pull --ff-only origin 'feat/it'\\''s'\nnpm ci")
        XCTAssertEqual(one.after, "Restart Pokemux on your Mac, then reload this page.")
        XCTAssertEqual(one.dismissKey, "origin:rev1")
        let many = UpdateResult(try status(#"{"running":"\#(sha)","local":"\#(sha)","origin":{"state":"ahead","ref":"main","revision":"rev2","commits":3}}"#))
        XCTAssertTrue(many.body.hasPrefix("3 new commits are available"))
    }

    func testTheOtherOriginStatesHaveTheirOwnTitlesAndOnlyDivergedOffersANotice() throws {
        func result(_ state: String) throws -> UpdateResult {
            UpdateResult(try status(#"{"running":"\#(sha)","local":"\#(sha)","origin":{"state":"\#(state)","ref":"main","revision":"r","commits":0}}"#))
        }
        XCTAssertEqual(try result("diverged").kind, .diverged)
        XCTAssertEqual(try result("diverged").title, "Git branches differ")
        XCTAssertEqual(try result("unreachable").title, "Couldn’t reach origin")
        XCTAssertEqual(try result("unconfigured").title, "No Git origin configured")
        XCTAssertNil(try result("unreachable").kind)
        XCTAssertEqual(try result("current").title, "The Mac server is up to date")
        XCTAssertEqual(try result("current").body, "Running commit 01234567.")
    }

    func testAServerThatCanRestartItselfOffersAnActionInsteadOfCommands() throws {
        let restart = UpdateResult(try status(#"{"running":"\#(other)","local":"\#(sha)","canRestart":true,"origin":{"state":"current","ref":"main","revision":"r","commits":0}}"#))
        XCTAssertEqual(restart.kind, .restart)
        XCTAssertEqual(restart.title, "Restart the Mac server")
        XCTAssertEqual(restart.action, "Restart")
        XCTAssertEqual(restart.running, other)
        XCTAssertEqual(restart.body, "The Pokemux server on your Mac runs an older build than commit 01234567. Restarting it changes the server only; this app stays as it is.")

        let update = UpdateResult(try status(#"{"running":"\#(sha)","local":"\#(sha)","canRestart":true,"origin":{"state":"ahead","ref":"main","revision":"rev","commits":2,"subjects":["Fix the dock","Add paste"]}}"#))
        XCTAssertEqual(update.title, "Update the Mac server")
        XCTAssertEqual(update.action, "Update")
        XCTAssertEqual(update.subjects, ["Fix the dock", "Add paste"])
        XCTAssertEqual(update.body, "2 new commits are available from origin. Pokemux installs them and restarts the Mac server; this app stays as it is.")
        XCTAssertNil(update.commands, "nothing is left to run on the Mac")
        XCTAssertEqual(update.dismissKey, "origin:rev")
    }

    func testAServerThatCannotRestartItselfKeepsTheMacInstructions() throws {
        let result = UpdateResult(try status(#"{"running":"\#(sha)","local":"\#(sha)","canRestart":false,"origin":{"state":"ahead","ref":"main","revision":"rev","commits":1}}"#))
        XCTAssertNil(result.action)
        XCTAssertEqual(result.commands, "git pull --ff-only origin 'main'\nnpm ci")
    }
}
