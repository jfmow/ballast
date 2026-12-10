import XCTest
@testable import BallastCore

final class CoreTests: XCTestCase {
    var home = ""
    let files = FileManager.default

    override func setUpWithError() throws {
        home = NSTemporaryDirectory() + "ballast-\(UUID().uuidString)"
        try files.createDirectory(atPath: home, withIntermediateDirectories: true)
        home = URL(fileURLWithPath: home).resolvingSymlinksInPath().path
    }
    override func tearDown() { try? files.removeItem(atPath: home) }

    @discardableResult
    func write(_ path: String, megabytes: Int = 0) throws -> String {
        let full = home + "/" + path
        try files.createDirectory(atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        var data = Data(count: megabytes * 1_000_000)
        for i in stride(from: 0, to: data.count, by: 512) { data[i] = UInt8.random(in: 1...255) }
        try data.write(to: URL(fileURLWithPath: full))
        return full
    }

    func tree() -> DiskTree {
        let scanner = Scanner(home: home)
        let root = scanner.scan(home)
        return DiskTree(roots: [root], artifacts: scanner.artifacts)
    }

    func testScanAgreesWithDu() throws {
        try write("a/b/c.bin", megabytes: 12)
        let original = try write("a/d.bin", megabytes: 3)
        try files.linkItem(atPath: original, toPath: home + "/a/hardlink.bin")
        try files.createSymbolicLink(atPath: home + "/loop", withDestinationPath: home)
        let du = try String(decoding: Shell.run("du", ["-sk", home]), as: UTF8.self).split(separator: "\t")[0]
        XCTAssertEqual(Double(tree().roots[0].size), Double(du)! * 1024, accuracy: 100_000)
    }

    func testArtifactsNeedTheirMarkerFile() throws {
        try write("code/site/package.json")
        try write("code/site/node_modules/x/big.bin", megabytes: 12)
        try write("code/site/node_modules/x/package.json")
        try write("code/site/node_modules/x/node_modules/y/big.bin", megabytes: 12)
        try write("code/photos/build/holiday.bin", megabytes: 12)
        XCTAssertEqual(tree().artifacts.map(\.path), [home + "/code/site/node_modules"])
    }

    func testDeletingIsLimitedToKnownPlaces() throws {
        for path in ["Documents/a", "Library/Caches/x/y", ".ssh/id", "Library/Keychains/k", "code/build/a", "app/package.json", "app/node_modules/m"] {
            try write(path)
        }
        let guardrail = Guardrail(home: home)
        XCTAssertTrue(guardrail.canDelete(home + "/Library/Caches/x"))
        XCTAssertTrue(guardrail.canDelete(home + "/app/node_modules"))
        for path in ["", "/Documents", "/Documents/a", "/Library", "/Library/Caches", "/.ssh", "/Library/Keychains", "/code/build",
                     "/app", "/Library/Caches/../../Documents", "/Library/Caches/x/../../../Documents"] {
            XCTAssertFalse(guardrail.canDelete(home + path), path)
        }
        XCTAssertFalse(guardrail.canDelete("/"))
        XCTAssertFalse(guardrail.canDelete("relative"))
    }

    func testSymlinkedFolderCannotRedirectADelete() throws {
        try write("Documents/keep/a")
        try write("Library/Caches/x")
        try files.createSymbolicLink(atPath: home + "/Library/Caches/link", withDestinationPath: home + "/Documents")
        XCTAssertFalse(Guardrail(home: home).canDelete(home + "/Library/Caches/link/keep"))
        // Deleting the link itself leaves what it points to.
        let item = Item(group: .other, name: "", detail: "", size: 0, rebuilds: true, action: .delete(home + "/Library/Caches/link"))
        XCTAssertNil(Cleaner(guardrail: Guardrail(home: home)).clear(item).error)
        XCTAssertTrue(files.fileExists(atPath: home + "/Documents/keep/a"))
    }

    func testTrashRefusesImportantFolders() throws {
        for path in ["Documents/a", ".ssh/id", "Library/Keychains/k/z", "Library/Application Support/Foo/b", "Library/Application Support/com.apple.TCC/b"] {
            try write(path)
        }
        let guardrail = Guardrail(home: home)
        XCTAssertTrue(guardrail.canTrash(home + "/Documents/a"))
        XCTAssertTrue(guardrail.canTrash(home + "/Library/Application Support/Foo"))
        for path in ["", "/Documents", "/Library", "/.ssh", "/.ssh/id", "/Library/Keychains/k", "/Library/Application Support",
                     "/Library/Application Support/com.apple.TCC"] {
            XCTAssertFalse(guardrail.canTrash(home + path), path)
        }
        XCTAssertFalse(guardrail.canTrash("/System/Library"))
        XCTAssertFalse(guardrail.canTrash("/Applications"))
    }

    func testClearingReadOnlyCacheUpdatesTheTree() throws {
        try write("Library/Caches/tool/pkg/a.bin", megabytes: 12)
        try write("Documents/b.bin", megabytes: 12)
        let tree = tree()
        let before = tree.roots[0].size
        let cache = home + "/Library/Caches/tool"
        try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: cache + "/pkg")
        let item = Item(group: .other, name: "", detail: "", size: tree.size(cache), rebuilds: true, action: .delete(cache))
        XCTAssertNil(Cleaner(guardrail: Guardrail(home: home)).clear(item).error)
        XCTAssertFalse(files.fileExists(atPath: cache))
        tree.refresh(cache, home: home)
        XCTAssertEqual(tree.roots[0].size, before - item.size)
        XCTAssertNil(tree.node(at: cache))
    }

    func testNestedSelectionsCollapse() {
        let make = { Item(group: .files, name: $0, detail: "", size: 1, rebuilds: false, action: .trash($0)) }
        XCTAssertEqual(Cleaner.withoutNested([make("/a/b"), make("/a/b/c/d"), make("/a/bc")]).map(\.id), ["/a/b", "/a/bc"])
    }

    func testDockerNeverBulkSelectsDataAndSkipsWhatIsInUse() throws {
        let json = """
        {"Images":[{"ID":"sha256:aaaaaaaaaaaaaaaa","Repository":"postgres","Tag":"17","Size":"450MB","Containers":"1"},
                   {"ID":"sha256:bbbbbbbbbbbbbbbb","Repository":"node","Tag":"24","Size":"1.1GB","Containers":"0"},
                   {"ID":"sha256:cccccccccccccccc","Repository":"<none>","Tag":"<none>","Size":"200MB","Containers":"0"}],
         "Containers":[{"ID":"1","Names":"db","Image":"postgres","Size":"63B (virtual 450MB)","State":"running"}],
         "Volumes":[{"Name":"shop_pgdata","Links":"0","Size":"66.16MB","Labels":"com.docker.compose.project=shop"},
                    {"Name":"used","Links":"1","Size":"5GB"}],
         "BuildCache":[{"ID":"x","Size":"117MB","InUse":"false","Shared":"false"},{"ID":"y","Size":"1GB","InUse":"true","Shared":"false"}]}
        """
        let items = try Docker.items(fromJSON: Data(json.utf8))
        XCTAssertEqual(items.map(\.name), ["node:24", "Untagged image cccccccccccc", "Build cache", "shop_pgdata"])
        XCTAssertEqual(items.map(\.rebuilds), [false, true, true, false])
        XCTAssertEqual(items.map(\.size), [1_100_000_000, 200_000_000, 117_000_000, 66_160_000])
    }

    // MARK: Apps

    func makeApp(_ path: String, id: String, name: String? = nil) throws {
        try write(path + "/Contents/MacOS/run")
        let info = ["CFBundleIdentifier": id, "CFBundleName": name ?? id]
        XCTAssertTrue((info as NSDictionary).write(toFile: home + "/" + path + "/Contents/Info.plist", atomically: true))
    }

    func findApps(history: [AppIdentity] = [], registered: Set<String> = []) -> (apps: [AppInfo], history: [AppIdentity]) {
        AppFinder(tree: tree(), home: home, fullDisk: true, appFolders: [home + "/Applications"], systemLibrary: home + "/SystemLibrary",
                  isRegistered: { registered.contains($0) }).find(remembering: history)
    }

    func paths(_ app: AppInfo?) -> Set<String> { Set((app?.items ?? []).compactMap(\.path).map { String($0.dropFirst(home.count + 1)) }) }

    func testAppOwnsItsFilesAndNothingElse() throws {
        try makeApp("Applications/Visual Studio Code.app", id: "com.microsoft.VSCode", name: "Code")
        try makeApp("Applications/Chrome.app", id: "com.google.Chrome", name: "Chrome")
        for path in ["Application Support/Code/a", "Caches/com.microsoft.VSCode.ShipIt/a", "Preferences/com.microsoft.VSCode.plist",
                     "Application Support/Google/Chrome/a", "Application Support/Google/Other/a", "Preferences/com.google.Chromecast.plist"] {
            try write("Library/" + path)
        }
        let apps = findApps(registered: ["com.google.chromecast"]).apps
        XCTAssertEqual(paths(apps.first { $0.id == "com.microsoft.VSCode" }),
                       ["Applications/Visual Studio Code.app", "Library/Application Support/Code", "Library/Caches/com.microsoft.VSCode.ShipIt",
                        "Library/Preferences/com.microsoft.VSCode.plist"])
        XCTAssertEqual(paths(apps.first { $0.id == "com.google.Chrome" }), ["Applications/Chrome.app", "Library/Application Support/Google/Chrome"])
        XCTAssertEqual(apps.count, 2)
    }

    func testDeletedAppIsStillRecognised() throws {
        try makeApp("Applications/Sketchy.app", id: "com.acme.draw", name: "Sketchy")
        try write("Library/Application Support/Sketchy/a")
        try write("Library/Preferences/com.acme.draw.plist")
        let history = findApps().history
        try files.removeItem(atPath: home + "/Applications/Sketchy.app")
        let app = findApps(history: history).apps.first
        XCTAssertEqual(app?.name, "Sketchy")
        XCTAssertEqual(app?.isInstalled, false)
        XCTAssertEqual(paths(app), ["Library/Application Support/Sketchy", "Library/Preferences/com.acme.draw.plist"])
        // Moved somewhere else rather than deleted.
        XCTAssertTrue(findApps(history: history, registered: ["com.acme.draw"]).apps.isEmpty)
    }

    func testLeftoversAreGroupedAndSystemFilesAreNeverListed() throws {
        for path in ["Containers/com.macpaw.Clean.Menu/a", "Group Containers/S8EX82NJP6.com.macpaw.Clean/a", "Application Scripts/com.macpaw.Clean/a",
                     "Preferences/com.apple.finder.plist", "Preferences/loginwindow.plist", "Group Containers/group.is.workflow.shortcuts/a",
                     "Group Containers/243LU875E5.groups.com.apple.podcasts/a", "Application Support/AddressBook/a", "Containers/com.apple.Notes/a",
                     "Application Support/default.store", "Caches/main.kts.compiled.cache/a", "Logs/fsck_hfs.log"] {
            try write("Library/" + path)
        }
        let apps = findApps().apps
        XCTAssertEqual(apps.map(\.id), ["com.macpaw.clean"])
        XCTAssertEqual(apps.first?.items.count, 3)
        let guardrail = Guardrail(home: home)
        for path in ["Preferences/com.apple.finder.plist", "Preferences/loginwindow.plist", "Group Containers/group.is.workflow.shortcuts",
                     "Group Containers/243LU875E5.groups.com.apple.podcasts", "Application Support/AddressBook", "Containers/com.apple.Notes",
                     "Containers", "Preferences", "Containers/com.macpaw.Clean.Menu/a"] {
            XCTAssertFalse(guardrail.canTrash(home + "/Library/" + path), path)
        }
    }

    func testOneCompanysRemainsAreShownTogether() throws {
        for path in ["Preferences/com.autodesk.Fusion.plist", "WebKit/com.autodesk.Login/a", "Application Support/Autodesk/a"] { try write("Library/" + path) }
        let apps = findApps().apps
        XCTAssertEqual(apps.map(\.name), ["Autodesk"])
        XCTAssertEqual(apps.first?.items.count, 3)
        // Fusion runs from inside this folder, so while its app is there the folder isn't a leftover.
        try makeApp("Library/Application Support/Autodesk/webdeploy/Fusion.app", id: "com.autodesk.fusion360")
        try write("Library/Application Support/Autodesk/webdeploy/Fusion.app/Contents/big", megabytes: 2)
        XCTAssertFalse(findApps().apps.contains { $0.items.contains { $0.path!.hasSuffix("Application Support/Autodesk") } })
    }

    func testAccessCheckSurvivesMissingPlaces() throws {
        let open = try write("open"), locked = try write("locked")
        try files.setAttributes([.posixPermissions: 0], ofItemAtPath: locked)
        XCTAssertTrue(Access.canOpenAny([home + "/missing", locked, open]))
        XCTAssertFalse(Access.canOpenAny([home + "/missing", locked]))
    }

    func testPhotoAndMusicLibrariesAreNeverOffered() throws {
        try write("Pictures/Photos Library.photoslibrary/originals/a.heic", megabytes: 60)
        try write("Music/Music/Media/song.m4a", megabytes: 60)
        try write("Movies/clip.mov", megabytes: 60)
        XCTAssertEqual(Catalogue(tree: tree(), home: home).largeFiles(excluding: []).map(\.name), ["clip.mov"])
        XCTAssertFalse(Guardrail(home: home).canTrash(home + "/Pictures/Photos Library.photoslibrary/originals/a.heic"))
        XCTAssertFalse(Guardrail(home: home).canTrash(home + "/Music/Music"))
    }

    func testScriptsAreClearedBeforeTheContainerThatIdentifiesThem() throws {
        let name = "85AD136D-091C-4A37-9B91-AA63DF3CA48E"
        let container = home + "/Library/Containers/" + name, scripts = home + "/Library/Application Scripts/" + name
        try files.createDirectory(atPath: container, withIntermediateDirectories: true)
        try files.createDirectory(atPath: scripts, withIntermediateDirectories: true)
        (["MCMMetadataIdentifier": "com.acme.draw"] as NSDictionary).write(toFile: container + "/.com.apple.containermanagerd.metadata.plist", atomically: true)
        let items = [container, scripts].map { Item(group: .files, name: "", detail: "", size: 0, rebuilds: false, action: .trash($0)) }
        // Removes each one for real, so the check sees what it would see while clearing.
        for item in Cleaner.inClearingOrder(items) {
            XCTAssertTrue(Guardrail(home: home).canTrash(item.id), item.id)
            try files.removeItem(atPath: item.id)
        }
    }

    func testQuickCleanOnlyPicksWhatComesBack() {
        func item(_ group: Group, _ path: String, rebuilds: Bool = true, kind: String = "Caches", daysAgo: Double = 0) -> Item {
            Item(group: group, name: path, detail: "", size: 1, rebuilds: rebuilds, action: .delete(path),
                 date: Date(timeIntervalSince1970: 1_000_000_000 - daysAgo * 86400), kind: kind)
        }
        let now = Date(timeIntervalSince1970: 1_000_000_000)
        let tools = [item(.xcode, "/x/cache"), item(.xcode, "/x/sim", rebuilds: false), item(.xcode, "/x/cache/inner"),
                     item(.other, "/t", rebuilds: false, kind: "Trash"), item(.other, "/brew")]
        let projects = [item(.projects, "/p/old/node_modules", daysAgo: 40), item(.projects, "/p/new/node_modules", daysAgo: 2)]
        let ids = { (options: Set<QuickClean>) in Set(QuickClean.items(options, tools: tools, projects: projects, now: now).map(\.id)) }

        XCTAssertEqual(ids(QuickClean.defaults), ["/x/cache", "/brew"])
        XCTAssertEqual(ids([.projects]), ["/p/old/node_modules"])
        XCTAssertEqual(ids([.trash]), ["/t"])
        XCTAssertEqual(QuickClean.decode(QuickClean.encode([.go, .trash])), [.go, .trash])
    }

    func testQuickMeasureReadsOnlyItsFolders() throws {
        let pip = try write("Library/Caches/pip/wheel.bin", megabytes: 6)
        try write("Library/Caches/pip/nested/more.bin", megabytes: 1)
        try write("Documents/big.bin", megabytes: 20)
        XCTAssertFalse(Catalogue.quickRoots(home: home).contains { $0.hasPrefix(home + "/Documents") })
        let found = QuickClean.measure(home: home).filter { $0.path?.hasPrefix(home) ?? false }
        XCTAssertEqual(found.map(\.id), [(pip as NSString).deletingLastPathComponent])
        XCTAssertEqual(Double(found[0].size), 7_000_000, accuracy: 200_000)
    }
}
