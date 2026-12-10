import AppKit
#if SNAPSHOT
@testable import BallastCore
#else
import BallastCore
#endif
import SwiftUI

enum Page: Hashable {
    case home, files, folders, apps
    case app(String)
    case group(BallastCore.Group)
}

struct ClearReport {
    var cleared: Int64 = 0
    var trashed: Int64 = 0
    var failures: [Outcome] = []
}

@MainActor @Observable
final class Store {
    /// Idle until the window opens: the menu bar never starts a full scan.
    enum Phase: Equatable { case idle, scanning, ready, clearing(name: String, done: Int, total: Int) }

    private(set) var phase = Phase.idle
    private(set) var volume = Volume.current()
    private(set) var progress = BallastCore.Scanner.Progress()
    private(set) var tree: DiskTree?
    private(set) var items: [Item] = []
    private(set) var projects: [Item] = []
    private(set) var largeFiles: [Item] = []
    private(set) var apps: [AppInfo] = []
    private(set) var docker = DockerReport(state: .notInstalled)
    private(set) var startingDocker = false
    private(set) var hasFullDisk = Access.hasFullDisk
    private(set) var selected: [String: Item] = [:]
    private(set) var selection: [Item] = []
    private(set) var segments: [Segment] = []
    private(set) var page = Page.home
    var search = ""
    /// The folder open on the Folders page. Empty is the list of top-level places.
    var folder = NSHomeDirectory()
    var report: ClearReport?
    var confirming = false
    private(set) var scannedAt: Date?
    /// What Quick Clean can clear: from a full scan when there's been one, or from measuring only its own folders.
    private(set) var quickTools: [Item] = []
    private(set) var quickMeasuredAt: Date?
    private(set) var measuring = false

    init() {
        #if !SNAPSHOT
        // Keeps the menu bar's free space current between scans.
        Task { [weak self] in
            while true {
                // Reading free space costs next to nothing. The tolerance lets macOS fold this wake into others.
                try? await Task.sleep(for: .seconds(60), tolerance: .seconds(20))
                guard let self else { return }
                self.refreshVolume()
            }
        }
        #endif
    }

    private(set) var machineName = Host.current().localizedName ?? "This Mac"
    let home = NSHomeDirectory()
    private let guardrail = Guardrail()

    var selectedSize: Int64 { selection.reduce(0) { $0 + $1.size } }
    var trashSize: Int64 { selection.filter(\.goesToTrash).reduce(0) { $0 + $1.size } }
    var isReady: Bool { phase == .ready }

    // MARK: Scanning

    private var started = false

    /// The window and the menu bar can each be the first thing open, so whichever comes first starts it.
    func firstScan() async {
        guard !started else { return }
        started = true
        await scan()
    }

    func scan() async {
        #if SNAPSHOT
        if ProcessInfo.processInfo.environment["SNAPSHOT_DEMO"] != nil { return showDemo() }
        #endif
        phase = .scanning
        report = nil
        select(none: true)
        volume = .current()
        hasFullDisk = Access.hasFullDisk
        let scanner = BallastCore.Scanner(home: home, skipping: Access.skipped(home: home, fullDisk: hasFullDisk))
        progress = scanner.progress
        let home = home
        let work = Task.detached(priority: .userInitiated) {
            let roots = [home, "/Applications", "/Library", "/opt/homebrew"].filter { FileManager.default.fileExists(atPath: $0) }
            return DiskTree(roots: roots.map(scanner.scan), artifacts: scanner.artifacts)
        }
        let ticker = Task {
            while !Task.isCancelled {
                progress = scanner.progress
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
        tree = await work.value
        await rebuild()
        ticker.cancel()
        scannedAt = .now
        phase = .ready
    }

    func refreshVolume() {
        volume = .current()
        if isReady && tree != nil { segments = Segment.all(store: self) }
    }

    #if SNAPSHOT
    /// Made-up data for the screenshot in the README. Reads nothing from the disk.
    private func showDemo() {
        func gb(_ value: Double) -> Int64 { Int64(value * 1e9) }
        func item(_ group: BallastCore.Group, _ kind: String, _ size: Double, _ rebuilds: Bool, _ path: String? = nil) -> Item {
            Item(group: group, name: kind, detail: "", size: gb(size), rebuilds: rebuilds, action: .delete(path ?? "/demo/\(group)/\(kind)"), kind: kind)
        }
        func app(_ name: String, _ size: Double, installed: Bool) -> AppInfo {
            AppInfo(id: name, name: name, path: installed ? "/demo/\(name).app" : nil, version: nil, lastUsed: nil,
                    items: [item(.files, name, size, false)], systemPaths: [], mayBeShared: false)
        }
        machineName = "MacBook Pro"
        hasFullDisk = true
        volume = Volume(total: gb(494.4), free: gb(148.2))
        progress.files = 1_482_906
        docker = DockerReport(state: .running, diskSize: gb(24.6))
        items = [
            item(.xcode, "Runtimes", 16.1, false), item(.xcode, "Build data", 12.4, true), item(.xcode, "Device support", 9.2, true),
            item(.xcode, "Simulators", 7.8, false), item(.xcode, "Archives", 2.1, false),
            item(.docker, "Build cache", 13.2, true), item(.docker, "Images", 8.4, false), item(.docker, "Volumes", 1.3, false),
            item(.android, "Gradle", 7.4, true), item(.android, "Emulators", 5.6, false), item(.android, "Emulator images", 2.8, false),
            item(.javascript, "npm", 4.3, true), item(.javascript, "Bun", 1.5, true), item(.javascript, "Browsers", 1.1, true),
            item(.go, "Modules", 6.2, true), item(.go, "Build cache", 1.4, true),
            item(.other, "App caches", 5.9, false), item(.other, "Homebrew", 1.8, true), item(.other, "Python", 0.9, true),
        ]
        projects = [("weather-app", 4.2), ("online-shop", 2.9), ("recipe-site", 1.6), ("photo-blog", 0.9), ("todo-list", 0.4)].map {
            item(.projects, "node_modules", $0.1, true, home + "/demo/\($0.0)/node_modules")
        }
        apps = [("Photo Editor", 6.8), ("Web Browser", 5.1), ("Code Editor", 4.4), ("Music Player", 2.2), ("Notes", 0.9)].map { app($0.0, $0.1, installed: true) }
            + [("Old Game", 3.6), ("Chat App", 0.7), ("Video Tool", 0.3)].map { app($0.0, $0.1, installed: false) }
        largeFiles = [("holiday.mov", 4.7), ("backup.zip", 2.3), ("installer.dmg", 1.2)].map { item(.files, $0.0, $0.1, false, home + "/demo/\($0.0)") }
        segments = Segment.all(store: self).map {
            $0.id == "files" ? Segment(id: $0.id, title: $0.title, paint: $0.paint, size: gb(88), group: $0.group)
                : $0.id == "system" ? Segment(id: $0.id, title: $0.title, paint: $0.paint, size: $0.size - gb(88), group: nil) : $0
        }
        phase = .ready
    }
    #endif

    private func rebuild() async {
        guard let tree else { return }
        struct Lists: Sendable { var items, projects, files: [Item]; var docker: DockerReport; var apps: [AppInfo] }
        let fullDisk = hasFullDisk
        let lists = await Task.detached(priority: .userInitiated) {
            async let apps = Task.detached(priority: .userInitiated) {
                let found = AppFinder(tree: tree, fullDisk: fullDisk).find(remembering: AppHistory.load())
                AppHistory.save(found.history)
                return found.apps
            }.value
            let catalogue = Catalogue(tree: tree)
            let docker = Docker.report()
            let items = (catalogue.items() + Simulators.items() + docker.items).sorted { $0.size > $1.size }
            let projects = catalogue.projectItems().sorted { $0.size > $1.size }
            let files = catalogue.largeFiles(excluding: Set((items + projects).compactMap(\.path))).map(Self.item)
            return Lists(items: items, projects: projects, files: files, docker: docker, apps: await apps)
        }.value
        items = lists.items
        projects = lists.projects
        largeFiles = lists.files
        docker = lists.docker
        apps = lists.apps
        quickTools = items.filter { $0.rebuilds || $0.kind == "Trash" }
        quickMeasuredAt = .now
        volume = .current()
        segments = Segment.all(store: self)
    }

    nonisolated static func item(for node: Node) -> Item {
        Item(group: .files, name: node.name, detail: "", size: node.size, rebuilds: false, action: .trash(node.path), date: node.modified)
    }

    func startDocker() async {
        startingDocker = true
        defer { startingDocker = false }
        NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Docker.app"))
        for _ in 0..<45 {
            try? await Task.sleep(for: .seconds(2))
            let state = await Task.detached { Docker.report().state }.value
            if state == .running { break }
        }
        if isReady { await rebuild() }
    }

    // MARK: Selecting

    func items(in group: BallastCore.Group) -> [Item] {
        switch group {
        case .projects: projects
        case .files: largeFiles
        default: items.filter { $0.group == group }
        }
    }

    /// Files in Library and hidden folders usually belong to an installed app or tool.
    func belongsToApp(_ item: Item) -> Bool {
        let folders = item.id.dropFirst(home.count).split(separator: "/").dropLast()
        return folders.first == "Library" || folders.contains { $0.hasPrefix(".") }
    }

    func show(_ page: Page) {
        search = ""
        self.page = page
    }

    /// Small folders aren't kept in the tree, so those open in Finder.
    func canBrowse(_ path: String) -> Bool {
        guard let node = tree?.node(at: path) else { return false }
        return !node.isPackage && !node.children.isEmpty
    }

    func browse(_ path: String) {
        folder = path
        show(.folders)
    }

    var installedApps: [AppInfo] { apps.filter(\.isInstalled) }
    var deletedApps: [AppInfo] { apps.filter { !$0.isInstalled } }

    func running(_ app: AppInfo) -> NSRunningApplication? {
        app.isInstalled ? NSRunningApplication.runningApplications(withBundleIdentifier: app.id).first : nil
    }

    var bulkItems: [Item] { items.filter(\.rebuilds) }

    /// The row to show for a folder: a known cache keeps its own safer way of being cleared.
    func selectable(_ node: Node) -> Item? {
        let path = node.path
        if let known = (items + projects).first(where: { $0.path == path }) { return known }
        return path != Docker.diskImage && guardrail.canTrash(path) ? Self.item(for: node) : nil
    }

    func binding(_ item: Item) -> Binding<Bool> {
        Binding { self.selected[item.id] != nil } set: { on in
            self.selected[item.id] = on ? item : nil
            self.selectionChanged()
        }
    }

    func allSelected(_ items: [Item]) -> Bool { !items.isEmpty && items.allSatisfy { selected[$0.id] != nil } }

    func toggleAll(_ items: [Item]) {
        let clear = allSelected(items)
        for item in items { selected[item.id] = clear ? nil : item }
        selectionChanged()
    }

    func select(none: Bool) {
        selected = [:]
        selectionChanged()
    }

    private func selectionChanged() {
        if !selected.isEmpty { report = nil }
        selection = Cleaner.withoutNested(Array(selected.values)).sorted { $0.size > $1.size }
    }

    // MARK: Clearing

    func clear() async {
        let queue = Cleaner.inClearingOrder(selection)
        guard isReady || phase == .idle, !queue.isEmpty else { return }
        var result = ClearReport()
        for (index, item) in queue.enumerated() {
            phase = .clearing(name: item.name, done: index, total: queue.count)
            // A running app would write its files straight back, or lose work.
            let owner = item.goesToTrash ? apps.first { app in app.items.contains { $0.id == item.id } } : nil
            let outcome: Outcome
            if let owner, running(owner) != nil {
                outcome = Outcome(item: item, error: "Quit \(owner.name) first.")
            } else {
                outcome = await Task.detached(priority: .userInitiated) { Cleaner().clear(item) }.value
            }
            if outcome.error != nil {
                result.failures.append(outcome)
            } else if item.goesToTrash {
                result.trashed += item.size
            } else {
                result.cleared += item.size
            }
            if let path = item.path { tree?.refresh(path, home: home) }
        }
        if tree != nil { await rebuild() }
        select(none: true)
        report = result
        phase = tree == nil ? .idle : .ready
        if tree == nil { await measureQuick(force: true) }
        refreshVolume()
    }

    // MARK: Quick Clean

    func quickItems(_ options: Set<QuickClean>) -> [Item] {
        QuickClean.items(options, tools: quickTools, projects: projects)
    }

    /// Measures Quick Clean's folders, unless that was done in the last five minutes.
    func measureQuick(force: Bool = false) async {
        guard !measuring, phase == .idle || phase == .ready else { return }
        if !force, let quickMeasuredAt, quickMeasuredAt > .now.addingTimeInterval(-300) { return }
        measuring = true
        let home = home
        quickTools = await Task.detached(priority: .utility) { QuickClean.measure(home: home) }.value
        quickMeasuredAt = .now
        measuring = false
    }

    /// Replaces any selection with what the options pick, then clears it as usual.
    func quickClean(_ options: Set<QuickClean>) async {
        guard isReady || phase == .idle, !measuring else { return }
        selected = Dictionary(quickItems(options).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        selectionChanged()
        await clear()
    }

    func reveal(_ path: String) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
    func openTrash() { NSWorkspace.shared.open(URL(fileURLWithPath: home + "/.Trash")) }
    func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
    }
}
