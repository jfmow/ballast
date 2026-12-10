import BallastCore
import SwiftUI

@main
struct BallastApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var store = Store()
    @AppStorage("appearance") private var appearance = "dark"
    @AppStorage("menuBar") private var menuBar = true

    var body: some Scene {
        Window("Ballast", id: "main") {
            ContentView()
                .environment(store)
                .frame(minWidth: 1040, minHeight: 640)
                .preferredColorScheme(appearance == "dark" ? .dark : .light)
                .task { await store.firstScan() }
                #if SNAPSHOT
                .task { await Snapshot.run(store) }
                #endif
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1200, height: 860)
        // With the menu bar item on, Launch decides whether the window opens, so a login can start in the background.
        .defaultLaunchBehavior(Launch.inBackgroundIfAsked ? .suppressed : .presented)
        .commands {
            CommandGroup(after: .appSettings) {
                Toggle("Show in Menu Bar", isOn: $menuBar)
            }
            CommandGroup(replacing: .newItem) {
                Button("Scan Again") { Task { await store.scan() } }.keyboardShortcut("r").disabled(!store.isReady)
            }
            CommandGroup(before: .toolbar) {
                Button("Overview") { store.show(.home) }.keyboardShortcut("1")
                Button("Project Builds") { store.show(.group(.projects)) }.keyboardShortcut("2")
                Button("Large Files") { store.show(.files) }.keyboardShortcut("3")
                Button("Folders") { store.show(.folders) }.keyboardShortcut("4")
                Button("Apps") { store.show(.apps) }.keyboardShortcut("5")
                Divider()
            }
        }

        MenuBarExtra(isInserted: $menuBar) {
            QuickCleanPanel()
                .environment(store)
                .preferredColorScheme(appearance == "dark" ? .dark : .light)
                // Measures only Quick Clean's folders. The full scan waits until the window opens.
                .task { await store.measureQuick() }
        } label: {
            MenuBarLabel().environment(store).modifier(WindowOpener())
        }
        .menuBarExtraStyle(.window)
    }
}

/// Ballast has no Dock icon (LSUIElement) until its window opens. Opened at login, it stays in the menu bar.
@MainActor final class Launch {
    static let shared = Launch()
    /// Read once at launch: only with the menu bar item on is there somewhere to stay.
    static let inBackgroundIfAsked = UserDefaults.standard.bool(forKey: "menuBar", default: true)

    private var atLogin: Bool?
    private var openWindow: (() -> Void)?

    /// The launch is known once AppKit has finished launching, and the opener once the menu bar item exists.
    /// Either can come first, so the window opens when both are in.
    func launched(atLogin: Bool) { self.atLogin = atLogin; openIfReady() }
    func opener(_ open: @escaping () -> Void) { openWindow = open; openIfReady() }

    private func openIfReady() {
        guard let atLogin, let openWindow else { return }
        if !atLogin { openWindow() }
        self.atLogin = true
    }

    /// Opening Ballast again from Finder or Spotlight while it sits in the menu bar.
    func reopen() { openWindow?() }

    static func showInDock(_ show: Bool) {
        NSApp.setActivationPolicy(show ? .regular : .accessory)
        if show { NSApp.activate() }
    }
}

private struct WindowOpener: ViewModifier {
    @Environment(\.openWindow) private var openWindow
    func body(content: Content) -> some View {
        content.task { Launch.shared.opener { openWindow(id: "main") } }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard Launch.inBackgroundIfAsked else { return Launch.showInDock(true) }
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        Launch.shared.launched(atLogin: atLogin)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { Launch.shared.reopen() }
        return true
    }

    /// With the menu bar item on, closing the window leaves Ballast running there.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !UserDefaults.standard.bool(forKey: "menuBar", default: true)
    }
}

extension UserDefaults {
    func bool(forKey key: String, default value: Bool) -> Bool { object(forKey: key) == nil ? value : bool(forKey: key) }
}

struct ContentView: View {
    @Environment(Store.self) private var store

    var body: some View {
        @Bindable var store = store
        VStack(spacing: 0) {
            // The strip above holds the window's close, minimise and zoom buttons.
            NavBar().padding(.horizontal, 12).padding(.top, 32).padding(.bottom, 12)
            ScrollView {
                page.padding(.horizontal, 12).padding(.bottom, 12)
                    .disabled(!store.isReady)
            }
            // A permanent scrollbar would push the cards out of line with the bar above.
            .scrollIndicators(.never)
            // Each page starts at the top.
            .id(store.search.isEmpty ? store.page : nil)
            Footer()
        }
        .background(Paint.background)
        .ignoresSafeArea()
        .sheet(isPresented: $store.confirming) { ConfirmSheet() }
        // The Dock icon and app menus come and go with the window.
        .onAppear { Launch.showInDock(true) }
        .onDisappear { if UserDefaults.standard.bool(forKey: "menuBar", default: true) { Launch.showInDock(false) } }
    }

    @ViewBuilder private var page: some View {
        if store.phase == .scanning {
            HomePage()
        } else if !store.search.isEmpty {
            SearchPage()
        } else {
            switch store.page {
            case .home: HomePage()
            case .group(.projects): ProjectsPage()
            case .group(let group): GroupPage(group: group)
            case .files: FilesPage()
            case .folders: FoldersPage()
            case .apps: AppsPage()
            case .app(let id): AppPage(id: id)
            }
        }
    }
}

struct NavBar: View {
    @Environment(Store.self) private var store
    @AppStorage("appearance") private var appearance = "dark"
    @FocusState private var searching: Bool

    var body: some View {
        HStack(spacing: 4) {
            if store.page != .home || !store.search.isEmpty {
                let back = if case .app = store.page, store.search.isEmpty { Page.apps } else { Page.home }
                Button { store.show(back) } label: { Image(systemName: "chevron.left").fontWeight(.semibold) }
                    .buttonStyle(IconButton()).keyboardShortcut("[")
                    .help(back == .apps ? "Back to apps" : "Back to overview").accessibilityLabel("Back")
            }
            Button { store.show(.home) } label: {
                Text("Ballast").font(.system(size: 19, weight: .bold, design: .rounded)).contentShape(.rect)
            }
            .buttonStyle(.plain).help("Overview").padding(.trailing, 10)
            searchField
            Spacer()
            link("square.grid.2x2", "Apps", .apps)
            link("hammer", "Project builds", .group(.projects))
            link("doc", "Large files", .files)
            link("folder", "Folders", .folders)
            Button { appearance = appearance == "dark" ? "light" : "dark" } label: {
                Image(systemName: appearance == "dark" ? "moon" : "sun.max")
            }
            .buttonStyle(IconButton()).help("Switch between dark and light").accessibilityLabel("Switch between dark and light")
            Button { Task { await store.scan() } } label: {
                Label(store.phase == .scanning ? "Scanning…" : "Scan again", systemImage: "arrow.clockwise")
            }
            .buttonStyle(OutlineButton()).disabled(!store.isReady).padding(.leading, 8)
        }
        .foregroundStyle(Paint.ink)
        .padding(.leading, 16).padding(.trailing, 12).frame(height: 54)
        .card()
        // macOS puts the cursor in the first text field when a window opens.
        .task { searching = false }
        .defaultFocus($searching, false)
    }

    private var searchField: some View {
        @Bindable var store = store
        return HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 12))
            TextField("Search", text: $store.search).textFieldStyle(.plain).focused($searching)
                .onExitCommand { store.search = ""; searching = false }
            if store.search.isEmpty {
                Text("⌘K").font(.system(size: 11, weight: .medium)).foregroundStyle(Paint.muted)
                    .padding(.horizontal, 6).frame(height: 18).background(Paint.track, in: .rect(cornerRadius: 4))
            }
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.leading, 11).padding(.trailing, 8).frame(width: 190, height: 34)
        .background(Paint.background, in: .rect(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(searching ? Paint.muted : Paint.line).allowsHitTesting(false))
        .background { Button("") { searching = true }.keyboardShortcut("k").opacity(0).accessibilityHidden(true) }
    }

    private func link(_ icon: String, _ title: String, _ page: Page) -> some View {
        Button { store.show(page) } label: { Image(systemName: icon) }
            .buttonStyle(IconButton(active: store.page == page && store.search.isEmpty))
            .help(title).accessibilityLabel(title)
    }
}

/// Follows you across pages, so you can pick things anywhere and clear them once.
struct Footer: View {
    @Environment(Store.self) private var store

    var body: some View {
        SwiftUI.Group {
            if case .clearing(let name, let done, let total) = store.phase {
                bar {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Clearing \(name)").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Meter(share: Double(done) / Double(total))
                    }
                    Text("\(done + 1) of \(total)").font(.system(size: 13)).monospacedDigit().foregroundStyle(Paint.muted)
                }
            } else if !store.selection.isEmpty {
                bar {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("^[\(store.selection.count) item](inflect: true) selected").font(.system(size: 13, weight: .semibold))
                        Text(summary).font(.system(size: 12.5)).foregroundStyle(Paint.muted)
                    }
                    Spacer()
                    Button("Deselect all") { store.select(none: true) }.buttonStyle(OutlineButton())
                    Button("Clear \(store.selectedSize.size)…") { store.confirming = true }
                        .buttonStyle(PrimaryButton()).keyboardShortcut(.return, modifiers: .command)
                }
            } else if let report = store.report {
                bar { result(report) }
            }
        }
        .foregroundStyle(Paint.ink)
    }

    private var summary: String {
        let now = store.selectedSize - store.trashSize
        if now == 0 { return "Goes to the Trash. The space is free once you empty it." }
        let text = "About \((store.volume.free + now).size) free afterwards"
        return store.trashSize > 0 ? text + ", plus \(store.trashSize.size) when you empty the Trash" : text
    }

    private func bar(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 10) { content() }
            .padding(.leading, 16).padding(.trailing, 12).padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Paint.cardHeader, in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Paint.input).allowsHitTesting(false))
            .padding(12)
    }

    @ViewBuilder private func result(_ report: ClearReport) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if report.cleared > 0 {
                HStack(spacing: 8) {
                    Dot(paint: Paint.good)
                    Text("Cleared \(report.cleared.size). You now have \(store.volume.free.size) free.").font(.system(size: 13, weight: .semibold))
                }
            }
            if report.trashed > 0 {
                Text("Moved \(report.trashed.size) to the Trash. Empty it to free the space.").font(.system(size: 13, weight: .medium))
            }
            ForEach(report.failures.prefix(4), id: \.item.id) { failure in
                HStack(spacing: 8) {
                    Dot(paint: Paint.bad)
                    Text("Couldn’t clear \(failure.item.name): \(failure.error ?? "")").font(.system(size: 12.5)).lineLimit(2).textSelection(.enabled)
                }
            }
            if report.failures.count > 4 {
                Text("\(report.failures.count - 4) more couldn’t be cleared.").font(.system(size: 12.5)).foregroundStyle(Paint.muted)
            }
        }
        Spacer()
        if report.trashed > 0 { Button("Open Trash") { store.openTrash() }.buttonStyle(OutlineButton()) }
        Button("Done") { store.report = nil }.buttonStyle(OutlineButton())
    }
}

struct ConfirmSheet: View {
    @Environment(Store.self) private var store

    var body: some View {
        let gone = store.selection.filter { !$0.goesToTrash }
        let trash = store.selection.filter(\.goesToTrash)
        VStack(alignment: .leading, spacing: 0) {
            Text("Clear \(store.selectedSize.size)?").font(.system(size: 21, weight: .semibold)).tracking(-0.4).padding(.bottom, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    list("These may not come back, and they’re deleted for good", gone.filter { !$0.rebuilds }, dot: Paint.warn)
                    list("Deleted for good. Your tools bring them back when needed", gone.filter(\.rebuilds), dot: Paint.good)
                    list("Moved to the Trash", trash, dot: Paint.files)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 340)
            HStack {
                Spacer()
                Button("Cancel") { store.confirming = false }.buttonStyle(OutlineButton()).keyboardShortcut(.cancelAction)
                Button("Clear \(store.selectedSize.size)") {
                    store.confirming = false
                    Task { await store.clear() }
                }
                .buttonStyle(PrimaryButton())
            }
            .padding(.top, 18)
        }
        .foregroundStyle(Paint.ink)
        .padding(24).frame(width: 520)
        .background(Paint.card)
    }

    @ViewBuilder private func list(_ title: String, _ items: [Item], dot: Color) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Dot(paint: dot, size: 8)
                    Text(title).font(.system(size: 13, weight: .semibold))
                }
                ForEach(items) { item in
                    HStack(spacing: 8) {
                        Text(label(item)).foregroundStyle(Paint.muted).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(item.sizeText).fontWeight(.medium).monospacedDigit()
                    }
                    .font(.system(size: 13)).padding(.leading, 16).padding(.trailing, 14)
                }
            }
        }
    }

    /// "node_modules" alone doesn't say which project it belongs to.
    private func label(_ item: Item) -> String {
        guard item.group == .projects || item.group == .files, let path = item.path else { return item.name }
        return (path as NSString).abbreviatingWithTildeInPath
    }
}
