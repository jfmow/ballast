import Foundation

/// Knows where developer tools keep things, and what happens when each one is removed.
public struct Catalogue {
    let tree: DiskTree
    let home: String
    static let smallest: Int64 = 5_000_000

    public init(tree: DiskTree, home: String = NSHomeDirectory()) {
        self.tree = tree
        self.home = home
    }

    private struct Known {
        let group: Group
        let path: String
        let name: String
        let detail: String
        var rebuilds = true
        var trash = false
        var kind = "Caches"
    }

    private static let known: [Known] = [
        Known(group: .xcode, path: "Library/Developer/Xcode/UserData/Previews", name: "SwiftUI preview data", detail: "Rebuilt when you open a preview", kind: "Build data"),
        Known(group: .xcode, path: "Library/Caches/com.apple.dt.Xcode", name: "Xcode cache", detail: "Rebuilt as you use Xcode"),
        Known(group: .xcode, path: "Library/Caches/org.swift.swiftpm", name: "Swift package cache", detail: "Packages download again when needed"),
        Known(group: .xcode, path: "Library/Caches/CocoaPods", name: "CocoaPods cache", detail: "Pods download again on the next install"),

        Known(group: .android, path: ".gradle/caches", name: "Gradle cache", detail: "Dependencies download again on the next build", kind: "Gradle"),
        Known(group: .android, path: ".gradle/wrapper", name: "Gradle versions", detail: "Each project downloads the version it needs", kind: "Gradle"),
        Known(group: .android, path: ".gradle/daemon", name: "Gradle daemon logs", detail: "Old logs. Nothing depends on them", kind: "Gradle"),
        Known(group: .android, path: ".gradle/jdks", name: "Java versions from Gradle", detail: "Downloaded again when a build needs them", kind: "Gradle"),
        Known(group: .android, path: "Library/Caches/Google/AndroidStudio", name: "Android Studio cache", detail: "Rebuilt when you open a project"),

        Known(group: .javascript, path: ".npm/_cacache", name: "npm cache", detail: "Packages download again when needed", kind: "npm"),
        Known(group: .javascript, path: ".npm/_npx", name: "npx packages", detail: "Downloaded again the next time you run them", kind: "npm"),
        Known(group: .javascript, path: ".npm/_prebuilds", name: "npm prebuilt binaries", detail: "Downloaded again on install", kind: "npm"),
        Known(group: .javascript, path: ".npm/_libvips", name: "Image library for sharp", detail: "Downloaded again on install", kind: "npm"),
        Known(group: .javascript, path: ".npm/_logs", name: "npm logs", detail: "Old logs. Nothing depends on them", kind: "npm"),
        Known(group: .javascript, path: ".bun/install/cache", name: "Bun cache", detail: "Packages download again when needed", kind: "Bun"),
        Known(group: .javascript, path: "Library/Caches/bun", name: "Bun runtime cache", detail: "Rebuilt as you use Bun", kind: "Bun"),
        Known(group: .javascript, path: "Library/Caches/node-gyp", name: "Node headers", detail: "Downloaded again when a native module builds"),
        Known(group: .javascript, path: "Library/Caches/Yarn", name: "Yarn cache", detail: "Packages download again when needed", kind: "Yarn"),
        Known(group: .javascript, path: ".yarn/berry/cache", name: "Yarn cache", detail: "Packages download again when needed", kind: "Yarn"),
        Known(group: .javascript, path: "Library/Caches/pnpm", name: "pnpm metadata cache", detail: "Downloaded again when needed", kind: "pnpm"),
        Known(group: .javascript, path: "Library/Caches/ms-playwright", name: "Playwright browsers", detail: "Run npx playwright install to get them back", kind: "Browsers"),
        Known(group: .javascript, path: ".cache/puppeteer", name: "Puppeteer browsers", detail: "Downloaded again on install", kind: "Browsers"),
        Known(group: .javascript, path: ".cache/prisma", name: "Prisma engines", detail: "Downloaded again on install"),
        Known(group: .javascript, path: "Library/Caches/Cypress", name: "Cypress", detail: "Run npx cypress install to get it back", kind: "Browsers"),
        Known(group: .javascript, path: "Library/Caches/electron", name: "Electron downloads", detail: "Downloaded again on install"),
        Known(group: .javascript, path: "Library/Caches/typescript", name: "TypeScript editor types", detail: "Your editor downloads them again"),

        Known(group: .other, path: "Library/Caches/Homebrew", name: "Homebrew downloads", detail: "Installed packages keep working", kind: "Homebrew"),
        Known(group: .other, path: ".cache/uv", name: "uv cache", detail: "Python packages download again when needed", kind: "Python"),
        Known(group: .other, path: "Library/Caches/uv", name: "uv cache", detail: "Python packages download again when needed", kind: "Python"),
        Known(group: .other, path: "Library/Caches/pip", name: "pip cache", detail: "Python packages download again when needed", kind: "Python"),
        Known(group: .other, path: "Library/Caches/pypoetry", name: "Poetry cache", detail: "May include Poetry’s virtual environments", rebuilds: false, kind: "Python"),
        Known(group: .other, path: ".cargo/registry", name: "Cargo registry", detail: "Crates download again on the next build", kind: "Rust"),
        Known(group: .other, path: ".cache/huggingface", name: "Hugging Face models", detail: "Large downloads, plus your saved login", rebuilds: false, kind: "AI models"),
        Known(group: .other, path: ".ollama/models", name: "Ollama models", detail: "You’d need to pull each model again", rebuilds: false, trash: true, kind: "AI models"),
        Known(group: .other, path: "Library/Application Support/MobileSync/Backup", name: "iPhone and iPad backups", detail: "Make sure you have another backup", rebuilds: false, trash: true, kind: "Backups"),
    ]

    public func items() -> [Item] {
        var items: [Item] = []
        func path(_ relative: String) -> String { home + "/" + relative }
        func children(_ relative: String) -> [Node] { tree.node(at: path(relative))?.children ?? [] }

        for known in Self.known {
            let full = path(known.path), size = tree.size(full)
            guard size >= Self.smallest else { continue }
            items.append(Item(group: known.group, name: known.name, detail: known.detail, size: size, rebuilds: known.rebuilds,
                              action: known.trash ? .trash(full) : .delete(full), kind: known.kind))
        }

        for node in children("Library/Developer/Xcode/DerivedData") where node.size >= Self.smallest {
            // Folders are named "Project-" plus 28 random letters.
            let parts = node.name.split(separator: "-")
            let isProject = parts.count > 1 && parts.last!.count == 28
            let name = isProject ? parts.dropLast().joined(separator: "-") + " build data"
                : node.name.replacingOccurrences(of: ".noindex", with: "") + ", shared by all projects"
            items.append(Item(group: .xcode, name: name, detail: "Xcode rebuilds it the next time you build",
                              size: node.size, rebuilds: true, action: .delete(node.path), date: node.modified, kind: "Build data"))
        }
        for system in ["iOS", "watchOS", "tvOS", "visionOS"] {
            for node in children("Library/Developer/Xcode/\(system) DeviceSupport") {
                items.append(Item(group: .xcode, name: "Device support, \(node.name)", detail: "Copied again when you plug in a device on this version",
                                  size: node.size, rebuilds: true, action: .delete(node.path), date: node.modified, kind: "Device support"))
            }
        }
        for day in children("Library/Developer/Xcode/Archives") {
            for node in day.children where node.name.hasSuffix(".xcarchive") && node.size >= Self.smallest {
                items.append(Item(group: .xcode, name: "Archive, \(node.name.replacingOccurrences(of: ".xcarchive", with: ""))",
                                  detail: "Holds the symbols that make crash reports for this build readable",
                                  size: node.size, rebuilds: false, action: .trash(node.path), date: node.modified, kind: "Archives"))
            }
        }

        for api in children("Library/Android/sdk/system-images") {
            items.append(Item(group: .android, name: "Emulator image, \(api.name)", detail: "Emulators on this version stop working until you download it again",
                              size: api.size, rebuilds: false, action: .delete(api.path), date: api.modified, kind: "Emulator images"))
        }
        for version in children("Library/Android/sdk/ndk") {
            items.append(Item(group: .android, name: "Android NDK \(version.name)", detail: "Native builds that use this version need it downloaded again",
                              size: version.size, rebuilds: false, action: .delete(version.path), date: version.modified, kind: "NDK"))
        }
        for device in children(".android/avd") where device.name.hasSuffix(".avd") {
            items.append(Item(group: .android, name: "\(device.name.dropLast(4).replacingOccurrences(of: "_", with: " ")) emulator",
                              detail: "Includes its apps and data. Remove its entry in Android Studio too",
                              size: device.size, rebuilds: false, action: .trash(device.path), date: device.modified, kind: "Emulators"))
        }

        items += goItems()

        let store = path("Library/pnpm/store")
        if tree.size(store) >= Self.smallest, Shell.find("pnpm") != nil {
            items.append(Item(group: .javascript, name: "pnpm store", detail: "Removes only packages no project uses, so expect less than this size",
                              size: tree.size(store), rebuilds: false, action: .command("pnpm", ["store", "prune"]), path: store, kind: "pnpm"))
        }
        let nodes = children(".nvm/versions/node")
        if nodes.count > 1 {
            for node in nodes {
                items.append(Item(group: .javascript, name: "Node \(node.name)", detail: "Includes its global packages. Check it isn’t your default version",
                                  size: node.size, rebuilds: false, action: .trash(node.path), date: node.modified, kind: "Node"))
            }
        }

        // Caches Ballast doesn't recognise are listed, but never picked in bulk.
        let claimed = items.compactMap(\.path)
        for folder in ["Library/Caches", ".cache"] {
            for node in children(folder) where node.size >= 50_000_000 && !node.name.hasPrefix("com.apple.") {
                let full = node.path
                if claimed.contains(where: { $0 == full || $0.hasPrefix(full + "/") }) { continue }
                items.append(Item(group: .other, name: "\(node.name) cache", detail: "Quit the app first. It should rebuild this itself",
                                  size: node.size, rebuilds: false, action: .delete(full), date: node.modified, kind: "App caches"))
            }
        }
        let trash = tree.size(path(".Trash"))
        if trash >= Self.smallest {
            items.append(Item(group: .other, name: "Trash", detail: "Everything in it is gone for good", size: trash, rebuilds: false,
                              action: .command("osascript", ["-e", "tell application \"Finder\" to empty trash"]), path: path(".Trash"), kind: "Trash"))
        }
        return items
    }

    /// Go's module cache and build cache, where `go env` says they are.
    static func goPaths() -> [String]? {
        guard Shell.find("go") != nil, let data = try? Shell.run("go", ["env", "GOMODCACHE", "GOCACHE"]) else { return nil }
        let paths = String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
        return paths.count == 2 ? paths : nil
    }

    /// Every folder that holds something Quick Clean may clear, none inside another.
    /// Measuring only these takes a moment, where a full scan reads the whole disk.
    public static func quickRoots(home: String = NSHomeDirectory()) -> [String] {
        let xcode = ["DerivedData", "iOS DeviceSupport", "watchOS DeviceSupport", "tvOS DeviceSupport", "visionOS DeviceSupport"]
        var paths = known.filter(\.rebuilds).map(\.path) + xcode.map { "Library/Developer/Xcode/" + $0 } + [".Trash"]
        paths = paths.map { home + "/" + $0 } + (goPaths() ?? [])
        var roots: [String] = []
        for path in Set(paths).sorted() where FileManager.default.fileExists(atPath: path) {
            if let last = roots.last, path.hasPrefix(last + "/") { continue }
            roots.append(path)
        }
        return roots
    }

    private func goItems() -> [Item] {
        guard let paths = Self.goPaths() else { return [] }
        return [
            Item(group: .go, name: "Go modules", detail: "Modules download again on the next build", size: tree.size(paths[0]),
                 rebuilds: true, action: .command("go", ["clean", "-modcache"]), path: paths[0], kind: "Modules"),
            Item(group: .go, name: "Go build cache", detail: "Your next build will be slower, then it’s back", size: tree.size(paths[1]),
                 rebuilds: true, action: .command("go", ["clean", "-cache"]), path: paths[1], kind: "Build cache"),
        ].filter { $0.size >= Self.smallest }
    }

    public func projectItems() -> [Item] {
        tree.artifacts.compactMap { artifact in
            let size = tree.size(artifact.path)
            guard size >= Self.smallest else { return nil }
            return Item(group: .projects, name: artifact.name, detail: ArtifactRules.explanation(artifact.name), size: size,
                        rebuilds: true, action: .delete(artifact.path), date: artifact.lastWorkedOn, kind: artifact.name)
        }
    }

    /// Large files that no other list already covers.
    public func largeFiles(excluding covered: Set<String>, atLeast minimum: Int64 = 50_000_000) -> [Node] {
        var found: [Node] = []
        let guardrail = Guardrail(home: home)
        func visit(_ node: Node, _ path: String) {
            if covered.contains(path) || path == Docker.diskImage { return }
            if !node.isFolder || node.isPackage {
                if node.size >= minimum && guardrail.canTrash(path) { found.append(node) }
                return
            }
            for child in node.children where child.size >= minimum { visit(child, path + "/" + child.name) }
        }
        for root in tree.roots where root.name == home { visit(root, root.name) }
        return found.sorted { $0.size > $1.size }
    }
}
