import SwiftUI

/// `#sidebar`: brand bar, window picker, search, grouped workspaces, footer.
struct Sidebar: View {
    @ObservedObject var model: AppModel
    var close: () -> Void
    @State private var search = ""
    @State private var collapsed = Set<String>()
    @State private var renaming: TreeWorkspace?
    @State private var newName = ""
    @State private var creating = false

    var body: some View {
        VStack(spacing: 0) {
            brandBar
            windowSelect
            searchBar
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(sections, id: \.id) { section in
                        if let title = section.title { groupRow(section.id, title) }
                        if !collapsed.contains(section.id) { ForEach(section.workspaces) { row($0, indented: section.title != nil) } }
                    }
                }
                .padding(.horizontal, 8).padding(.bottom, 12)
            }
            footer
        }
        .background(Theme.chrome.ignoresSafeArea())
        .overlay(alignment: .trailing) { Theme.line.frame(width: 1).ignoresSafeArea() }
        .accessibilityIdentifier("sidebar")
        .alert("Rename workspace", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Save") { if let renaming { Task { await model.rename(workspace: renaming.id, to: newName) } } }
            Button("Cancel", role: .cancel) {}
        }
        .alert("New workspace", isPresented: $creating) {
            TextField("Name", text: $newName)
            Button("Create") { Task { await model.newWorkspace(name: newName); close() } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var brandBar: some View {
        HStack {
            Image("BrandMark").resizable().frame(width: 26, height: 26).clipShape(RoundedRectangle(cornerRadius: 6))
            Text("Pokemux").font(.system(size: 18, weight: .bold)).tracking(-0.7).foregroundStyle(Theme.ink).padding(.leading, 9)
            Spacer()
            Button { newName = ""; creating = true } label: { Image(systemName: "plus") }
                .buttonStyle(IconButtonStyle()).accessibilityLabel("Create workspace")
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
    }

    private var windowSelect: some View {
        VStack(alignment: .leading, spacing: 8) {
            Menu {
                ForEach(Array(model.windows.enumerated()), id: \.element.id) { index, window in
                    Button("Window \(index + 1)") { model.select(window: window.id) }
                }
            } label: {
                HStack {
                    Text("Window \((model.windows.firstIndex { $0.id == model.window?.id } ?? 0) + 1)").font(.system(size: 16))
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 12))
                }
                .foregroundStyle(Theme.ink).padding(.horizontal, 10).frame(height: 44)
                .background(Theme.paper, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.line, lineWidth: 1))
            }
            HStack(spacing: 6) {
                Circle().fill(Theme.green).frame(width: 6, height: 6)
                Text(model.client.origin.host() ?? "").font(.system(size: 10)).foregroundStyle(Theme.muted)
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 12)
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 15)).foregroundStyle(Theme.ink)
            TextField("Find a workspace…", text: $search).font(.system(size: 16)).foregroundStyle(Theme.ink)
                .textInputAutocapitalization(.never).autocorrectionDisabled().frame(height: 44)
            if !search.isEmpty {
                Button { search = "" } label: { Image(systemName: "xmark") }.buttonStyle(IconButtonStyle()).frame(width: 30)
            }
        }
        .padding(.horizontal, 9)
        .background(Theme.paper, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.line, lineWidth: 1))
        .padding(.horizontal, 16).padding(.bottom, 10)
    }

    private var footer: some View {
        HStack {
            Button { Task { await model.logout() } } label: {
                VStack(spacing: 4) { Image(systemName: "lock").font(.system(size: 17)); Text("Lock").font(.system(size: 10)) }
                    .foregroundStyle(Theme.muted).frame(maxWidth: .infinity, minHeight: 48)
            }
        }
        .padding(.horizontal, 8)
        .overlay(alignment: .top) { Theme.line.frame(height: 1) }
    }

    private struct Section { var id: String; var title: String?; var workspaces: [TreeWorkspace] }

    private var sections: [Section] {
        guard let window = model.window else { return [] }
        let query = search.trimmingCharacters(in: .whitespaces)
        let matches: (TreeWorkspace) -> Bool = { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
        let grouped = Set(window.groups.flatMap(\.memberWorkspaceIds))
        let loose = window.workspaces.filter { !grouped.contains($0.id) && matches($0) }
        let groups = window.groups.map { group in
            Section(id: group.id, title: group.name, workspaces: group.memberWorkspaceIds.compactMap { id in window.workspaces.first { $0.id == id } }.filter(matches))
        }
        return ([Section(id: "", title: nil, workspaces: loose)] + groups).filter { !$0.workspaces.isEmpty || query.isEmpty }
    }

    private func groupRow(_ id: String, _ title: String) -> some View {
        Button { if collapsed.contains(id) { collapsed.remove(id) } else { collapsed.insert(id) } } label: {
            HStack(spacing: 7) {
                Image(systemName: collapsed.contains(id) ? "chevron.right" : "chevron.down").font(.system(size: 11))
                Text(title).font(.system(size: 12, weight: .bold))
                Spacer()
            }
            .foregroundStyle(Theme.ink).padding(.leading, 14).frame(height: 44)
        }
        .padding(.top, 8)
    }

    private func row(_ workspace: TreeWorkspace, indented: Bool) -> some View {
        let selected = workspace.id == model.workspaceId
        let shape = RoundedRectangle(cornerRadius: 8)
        let tabs = workspace.panes.flatMap(\.surfaces).filter { $0.type == "terminal" }
        return HStack(spacing: 0) {
            Button { model.select(workspace: workspace.id); close() } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(workspace.title.isEmpty ? "Workspace" : workspace.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        Spacer(minLength: 0)
                        if model.hasUnread(workspace: workspace.id) { Circle().fill(Theme.green).frame(width: 6, height: 6) }
                    }
                    Text("\(tabs.first.map { $0.title.isEmpty ? "Terminal" : $0.title } ?? "Terminal") · \(tabs.count) tab\(tabs.count == 1 ? "" : "s")")
                        .font(.system(size: 10)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                .foregroundStyle(Theme.ink).padding(.leading, 11).padding(.trailing, 7).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Menu {
                Button("Rename") { newName = workspace.title; renaming = workspace }
                Button("Close", role: .destructive) { Task { await model.close(workspace: workspace.id) } }
            } label: { Image(systemName: "ellipsis").font(.system(size: 14)).foregroundStyle(Theme.muted).frame(width: 40, height: 44) }
        }
        .background(selected ? Theme.paper : .clear, in: shape)
        .overlay(selected ? shape.stroke(Theme.line, lineWidth: 1) : nil)
        .padding(.leading, indented ? 20 : 0).padding(.vertical, 2)
        .overlay(alignment: .leading) { if indented { Theme.line.frame(width: 1).padding(.leading, 20) } }
    }
}
