import CWalk
import Foundation
import os

/// A folder or a large file. Small things count towards their parent's size but get no node.
public final class Node: Identifiable, @unchecked Sendable {
    public let name: String
    public let isFolder: Bool
    /// Libraries, apps and bundles: folders that people treat as one file.
    public let isPackage: Bool
    public let modified: Date
    public internal(set) var size: Int64
    public internal(set) var children: [Node] = []
    public internal(set) weak var parent: Node?

    init(name: String, isFolder: Bool, isPackage: Bool = false, modified: Date, size: Int64) {
        self.name = name
        self.isFolder = isFolder
        self.isPackage = isPackage
        self.modified = modified
        self.size = size
    }

    public var id: ObjectIdentifier { ObjectIdentifier(self) }

    /// The root node's name is its full path.
    public var path: String {
        guard let parent else { return name }
        return parent.path + "/" + name
    }

    public func descendant(_ components: some Sequence<Substring>) -> Node? {
        var node = self
        for part in components {
            guard let next = node.children.first(where: { $0.name == part }) else { return nil }
            node = next
        }
        return node
    }
}

/// Build output found next to the file that can recreate it.
public struct Artifact: Sendable, Hashable {
    public let path: String
    public let project: String
    public let lastWorkedOn: Date
    public var name: String { (path as NSString).lastPathComponent }
}

public enum ArtifactRules {
    /// A folder only counts as build output when one of these files sits beside it.
    static let markers: [String: [String]] = [
        "node_modules": ["package.json"],
        ".next": ["package.json"], ".nuxt": ["package.json"], ".turbo": ["package.json"],
        ".svelte-kit": ["package.json"], ".parcel-cache": ["package.json"],
        "target": ["Cargo.toml", "pom.xml"],
        "Pods": ["Podfile"],
        ".build": ["Package.swift"],
        "build": ["build.gradle", "build.gradle.kts", "pubspec.yaml"],
        ".gradle": ["settings.gradle", "settings.gradle.kts"],
        ".venv": ["pyproject.toml", "requirements.txt"],
        "venv": ["pyproject.toml", "requirements.txt"],
        ".dart_tool": ["pubspec.yaml"],
    ]

    public static func explanation(_ name: String) -> String {
        switch name {
        case "node_modules": "Reinstall with your package manager"
        case "Pods": "Reinstall with pod install"
        case ".venv", "venv": "Recreate the environment and reinstall packages"
        default: "Recreated by the next build"
        }
    }

    /// Re-checked right before deleting, in case the project changed since the scan.
    public static func isArtifact(_ path: String) -> Bool {
        let url = URL(fileURLWithPath: path)
        guard let files = markers[url.lastPathComponent] else { return false }
        let folder = url.deletingLastPathComponent()
        return files.contains { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }
    }
}

public final class Scanner: @unchecked Sendable {
    public struct Progress: Sendable {
        public var files = 0
        public var bytes: Int64 = 0
        public var unreadable = 0
        public init() {}
    }

    private struct State {
        var progress = Progress()
        var linked = Set<UInt64>()
        var artifacts: [Artifact] = []
    }

    static let packageExtensions: Set<String> = [
        "app", "photoslibrary", "musiclibrary", "tvlibrary", "imovielibrary", "fcpbundle", "logicx", "band",
        "xcarchive", "framework", "bundle", "sparsebundle", "utm", "pvm", "vmwarevm", "rtfd", "pages", "numbers", "key",
    ]
    static let smallestFolder: Int64 = 1_000_000
    static let smallestFile: Int64 = 10_000_000

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let skipped: Set<String>
    private let home: String

    public init(home: String, skipping: Set<String> = []) {
        self.home = home
        self.skipped = skipping
    }

    public var progress: Progress { state.withLock { $0.progress } }
    public var artifacts: [Artifact] { state.withLock { $0.artifacts } }

    private struct Entry {
        let name: String
        let modified: Int64
    }

    private final class Listing {
        var folders: [Entry] = []
        var names = Set<String>()
        var keep: [Node] = []
        var linked: [(UInt64, Int64)] = []
        var size: Int64 = 0
        var files = 0
        var newest: Int64 = 0
    }

    public func scan(_ path: String) -> Node {
        let modified = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date) ?? .distantPast
        let name = (path as NSString).lastPathComponent
        let lookForProjects = !path.dropFirst(home.count).split(separator: "/").contains { $0.hasPrefix(".") || $0 == "Library" }
            && path.hasPrefix(home)
        return walk(path, name: path, package: Self.isPackage(name), modified: modified, depth: 0, projects: lookForProjects)
    }

    static func isPackage(_ name: String) -> Bool {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return false }
        return packageExtensions.contains(name[name.index(after: dot)...].lowercased())
    }

    private func walk(_ path: String, name: String, package: Bool, modified: Date, depth: Int, projects: Bool) -> Node {
        let node = Node(name: name, isFolder: true, isPackage: package, modified: modified, size: 0)
        let listing = Listing()
        let error = walk_list(path, { context, entry in
            let list = Unmanaged<Listing>.fromOpaque(context!).takeUnretainedValue()
            let e = entry!.pointee
            switch Int(e.type) {
            case WALK_DIR:
                // Opening a folder that only exists in iCloud would download it.
                if e.flags & UInt32(SF_DATALESS) != 0 { return }
                list.folders.append(Entry(name: String(cString: e.name), modified: e.modified))
            case WALK_FILE:
                let name = String(cString: e.name)
                list.names.insert(name)
                list.newest = max(list.newest, e.modified)
                list.files += 1
                if e.links > 1 {
                    list.linked.append((e.inode, e.allocated))
                } else {
                    list.size += e.allocated
                }
                if e.allocated >= Scanner.smallestFile {
                    list.keep.append(Node(name: name, isFolder: false,
                                          modified: Date(timeIntervalSince1970: TimeInterval(e.modified)), size: e.allocated))
                }
            default: break
            }
        }, Unmanaged.passUnretained(listing).toOpaque())

        let ownSize = state.withLock { s -> Int64 in
            var size = listing.size
            // A file with several hard links takes its space once.
            for (inode, bytes) in listing.linked where s.linked.insert(inode).inserted { size += bytes }
            s.progress.files += listing.files
            s.progress.bytes += size
            if error == EACCES || error == EPERM { s.progress.unreadable += 1 }
            return size
        }

        var artifacts = Set<String>()
        if projects {
            for folder in listing.folders {
                if let markers = ArtifactRules.markers[folder.name], markers.contains(where: listing.names.contains) {
                    artifacts.insert(folder.name)
                }
            }
            if !artifacts.isEmpty {
                // Building touches output folders, so judge activity by source files and commits.
                var last = listing.newest
                for folder in listing.folders where !artifacts.contains(folder.name) && !folder.name.hasPrefix(".") {
                    last = max(last, folder.modified)
                }
                var info = stat()
                if stat(path + "/.git/logs/HEAD", &info) == 0 { last = max(last, Int64(info.st_mtimespec.tv_sec)) }
                let date = Date(timeIntervalSince1970: TimeInterval(last))
                let found = artifacts.map { Artifact(path: path + "/" + $0, project: path, lastWorkedOn: date) }
                state.withLock { $0.artifacts += found }
            }
        }

        let folders = listing.folders.filter { !skipped.contains(path + "/" + $0.name) }
        var results = [Node?](repeating: nil, count: folders.count)
        let visit: (Int) -> Node = { i in
            let folder = folders[i]
            let hidden = folder.name.hasPrefix(".") || artifacts.contains(folder.name)
                || (path == self.home && ["Library", "go"].contains(folder.name))
            return self.walk(path + "/" + folder.name, name: folder.name, package: Self.isPackage(folder.name),
                             modified: Date(timeIntervalSince1970: TimeInterval(folder.modified)),
                             depth: depth + 1, projects: projects && !hidden)
        }
        if folders.count > 1 && depth < 7 {
            results.withUnsafeMutableBufferPointer { buffer in
                nonisolated(unsafe) let slots = buffer
                DispatchQueue.concurrentPerform(iterations: folders.count) { slots[$0] = visit($0) }
            }
        } else {
            for i in folders.indices { results[i] = visit(i) }
        }

        let children = results.compactMap { $0 }
        node.size = ownSize + children.reduce(0) { $0 + $1.size }
        if !package {
            node.children = (children.filter { $0.size >= Self.smallestFolder } + listing.keep).sorted { $0.size > $1.size }
            for child in node.children { child.parent = node }
        }
        return node
    }
}

/// The scanned folders, kept up to date as things are cleared.
public final class DiskTree: @unchecked Sendable {
    public private(set) var roots: [Node]
    public private(set) var artifacts: [Artifact]

    public init(roots: [Node], artifacts: [Artifact]) {
        self.roots = roots
        self.artifacts = artifacts
    }

    public func node(at path: String) -> Node? {
        for root in roots {
            if path == root.name { return root }
            if path.hasPrefix(root.name + "/") {
                return root.descendant(path.dropFirst(root.name.count + 1).split(separator: "/"))
            }
        }
        return nil
    }

    public func size(_ path: String) -> Int64 { node(at: path)?.size ?? 0 }

    /// Measures a path again after something was removed from it.
    public func refresh(_ path: String, home: String) {
        guard let old = node(at: path), let parent = old.parent else { return }
        var replacement: Node?
        if FileManager.default.fileExists(atPath: path) {
            if old.isFolder {
                let fresh = Scanner(home: home).scan(path)
                let renamed = Node(name: old.name, isFolder: true, isPackage: old.isPackage, modified: old.modified, size: fresh.size)
                renamed.children = fresh.children
                for child in renamed.children { child.parent = renamed }
                replacement = renamed
            } else {
                replacement = old
            }
        } else {
            artifacts.removeAll { $0.path == path || $0.path.hasPrefix(path + "/") }
        }
        let change = (replacement?.size ?? 0) - old.size
        parent.children.removeAll { $0 === old }
        if let replacement {
            replacement.parent = parent
            parent.children.append(replacement)
        }
        var ancestor: Node? = parent
        while let node = ancestor {
            node.size += change
            node.children.sort { $0.size > $1.size }
            ancestor = node.parent
        }
    }
}
