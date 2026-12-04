import XCTest
@testable import Pokemux

/// navigation.md "Groups and workspace rows", "Search", "Notifications".
final class SidebarLayoutTests: XCTestCase {
    private func tree(_ json: String) throws -> Tree {
        let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Tree.self, from: Data(json.utf8))
    }

    private func workspace(_ id: String, _ title: String, tabs: [(String, String, String)] = [("t-\("")", "Terminal", "terminal")], description: String? = nil) -> String {
        let surfaces = tabs.map { #"{"id":"\#($0.0)","title":"\#($0.1)","type":"\#($0.2)"}"# }.joined(separator: ",")
        let desc = description.map { #","description":"\#($0)""# } ?? ""
        return #"{"id":"\#(id)","title":"\#(title)"\#(desc),"panes":[{"id":"p-\#(id)","surfaces":[\#(surfaces)]}]}"#
    }

    private func window(workspaces: [String], groups: String = "[]", notifications: String = "[]") throws -> (TreeWindow, [TreeNotification]) {
        let t = try tree(#"{"windows":[{"id":"w","workspaces":[\#(workspaces.joined(separator: ","))],"groups":\#(groups)}],"notifications":\#(notifications)}"#)
        return (t.windows[0], t.notifications)
    }

    func testCmuxTopLevelOrderKeepsAGroupWhereItsFirstWorkspaceAppearsAndEmptyGroupsGoLast() throws {
        let (w, _) = try window(
            workspaces: [workspace("a", "A", tabs: [("a1", "x", "terminal")]), workspace("g1", "G1 anchor", tabs: [("g1", "x", "terminal")]), workspace("b", "B", tabs: [("b1", "x", "terminal")]), workspace("g2", "G2", tabs: [("g2", "x", "terminal")])],
            groups: #"[{"id":"G","name":"Group","anchor_workspace_id":"g1","member_workspace_ids":["g1","g2"]},{"id":"E","name":"Empty","is_empty":true,"member_workspace_ids":[]}]"#)
        let entries = SidebarLayout.entries(window: w, query: "", screenText: { _ in nil })
        XCTAssertEqual(entries.map(\.id), ["a", "G", "b", "E"])
        guard case .group(let group) = entries[1] else { return XCTFail("a group block") }
        XCTAssertEqual(group.anchor?.id, "g1")
        XCTAssertEqual(group.members.map(\.id), ["g2"], "the anchor has no row of its own")
        guard case .group(let empty) = entries[3] else { return XCTFail("an empty group block") }
        XCTAssertNil(empty.anchor)
        XCTAssertEqual(empty.selectionTarget?.id, nil, "an empty group selects nothing")
    }

    func testTappingAGroupNameSelectsItsAnchorOrItsFirstMember() throws {
        let (w, _) = try window(
            workspaces: [workspace("m1", "M1"), workspace("m2", "M2")],
            groups: #"[{"id":"G","name":"No anchor","member_workspace_ids":["m1","m2"]}]"#)
        guard case .group(let group) = SidebarLayout.entries(window: w, query: "", screenText: { _ in nil })[0] else { return XCTFail() }
        XCTAssertNil(group.anchor)
        XCTAssertEqual(group.selectionTarget?.id, "m1")
    }

    func testSearchMatchesNameDescriptionAndTabsShowsTheMatchingTabsAndExpandsGroups() throws {
        let (w, _) = try window(
            workspaces: [workspace("a", "Alpha", tabs: [("a1", "build", "terminal"), ("a2", "logs", "terminal")], description: "web client"),
                         workspace("b", "Beta", tabs: [("b1", "shell", "terminal")])],
            groups: #"[{"id":"G","name":"Group","anchor_workspace_id":"b","member_workspace_ids":["b"]}]"#)
        let screens = ["a1": "compiling ok", "b1": "needle in the haystack"]
        let byDescription = SidebarLayout.entries(window: w, query: "web", screenText: { screens[$0] })
        XCTAssertEqual(byDescription.map(\.id), ["a"], "a group is hidden when neither its anchor nor a member matches")
        let byScreen = SidebarLayout.entries(window: w, query: "needle", screenText: { screens[$0] })
        XCTAssertEqual(byScreen.map(\.id), ["G"], "a match on the anchor's tab screen shows the group")
        let byTab = SidebarLayout.entries(window: w, query: "log", screenText: { screens[$0] })
        guard case .workspace(let row) = byTab[0] else { return XCTFail() }
        XCTAssertEqual(row.matchingTabs.map(\.id), ["a2"], "one indented button per matching tab")
        XCTAssertEqual(SidebarLayout.entries(window: w, query: "  ", screenText: { _ in nil }).map(\.id), [], "the query is lowercased, not trimmed")
    }

    func testTheSecondLineCountsEveryTabOfEveryPaneAndAlwaysSaysTabs() throws {
        let (w, _) = try window(workspaces: [workspace("a", "A", tabs: [("a1", "x", "terminal"), ("a2", "https://example.com", "browser")])])
        XCTAssertEqual(SidebarLayout.detail(w.workspaces[0]), "Shell · 2 tabs")
        let (single, _) = try window(workspaces: [workspace("b", "B", tabs: [("b1", "x", "terminal")])])
        XCTAssertEqual(SidebarLayout.detail(single.workspaces[0]), "Shell · 1 tabs")
    }

    func testOnlyAnUnreadNoticeThatNamesTheWorkspaceOrOneOfItsTabsMarksIt() throws {
        let (w, notes) = try window(
            workspaces: [workspace("a", "A", tabs: [("a1", "x", "terminal")]), workspace("b", "B", tabs: [("b1", "x", "terminal")])],
            notifications: #"[{"workspace_id":"a","surface_id":null,"title":"t","is_read":false},{"workspace_id":"b","surface_id":"elsewhere","title":"t","is_read":false},{"workspace_id":"b","surface_id":"b1","title":"t","is_read":true}]"#)
        XCTAssertTrue(SidebarLayout.needsAttention(w.workspaces[0], notifications: notes))
        XCTAssertFalse(SidebarLayout.needsAttention(w.workspaces[1], notifications: notes), "a notice for a tab it does not hold, or a read one, marks nothing")
    }
}
