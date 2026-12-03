import SwiftUI

struct Sidebar: View {
    @ObservedObject var model: AppModel
    var close: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(sections, id: \.title) { section in
                    if let title = section.title {
                        Text(title.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                            .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 4)
                    }
                    ForEach(section.workspaces) { workspace in row(workspace) }
                }
            }
            .padding(.vertical, 8)
        }
        .background(Theme.chrome.ignoresSafeArea())
        .accessibilityIdentifier("sidebar")
    }

    private struct Section { var title: String?; var workspaces: [TreeWorkspace] }

    private var sections: [Section] {
        guard let window = model.window else { return [] }
        let grouped = Set(window.groups.flatMap(\.memberWorkspaceIds))
        let loose = window.workspaces.filter { !grouped.contains($0.id) }
        let groups = window.groups.map { group in
            Section(title: group.name, workspaces: group.memberWorkspaceIds.compactMap { id in window.workspaces.first { $0.id == id } })
        }
        return [Section(title: nil, workspaces: loose)] + groups
    }

    private func row(_ workspace: TreeWorkspace) -> some View {
        let selected = workspace.id == model.workspaceId
        return Button { model.select(workspace: workspace.id); close() } label: {
            HStack(spacing: 8) {
                Text(workspace.title.isEmpty ? "Workspace" : workspace.title).lineLimit(1)
                Spacer(minLength: 0)
                if model.hasUnread(workspace: workspace.id) { Circle().fill(Theme.accent).frame(width: 7, height: 7) }
            }
            .font(.system(size: 15, weight: selected ? .semibold : .regular))
            .foregroundStyle(selected ? Theme.ink : Theme.muted)
            .padding(.horizontal, 14).frame(height: 40)
            .background(selected ? Theme.raised : .clear, in: RoundedRectangle(cornerRadius: 10))
            .padding(.horizontal, 6)
        }
    }
}
