import CoreGraphics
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

/// Where a dragged tab lands: on a tab of its own pane, after it past its midpoint and before it otherwise (navigation.md NAV-73).
enum TabDrop {
    struct Slot: Equatable { var id: String, pane: String, minX: CGFloat, maxX: CGFloat }
    struct Drop: Equatable { var reference: String, after: Bool }

    static func target(source: String, finger: CGFloat, slots: [Slot]) -> Drop? {
        guard let from = slots.first(where: { $0.id == source }),
              let over = slots.first(where: { $0.id != source && $0.pane == from.pane && finger >= $0.minX && finger <= $0.maxX }) else { return nil }
        return Drop(reference: over.id, after: finger > (over.minX + over.maxX) / 2)
    }
}

/// Dropping a dragged workspace or group in the sidebar (navigation.md NAV-50 to NAV-53, NAV-146).
enum WorkspaceDrop {
    /// Where the rows, and the blocks of the groups, are in the list.
    struct Layout { var rows: [String: CGRect]; var groups: [String: CGRect] }

    enum Target: Equatable { case row(String, after: Bool), group(String), blank }

    struct Move: Equatable { var workspace: String; var group: String?; var before: String?; var moveGroup: Bool }

    /// A row is hit first (the upper half is before it, the lower after), then a group's block (header or blank space inside it), else blank space.
    static func target(finger: CGPoint, layout: Layout) -> Target? {
        if let (id, frame) = layout.rows.first(where: { $0.value.contains(finger) }) { return .row(id, after: finger.y > frame.midY) }
        if let (id, _) = layout.groups.first(where: { $0.value.contains(finger) }) { return .group(id) }
        return .blank
    }

    /// The `move-workspace` a drop asks for, or nil when it does nothing: over the source itself, or a group onto a group.
    static func plan(source: String, moveGroup: Bool, target: Target, window: TreeWindow) -> Move? {
        func group(of id: String) -> TreeGroup? { window.groups.first { $0.contains(id) } }
        /// The top-level blocks in order: an ungrouped workspace, or a group's first workspace.
        func blockHeads() -> [(head: String, group: String?)] {
            var seen = Set<String>(), result = [(String, String?)]()
            for workspace in window.workspaces {
                if let group = group(of: workspace.id) { if seen.insert(group.id).inserted { result.append((workspace.id, group.id)) } }
                else { result.append((workspace.id, nil)) }
            }
            return result
        }
        switch target {
        case .row(let id, let after):
            guard id != source else { return nil }
            if moveGroup {
                let blocks = blockHeads()
                let container = group(of: id)?.id
                guard let index = blocks.firstIndex(where: { $0.group == container && (container != nil || $0.head == id) }) else { return nil }
                let before = after ? (blocks.indices.contains(index + 1) ? blocks[index + 1].head : nil) : blocks[index].head
                return Move(workspace: source, group: nil, before: before, moveGroup: true)
            }
            if let group = group(of: id) {
                let members = group.memberWorkspaceIds.filter { $0 != group.anchor }
                guard let index = members.firstIndex(of: id) else { return nil }
                let before = after ? (members.indices.contains(index + 1) ? members[index + 1] : nil) : id
                return Move(workspace: source, group: group.id, before: before, moveGroup: false)
            }
            let blocks = blockHeads()
            guard let index = blocks.firstIndex(where: { $0.head == id && $0.group == nil }) else { return nil }
            let before = after ? (blocks.indices.contains(index + 1) ? blocks[index + 1].head : nil) : id
            return Move(workspace: source, group: nil, before: before, moveGroup: false)
        case .group(let id):
            guard !moveGroup else { return nil }
            return Move(workspace: source, group: id, before: nil, moveGroup: false)
        case .blank:
            return Move(workspace: source, group: nil, before: nil, moveGroup: moveGroup)
        }
    }
}
