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

/// navigation.md NAV-73, NAV-74: where a dragged tab lands.
final class TabDropTests: XCTestCase {
    private let frames = [
        TabDrop.Slot(id: "a", pane: "p1", minX: 0, maxX: 100), TabDrop.Slot(id: "b", pane: "p1", minX: 101, maxX: 201),
        TabDrop.Slot(id: "c", pane: "p2", minX: 202, maxX: 302),
    ]

    func testTheTabGoesAfterATargetWhenTheFingerIsPastItsMidpointOtherwiseBefore() {
        XCTAssertEqual(TabDrop.target(source: "a", finger: 160, slots: frames), TabDrop.Drop(reference: "b", after: true))
        XCTAssertEqual(TabDrop.target(source: "a", finger: 120, slots: frames), TabDrop.Drop(reference: "b", after: false))
        XCTAssertEqual(TabDrop.target(source: "b", finger: 20, slots: frames), TabDrop.Drop(reference: "a", after: false))
    }

    func testOnlyTabsInTheSamePaneAreTargetsAndTheSourceItselfIsNone() {
        XCTAssertNil(TabDrop.target(source: "a", finger: 250, slots: frames), "c is in another pane")
        XCTAssertNil(TabDrop.target(source: "a", finger: 50, slots: frames), "over itself")
        XCTAssertNil(TabDrop.target(source: "a", finger: 900, slots: frames), "past every tab")
    }
}

/// navigation.md NAV-50 to NAV-55: what a dropped workspace or group asks cmux to do.
final class WorkspaceDropTests: XCTestCase {
    /// a, then group G (anchor g, members m1 m2), then b.
    private func window() throws -> TreeWindow {
        let json = """
        {"id":"w","workspaces":[{"id":"a","title":"A","panes":[]},{"id":"g","title":"G","panes":[]},{"id":"m1","title":"M1","panes":[]},{"id":"m2","title":"M2","panes":[]},{"id":"b","title":"B","panes":[]}],
         "groups":[{"id":"G","name":"Group","anchor_workspace_id":"g","member_workspace_ids":["g","m1","m2"]}]}
        """
        let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(TreeWindow.self, from: Data(json.utf8))
    }

    private let layout = WorkspaceDrop.Layout(
        rows: ["a": CGRect(x: 0, y: 0, width: 300, height: 50), "m1": CGRect(x: 0, y: 100, width: 300, height: 50), "m2": CGRect(x: 0, y: 150, width: 300, height: 50), "b": CGRect(x: 0, y: 300, width: 300, height: 50)],
        groups: ["G": CGRect(x: 0, y: 50, width: 300, height: 200)])

    func testTheFingerFindsARowAndWhichHalfItIsInAGroupOrBlankSpace() {
        XCTAssertEqual(WorkspaceDrop.target(finger: CGPoint(x: 10, y: 10), layout: layout), .row("a", after: false))
        XCTAssertEqual(WorkspaceDrop.target(finger: CGPoint(x: 10, y: 40), layout: layout), .row("a", after: true))
        XCTAssertEqual(WorkspaceDrop.target(finger: CGPoint(x: 10, y: 60), layout: layout), .group("G"), "the header")
        XCTAssertEqual(WorkspaceDrop.target(finger: CGPoint(x: 10, y: 225), layout: layout), .group("G"), "blank space inside the block")
        XCTAssertEqual(WorkspaceDrop.target(finger: CGPoint(x: 10, y: 280), layout: layout), .blank)
    }

    func testAWorkspaceDroppedBeforeARowGoesBeforeItAndJoinsItsGroup() throws {
        let plan = try WorkspaceDrop.plan(source: "b", moveGroup: false, target: .row("m1", after: false), window: window())
        XCTAssertEqual(plan, WorkspaceDrop.Move(workspace: "b", group: "G", before: "m1", moveGroup: false))
    }

    func testAfterARowMeansBeforeTheNextOneInItsContainerOrTheEnd() throws {
        let inGroup = try WorkspaceDrop.plan(source: "b", moveGroup: false, target: .row("m1", after: true), window: window())
        XCTAssertEqual(inGroup, WorkspaceDrop.Move(workspace: "b", group: "G", before: "m2", moveGroup: false))
        let lastInGroup = try WorkspaceDrop.plan(source: "b", moveGroup: false, target: .row("m2", after: true), window: window())
        XCTAssertEqual(lastInGroup, WorkspaceDrop.Move(workspace: "b", group: "G", before: nil, moveGroup: false), "the end of the group")
        let topLevel = try WorkspaceDrop.plan(source: "m1", moveGroup: false, target: .row("a", after: true), window: window())
        XCTAssertEqual(topLevel, WorkspaceDrop.Move(workspace: "m1", group: nil, before: "g", moveGroup: false), "before the next top-level block's first workspace, and ungrouped")
    }

    func testDroppingOnAGroupJoinsItAtTheEndAndOnBlankSpaceUngroupsToTheEnd() throws {
        XCTAssertEqual(try WorkspaceDrop.plan(source: "a", moveGroup: false, target: .group("G"), window: window()), WorkspaceDrop.Move(workspace: "a", group: "G", before: nil, moveGroup: false))
        XCTAssertEqual(try WorkspaceDrop.plan(source: "m2", moveGroup: false, target: .blank, window: window()), WorkspaceDrop.Move(workspace: "m2", group: nil, before: nil, moveGroup: false))
    }

    func testDraggingAGroupMovesItAsAWholeBeforeOrAfterTopLevelBlocks() throws {
        XCTAssertEqual(try WorkspaceDrop.plan(source: "g", moveGroup: true, target: .row("b", after: false), window: window()),
                       WorkspaceDrop.Move(workspace: "g", group: nil, before: "b", moveGroup: true))
        XCTAssertEqual(try WorkspaceDrop.plan(source: "g", moveGroup: true, target: .row("a", after: false), window: window()),
                       WorkspaceDrop.Move(workspace: "g", group: nil, before: "a", moveGroup: true))
        XCTAssertEqual(try WorkspaceDrop.plan(source: "g", moveGroup: true, target: .blank, window: window()),
                       WorkspaceDrop.Move(workspace: "g", group: nil, before: nil, moveGroup: true))
        XCTAssertNil(try WorkspaceDrop.plan(source: "g", moveGroup: true, target: .group("G"), window: window()), "a group cannot be dropped inside another")
    }

    func testMovingOverTheSourceItselfSendsNothing() throws {
        XCTAssertNil(try WorkspaceDrop.plan(source: "a", moveGroup: false, target: .row("a", after: true), window: window()))
    }
}
