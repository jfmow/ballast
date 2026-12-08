import Foundation

/// The last check before anything is removed. It doesn't trust the rest of the app.
public struct Guardrail: Sendable {
    let home: String

    public init(home: String = NSHomeDirectory()) { self.home = home }

    /// Only things strictly inside these folders may be deleted for good…
    static let deletableInside = [
        "Library/Developer/Xcode/DerivedData", "Library/Developer/Xcode/iOS DeviceSupport",
        "Library/Developer/Xcode/watchOS DeviceSupport", "Library/Developer/Xcode/tvOS DeviceSupport",
        "Library/Developer/Xcode/visionOS DeviceSupport", "Library/Developer/Xcode/UserData/Previews",
        "Library/Caches", ".npm", ".cache", ".gradle",
        "Library/Android/sdk/system-images", "Library/Android/sdk/ndk",
    ]
    /// …plus these exact folders.
    static let deletableExactly = [
        ".bun/install/cache", ".yarn/berry/cache", ".cargo/registry", "Library/Developer/Xcode/UserData/Previews",
    ]
    static let untouchable: Set<String> = [
        "Desktop", "Documents", "Downloads", "Library", "Movies", "Music", "Pictures", "Public", "Applications",
        ".ssh", ".gnupg", ".aws", ".config", ".kube", ".docker", ".zshrc", ".gitconfig", ".Trash", ".local", "iCloud Drive",
    ]
    static let mediaLibraries = [".photoslibrary", ".musiclibrary", ".tvlibrary", ".aplibrary", ".migratedphotolibrary"]
    static let secrets: Set<String> = [".ssh", ".gnupg", ".aws", ".kube", ".docker", ".Trash"]
    /// Other parts of ~/Library hold mail, messages, keychains and app sandboxes.
    static let trashableInLibrary = ["Application Support", "Caches", "Developer", "Logs", "Android"]
    /// Here an app's own entry may go to the Trash, but only whole and only if it's named by an app ID.
    static let appEntries: Set<String> = [
        "Preferences", "Containers", "Group Containers", "HTTPStorages", "WebKit", "Saved Application State", "Application Scripts", "LaunchAgents",
    ]
    /// macOS keeps contacts, call history, iCloud state and more among the apps' folders.
    static let systemSupport: Set<String> = [
        "AddressBook", "Animoji", "App Store", "Apple", "CallHistoryDB", "CallHistoryTransactions", "CloudDocs", "ConfigurationProfiles",
        "ControlCenter", "CrashReporter", "DifferentialPrivacy", "DiskImages", "Dock", "FaceTime", "FamilySettings", "FileProvider",
        "IntelligenceFlow", "Knowledge", "Music", "SESStorage", "Spotlight", "SyncServices", "TV", "appplaceholdersyncd", "contactsd",
        "homeenergyd", "iCloud", "iLifeMediaBrowser", "icdd", "icloudmailagent", "identityservicesd", "locationaccessstored",
        "networkserviceproxy", "stickersd", "tipsd", "Ballast",
    ]

    /// Containers with a random name record their app's ID in a hidden file.
    static func containerID(_ path: String) -> String? {
        NSDictionary(contentsOfFile: path + "/.com.apple.containermanagerd.metadata.plist")?["MCMMetadataIdentifier"] as? String
    }

    private func isAppEntry(_ name: String) -> Bool {
        if UUID(uuidString: name) != nil {
            guard let id = Self.containerID(home + "/Library/Containers/" + name) else { return false }
            return !id.contains("com.apple")
        }
        // Group containers such as "G69SCX94XU.duck" have a team ID in place of a company.
        let team = name.prefix { $0 != "." }
        let isTeam = team.count == 10 && name.contains(".") && team.allSatisfy { $0.isASCII && ($0.isUppercase || $0.isNumber) }
        guard let id = AppFinder.bundleID(from: name) else { return isTeam }
        return !["com.apple", "is.workflow", "tvappservices"].contains { id.contains($0) }
    }

    /// Resolves the parent folder so a symlink can't point the removal somewhere else.
    private func resolved(_ path: String) -> String? {
        guard path.hasPrefix("/"), !path.split(separator: "/").contains(where: { $0 == ".." || $0 == "." }) else { return nil }
        let url = URL(fileURLWithPath: path)
        guard let parent = realpath(url.deletingLastPathComponent().path, nil) else { return nil }
        defer { free(parent) }
        let folder = String(cString: parent)
        return (folder == "/" ? "" : folder) + "/" + url.lastPathComponent
    }

    private var realHome: String {
        guard let p = realpath(home, nil) else { return home }
        defer { free(p) }
        return String(cString: p)
    }

    public func canDelete(_ path: String) -> Bool {
        guard let real = resolved(path), real.hasPrefix(realHome + "/") else { return false }
        let relative = String(real.dropFirst(realHome.count + 1))
        if Self.deletableExactly.contains(relative) { return true }
        if Self.deletableInside.contains(where: { relative.hasPrefix($0 + "/") }) { return true }
        let top = relative.prefix { $0 != "/" }
        return !top.hasPrefix(".") && top != "Library" && ArtifactRules.isArtifact(real)
    }

    public func canTrash(_ path: String) -> Bool {
        guard let real = resolved(path) else { return false }
        if real.hasPrefix("/Applications/") {
            let depth = real.split(separator: "/").count
            return depth == 2 || (depth == 3 && real.hasSuffix(".app"))
        }
        guard real.hasPrefix(realHome + "/") else { return false }
        let relative = String(real.dropFirst(realHome.count + 1))
        if Self.untouchable.contains(relative) { return false }
        let parts = relative.split(separator: "/").map(String.init)
        if Self.secrets.contains(parts[0]) { return false }
        // Someone's photos or music, whole or in part, should only ever be removed in the app that manages them.
        if parts.contains(where: { part in Self.mediaLibraries.contains { part.lowercased().hasSuffix($0) } }) { return false }
        if relative == "Music/Music" || relative.hasPrefix("Music/Music/") { return false }
        if parts[0] == "Library" {
            guard parts.count >= 3, !parts[2].contains("com.apple.") || parts[1] == "Caches" || parts[1] == "Developer" else { return false }
            if Self.appEntries.contains(parts[1]) { return parts.count == 3 && isAppEntry(parts[2]) }
            guard Self.trashableInLibrary.contains(parts[1]) else { return false }
            if parts[1] == "Application Support" && Self.systemSupport.contains(parts[2]) { return false }
            if relative == "Library/Application Support/MobileSync" { return false }
        }
        return true
    }
}
