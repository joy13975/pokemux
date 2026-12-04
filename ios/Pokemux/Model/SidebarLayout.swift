import Foundation

/// What the sidebar lists, from the tree, the search query and the screen text received so far (navigation.md NAV-14 to NAV-27).
enum SidebarLayout {
    struct WorkspaceRow: Equatable, Identifiable {
        var workspace: TreeWorkspace
        /// While searching, the tabs that match, one indented button each (NAV-18).
        var matchingTabs: [TreeSurface]
        var id: String { workspace.id }
    }

    struct GroupBlock: Equatable, Identifiable {
        var group: TreeGroup
        var anchor: TreeWorkspace?
        var members: [WorkspaceRow]
        var id: String { group.id }

        /// Tapping the group name selects the anchor, else the first member, else nothing (NAV-23).
        var selectionTarget: TreeWorkspace? { anchor ?? members.first?.workspace }
    }

    enum Entry: Equatable, Identifiable {
        case workspace(WorkspaceRow)
        case group(GroupBlock)

        var id: String {
            switch self { case .workspace(let row): row.id; case .group(let block): block.id }
        }
    }

    /// The list keeps cmux's top-level order: a group is one block where its first workspace appears, and empty groups go last (NAV-21).
    static func entries(window: TreeWindow, query: String, screenText: (String) -> String?) -> [Entry] {
        let query = query.lowercased()
        let searching = !query.isEmpty
        func tabMatches(_ tab: TreeSurface) -> Bool {
            tab.title.lowercased().contains(query) || (screenText(tab.id)?.contains(query) ?? false)
        }
        func row(_ workspace: TreeWorkspace) -> WorkspaceRow? {
            let tabs = workspace.panes.flatMap(\.surfaces)
            let matching = searching ? tabs.filter(tabMatches) : []
            let text = [workspace.title, workspace.description ?? ""].joined(separator: " ").lowercased()
            if searching, !text.contains(query), matching.isEmpty { return nil }
            return WorkspaceRow(workspace: workspace, matchingTabs: matching)
        }
        func block(_ group: TreeGroup) -> GroupBlock? {
            let anchor = group.anchor.flatMap { id in window.workspaces.first { $0.id == id } }
            let members = group.memberWorkspaceIds.filter { $0 != group.anchor }.compactMap { id in window.workspaces.first { $0.id == id } }
            let rows = members.compactMap(row)
            let anchorMatches = anchor.map { row($0) != nil } ?? false
            if searching, !anchorMatches, rows.isEmpty { return nil }
            return GroupBlock(group: group, anchor: anchor, members: rows)
        }

        var entries = [Entry](), emitted = Set<String>()
        for workspace in window.workspaces {
            if let group = window.groups.first(where: { $0.contains(workspace.id) }) {
                guard emitted.insert(group.id).inserted else { continue }
                if let block = block(group) { entries.append(.group(block)) }
            } else if let row = row(workspace) {
                entries.append(.workspace(row))
            }
        }
        for group in window.groups where !emitted.contains(group.id) {
            if let block = block(group) { entries.append(.group(block)) }
        }
        return entries
    }

    /// "Shell · N tabs": N counts the tabs of every pane, and the word is always "tabs" (NAV-26).
    static func detail(_ workspace: TreeWorkspace) -> String { "Shell · \(workspace.panes.reduce(0) { $0 + $1.surfaces.count }) tabs" }

    /// A workspace needs attention for an unread notice that has no tab, or names one of its tabs (NAV-79, NAV-80).
    static func needsAttention(_ workspace: TreeWorkspace, notifications: [TreeNotification]) -> Bool {
        let tabs = Set(workspace.panes.flatMap(\.surfaces).map(\.id))
        return notifications.contains { $0.workspaceId == workspace.id && !$0.isRead && ($0.surfaceId == nil || tabs.contains($0.surfaceId!)) }
    }

    static func tabHasUnread(_ tab: String, in workspace: String, notifications: [TreeNotification]) -> Bool {
        notifications.contains { $0.workspaceId == workspace && $0.surfaceId == tab && !$0.isRead }
    }
}
