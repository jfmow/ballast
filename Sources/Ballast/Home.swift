import BallastCore
import SwiftUI

struct HomePage: View {
    @Environment(Store.self) private var store

    private struct Card: Identifiable {
        struct Row {
            let icon: String
            let label: String
            let size: Int64
        }
        let id: String
        let title: String
        let paint: Color
        let page: Page
        let rows: [Row]
        var items: [Item] = []
        var stopped = false
        var total: Int64
    }

    private var cards: [Card] {
        var cards = BallastCore.Group.toolchains.compactMap { group -> Card? in
            let items = store.items(in: group)
            let stopped = group == .docker && store.docker.state == .stopped
            guard !items.isEmpty || stopped else { return nil }
            let kinds = Dictionary(grouping: items, by: \.kind).map { Card.Row(icon: Icon.kind($0.key), label: $0.key, size: $0.value.total) }
            return Card(id: group.rawValue, title: group.title, paint: group.paint, page: .group(group),
                        rows: kinds.sorted { $0.size > $1.size }, items: items, stopped: stopped,
                        total: stopped ? store.docker.diskSize : items.total)
        }
        if !store.projects.isEmpty {
            let rows = Project.all(store).map { Card.Row(icon: "folder", label: $0.name, size: $0.size) }
            cards.append(Card(id: "projects", title: "Project builds", paint: BallastCore.Group.projects.paint, page: .group(.projects),
                              rows: rows, items: store.projects, total: store.projects.total))
        }
        let installed = store.installedApps, deleted = store.deletedApps
        if !installed.isEmpty {
            cards.append(Card(id: "apps", title: "Apps and their files", paint: Paint.files, page: .apps,
                              rows: installed.map { Card.Row(icon: "app", label: $0.name, size: $0.size) }, total: installed.reduce(0) { $0 + $1.size }))
        }
        if !deleted.isEmpty {
            cards.append(Card(id: "deleted", title: "Left by deleted apps", paint: Paint.files, page: .apps,
                              rows: deleted.map { Card.Row(icon: "app.dashed", label: $0.name, size: $0.size) }, total: deleted.reduce(0) { $0 + $1.size }))
        }
        let files = store.largeFiles.filter { !store.belongsToApp($0) }
        if !files.isEmpty {
            cards.append(Card(id: "files", title: "Large files", paint: Paint.files, page: .files,
                              rows: files.map { Card.Row(icon: "doc", label: $0.name, size: $0.size) }, total: files.total))
        }
        if let home = store.tree?.node(at: store.home) {
            cards.append(Card(id: "folders", title: "Folders", paint: Paint.files, page: .folders,
                              rows: home.children.map { Card.Row(icon: "folder", label: $0.name, size: $0.size) }, total: home.size))
        }
        return cards
    }

    var body: some View {
        let bulk = store.bulkItems
        VStack(spacing: 12) {
            MachineCard()
            if store.phase == .scanning {
                EmptyCard(title: "Counting what’s on your disk",
                          detail: "\(store.progress.files.formatted()) files so far. This usually takes under a minute, and nothing is changed.")
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    PageTitle(title: "What’s using space", detail: "Click a card to choose what to clear.") {
                        if !bulk.isEmpty {
                            Button(store.allSelected(bulk) ? "Deselect all" : "Select \(bulk.total.short) that comes back by itself") { store.toggleAll(bulk) }
                                .buttonStyle(PrimaryButton())
                                .help("Caches that your tools rebuild or download again when they need them")
                        }
                    }
                    let cards = cards
                    Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                        ForEach(Array(stride(from: 0, to: cards.count, by: 3)), id: \.self) { start in
                            GridRow {
                                ForEach(cards[start..<min(start + 3, cards.count)]) { view($0) }
                                ForEach(0..<max(0, start + 3 - cards.count), id: \.self) { _ in Color.clear.frame(height: 1) }
                            }
                        }
                    }
                }
                .padding(16)
                .card()
            }
        }
    }

    private func view(_ card: Card) -> some View {
        let safe = card.items.filter(\.rebuilds), risky = card.items.filter { !$0.rebuilds }
        let on = store.allSelected(safe)
        return VStack(spacing: 0) {
            HStack(spacing: 9) {
                Dot(paint: card.paint, size: 8)
                Text(card.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 4)
                Text(card.total.short).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(Paint.muted)
                if !safe.isEmpty {
                    Button { store.toggleAll(safe) } label: { Image(systemName: on ? "checkmark.circle.fill" : "checkmark.circle") }
                        .buttonStyle(IconButton())
                        .help(on ? "Deselect" : "Select the \(safe.total.short) that comes back by itself")
                        .accessibilityLabel(on ? "Deselect \(card.title)" : "Select what comes back by itself in \(card.title)")
                }
            }
            .padding(.leading, 14).padding(.trailing, safe.isEmpty ? 14 : 6).frame(height: 42)
            .background(Paint.cardHeader)
            Line()
            VStack(spacing: 0) {
                ForEach(Array(card.rows.prefix(card.items.isEmpty ? 7 : 5).enumerated()), id: \.offset) { _, row in
                    line(icon: row.icon, label: row.label) {
                        Text(row.size.short).frame(width: 62, alignment: .leading)
                        Meter(share: Double(row.size) / Double(max(card.total, 1)))
                    }
                }
                if card.stopped {
                    line(icon: "power", label: "Status") { status(Paint.warn, "Not running") }
                }
                if !safe.isEmpty {
                    line(icon: "arrow.clockwise", label: "Comes back") { status(Paint.good, safe.total.short) }
                }
                if !risky.isEmpty {
                    line(icon: "exclamationmark.triangle", label: "Check first") { status(Paint.warn, risky.total.short) }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Paint.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(CardLink(title: card.title) { store.show(card.page) })
    }

    @ViewBuilder private func status(_ paint: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            Dot(paint: paint, size: 6)
            Text(text)
        }
        Spacer(minLength: 0)
    }

    private func line(icon: String, label: String, @ViewBuilder value: () -> some View) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 11.5)).foregroundStyle(Paint.muted).frame(width: 16)
            Text(label).foregroundStyle(Paint.muted).lineLimit(1).truncationMode(.middle).frame(width: 112, alignment: .leading)
            value().fontWeight(.medium).monospacedDigit()
        }
        .font(.system(size: 13)).frame(height: 23)
    }
}

/// Makes a card open its page while the buttons inside it keep working.
private struct CardLink: ViewModifier {
    let title: String
    let open: () -> Void
    @State private var hovering = false
    func body(content: Content) -> some View {
        content
            .card()
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Paint.input).opacity(hovering ? 1 : 0))
            .contentShape(.rect)
            .onTapGesture(perform: open)
            .onHover { hovering = $0 }
            .focusable()
            .onKeyPress(keys: [.return, .space]) { _ in open(); return .handled }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
            .accessibilityAction(named: "Open \(title)", open)
    }
}

/// The Mac itself, laid out like the top of a system page.
struct MachineCard: View {
    @Environment(Store.self) private var store
    private let name = Host.current().localizedName ?? "This Mac"

    var body: some View {
        let volume = store.volume
        let used = Double(volume.used) / Double(max(volume.total, 1))
        let version = ProcessInfo.processInfo.operatingSystemVersion
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(name).font(.system(size: 21, weight: .semibold)).tracking(-0.4)
                    Facts(facts: [
                        .init(dot: used > 0.9 ? Paint.bad : used > 0.75 ? Paint.warn : Paint.good, text: "\(volume.free.size) free"),
                        .init(icon: "internaldrive", text: "\(volume.used.short) used of \(volume.total.short)"),
                        .init(icon: "doc.on.doc", text: "\(store.progress.files.formatted()) files"),
                        .init(icon: "apple.logo", text: "macOS \(version.majorVersion).\(version.minorVersion)"),
                    ])
                }
                Spacer()
                if !store.hasFullDisk {
                    Button { store.openPrivacySettings() } label: { Label("Allow Full Disk Access", systemImage: "lock") }
                        .buttonStyle(OutlineButton())
                        .help("Parts of your Library aren’t counted yet. Turn on Full Disk Access for Ballast in System Settings, then scan again.")
                }
            }
            DiskBar()
        }
        .foregroundStyle(Paint.ink)
        .padding(16)
        .card()
    }
}
