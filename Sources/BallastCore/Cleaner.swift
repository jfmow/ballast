import Foundation

public struct Outcome: Sendable {
    public let item: Item
    public let error: String?

    public init(item: Item, error: String?) {
        self.item = item
        self.error = error
    }
}

public struct Cleaner: Sendable {
    let guardrail: Guardrail

    public init(guardrail: Guardrail = Guardrail()) { self.guardrail = guardrail }

    /// Drops anything that sits inside another selected folder, so nothing is counted or removed twice.
    public static func withoutNested(_ items: [Item]) -> [Item] {
        let paths = Set(items.compactMap(\.path))
        return items.filter { item in
            guard let path = item.path else { return true }
            var parent = (path as NSString).deletingLastPathComponent
            while parent.count > 1 {
                if paths.contains(parent) { return false }
                parent = (parent as NSString).deletingLastPathComponent
            }
            return true
        }
    }

    /// Containers go last. A randomly named one holds the only record of which app its other folders belong to.
    public static func inClearingOrder(_ items: [Item]) -> [Item] {
        func isContainer(_ item: Item) -> Bool { item.path?.contains("/Library/Containers/") ?? false }
        return items.filter { !isContainer($0) } + items.filter(isContainer)
    }

    public func clear(_ item: Item) -> Outcome {
        do {
            switch item.action {
            case .delete(let path):
                guard guardrail.canDelete(path) else { throw CommandError(message: "Ballast won’t delete this location.") }
                try remove(path)
            case .trash(let path):
                guard guardrail.canTrash(path) else { throw CommandError(message: "Ballast won’t move this location to the Trash.") }
                do {
                    try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
                } catch where path.hasSuffix(".app") || (error as? CocoaError)?.code == .fileWriteNoPermission {
                    // App Store apps belong to the system. Finder can ask for an administrator's password.
                    // iCloud Drive (including a synced Desktop or Documents) can refuse Ballast even with
                    // Full Disk Access, but lets Finder move the same file to the Trash.
                    try Shell.run("osascript", ["-e", "on run argv", "-e", "tell application \"Finder\" to delete (POSIX file (item 1 of argv) as alias)",
                                                "-e", "end run", path], timeout: 300)
                }
            case .command(let tool, let arguments):
                try Shell.run(tool, arguments, timeout: 900)
            }
            return Outcome(item: item, error: nil)
        } catch {
            return Outcome(item: item, error: error.localizedDescription)
        }
    }

    private func remove(_ path: String) throws {
        let files = FileManager.default
        do {
            try files.removeItem(atPath: path)
        } catch {
            guard files.fileExists(atPath: path) else { return }
            // Package caches are often read-only. chmod -P leaves symlink targets alone.
            _ = try? Shell.run("chmod", ["-R", "-P", "u+w", path], timeout: 300)
            try files.removeItem(atPath: path)
        }
    }
}
