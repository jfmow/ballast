import AppKit
import BallastCore
import SwiftUI

struct Meter: View {
    let share: Double
    var paint = Paint.good
    var body: some View {
        GeometryReader { proxy in
            Rectangle().fill(paint).frame(width: share <= 0 ? 0 : max(2, proxy.size.width * min(share, 1)))
        }
        .frame(height: 9)
        .background(Paint.track)
        .clipShape(.rect(cornerRadius: 3))
        .accessibilityHidden(true)
    }
}

struct Dot: View {
    let paint: Color
    var size: CGFloat = 7
    var body: some View { Circle().fill(paint).frame(width: size, height: size) }
}

struct Checkbox: View {
    let on: Bool
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4).fill(on ? Paint.primary : .clear)
            RoundedRectangle(cornerRadius: 4).strokeBorder(on ? Paint.primary : Paint.muted, lineWidth: 1)
            if on { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Paint.onPrimary) }
        }
        .frame(width: 16, height: 16)
    }
}

/// The whole row is the checkbox, so there's nothing small to aim for.
struct RowToggle: ToggleStyle {
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 12) {
                Checkbox(on: configuration.isOn)
                configuration.label
            }
            .padding(.horizontal, 16)
            .background(configuration.isOn || hovering ? Paint.hover.opacity(configuration.isOn ? 1 : 0.6) : .clear)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

struct PathMenu: View {
    @Environment(Store.self) private var store
    let path: String
    var body: some View {
        Button("Show in Finder") { store.reveal(path) }
        Button("Copy Path") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(path, forType: .string)
        }
    }
}

struct Line: View {
    var body: some View { Rectangle().fill(Paint.line).frame(height: 1) }
}

/// Facts in a row with dividers between them, as under a system's name in Beszel.
struct Facts: View {
    struct Fact {
        var icon: String?
        var dot: Color?
        var text: String
    }
    let facts: [Fact]
    var body: some View {
        HStack(spacing: 10) {
            ForEach(facts.indices, id: \.self) { i in
                if i > 0 { Rectangle().fill(Paint.input).frame(width: 1, height: 14) }
                HStack(spacing: 6) {
                    if let dot = facts[i].dot { Dot(paint: dot, size: 9) }
                    if let icon = facts[i].icon { Image(systemName: icon).font(.system(size: 12)) }
                    Text(facts[i].text).monospacedDigit()
                }
            }
        }
        .font(.system(size: 13)).foregroundStyle(Paint.ink).lineLimit(1)
    }
}

struct PageTitle<Trailing: View>: View {
    let title: String
    let detail: String
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 21, weight: .semibold)).tracking(-0.4).foregroundStyle(Paint.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(detail).font(.system(size: 13)).foregroundStyle(Paint.muted)
            }
            Spacer(minLength: 16)
            trailing
        }
    }
}

struct FilterField: View {
    let prompt: String
    @Binding var text: String
    var body: some View {
        TextField(prompt, text: $text)
            .textFieldStyle(.plain).font(.system(size: 13))
            .padding(.horizontal, 12).frame(width: 190, height: 34)
            .background(Paint.background, in: .rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Paint.line))
    }
}

/// A table in a card. The header's checkbox selects every row.
struct ItemTable: View {
    @Environment(Store.self) private var store
    let title: String
    let detail: String
    let items: [Item]
    var caution = false
    var showsPath = false
    /// Shows each item's full path and a button that opens it.
    var browsable = false

    var body: some View {
        let largest = Double(max(items.map(\.size).max() ?? 1, 1))
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Dot(paint: caution ? Paint.warn : Paint.good, size: 8)
                        Text(title).font(.system(size: 16, weight: .semibold)).tracking(-0.2)
                    }
                    Text(detail).font(.system(size: 12.5)).foregroundStyle(Paint.muted)
                }
                Spacer()
                Text(items.total.size).font(.system(size: 16, weight: .semibold)).monospacedDigit()
            }
            .padding(16)
            Line()
            HStack(spacing: 12) {
                Button { store.toggleAll(items) } label: { Checkbox(on: store.allSelected(items)) }
                    .buttonStyle(.plain).accessibilityLabel("Select all in \(title)")
                columns(name: Text("Name"), date: Text("Last changed or used"), size: Text("Size"), meter: Color.clear.frame(height: 1))
                    .padding(.trailing, browsable ? 34 : 0)
            }
            .font(.system(size: 12, weight: .medium)).foregroundStyle(Paint.muted)
            .padding(.horizontal, 16).frame(height: 36)
            .background(Paint.cardHeader)
            LazyVStack(spacing: 0) {
                ForEach(items) { item in
                    Line()
                    Toggle(isOn: store.binding(item)) { row(item, largest: largest).padding(.trailing, browsable ? 34 : 0) }
                        .toggleStyle(RowToggle())
                        .overlay(alignment: .trailing) { if browsable, let path = item.path { open(path) } }
                        .contextMenu { if let path = item.path { PathMenu(path: path) } }
                        .help(item.path ?? item.name)
                }
            }
        }
        .foregroundStyle(Paint.ink)
        .card()
    }

    private func row(_ item: Item, largest: Double) -> some View {
        columns(
            name: VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Paint.ink)
                Text(showsPath ? folder(item) : item.detail).font(.system(size: 12)).foregroundStyle(Paint.muted)
            }.lineLimit(1).truncationMode(.middle),
            date: Text(item.date.map { $0 > .distantPast ? $0.ago : "" } ?? "").font(.system(size: 12.5)).foregroundStyle(Paint.muted),
            size: Text(item.sizeText).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(Paint.ink),
            meter: Meter(share: Double(item.size) / largest)
        )
        .frame(height: 50)
    }

    private func open(_ path: String) -> some View {
        let inside = store.canBrowse(path)
        return Button { inside ? store.browse(path) : store.reveal(path) } label: { Image(systemName: inside ? "chevron.right" : "arrow.up.forward.app") }
            .buttonStyle(IconButton()).padding(.trailing, 10)
            .help(inside ? "See what’s inside" : "Show in Finder")
            .accessibilityLabel(inside ? "See what’s inside" : "Show in Finder")
    }

    private func folder(_ item: Item) -> String {
        guard let path = item.path else { return item.detail }
        if browsable { return (path as NSString).abbreviatingWithTildeInPath }
        return ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
    }

    private func columns(name: some View, date: some View, size: some View, meter: some View) -> some View {
        HStack(spacing: 12) {
            name.frame(maxWidth: .infinity, alignment: .leading)
            date.frame(width: 140, alignment: .leading)
            size.frame(width: 66, alignment: .leading)
            meter.frame(width: 170)
        }
    }
}

struct EmptyCard: View {
    let title: String
    let detail: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Paint.ink)
            Text(detail).font(.system(size: 13)).monospacedDigit().foregroundStyle(Paint.muted)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
