@testable import Pokemux
import XCTest

/// NAV-29a: returning to a workspace shows the tab last shown there, not cmux's selection on the Mac.
@MainActor
final class WorkspaceTabTests: XCTestCase {
    private func tree(closing closed: String? = nil) throws -> Tree {
        func workspace(_ id: String, _ tabs: [String]) -> String {
            let surfaces = tabs.filter { $0 != closed }.map { #"{"id":"\#($0)","title":"\#($0)","type":"terminal"}"# }.joined(separator: ",")
            return #"{"id":"\#(id)","title":"\#(id)","panes":[{"id":"p-\#(id)","selected_surface_id":"\#(tabs[0])","surfaces":[\#(surfaces)]}]}"#
        }
        let json = #"{"windows":[{"id":"w","workspaces":[\#(workspace("a", ["a1", "a2", "a3"])),\#(workspace("b", ["b1", "b2"]))]}]}"#
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Tree.self, from: Data(json.utf8))
    }

    func testReturningToAWorkspaceShowsTheTabLastShownThere() throws {
        let model = AppModel(defaults: .empty(#function))
        model.apply(tree: try tree())
        model.select(workspace: "a", tab: "a3")
        model.select(workspace: "b")
        XCTAssertEqual(model.surfaceId, "b1", "a workspace never shown opens on cmux's selected tab")
        model.select(workspace: "a")
        XCTAssertEqual(model.surfaceId, "a3")

        model.select(workspace: "b")
        model.apply(tree: try tree(closing: "a3"))
        model.select(workspace: "a")
        XCTAssertEqual(model.surfaceId, "a1", "a closed tab gives way to cmux's selected tab")
    }
}
