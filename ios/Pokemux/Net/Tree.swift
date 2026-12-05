import Foundation

/// The cmux window tree as the server returns it from `/api/tree` and `workspace.updated`.
struct Tree: Decodable, Equatable {
    var windows: [TreeWindow]
    var notifications: [TreeNotification] = []

    private enum Keys: String, CodingKey { case windows, notifications }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        windows = try container.decode([TreeWindow].self, forKey: .windows)
        notifications = try container.decodeIfPresent([TreeNotification].self, forKey: .notifications) ?? []
    }
}

struct TreeWindow: Decodable, Equatable, Identifiable {
    var id: String
    var selectedWorkspaceId: String?
    var workspaces: [TreeWorkspace]
    var groups: [TreeGroup] = []

    private enum Keys: String, CodingKey { case id, selectedWorkspaceId, workspaces, groups }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        id = try container.decode(String.self, forKey: .id)
        selectedWorkspaceId = try container.decodeIfPresent(String.self, forKey: .selectedWorkspaceId)
        workspaces = try container.decode([TreeWorkspace].self, forKey: .workspaces)
        groups = try container.decodeIfPresent([TreeGroup].self, forKey: .groups) ?? []
    }
}

struct TreeWorkspace: Decodable, Equatable, Identifiable {
    var id: String
    var title: String
    var description: String?
    var selected: Bool = false
    var pinned: Bool = false
    var panes: [TreePane]

    private enum Keys: String, CodingKey { case id, title, description, selected, pinned, panes }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        description = try container.decodeIfPresent(String.self, forKey: .description)
        selected = try container.decodeIfPresent(Bool.self, forKey: .selected) ?? false
        pinned = try container.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        panes = try container.decode([TreePane].self, forKey: .panes)
    }
}

struct TreePane: Decodable, Equatable, Identifiable {
    var id: String
    var selectedSurfaceId: String?
    var surfaces: [TreeSurface]
}

struct TreeSurface: Decodable, Equatable, Identifiable {
    var id: String
    var title: String
    var type: String
    var url: String?
}

struct TreeGroup: Decodable, Equatable, Identifiable {
    var id: String
    var name: String
    var anchorWorkspaceId: String?
    var memberWorkspaceIds: [String] = []
    var isEmpty: Bool = false
    var isPinned: Bool = false

    private enum Keys: String, CodingKey { case id, name, anchorWorkspaceId, memberWorkspaceIds, isEmpty, isPinned }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        anchorWorkspaceId = try container.decodeIfPresent(String.self, forKey: .anchorWorkspaceId)
        memberWorkspaceIds = try container.decodeIfPresent([String].self, forKey: .memberWorkspaceIds) ?? []
        isEmpty = try container.decodeIfPresent(Bool.self, forKey: .isEmpty) ?? false
        isPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
    }

    /// The workspace the group header stands for; none when the group reports empty (navigation.md NAV-24).
    var anchor: String? { isEmpty ? nil : anchorWorkspaceId }

    func contains(_ workspace: String) -> Bool { memberWorkspaceIds.contains(workspace) || anchor == workspace }
}

struct TreeNotification: Decodable, Equatable {
    var workspaceId: String
    var surfaceId: String?
    var title: String = ""
    var isRead: Bool

    private enum Keys: String, CodingKey { case workspaceId, surfaceId, title, isRead }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        workspaceId = try container.decode(String.self, forKey: .workspaceId)
        surfaceId = try container.decodeIfPresent(String.self, forKey: .surfaceId)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        isRead = try container.decode(Bool.self, forKey: .isRead)
    }
}
