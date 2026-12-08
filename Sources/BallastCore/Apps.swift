import AppKit
import Foundation
import Security

/// What an app calls itself. Saved after each scan, so its files can be recognised once it's gone.
public struct AppIdentity: Codable, Sendable, Hashable {
    public var id: String
    public var name: String
    /// Bundle IDs of the app and the helpers inside it.
    var ids: [String]
    /// Folder names it may use, such as "Code" for Visual Studio Code.
    var names: [String]
    /// Shared containers listed in its signature.
    var groups: [String] = []
    /// Places that no rule would find, relative to the home folder.
    var extras: [String] = []
}

public struct AppInfo: Identifiable, Sendable {
    public let id: String
    public let name: String
    /// Nil once the app has been deleted.
    public let path: String?
    public let version: String?
    public let lastUsed: Date?
    public let items: [Item]
    /// Files outside the home folder. Only an administrator can remove these.
    public let systemPaths: [String]
    /// Another app from the same company is installed and might use these files too.
    public let mayBeShared: Bool

    public var isInstalled: Bool { path != nil }
    public var size: Int64 { items.reduce(0) { $0 + $1.size } }
    public var appSize: Int64 { items.first { $0.path == path }?.size ?? 0 }
    public var dataSize: Int64 { size - appSize }
}

public struct AppFinder {
    let tree: DiskTree
    let home: String
    let fullDisk: Bool
    let appFolders: [String]
    let systemLibrary: String
    let isRegistered: (String) -> Bool
    let guardrail: Guardrail

    public init(tree: DiskTree, home: String = NSHomeDirectory(), fullDisk: Bool = Access.hasFullDisk, appFolders: [String]? = nil,
                systemLibrary: String = "/Library", isRegistered: ((String) -> Bool)? = nil) {
        self.tree = tree
        self.home = home
        self.fullDisk = fullDisk
        self.appFolders = appFolders ?? ["/Applications", home + "/Applications"]
        self.systemLibrary = systemLibrary
        self.isRegistered = isRegistered ?? Self.launchServicesKnows
        guardrail = Guardrail(home: home)
    }

    /// Catches apps kept somewhere unusual. An app sitting in the Trash counts as deleted.
    static func launchServicesKnows(_ id: String) -> Bool {
        NSWorkspace.shared.urlsForApplications(withBundleIdentifier: id).contains {
            !$0.path.contains("/.Trash/") && FileManager.default.fileExists(atPath: $0.path)
        }
    }

    /// macOS hides what's inside, so a size of zero would be misleading.
    public static let unreadable = "Size unknown"

    // MARK: Rules

    /// Popular apps whose folders don't resemble their bundle ID.
    static let wellKnown: [AppIdentity] = [
        AppIdentity(id: "com.todesktop.230313mzl4w4u92", name: "Cursor", ids: ["com.todesktop.230313mzl4w4u92"], names: ["Cursor"], extras: [".cursor"]),
        AppIdentity(id: "company.thebrowser.Browser", name: "Arc", ids: ["company.thebrowser.Browser"], names: ["Arc"]),
        AppIdentity(id: "com.brave.Browser", name: "Brave", ids: ["com.brave.Browser"], names: ["BraveSoftware"]),
        AppIdentity(id: "com.microsoft.edgemac", name: "Microsoft Edge", ids: ["com.microsoft.edgemac"], names: ["Microsoft Edge"]),
        AppIdentity(id: "com.vivaldi.Vivaldi", name: "Vivaldi", ids: ["com.vivaldi.Vivaldi"], names: ["Vivaldi"]),
        AppIdentity(id: "com.operasoftware.Opera", name: "Opera", ids: ["com.operasoftware.Opera"], names: []),
        AppIdentity(id: "app.zen-browser.zen", name: "Zen Browser", ids: ["app.zen-browser.zen"], names: ["zen"]),
        AppIdentity(id: "com.kagi.kagimacOS", name: "Orion", ids: ["com.kagi.kagimacOS"], names: ["Orion"]),
        AppIdentity(id: "com.openai.chat", name: "ChatGPT", ids: ["com.openai.chat"], names: []),
        AppIdentity(id: "com.openai.atlas", name: "ChatGPT Atlas", ids: ["com.openai.atlas"], names: []),
        AppIdentity(id: "ai.elementlabs.lmstudio", name: "LM Studio", ids: ["ai.elementlabs.lmstudio"], names: ["LM Studio"], extras: [".lmstudio"]),
        AppIdentity(id: "com.mojang.minecraftlauncher", name: "Minecraft", ids: ["com.mojang.minecraftlauncher"], names: ["minecraft"]),
        AppIdentity(id: "com.roblox.RobloxPlayer", name: "Roblox", ids: ["com.roblox.RobloxPlayer", "com.roblox.RobloxPlayerChannel"], names: ["Roblox"]),
        AppIdentity(id: "com.figma.Desktop", name: "Figma", ids: ["com.figma.Desktop", "com.figma.agent"], names: ["Figma"]),
        AppIdentity(id: "notion.id", name: "Notion", ids: ["notion.id"], names: ["Notion"]),
        AppIdentity(id: "com.tinyspeck.slackmacgap", name: "Slack", ids: ["com.tinyspeck.slackmacgap"], names: ["Slack"]),
        AppIdentity(id: "com.hnc.Discord", name: "Discord", ids: ["com.hnc.Discord"], names: ["discord"]),
        AppIdentity(id: "org.audacityteam.audacity", name: "Audacity", ids: ["org.audacityteam.audacity"], names: ["audacity"]),
        AppIdentity(id: "com.logi.optionsplus", name: "Logi Options+", ids: ["com.logi.optionsplus", "com.logi.cp-dev-mgr"], names: []),
        AppIdentity(id: "com.blackmagic-design.DaVinciResolve", name: "DaVinci Resolve",
                    ids: ["com.blackmagic-design.DaVinciResolve", "com.blackmagic-design.DaVinciResolveWelcome"], names: ["DaVinci Resolve", "DaVinci Resolve Welcome"]),
    ]
    /// Extra places for apps that are installed.
    static let additions: [String: (names: [String], ids: [String], extras: [String])] = [
        "com.docker.docker": (["Docker Desktop", "docker-secrets-engine"], ["com.electron.dockerdesktop", "com.docker.install", "com.docker", "com.docker.socket"], []),
        "com.microsoft.VSCode": ([], [], [".vscode"]),
    ]

    /// Frameworks, command-line tools and parts of macOS that use IDs but aren't apps.
    static let notApps = [
        "com.apple", "is.workflow", "tvappservices", "developer.apple", "org.swift", "org.freedesktop", "org.cups", "com.qtproject",
        "org.sparkle-project", "com.android", "io.branch", "net.java", "com.oracle", "com.segment", "org.cef", "com.github", "local.ballast", "dev.suddsy.ballast",
        "com.crashlytics", "com.google.GoogleUpdater", "com.google.Keystone", "com.microsoft.shared", "com.microsoft.office", "com.microsoft.oneauth",
    ]
    /// Too common to identify an app by.
    static let vagueNames: Set<String> = [
        "app", "apps", "mac", "macos", "desktop", "client", "launcher", "main", "browser", "player", "helper", "electron", "google", "apple",
        "microsoft", "x", "id", "ios", "osx", "developer", "music", "tv", "studio", "editor", "viewer", "remote", "edit",
    ]

    /// First parts of real app IDs, which are web addresses written backwards. Rules out files like "default.store".
    static let domains: Set<String> = [
        "com", "org", "net", "io", "app", "dev", "me", "co", "ai", "ch", "de", "uk", "fr", "nl", "no", "se", "jp", "cn", "us", "eu", "tv", "md",
        "sh", "xyz", "company", "tech", "cloud", "gg", "la", "am", "im", "to", "so", "is", "pl", "it", "es", "fi", "dk", "at", "be", "cz", "ca",
        "au", "nz", "br", "ru", "in", "info", "edu", "gov", "software", "design", "studio", "systems", "network", "one", "pro", "cc", "fm",
    ]

    static func looksLikeAnApp(_ id: String) -> Bool {
        let parts = id.split(separator: ".").map(String.init)
        return parts.count >= 3 && domains.contains(parts[0])
    }

    static let places: [(folder: String, label: String, byName: Bool)] = [
        ("Application Support", "App data", true),
        ("Containers", "App data", false),
        ("Group Containers", "Shared app data", false),
        ("Caches", "Cache", true),
        ("Logs", "Logs", true),
        ("Preferences", "Settings", false),
        ("HTTPStorages", "Web data", false),
        ("WebKit", "Web data", false),
        ("Saved Application State", "Window positions", false),
        ("Application Scripts", "Scripts", false),
        ("LaunchAgents", "Starts at login", false),
    ]

    /// "S8EX82NJP6.group.com.example.App.plist" becomes "com.example.app". Nil if it isn't an ID.
    static func bundleID(from name: String) -> String? {
        var text = name
        for suffix in [".plist", ".binarycookies", ".savedState", ".sfl3", ".sfl4"] where text.hasSuffix(suffix) { text.removeLast(suffix.count) }
        for _ in 0..<3 {
            let first = text.prefix { $0 != "." }
            let isTeam = first.count == 10 && first.allSatisfy { $0.isASCII && ($0.isUppercase || $0.isNumber) }
            guard first == "group" || isTeam, first.count < text.count else { break }
            text.removeFirst(first.count + 1)
        }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, !text.hasPrefix("."), parts.allSatisfy({ !$0.isEmpty }), !text.contains("/"),
              parts[0].allSatisfy({ $0.isASCII && $0.isLowercase }) else { return nil }
        return text.lowercased()
    }

    static func covers(_ owner: String, _ id: String) -> Bool {
        let owner = owner.lowercased()
        guard id.hasPrefix(owner) else { return false }
        guard let next = id.dropFirst(owner.count).first else { return true }
        return ".- ".contains(next)
    }

    static func vendor(_ id: String) -> String { id.lowercased().split(separator: ".").prefix(2).joined(separator: ".") }

    static func isNotAnApp(_ id: String) -> Bool { id.contains("com.apple") || notApps.contains { covers($0, id) } }

    /// "AndroidStudio2026.1" and "Android Studio" both become "androidstudio".
    static func squash(_ name: String) -> String {
        var text = name.lowercased()
        while let last = text.last, last.isNumber || last == "." { text.removeLast() }
        return text.filter { $0.isLetter || $0.isNumber }
    }

    // MARK: Reading apps

    private struct Installed {
        var identity: AppIdentity
        let path: String
        let version: String?
    }

    static func info(_ app: String) -> [String: Any]? {
        var candidates = [app + "/Contents/Info.plist"]
        // iPhone and iPad apps keep the real app inside a wrapper.
        let wrapper = app + "/Wrapper"
        for name in (try? FileManager.default.contentsOfDirectory(atPath: wrapper)) ?? [] where name.hasSuffix(".app") {
            candidates.append("\(wrapper)/\(name)/Info.plist")
        }
        for path in candidates {
            if let data = FileManager.default.contents(atPath: path),
               let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] { return plist }
        }
        return nil
    }

    static func sharedContainers(_ app: String) -> [String] {
        var code: SecStaticCode?, details: CFDictionary?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: app) as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation | kSecCSRequirementInformation), &details) == errSecSuccess,
              let entitlements = (details as? [String: Any])?[kSecCodeInfoEntitlementsDict as String] as? [String: Any] else { return [] }
        return (entitlements["com.apple.security.application-groups"] as? [String] ?? []).filter { !$0.contains("com.apple") }
    }

    private func readApp(_ path: String) -> Installed? {
        guard let info = Self.info(path), let id = info["CFBundleIdentifier"] as? String else { return nil }
        let files = FileManager.default
        let fileName = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        var ids = [id]
        for folder in ["PlugIns", "XPCServices", "Library/LoginItems", "Library/SystemExtensions", "Frameworks", "Helpers"] {
            for name in (try? files.contentsOfDirectory(atPath: "\(path)/Contents/\(folder)")) ?? []
            where ["appex", "xpc", "app", "systemextension"].contains((name as NSString).pathExtension) {
                // Helpers from another company, such as Sparkle's updater, are shared between apps.
                if let helper = Self.info("\(path)/Contents/\(folder)/\(name)")?["CFBundleIdentifier"] as? String,
                   Self.vendor(helper) == Self.vendor(id) { ids.append(helper) }
            }
        }
        var names = [fileName, info["CFBundleName"] as? String, info["CFBundleDisplayName"] as? String, id.split(separator: ".").last.map(String.init)].compactMap { $0 }
        let extra = Self.additions[id]
        names += extra?.names ?? []
        ids += extra?.ids ?? []
        let known = Self.wellKnown.first { $0.id == id }
        names += known?.names ?? []
        ids += known?.ids ?? []
        let identity = AppIdentity(id: id, name: fileName, ids: Array(Set(ids)).sorted(), names: Array(Set(names)).sorted(),
                                   groups: Self.sharedContainers(path), extras: (extra?.extras ?? []) + (known?.extras ?? []))
        return Installed(identity: identity, path: path, version: info["CFBundleShortVersionString"] as? String)
    }

    private func installedApps() -> [Installed] {
        let files = FileManager.default
        var found: [Installed] = []
        func isLink(_ path: String) -> Bool { (try? files.destinationOfSymbolicLink(atPath: path)) != nil }
        for folder in appFolders {
            for name in (try? files.contentsOfDirectory(atPath: folder)) ?? [] where !name.hasPrefix(".") {
                let path = folder + "/" + name
                if isLink(path) { continue }
                if name.hasSuffix(".app") {
                    if let app = readApp(path) { found.append(app) }
                } else {
                    for inner in (try? files.contentsOfDirectory(atPath: path)) ?? [] where inner.hasSuffix(".app") && !isLink(path + "/" + inner) {
                        if let app = readApp(path + "/" + inner) { found.append(app) }
                    }
                }
            }
        }
        var seen: Set<String> = ["dev.suddsy.ballast", "local.ballast.app"]
        return found.filter { seen.insert($0.identity.id).inserted }
    }

    /// IDs of apps stored outside the usual folders, such as Fusion inside Application Support.
    private func appsElsewhere() -> Set<String> {
        var ids = Set<String>()
        func visit(_ node: Node, _ path: String) {
            if node.isPackage {
                if node.name.hasSuffix(".app"), let id = Self.info(path)?["CFBundleIdentifier"] as? String { ids.insert(id.lowercased()) }
                return
            }
            for child in node.children where child.isFolder && child.name != ".Trash" && child.name != "node_modules" { visit(child, path + "/" + child.name) }
        }
        for folder in ["/Library/Application Support"] {
            if let node = tree.node(at: home + folder) { visit(node, home + folder) }
        }
        // A login item whose program still exists belongs to something that's still installed.
        let agents = home + "/Library/LaunchAgents"
        for name in (try? FileManager.default.contentsOfDirectory(atPath: agents)) ?? [] {
            guard let plist = NSDictionary(contentsOfFile: agents + "/" + name) else { continue }
            let program = plist["Program"] as? String ?? (plist["ProgramArguments"] as? [String])?.first
            if let program, FileManager.default.fileExists(atPath: program), let id = Self.bundleID(from: name) { ids.insert(id) }
        }
        return ids
    }

    // MARK: Matching

    private struct Entry {
        let path: String
        let name: String
        let label: String
        let id: String?
        let byName: Bool
    }

    private func entries() -> [Entry] {
        let files = FileManager.default
        var result: [Entry] = []
        for place in Self.places {
            // Looking inside other apps' containers without permission raises a system prompt.
            if !fullDisk && ["Containers", "Group Containers"].contains(place.folder) { continue }
            let folder = home + "/Library/" + place.folder
            for name in (try? files.contentsOfDirectory(atPath: folder)) ?? [] where !name.hasPrefix(".") {
                let path = folder + "/" + name
                guard guardrail.canTrash(path) else { continue }
                var id = Self.bundleID(from: name)
                if UUID(uuidString: name) != nil { id = Guardrail.containerID(home + "/Library/Containers/" + name)?.lowercased() }
                result.append(Entry(path: path, name: name, label: place.label, id: id, byName: place.byName))
                // Company folders such as Google hold one folder per app.
                if place.byName && id == nil {
                    for inner in (try? files.contentsOfDirectory(atPath: path)) ?? [] where !inner.hasPrefix(".") && guardrail.canTrash(path + "/" + inner) {
                        result.append(Entry(path: path + "/" + inner, name: name + "/" + inner, label: place.label, id: nil, byName: true))
                    }
                }
            }
        }
        return result
    }

    private func matchesName(_ entry: Entry, _ identity: AppIdentity) -> Bool {
        let parts = entry.name.split(separator: "/").map { Self.squash(String($0)) }
        let names = Set(identity.names.map(Self.squash)).subtracting(Self.vagueNames).filter { $0.count >= 3 }
        if parts.count == 1 { return names.contains(parts[0]) }
        // Inside a company folder a vaguer name is fine, as long as the company is right.
        let company = identity.id.lowercased().split(separator: ".").dropFirst().first.map { Self.squash(String($0)) }
        return parts[0] == company && identity.names.map(Self.squash).contains(parts[1])
    }

    private func measure(_ path: String) -> (size: Int64, date: Date?, readable: Bool) {
        if let node = tree.node(at: path) { return (node.size, node.modified, true) }
        var info = stat()
        guard lstat(path, &info) == 0 else { return (0, nil, false) }
        let date = Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec))
        let isFolder = info.st_mode & S_IFMT == S_IFDIR
        guard isFolder else { return (Int64(info.st_blocks) * 512, date, true) }
        let scanner = Scanner(home: home)
        let size = scanner.scan(path).size
        return (size, date, size > 0 || scanner.progress.unreadable == 0)
    }

    private func item(_ path: String, label: String) -> Item {
        let measured = measure(path)
        return Item(group: .files, name: label, detail: measured.readable ? "" : Self.unreadable, size: measured.size, rebuilds: false, action: .trash(path), date: measured.date, kind: "App files")
    }

    public func find(remembering history: [AppIdentity] = []) -> (apps: [AppInfo], history: [AppIdentity]) {
        let installed = installedApps()
        let installedIDs = Set(installed.map { $0.identity.id.lowercased() })
        let elsewhere = appsElsewhere()
        func isPresent(_ id: String) -> Bool {
            let id = id.lowercased()
            return installedIDs.contains(id) || elsewhere.contains(id) || isRegistered(id)
        }

        // What Ballast saw itself is more reliable than the built-in list.
        var gone: [AppIdentity] = []
        for identity in history + Self.wellKnown
        where !gone.contains(where: { $0.id.lowercased() == identity.id.lowercased() }) && !identity.id.hasPrefix("com.apple.") && !isPresent(identity.id) {
            gone.append(identity)
        }

        let identities = installed.map(\.identity) + gone
        let groupOwners = Dictionary(grouping: identities.indices.flatMap { i in identities[i].groups.map { ($0, i) } }, by: \.0).mapValues { $0.map(\.1) }
        var owned: [Int: [Entry]] = [:]
        var strays: [(id: String, entry: Entry)] = []
        var unclaimed: [Entry] = []

        for entry in entries() {
            if let owners = groupOwners[entry.name] {
                let current = owners.filter { $0 < installed.count }
                // Shared by several installed apps, so removing one app mustn't take it.
                if current.count > 1 { continue }
                owned[current.first ?? owners[0], default: []].append(entry)
                continue
            }
            if let id = entry.id {
                if Self.isNotAnApp(id) && !identities.contains(where: { $0.ids.contains { $0.lowercased() == id } && !$0.id.hasPrefix("com.apple.") }) { continue }
                // The longest match wins, so Chrome doesn't take Chrome Canary's files.
                let best = identities.indices.compactMap { i -> (Int, Int)? in
                    identities[i].ids.filter { Self.covers($0, id) }.map(\.count).max().map { (i, $0) }
                }.max { $0.1 < $1.1 }
                if let best {
                    owned[best.0, default: []].append(entry)
                } else if Self.looksLikeAnApp(id) {
                    strays.append((id, entry))
                }
            } else if entry.byName, let i = identities.firstIndex(where: { !$0.id.hasPrefix("com.apple.") && matchesName(entry, $0) }) {
                owned[i, default: []].append(entry)
            } else if entry.byName, !entry.name.contains("/") {
                unclaimed.append(entry)
            }
        }

        func build(_ identity: AppIdentity, path: String?, version: String?, entries: [Entry]) -> AppInfo {
            var items: [Item] = []
            if let path, guardrail.canTrash(path) { items.append(item(path, label: "The app itself")) }
            items += entries.map { item($0.path, label: $0.label) }
            items += identity.extras.map { home + "/" + $0 }.filter { FileManager.default.fileExists(atPath: $0) && guardrail.canTrash($0) }.map { item($0, label: "App data") }
            // A company folder and an app inside it can both match.
            items = Cleaner.withoutNested(items).sorted { $0.size > $1.size }
            let lastUsed = path.flatMap { MDItemCreate(nil, $0 as CFString) }.flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date }
            let shared = path == nil && (installedIDs.union(elsewhere)).contains { Self.vendor($0) == Self.vendor(identity.id) }
            return AppInfo(id: identity.id, name: identity.name, path: path, version: version, lastUsed: lastUsed, items: items,
                           systemPaths: systemPaths(identity), mayBeShared: shared)
        }

        var apps = installed.enumerated().map { build($1.identity, path: $1.path, version: $1.version, entries: owned[$0] ?? []) }
        for (offset, identity) in gone.enumerated() {
            let app = build(identity, path: nil, version: nil, entries: owned[installed.count + offset] ?? [])
            if !app.items.isEmpty { apps.append(app) }
        }

        // Shortest IDs first, so "com.example.app.helper" joins "com.example.app".
        var clusters: [(id: String, entries: [Entry])] = []
        for stray in strays.sorted(by: { $0.id.count < $1.id.count }) {
            if let i = clusters.firstIndex(where: { Self.covers($0.id, stray.id) }) {
                clusters[i].entries.append(stray.entry)
            } else {
                clusters.append((stray.id, [stray.entry]))
            }
        }
        clusters.removeAll { cluster in
            let ids = Set(cluster.entries.compactMap(\.id)).union([cluster.id])
            return ids.contains(where: isPresent) || elsewhere.contains { Self.covers(cluster.id, $0) || Self.covers($0, cluster.id) }
        }
        let presentVendors = Set(installedIDs.union(elsewhere).map(Self.vendor))
        for (vendor, group) in Dictionary(grouping: clusters, by: { Self.vendor($0.id) }) {
            func name(_ cluster: (id: String, entries: [Entry])) -> String {
                Self.readableName(cluster.entries.first { $0.id == cluster.id }?.name ?? cluster.id, id: cluster.id)
            }
            // With nothing left from a company, its remains are shown together, including a folder with its name.
            if presentVendors.contains(vendor) || gone.contains(where: { Self.vendor($0.id) == vendor }) {
                for cluster in group {
                    let identity = AppIdentity(id: cluster.id, name: name(cluster), ids: [cluster.id], names: [])
                    apps.append(build(identity, path: nil, version: nil, entries: cluster.entries))
                }
            } else {
                let company = vendor.split(separator: ".").last.map(String.init) ?? vendor
                let folders = company.count >= 4 && !Self.vagueNames.contains(company) ? unclaimed.filter { Self.squash($0.name) == Self.squash(company) } : []
                let title = group.count == 1 ? name(group[0]) : folders.first?.name ?? company.prefix(1).uppercased() + company.dropFirst()
                let identity = AppIdentity(id: group.count == 1 ? group[0].id : vendor, name: title, ids: group.map(\.id), names: [])
                apps.append(build(identity, path: nil, version: nil, entries: group.flatMap(\.entries) + folders))
            }
        }

        let remembered = installed.map(\.identity).filter { !$0.id.hasPrefix("com.apple.") }
        let older = history.filter { old in !remembered.contains { $0.id == old.id } }
        return (apps.sorted { $0.size > $1.size }, remembered + older)
    }

    /// Uses the last part of the ID, or the company when that part says nothing.
    static func readableName(_ written: String, id: String) -> String {
        let parts = id.split(separator: ".").map(String.init)
        var part = parts.last ?? id
        if vagueNames.contains(part) || part.count < 3, parts.count >= 2 { part = parts[parts.count - 2] }
        // Takes the capitals from the file's own name.
        if let range = written.range(of: part, options: .caseInsensitive) { part = String(written[range]) }
        return part.prefix(1).uppercased() + part.dropFirst()
    }

    private func systemPaths(_ identity: AppIdentity) -> [String] {
        if identity.id.hasPrefix("com.apple.") { return [] }
        let names = Set(identity.names.map(Self.squash)).subtracting(Self.vagueNames).filter { $0.count >= 3 }
        return ["Application Support", "LaunchAgents", "LaunchDaemons", "PrivilegedHelperTools", "Preferences"].flatMap { folder -> [String] in
            let base = systemLibrary + "/" + folder
            return ((try? FileManager.default.contentsOfDirectory(atPath: base)) ?? []).filter { name in
                if let id = Self.bundleID(from: name) { return identity.ids.contains { Self.covers($0, id) } }
                return folder == "Application Support" && names.contains(Self.squash(name))
            }.map { base + "/" + $0 }
        }
    }
}

/// The list of apps Ballast has seen, kept between launches.
public enum AppHistory {
    static var file: URL { URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support/Ballast/apps.json") }

    public static func load() -> [AppIdentity] {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([AppIdentity].self, from: $0) } ?? []
    }

    public static func save(_ apps: [AppIdentity]) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(apps).write(to: file, options: .atomic)
    }
}
