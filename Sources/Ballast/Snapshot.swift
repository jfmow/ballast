#if SNAPSHOT
import AppKit
import SwiftUI

/// Saves pictures of every screen for design review. Only in builds made with -DSNAPSHOT, and never clears anything.
@MainActor
enum Snapshot {
    static func run(_ store: Store) async {
        // Stays open so the window can be captured.
        if ProcessInfo.processInfo.environment["SNAPSHOT_DEMO"] != nil { return }
        let folder = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"]!
        func save(_ name: String, _ window: NSWindow? = NSApp.windows.first { $0.isVisible && $0.frame.height > 300 && !$0.isSheet }) async {
            try? await Task.sleep(for: .milliseconds(900))
            guard let view = window?.contentView, let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return print("no window", name) }
            view.cacheDisplay(in: view.bounds, to: image)
            try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
        }
        try? await Task.sleep(for: .seconds(3))
        await save("scanning")
        while !store.isReady { try? await Task.sleep(for: .milliseconds(200)) }
        // A full clear, only ever inside a throwaway home folder and only for plain file deletes.
        if ProcessInfo.processInfo.environment["SNAPSHOT_CLEAR"] != nil {
            guard store.home.contains("/fakehome") else { exit(1) }
            let doomed = (store.items + store.projects).filter { if case .delete(let p) = $0.action { p.hasPrefix(store.home) } else { false } }
            print("clearing", doomed.map(\.id))
            store.toggleAll(doomed)
            await store.clear()
            print("cleared", store.report?.cleared ?? -1, "failures", store.report?.failures.count ?? -1, "left", store.projects.count)
            await save("result")
            exit(0)
        }
        let pages: [(String, Page)] = [("home", .home), ("xcode", .group(.xcode)), ("projects", .group(.projects)),
                                       ("files", .files), ("folders", .folders),
                                       ("apps", .apps), ("app", .app("com.docker.docker")), ("gone", .app("com.kagi.kagimacOS"))]
        for mode in ["light", "dark"] {
            UserDefaults.standard.set(mode, forKey: "appearance")
            store.select(none: true)
            for (name, page) in pages {
                store.show(page)
                await save("\(mode)-\(name)")
            }
            store.search = "transit"
            await save("\(mode)-search")
            store.show(.home)
            store.toggleAll(store.bulkItems)
            if let risky = store.items.first(where: { !$0.rebuilds }) { store.toggleAll([risky]) }
            await save("\(mode)-selected")
            store.confirming = true
            try? await Task.sleep(for: .seconds(1))
            await save("\(mode)-confirm", NSApp.windows.first { $0.isSheet })
            store.confirming = false
            try? await Task.sleep(for: .seconds(1))
        }
        exit(0)
    }
}
#endif
