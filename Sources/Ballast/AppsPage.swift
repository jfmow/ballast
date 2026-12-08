import AppKit
import BallastCore
import SwiftUI

struct AppIcon: View {
    let app: AppInfo
    let size: CGFloat
    var body: some View {
        SwiftUI.Group {
            if let path = app.path {
                Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable()
            } else {
                Image(systemName: "app.dashed").resizable().scaledToFit().fontWeight(.light).foregroundStyle(Paint.muted).padding(size * 0.1)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct AppsPage: View {
    @Environment(Store.self) private var store
    @State private var filter = ""
    @AppStorage("appOrder") private var order = "size"

    private func shown(_ apps: [AppInfo]) -> [AppInfo] {
        let found = apps.filter { filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter) || $0.id.localizedCaseInsensitiveContains(filter) }
        return switch order {
        case "name": found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case "used": found.sorted { ($0.lastUsed ?? .distantPast) < ($1.lastUsed ?? .distantPast) }
        default: found
        }
    }

    var body: some View {
        let deleted = shown(store.deletedApps), installed = shown(store.installedApps)
        VStack(spacing: 12) {
            PageTitle(title: "Apps", detail: "Click an app to see every file it keeps. Tick it to remove the app and those files together.") {
                FilterField(prompt: "Filter…", text: $filter)
                Menu {
                    Picker("Order", selection: $order) {
                        Text("Largest first").tag("size")
                        Text("Least recently used first").tag("used")
                        Text("By name").tag("name")
                    }
                    .pickerStyle(.inline)
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .menuStyle(.button).buttonStyle(OutlineButton(square: true)).menuIndicator(.hidden).fixedSize()
                .help("Change the order").accessibilityLabel("Change the order")
            }
            .padding(16).card()
            if !store.hasFullDisk {
                HStack(spacing: 12) {
                    Dot(paint: Paint.warn, size: 8)
                    Text("Many apps keep their files where Ballast can’t look yet. Turn on Full Disk Access, then scan again, to see all of them.")
                        .font(.system(size: 13)).foregroundStyle(Paint.ink)
                    Spacer()
                    Button("Allow Full Disk Access") { store.openPrivacySettings() }.buttonStyle(OutlineButton())
                }
                .padding(16).card()
            }
            if deleted.isEmpty && installed.isEmpty { EmptyCard(title: "No matches", detail: "Try a different filter.") }
            if !deleted.isEmpty {
                AppTable(title: "Left by deleted apps", detail: "These apps are gone, but their files are still here", apps: deleted)
            }
            if !installed.isEmpty {
                AppTable(title: "Installed", detail: "Sizes include the app and the files it keeps in your Library", apps: installed)
            }
        }
    }
}

struct AppTable: View {
    @Environment(Store.self) private var store
    let title: String
    let detail: String
    let apps: [AppInfo]

    var body: some View {
        let largest = Double(max(apps.map(\.size).max() ?? 1, 1))
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 16, weight: .semibold)).tracking(-0.2)
                    Text(detail).font(.system(size: 12.5)).foregroundStyle(Paint.muted)
                }
                Spacer()
                Text(apps.reduce(0) { $0 + $1.size }.size).font(.system(size: 16, weight: .semibold)).monospacedDigit()
            }
            .padding(16)
            LazyVStack(spacing: 0) {
                ForEach(apps) { app in
                    Line()
                    AppRow(app: app, share: Double(app.size) / largest)
                }
            }
        }
        .foregroundStyle(Paint.ink)
        .card()
    }
}

private struct AppRow: View {
    @Environment(Store.self) private var store
    let app: AppInfo
    let share: Double
    @State private var hovering = false

    private var note: String {
        if !app.isInstalled { return app.id }
        return app.dataSize > 0 ? "App \(app.appSize.short), files \(app.dataSize.short)" : "App \(app.appSize.short)"
    }

    var body: some View {
        HStack(spacing: 0) {
            Button { store.toggleAll(app.items) } label: {
                Checkbox(on: store.allSelected(app.items)).frame(width: 48, height: 50).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityLabel("Select \(app.name) and all its files")
            Button { store.show(.app(app.id)) } label: {
                HStack(spacing: 12) {
                    AppIcon(app: app, size: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 7) {
                            Text(app.name).font(.system(size: 13, weight: .medium))
                            if store.running(app) != nil { Dot(paint: Paint.good, size: 6).help("Running") }
                        }
                        Text(note).font(.system(size: 12)).monospacedDigit().foregroundStyle(Paint.muted)
                    }
                    .lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(app.lastUsed.map { "Used \($0.ago)" } ?? "").font(.system(size: 12.5)).foregroundStyle(Paint.muted).frame(width: 150, alignment: .leading)
                    Text(app.size.short).font(.system(size: 13, weight: .medium)).monospacedDigit().frame(width: 66, alignment: .leading)
                    Meter(share: share).frame(width: 170)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Paint.muted)
                }
                .foregroundStyle(Paint.ink).padding(.trailing, 16).frame(height: 50).contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .background(hovering ? Paint.hover.opacity(0.6) : .clear)
        .onHover { hovering = $0 }
        .contextMenu { if let path = app.path ?? app.items.first?.path { PathMenu(path: path) } }
    }
}

struct AppPage: View {
    @Environment(Store.self) private var store
    let id: String

    var body: some View {
        if let app = store.apps.first(where: { $0.id.lowercased() == id.lowercased() }) {
            // Checks every second, so the page notices when the app quits.
            TimelineView(.periodic(from: .now, by: 1)) { _ in page(app, running: store.running(app)) }
        } else {
            EmptyCard(title: "Nothing left", detail: "This app and all the files Ballast knew about are gone.")
        }
    }

    private func page(_ app: AppInfo, running: NSRunningApplication?) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                AppIcon(app: app, size: 48)
                VStack(alignment: .leading, spacing: 7) {
                    Text(app.name).font(.system(size: 21, weight: .semibold)).tracking(-0.4)
                    Facts(facts: facts(app, running: running != nil))
                }
                Spacer()
                if let running { Button("Quit \(app.name)") { running.terminate() }.buttonStyle(OutlineButton()) }
                Button(store.allSelected(app.items) ? "Deselect all" : app.isInstalled ? "Select app and all files" : "Select all files") { store.toggleAll(app.items) }
                    .buttonStyle(PrimaryButton())
            }
            .foregroundStyle(Paint.ink).padding(16).card()

            if !store.hasFullDisk {
                note("Ballast can’t look inside app containers yet, so some files may be missing here. Turn on Full Disk Access, then scan again.")
            }
            if app.mayBeShared {
                note("Another app from the same company is still installed. Check that it doesn’t use these files.")
            }
            if running != nil {
                note("Quit \(app.name) before removing it. Ballast skips the files of apps that are running.")
            }
            ItemTable(title: app.isInstalled ? "App and files" : "Files left behind", detail: "Everything here goes to the Trash, so you can put it back",
                      items: app.items, caution: true, showsPath: true, browsable: true)
            if !app.systemPaths.isEmpty { system(app) }
        }
    }

    private func facts(_ app: AppInfo, running: Bool) -> [Facts.Fact] {
        var facts: [Facts.Fact] = [.init(dot: running ? Paint.good : app.isInstalled ? Paint.files : Paint.warn,
                                         text: running ? "Running" : app.isInstalled ? "Not running" : "Deleted"),
                                   .init(icon: "internaldrive", text: app.size.size)]
        if let version = app.version { facts.append(.init(icon: "tag", text: version)) }
        if let used = app.lastUsed { facts.append(.init(icon: "clock", text: "Used \(used.ago)")) }
        facts.append(.init(icon: "number", text: app.id))
        return facts
    }

    private func note(_ text: String) -> some View {
        HStack(spacing: 10) {
            Dot(paint: Paint.warn, size: 8)
            Text(text).font(.system(size: 13)).foregroundStyle(Paint.ink)
            Spacer()
        }
        .padding(.horizontal, 16).padding(.vertical, 12).card()
    }

    private func system(_ app: AppInfo) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Remove these yourself").font(.system(size: 16, weight: .semibold)).tracking(-0.2)
                Text("They’re shared by everyone on this Mac, so Finder will ask for an administrator’s password").font(.system(size: 12.5)).foregroundStyle(Paint.muted)
            }
            .padding(16)
            ForEach(app.systemPaths, id: \.self) { path in
                Line()
                HStack {
                    Text(path).font(.system(size: 13)).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    Spacer()
                    Button("Show in Finder") { store.reveal(path) }.buttonStyle(OutlineButton())
                }
                .padding(.horizontal, 16).frame(height: 50)
            }
        }
        .foregroundStyle(Paint.ink).card()
    }
}
