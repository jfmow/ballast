import Foundation

public enum Group: String, CaseIterable, Sendable, Identifiable {
    case xcode, docker, android, javascript, go, projects, other
    /// Files and folders picked by hand. Not a toolchain, so it has no paint of its own.
    case files

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .xcode: "Xcode"
        case .docker: "Docker"
        case .android: "Android and Gradle"
        case .javascript: "JavaScript"
        case .go: "Go"
        case .projects: "Project builds"
        case .other: "Other tools and caches"
        case .files: "Your files"
        }
    }
    public static let toolchains: [Group] = [.xcode, .docker, .android, .javascript, .go, .other]
}

public enum Action: Sendable, Hashable {
    /// Removed for good. Only for things that a tool can recreate.
    case delete(String)
    case trash(String)
    /// The owning tool removes it, because deleting the files behind its back would break it.
    case command(String, [String])
}

public struct Item: Identifiable, Sendable, Hashable {
    public let id: String
    public let group: Group
    public let name: String
    public let detail: String
    public let size: Int64
    /// True when a tool rebuilds or downloads it again. Bulk selection only ever picks these.
    public let rebuilds: Bool
    public let action: Action
    /// Where it lives on disk, if it has a place of its own.
    public let path: String?
    public let date: Date?
    /// What sort of thing it is, so a summary can add up all simulators or all archives.
    public let kind: String

    public init(group: Group, name: String, detail: String, size: Int64, rebuilds: Bool, action: Action,
                path: String? = nil, date: Date? = nil, kind: String = "Other") {
        switch action {
        case .delete(let p), .trash(let p):
            id = p
            self.path = path ?? p
        case .command(let tool, let arguments):
            id = ([tool] + arguments).joined(separator: " ")
            self.path = path
        }
        self.group = group
        self.name = name
        self.detail = detail
        self.size = size
        self.rebuilds = rebuilds
        self.action = action
        self.date = date
        self.kind = kind
    }

    public var goesToTrash: Bool { if case .trash = action { true } else { false } }
}

public struct Volume: Sendable, Equatable {
    public var total: Int64
    public var free: Int64
    public var used: Int64 { total - free }

    public static func current() -> Volume {
        var info = statfs()
        guard statfs(NSHomeDirectory(), &info) == 0 else { return Volume(total: 0, free: 0) }
        return Volume(total: Int64(info.f_blocks) * Int64(info.f_bsize), free: Int64(info.f_bavail) * Int64(info.f_bsize))
    }
}

public enum Access {
    /// macOS has no way to ask, so this tries places that only open with Full Disk Access.
    /// Which of them exist varies between macOS versions and Macs, so one success is enough.
    public static var hasFullDisk: Bool {
        let library = NSHomeDirectory() + "/Library/"
        return canOpenAny([library + "Safari", library + "Mail", library + "Cookies", library + "Application Support/com.apple.TCC/TCC.db",
                           "/Library/Application Support/com.apple.TCC/TCC.db"])
    }

    static func canOpenAny(_ paths: [String]) -> Bool {
        paths.contains { path in
            let fd = open(path, O_RDONLY | O_CLOEXEC)
            if fd >= 0 { close(fd) }
            return fd >= 0
        }
    }

    /// Cloud folders are never scanned: removing something there removes it from every device.
    public static func skipped(home: String, fullDisk: Bool) -> Set<String> {
        var paths = ["Mobile Documents", "CloudStorage"]
        if !fullDisk {
            // Without permission each of these would raise its own system prompt.
            paths += ["Containers", "Group Containers", "Daemon Containers", "Mail", "Messages", "Safari", "Calendars",
                      "Application Support/AddressBook", "Application Support/CallHistoryDB",
                      "Application Support/MobileSync", "Application Support/com.apple.TCC"]
        }
        var result = Set(paths.map { home + "/Library/" + $0 })
        if !fullDisk {
            result.insert(home + "/.Trash")
            result.insert(home + "/Pictures/Photos Library.photoslibrary")
            result.insert(home + "/Music/Music")
        }
        return result
    }
}
