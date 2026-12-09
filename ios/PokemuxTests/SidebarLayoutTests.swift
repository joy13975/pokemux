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

    func testReadingATabClearsItsNoticesAndItsWorkspacesButNotASiblings() throws {
        let (_, notes) = try window(workspaces: [workspace("a", "A", tabs: [("a1", "x", "terminal"), ("a2", "x", "terminal")])],
            notifications: #"[{"workspace_id":"a","surface_id":"a2","title":"t","is_read":false},{"workspace_id":"b","surface_id":null,"title":"t","is_read":false}]"#)
        XCTAssertTrue(SidebarLayout.readingClears("a2", in: "a", notifications: notes))
        XCTAssertFalse(SidebarLayout.readingClears("a1", in: "a", notifications: notes), "a sibling's notice stays")
        XCTAssertTrue(SidebarLayout.readingClears("b1", in: "b", notifications: notes), "a workspace notice clears with any of its tabs")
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

    /// Pinned: a, p; then group G (unpinned; anchor g, pinned member m1, unpinned member m2); then unpinned b, c. cmux keeps pinned entries first at every level.
    private func pinnedWindow() throws -> TreeWindow {
        let json = """
        {"id":"w","workspaces":[{"id":"a","title":"A","pinned":true,"panes":[]},{"id":"p","title":"P","pinned":true,"panes":[]},{"id":"g","title":"G","pinned":false,"panes":[]},{"id":"m1","title":"M1","pinned":true,"panes":[]},{"id":"m2","title":"M2","pinned":false,"panes":[]},{"id":"b","title":"B","pinned":false,"panes":[]},{"id":"c","title":"C","pinned":false,"panes":[]}],
         "groups":[{"id":"G","name":"Group","is_pinned":false,"anchor_workspace_id":"g","member_workspace_ids":["g","m1","m2"]}]}
        """
        let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(TreeWindow.self, from: Data(json.utf8))
    }

    func testADropAcrossThePinnedLineAsksForThePinOfTheRowItLandsBeside() throws {
        let window = try pinnedWindow()
        func pinned(_ source: String, _ target: WorkspaceDrop.Target, group: Bool = false) -> Bool?? {
            WorkspaceDrop.plan(source: source, moveGroup: group, target: target, window: window).map { $0.pinned }
        }
        XCTAssertEqual(pinned("b", .row("p", after: true)), .some(true), "an unpinned workspace dropped after the last pinned one is pinned")
        XCTAssertEqual(pinned("a", .row("b", after: false)), .some(false), "a pinned workspace dropped before an unpinned one is unpinned")
        XCTAssertEqual(pinned("a", .row("p", after: true)), .some(nil), "within its own section nothing changes")
        XCTAssertEqual(pinned("b", .row("c", after: true)), .some(nil))
        XCTAssertEqual(pinned("b", .row("m1", after: false)), .some(true), "inside a group the member's own pin decides")
        XCTAssertEqual(pinned("m1", .row("m2", after: false)), .some(false))
        XCTAssertEqual(pinned("a", .blank), .some(false), "blank space is the end of the unpinned section")
        XCTAssertEqual(pinned("b", .blank), .some(nil))
        XCTAssertEqual(pinned("a", .group("G")), .some(nil), "joining a group keeps the pin")
    }

    func testADraggedGroupCrossesThePinnedLineByPinningTheGroup() throws {
        let window = try pinnedWindow()
        XCTAssertEqual(try WorkspaceDrop.plan(source: "g", moveGroup: true, target: .row("a", after: false), window: window),
                       WorkspaceDrop.Move(workspace: "g", group: nil, before: "a", moveGroup: true, pinned: true), "the group's pin, not the anchor's")
        XCTAssertEqual(try WorkspaceDrop.plan(source: "g", moveGroup: true, target: .row("c", after: true), window: window)?.pinned, nil)
    }

    func testAPinTheServerLeftUnchangedIsNotTaken() throws {
        let window = try pinnedWindow()   // b is unpinned, a is pinned, group G is unpinned
        XCTAssertFalse(WorkspaceDrop.pinApplied(WorkspaceDrop.Move(workspace: "b", group: nil, before: "g", moveGroup: false, pinned: true), in: window))
        XCTAssertFalse(WorkspaceDrop.pinApplied(WorkspaceDrop.Move(workspace: "a", group: nil, before: "b", moveGroup: false, pinned: false), in: window))
        XCTAssertFalse(WorkspaceDrop.pinApplied(WorkspaceDrop.Move(workspace: "g", group: nil, before: "a", moveGroup: true, pinned: true), in: window))
        XCTAssertTrue(WorkspaceDrop.pinApplied(WorkspaceDrop.Move(workspace: "a", group: nil, before: "p", moveGroup: false, pinned: true), in: window))
        XCTAssertTrue(WorkspaceDrop.pinApplied(WorkspaceDrop.Move(workspace: "b", group: nil, before: nil, moveGroup: false), in: window), "a move that asks for no pin has nothing to check")
    }

    func testTheTreeReadsWhatIsPinned() throws {
        let window = try pinnedWindow()
        XCTAssertEqual(window.workspaces.filter(\.pinned).map(\.id), ["a", "p", "m1"])
        XCTAssertEqual(window.groups.map(\.isPinned), [false])
    }
}
