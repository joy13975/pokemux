import Foundation

/// The cmux window tree as the server returns it from `/api/tree` and `workspace.updated`.
struct Tree: Decodable, Equatable {
    var windows: [TreeWindow]
    var notifications: [TreeNotification] = []
}

struct TreeWindow: Decodable, Equatable, Identifiable {
    var id: String
    var selectedWorkspaceId: String?
    var workspaces: [TreeWorkspace]
    var groups: [TreeGroup] = []
}

struct TreeWorkspace: Decodable, Equatable, Identifiable {
    var id: String
    var title: String
    var description: String?
    var selected: Bool = false
    var panes: [TreePane]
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
    var memberWorkspaceIds: [String]
}

struct TreeNotification: Decodable, Equatable {
    var workspaceId: String
    var surfaceId: String?
    var isRead: Bool
}
