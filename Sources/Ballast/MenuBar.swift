import BallastCore
import ServiceManagement
import SwiftUI

/// Free space in the menu bar.
struct MenuBarLabel: View {
    @Environment(Store.self) private var store
    var body: some View {
        Label(store.volume.free.short, systemImage: "internaldrive")
            .labelStyle(.titleAndIcon)
            .help("\(store.volume.free.size) free of \(store.volume.total.size)")
    }
}

/// Free and used space, and Quick Clean, under the menu bar item.
struct QuickCleanPanel: View {
    @Environment(Store.self) private var store
    @Environment(\.openWindow) private var openWindow
    @AppStorage("quickClean") private var chosen = QuickClean.encode(QuickClean.defaults)
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    private var options: Set<QuickClean> { QuickClean.decode(chosen) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            space.padding(16)
            Line()
            quickClean.padding(.vertical, 12)
            Line()
            footer.padding(.horizontal, 12).padding(.vertical, 10)
        }
        .frame(width: 340)
        .foregroundStyle(Paint.ink)
        .background(Paint.card)
    }

    // MARK: Space

    private var space: some View {
        let volume = store.volume
        let used = Double(volume.used) / Double(max(volume.total, 1))
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(volume.free.short).font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
                Text("free").font(.system(size: 13, weight: .medium)).foregroundStyle(Paint.muted)
                Spacer()
                Text(store.machineName).font(.system(size: 12)).foregroundStyle(Paint.muted).lineLimit(1)
            }
            Meter(share: used, paint: 1 - used < 0.05 ? Paint.bad : 1 - used < 0.15 ? Paint.warn : Paint.good)
            Text("\(volume.used.short) of \(volume.total.short) used").font(.system(size: 12)).monospacedDigit().foregroundStyle(Paint.muted)
        }
    }

    // MARK: Quick Clean

    @ViewBuilder private var quickClean: some View {
        let picked = store.quickItems(options)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Quick clean").font(.system(size: 13, weight: .semibold))
                Spacer()
                if store.measuring {
                    Text("Measuring…").font(.system(size: 11.5)).foregroundStyle(Paint.muted)
                } else if let measured = store.quickMeasuredAt {
                    Text("Sizes from \(measured.ago)").font(.system(size: 11.5)).foregroundStyle(Paint.muted)
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 8)

            ForEach(QuickClean.allCases) { option in
                Toggle(isOn: binding(option)) {
                    HStack {
                        Text(option.title).lineLimit(1)
                        Spacer()
                        Text(sizeText(option)).monospacedDigit()
                            .foregroundStyle(sizeText(option).first?.isNumber == true ? Paint.ink : Paint.muted)
                    }
                    .font(.system(size: 13)).frame(height: 30)
                }
                .toggleStyle(RowToggle())
            }

            status(picked).padding(.horizontal, 16).padding(.top, 10)
        }
    }

    @ViewBuilder private func status(_ picked: [Item]) -> some View {
        switch store.phase {
        case .scanning:
            VStack(alignment: .leading, spacing: 6) {
                Text("Scanning… \(store.progress.files.formatted()) files").font(.system(size: 12.5)).foregroundStyle(Paint.muted)
                Meter(share: Double(store.progress.bytes) / Double(max(store.volume.used, 1)))
            }
        case .clearing(let name, let done, let total):
            VStack(alignment: .leading, spacing: 6) {
                Text("Clearing \(name), \(done + 1) of \(total)").font(.system(size: 12.5)).lineLimit(1)
                Meter(share: Double(done) / Double(total))
            }
        case .idle, .ready:
            VStack(alignment: .leading, spacing: 8) {
                if let report = store.report { result(report) }
                HStack {
                    Button("Measure again") { Task { await store.measureQuick(force: true) } }
                        .buttonStyle(OutlineButton()).disabled(store.measuring)
                    Button(picked.isEmpty ? "Nothing to clean" : "Clean \(picked.total.short)") {
                        Task { await store.quickClean(options) }
                    }
                    .buttonStyle(PrimaryButton()).frame(maxWidth: .infinity).disabled(picked.isEmpty || store.measuring)
                }
                Text(options.contains(.trash) ? "Deleted for good, including what’s in the Trash. Tools bring their files back when needed."
                     : "Deleted for good. Your tools bring them back when needed.")
                    .font(.system(size: 11.5)).foregroundStyle(Paint.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private func result(_ report: ClearReport) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if report.cleared + report.trashed > 0 {
                HStack(spacing: 8) {
                    Dot(paint: Paint.good)
                    Text("Cleared \((report.cleared + report.trashed).short)").font(.system(size: 12.5, weight: .semibold))
                }
            }
            ForEach(report.failures.prefix(2), id: \.item.id) { failure in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Dot(paint: Paint.bad)
                    Text("Couldn’t clear \(failure.item.name): \(failure.error ?? "")").font(.system(size: 12)).lineLimit(2)
                }
            }
            if report.failures.count > 2 {
                Text("\(report.failures.count - 2) more couldn’t be cleared.").font(.system(size: 12)).foregroundStyle(Paint.muted)
            }
        }
    }

    private func sizeText(_ option: QuickClean) -> String {
        // Finding project builds means reading every folder, which only the window's full scan does.
        if option == .projects && store.scannedAt == nil { return "Found by a full scan" }
        if store.quickMeasuredAt == nil { return "" }
        let size = option.items(tools: store.quickTools, projects: store.projects).total
        return size > 0 ? size.short : "None"
    }

    private func binding(_ option: QuickClean) -> Binding<Bool> {
        Binding { options.contains(option) } set: { on in
            var set = options
            if on { set.insert(option) } else { set.remove(option) }
            chosen = QuickClean.encode(set)
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 8) {
            Toggle("Open at login", isOn: Binding { opensAtLogin } set: { setOpensAtLogin($0) })
                .toggleStyle(.checkbox).font(.system(size: 12.5))
            Spacer()
            Button("Open Ballast") {
                openWindow(id: "main")
                NSApp.activate()
            }
            .buttonStyle(OutlineButton())
            Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                .buttonStyle(OutlineButton(square: true)).help("Quit Ballast").accessibilityLabel("Quit Ballast")
        }
        .onAppear { opensAtLogin = SMAppService.mainApp.status == .enabled }
    }

    private func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            // macOS can need approval in System Settings > General > Login Items first.
            SMAppService.openSystemSettingsLoginItems()
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}
