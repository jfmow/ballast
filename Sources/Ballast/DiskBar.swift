import BallastCore
import SwiftUI

/// One coloured stretch of the disk bar.
struct Segment: Identifiable {
    let id: String
    let title: String
    let paint: Color
    let size: Int64
    let group: BallastCore.Group?

    @MainActor static func all(store: Store) -> [Segment] {
        let known = store.items + store.projects
        var sizes: [BallastCore.Group: Int64] = [:]
        for item in known { sizes[item.group, default: 0] += item.size }
        // What Docker's disk takes on the Mac, which is more than the things inside it.
        sizes[.docker] = store.docker.diskSize

        let tree = store.tree
        let insideHome = known.filter { $0.path.map { $0.hasPrefix(store.home) && tree?.node(at: $0) != nil } ?? false }.total
        let files = max(0, (tree?.size(store.home) ?? 0) - insideHome - (tree?.size(Docker.diskImage) ?? 0))
        let system = max(0, store.volume.used - files - sizes.values.reduce(0, +))
        let groups = BallastCore.Group.allCases.filter { $0 != .files }.compactMap { group -> Segment? in
            guard let size = sizes[group], size > 0 else { return nil }
            return Segment(id: group.rawValue, title: group.title, paint: group.paint, size: size, group: group)
        }
        return groups + [
            Segment(id: "files", title: "Your files", paint: Paint.files, size: files, group: .files),
            Segment(id: "system", title: "macOS, apps and the rest", paint: Paint.system, size: system, group: nil),
        ]
    }
}

struct DiskBar: View {
    @Environment(Store.self) private var store
    @State private var hovered: String?

    private func open(_ segment: Segment) {
        switch segment.group {
        case .none: store.show(.folders)
        case .files: store.show(.files)
        case .some(let group): store.show(.group(group))
        }
    }

    var body: some View {
        let total = Double(max(store.volume.total, 1))
        let selected = Dictionary(grouping: store.selection, by: \.group).mapValues(\.total)
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    if store.phase == .scanning {
                        Rectangle().fill(Paint.good)
                            .frame(width: proxy.size.width * min(Double(store.progress.bytes), Double(store.volume.used)) / total)
                    } else {
                        ForEach(store.segments) { segment in
                            let width = proxy.size.width * Double(segment.size) / total
                            let leaving = segment.group.flatMap { selected[$0] } ?? 0
                            // The part that the selection would clear is dimmed.
                            HStack(spacing: 0) {
                                Rectangle().fill(segment.paint)
                                Rectangle().fill(segment.paint.opacity(0.3))
                                    .frame(width: max(0, width - 2) * min(1, Double(leaving) / Double(max(segment.size, 1))))
                            }
                            .frame(width: max(2, width - 2))
                            .opacity(hovered == nil || hovered == segment.id ? 1 : 0.35)
                            .onHover { hovered = $0 ? segment.id : nil }
                            .onTapGesture { open(segment) }
                            .help("\(segment.title), \(segment.size.size)")
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 14)
            .background(Paint.track)
            .clipShape(.rect(cornerRadius: 4))
            .accessibilityElement()
            .accessibilityLabel("\(store.volume.used.size) used of \(store.volume.total.size)")

            if store.phase != .scanning {
                FlowLayout(spacing: 16, lineSpacing: 2) {
                    ForEach(store.segments) { segment in
                        Button { open(segment) } label: {
                            HStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 2).fill(segment.paint).frame(width: 9, height: 9)
                                Text(segment.title).foregroundStyle(Paint.muted)
                                Text(segment.size.short).fontWeight(.medium).monospacedDigit().foregroundStyle(Paint.ink)
                            }
                            .font(.system(size: 12)).frame(height: 20).contentShape(.rect)
                            .opacity(hovered == nil || hovered == segment.id ? 1 : 0.45)
                        }
                        .buttonStyle(.plain)
                        .onHover { hovered = $0 ? segment.id : nil }
                    }
                }
            }
        }
    }
}

/// Lays children out in lines, wrapping like text.
struct FlowLayout: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    private func place(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], height: CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        var points: [CGPoint] = []
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += line + lineSpacing; line = 0 }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            line = max(line, size.height)
        }
        return (points, y + line)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 800
        return CGSize(width: width, height: place(subviews, width: width).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, place(subviews, width: bounds.width).points) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }
}
