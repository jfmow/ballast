import Foundation

/// The kinds of thing Quick Clean can clear, each switched on or off by the person.
/// Only things a tool brings back are offered, apart from the Trash, which is off unless they turn it on.
public enum QuickClean: String, CaseIterable, Sendable, Identifiable {
    case xcode, docker, android, javascript, go, other, projects, trash

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .xcode: "Xcode caches and build data"
        case .docker: "Docker build cache"
        case .android: "Gradle and Android Studio caches"
        case .javascript: "JavaScript package caches"
        case .go: "Go modules and build cache"
        case .other: "Homebrew, Python and Rust caches"
        case .projects: "Builds in projects idle for 30 days"
        case .trash: "Empty the Trash"
        }
    }

    public var isOnByDefault: Bool { self != .projects && self != .trash }

    public static let defaults = Set(allCases.filter(\.isOnByDefault))

    /// What this option would clear, out of a scan's tool items and project builds.
    public func items(tools: [Item], projects: [Item], now: Date = .now) -> [Item] {
        switch self {
        case .trash:
            return tools.filter { $0.kind == "Trash" }
        case .projects:
            let idle = now.addingTimeInterval(-30 * 86400)
            return projects.filter { $0.rebuilds && ($0.date ?? now) < idle }
        default:
            return tools.filter { $0.group.rawValue == rawValue && $0.rebuilds }
        }
    }

    /// Everything the chosen options would clear, with nothing counted twice.
    public static func items(_ options: Set<QuickClean>, tools: [Item], projects: [Item], now: Date = .now) -> [Item] {
        let all = allCases.filter(options.contains).flatMap { $0.items(tools: tools, projects: projects, now: now) }
        return Cleaner.withoutNested(Array(Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }).values))
    }

    /// Measures only the folders Quick Clean clears from, plus Docker's build cache if Docker is already running.
    /// Project builds can only be found by reading every folder, so they come from the last full scan instead.
    public static func measure(home: String = NSHomeDirectory()) -> [Item] {
        let scanner = Scanner(home: home)
        let tree = DiskTree(roots: Catalogue.quickRoots(home: home).map(scanner.scan), artifacts: [])
        let tools = Catalogue(tree: tree, home: home).items() + Docker.report().items
        return tools.filter { $0.rebuilds || $0.kind == "Trash" }
    }

    /// Stored as a comma-separated list, so it fits in UserDefaults through @AppStorage.
    public static func decode(_ text: String) -> Set<QuickClean> {
        Set(text.split(separator: ",").compactMap { QuickClean(rawValue: String($0)) })
    }

    public static func encode(_ options: Set<QuickClean>) -> String {
        allCases.filter(options.contains).map(\.rawValue).joined(separator: ",")
    }
}
