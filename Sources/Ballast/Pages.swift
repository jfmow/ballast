import BallastCore
import SwiftUI

struct Project: Identifiable {
    let id: String
    let items: [Item]
    var name: String { (id as NSString).lastPathComponent }
    var size: Int64 { items.total }
    var date: Date { items.compactMap(\.date).max() ?? .distantPast }

    /// Groups a monorepo's packages under the repository they belong to.
    @MainActor static func all(_ store: Store) -> [Project] {
        var roots: [String: String] = [:]
        func root(_ folder: String) -> String {
            if let known = roots[folder] { return known }
            var candidate = folder
            while candidate.count > store.home.count, !FileManager.default.fileExists(atPath: candidate + "/.git") {
                candidate = (candidate as NSString).deletingLastPathComponent
            }
            let result = candidate.count > store.home.count ? candidate : folder
            roots[folder] = result
            return result
        }
        return Dictionary(grouping: store.projects) { root((($0.path ?? "") as NSString).deletingLastPathComponent) }
            .map { Project(id: $0.key, items: $0.value) }
            .sorted { $0.size > $1.size }
    }
}

struct GroupPage: View {
    @Environment(Store.self) private var store
    let group: BallastCore.Group
    @State private var filter = ""

    var body: some View {
        let all = store.items(in: group)
        let items = all.filter { filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter) }
        let safe = items.filter(\.rebuilds), risky = items.filter { !$0.rebuilds }
        let stopped = group == .docker && store.docker.state == .stopped
        VStack(spacing: 12) {
            PageTitle(title: group.title, detail: group.summary) { FilterField(prompt: "Filter…", text: $filter) }
                .padding(16).card()
            if stopped {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Docker isn’t running").font(.system(size: 16, weight: .semibold))
                        Text("It uses \(store.docker.diskSize.size). Start it to see what’s inside.").font(.system(size: 13)).foregroundStyle(Paint.muted)
                    }
                    Spacer()
                    Button(store.startingDocker ? "Starting Docker…" : "Start Docker") { Task { await store.startDocker() } }
                        .buttonStyle(PrimaryButton()).disabled(store.startingDocker)
                }
                .foregroundStyle(Paint.ink).padding(16).card()
            } else if items.isEmpty {
                EmptyCard(title: all.isEmpty ? "Nothing to clear here" : "No matches",
                          detail: all.isEmpty ? "Scan again after you’ve used these tools for a while." : "Try a different filter.")
            }
            if !safe.isEmpty {
                ItemTable(title: "Comes back by itself", detail: "Your tools rebuild or download these again when they need them", items: safe)
            }
            if !risky.isEmpty {
                ItemTable(title: "Check first", detail: "These may hold data you can’t get back, or need setting up again", items: risky, caution: true)
            }
        }
    }
}

struct ProjectsPage: View {
    @Environment(Store.self) private var store
    @State private var filter = ""

    var body: some View {
        let projects = Project.all(store).filter { filter.isEmpty || $0.id.localizedCaseInsensitiveContains(filter) }
        let idle = projects.filter { $0.date < .now.addingTimeInterval(-30 * 86400) }.flatMap(\.items)
        let columns = split(projects)
        VStack(spacing: 12) {
            PageTitle(title: "Project builds", detail: BallastCore.Group.projects.summary) {
                FilterField(prompt: "Filter…", text: $filter)
                if !idle.isEmpty {
                    Button(store.allSelected(idle) ? "Deselect idle projects" : "Select \(idle.total.short) idle for 30 days") { store.toggleAll(idle) }
                        .buttonStyle(PrimaryButton())
                }
            }
            .padding(16).card()
            if projects.isEmpty {
                EmptyCard(title: "No build output found", detail: "Folders such as node_modules, .next and Pods show up here after you build a project.")
            }
            HStack(alignment: .top, spacing: 12) {
                ForEach(0..<2, id: \.self) { column in
                    VStack(spacing: 12) {
                        ForEach(columns[column]) { card($0) }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    /// Fills whichever column is shorter, so the two stay level.
    private func split(_ projects: [Project]) -> [[Project]] {
        var columns: [[Project]] = [[], []], heights = [0, 0]
        for project in projects {
            let i = heights[0] <= heights[1] ? 0 : 1
            columns[i].append(project)
            heights[i] += project.items.count * 34 + 74
        }
        return columns
    }

    private func card(_ project: Project) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { store.toggleAll(project.items) } label: { Checkbox(on: store.allSelected(project.items)) }
                    .buttonStyle(.plain).accessibilityLabel("Select all in \(project.name)")
                Text(project.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Spacer()
                Text("Worked on \(project.date.ago)").font(.system(size: 12)).foregroundStyle(Paint.muted).lineLimit(1)
                Text(project.size.short).font(.system(size: 13, weight: .medium)).monospacedDigit()
            }
            .padding(.horizontal, 16).frame(height: 42)
            .background(Paint.cardHeader)
            Line()
            VStack(spacing: 0) {
                ForEach(project.items) { item in
                    Toggle(isOn: store.binding(item)) {
                        HStack(spacing: 10) {
                            Text((item.path ?? "").dropFirst(project.id.count + 1)).foregroundStyle(Paint.muted).lineLimit(1).truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(item.size.short).fontWeight(.medium).monospacedDigit().frame(width: 62, alignment: .leading)
                            Meter(share: Double(item.size) / Double(max(project.size, 1))).frame(width: 110)
                        }
                        .font(.system(size: 13)).frame(height: 34)
                    }
                    .toggleStyle(RowToggle())
                    .contextMenu { PathMenu(path: item.path ?? "") }
                    .help(item.detail)
                }
            }
            .padding(.vertical, 5)
        }
        .foregroundStyle(Paint.ink)
        .card()
    }
}

struct FilesPage: View {
    @Environment(Store.self) private var store
    @State private var filter = ""
    @AppStorage("minimum") private var minimum = 100
    @AppStorage("oldest") private var oldest = false
    @AppStorage("appFiles") private var appFiles = false

    private var files: [Item] {
        let found = store.largeFiles.filter {
            $0.size >= Int64(minimum) * 1_000_000 && (appFiles || !store.belongsToApp($0))
                && (filter.isEmpty || $0.id.localizedCaseInsensitiveContains(filter))
        }
        return oldest ? found.sorted { ($0.date ?? .now) < ($1.date ?? .now) } : found
    }

    var body: some View {
        let files = files
        VStack(spacing: 12) {
            PageTitle(title: "Large files", detail: BallastCore.Group.files.summary) {
                FilterField(prompt: "Name or folder…", text: $filter)
                options
            }
            .padding(16).card()
            if files.isEmpty {
                EmptyCard(title: "No files match", detail: "Try a smaller size or a different filter.")
            } else {
                ItemTable(title: "Over \(Int64(minimum * 1_000_000).size)",
                          detail: appFiles ? "Includes files that apps rely on, so check before removing one" : "Leaves out files that apps rely on",
                          items: files, caution: true, showsPath: true)
            }
        }
    }

    private var options: some View {
        Menu {
            Picker("Size", selection: $minimum) {
                Text("Over 50 MB").tag(50)
                Text("Over 100 MB").tag(100)
                Text("Over 500 MB").tag(500)
                Text("Over 1 GB").tag(1000)
            }
            .pickerStyle(.inline)
            Picker("Order", selection: $oldest) {
                Text("Largest first").tag(false)
                Text("Oldest first").tag(true)
            }
            .pickerStyle(.inline)
            Toggle("Include files that apps rely on", isOn: $appFiles)
        } label: {
            Image(systemName: "slider.horizontal.3")
        }
        .menuStyle(.button).buttonStyle(OutlineButton(square: true)).menuIndicator(.hidden).fixedSize()
        .help("Size, order and app files")
        .accessibilityLabel("View options")
    }
}

struct SearchPage: View {
    @Environment(Store.self) private var store

    var body: some View {
        let found = (store.items + store.projects + store.largeFiles).filter {
            $0.name.localizedCaseInsensitiveContains(store.search) || ($0.path ?? "").localizedCaseInsensitiveContains(store.search)
        }.sorted { $0.size > $1.size }
        let safe = found.filter(\.rebuilds), risky = found.filter { !$0.rebuilds }
        let apps = store.apps.filter { $0.name.localizedCaseInsensitiveContains(store.search) || $0.id.localizedCaseInsensitiveContains(store.search) }
        VStack(spacing: 12) {
            PageTitle(title: "Results for “\(store.search)”",
                      detail: found.isEmpty && apps.isEmpty ? "Nothing matches. Try part of an app, project, tool or file name."
                          : "Apps, tools, projects and large files") {}
                .padding(16).card()
            if !apps.isEmpty { AppTable(title: "Apps", detail: "Installed apps and what deleted ones left behind", apps: apps) }
            if !safe.isEmpty {
                ItemTable(title: "Comes back by itself", detail: "Your tools rebuild or download these again when they need them", items: safe, showsPath: true)
            }
            if !risky.isEmpty {
                ItemTable(title: "Check first", detail: "These may hold data you can’t get back, or need setting up again", items: risky, caution: true, showsPath: true)
            }
        }
    }
}

struct FoldersPage: View {
    @Environment(Store.self) private var store

    var body: some View {
        // Looked up by path every time, because clearing something replaces nodes.
        let shown = store.folder
        let current = shown.isEmpty ? nil : store.tree?.node(at: shown)
        let rows = (current?.children ?? store.tree?.roots ?? []).sorted { $0.size > $1.size }
        let whole = Double(max(current?.size ?? store.volume.used, 1))
        VStack(spacing: 12) {
            PageTitle(title: "Folders", detail: "Anything you pick here goes to the Trash, except caches your tools can rebuild") {}
                .padding(16).card()
            VStack(spacing: 0) {
                crumbs(current).padding(12)
                if rows.isEmpty {
                    Line()
                    Text("Nothing large in here. Files under 10 MB and folders under 1 MB aren’t listed.")
                        .font(.system(size: 13)).foregroundStyle(Paint.muted).padding(16).frame(maxWidth: .infinity, alignment: .leading)
                }
                LazyVStack(spacing: 0) {
                    ForEach(rows) { node in
                        Line()
                        FolderRow(node: node, share: Double(node.size) / whole) { store.folder = node.path }
                    }
                }
            }
            .card()
        }
    }

    private func crumbs(_ node: Node?) -> some View {
        var trail: [Node] = []
        var next = node
        while let n = next { trail.insert(n, at: 0); next = n.parent }
        return HStack(spacing: 6) {
            Button("Disk") { store.folder = "" }.buttonStyle(OutlineButton())
            ForEach(trail) { step in
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Paint.muted)
                Button(step.path == store.home ? "Home" : (step.name as NSString).lastPathComponent) { store.folder = step.path }.buttonStyle(OutlineButton())
            }
            Spacer()
            if let node {
                Text(node.size.size).font(.system(size: 16, weight: .semibold)).monospacedDigit().foregroundStyle(Paint.ink)
                    .fixedSize().padding(.trailing, 4)
            }
        }
    }
}

private struct FolderRow: View {
    @Environment(Store.self) private var store
    let node: Node
    let share: Double
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        let item = store.selectable(node)
        let opens = node.isFolder && !node.isPackage && !node.children.isEmpty
        HStack(spacing: 0) {
            if let item {
                let on = store.binding(item)
                Button { on.wrappedValue.toggle() } label: { Checkbox(on: on.wrappedValue).frame(width: 48, height: 40).contentShape(.rect) }
                    .buttonStyle(.plain).accessibilityLabel("Select \(node.name)")
            } else {
                Image(systemName: "lock").font(.system(size: 11)).foregroundStyle(Paint.muted).frame(width: 48)
                    .help("Ballast won’t remove this as a whole. Open it to pick things inside.")
            }
            Button(action: opens ? open : { store.reveal(node.path) }) {
                HStack(spacing: 10) {
                    Image(systemName: node.isFolder && !node.isPackage ? "folder" : "doc").font(.system(size: 12)).foregroundStyle(Paint.muted).frame(width: 18)
                    Text((node.name as NSString).lastPathComponent).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(node.size.short).fontWeight(.medium).monospacedDigit().frame(width: 66, alignment: .leading)
                    Meter(share: share).frame(width: 220)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Paint.muted).opacity(opens ? 1 : 0)
                }
                .font(.system(size: 13)).foregroundStyle(Paint.ink)
                .padding(.trailing, 16).frame(height: 40).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(opens ? "Open \(node.name)" : "Show in Finder")
        }
        .background(hovering ? Paint.hover.opacity(0.6) : .clear)
        .onHover { hovering = $0 }
        .contextMenu { PathMenu(path: node.path) }
    }
}
