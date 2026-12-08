import AppKit
import BallastCore
import SwiftUI

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
}

/// Beszel's design tokens, read from its stylesheet.
enum Paint {
    static let background = Color(light: 0xFAFAF9, dark: 0x161718)
    static let card = Color(light: 0xFFFFFF, dark: 0x191A1C)
    static let cardHeader = Color(light: 0xF7F7F8, dark: 0x1F2023)
    static let ink = Color(light: 0x1A1A1A, dark: 0xF7F7F8)
    static let muted = Color(light: 0x5C5957, dark: 0xA7AAAE)
    static let track = Color(light: 0xF1F0EF, dark: 0x26282B)
    static let hover = Color(light: 0xF3EFEC, dark: 0x26272A)
    static let line = Color(light: 0xDDDAD7, dark: 0x2A2B2D)
    static let input = Color(light: 0xBCB9B6, dark: 0x36373A)
    static let primary = Color(light: 0x18181B, dark: 0xF5F5F5)
    static let onPrimary = Color(light: 0xFFFFFF, dark: 0x18191B)
    static let good = Color(light: 0x22A04F, dark: 0x3FB968)
    static let warn = Color(light: 0xD08700, dark: 0xF0B100)
    static let bad = Color(light: 0xD63838, dark: 0xE5484D)
    static let files = Color(light: 0x8A8D93, dark: 0x74777D)
    static let system = Color(light: 0xB4B6BA, dark: 0x4A4C51)
}

extension BallastCore.Group {
    /// Beszel's five chart colours, plus amber and cyan to cover every tool.
    var paint: Color {
        switch self {
        case .xcode: Color(light: 0x2662D9, dark: 0x2662D9)
        case .docker: Color(light: 0xD97A1C, dark: 0xD97A1C)
        case .android: Color(light: 0x22A077, dark: 0x22A077)
        case .javascript: Color(light: 0xB98A00, dark: 0xB98A00)
        case .go: Color(light: 0x0F93B3, dark: 0x0F93B3)
        case .projects: Color(light: 0xE23670, dark: 0xE23670)
        case .other: Color(light: 0xAF57DB, dark: 0xAF57DB)
        case .files: Paint.files
        }
    }

    var summary: String {
        switch self {
        case .xcode: "Simulators, build data, device files and archives"
        case .docker: "Images, containers, volumes and build cache"
        case .android: "Gradle downloads, emulators and SDK parts"
        case .javascript: "Package caches and downloaded browsers"
        case .go: "Downloaded modules and compiled packages"
        case .other: "Homebrew, Python and the caches of other apps"
        case .projects: "Installed packages and build output. Your source code isn’t touched."
        case .files: "Anything you pick here goes to the Trash."
        }
    }
}

enum Icon {
    static func kind(_ kind: String) -> String {
        switch kind {
        case "Simulators", "Emulators": "iphone"
        case "Runtimes", "Emulator images": "square.stack.3d.up"
        case "Device support": "cable.connector"
        case "Build data", "Build cache": "hammer"
        case "Archives": "archivebox"
        case "Images": "square.stack"
        case "Containers", "Modules", "npm", "pnpm", "Yarn", "Bun": "shippingbox"
        case "Volumes": "cylinder.split.1x2"
        case "Gradle", "Node": "gearshape.2"
        case "NDK": "cpu"
        case "Browsers": "globe"
        case "Homebrew": "mug"
        case "Python", "Rust": "chevron.left.forwardslash.chevron.right"
        case "AI models": "brain"
        case "Backups": "clock.arrow.circlepath"
        case "Trash": "trash"
        default: "internaldrive"
        }
    }
}

extension Int64 {
    var size: String { Swift.max(0, self).formatted(.byteCount(style: .file, spellsOutZero: false)) }

    /// Three significant digits, for tight columns.
    var short: String {
        var value = Double(Swift.max(0, self)), unit = 0
        let units = ["B", "KB", "MB", "GB", "TB"]
        while value >= 999.5 && unit < units.count - 1 { value /= 1000; unit += 1 }
        let digits = unit < 3 || value >= 100 ? 0 : value >= 10 ? 1 : 2
        return value.formatted(.number.precision(.fractionLength(digits))) + " " + units[unit]
    }
}

extension Item {
    var sizeText: String { size == 0 && detail == AppFinder.unreadable ? "Unknown" : size.short }
}

extension [Item] {
    var total: Int64 { reduce(0) { $0 + $1.size } }
}

extension Date {
    var ago: String { formatted(.relative(presentation: .numeric, unitsStyle: .wide)) }
}

struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium)).lineLimit(1)
            .foregroundStyle(Paint.onPrimary)
            .padding(.horizontal, 14).frame(height: 34)
            .background(Paint.primary.opacity(configuration.isPressed ? 0.8 : 1), in: .rect(cornerRadius: 8))
            .opacity(enabled ? 1 : 0.5)
            .contentShape(.rect)
    }
}

struct OutlineButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false
    var square = false

    init(square: Bool = false) { self.square = square }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium)).lineLimit(1)
            .foregroundStyle(Paint.ink)
            .padding(.horizontal, square ? 0 : 13).frame(width: square ? 34 : nil, height: 34)
            .background(hovering || configuration.isPressed ? Paint.hover : Paint.background, in: .rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Paint.line))
            .opacity(enabled ? 1 : 0.5)
            .contentShape(.rect)
            .onHover { hovering = $0 }
    }
}

struct IconButton: ButtonStyle {
    @State private var hovering = false
    var active = false

    init(active: Bool = false) { self.active = active }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14))
            .foregroundStyle(Paint.ink)
            .frame(width: 32, height: 32)
            .background(hovering || active ? Paint.hover : .clear, in: .rect(cornerRadius: 8))
            .contentShape(.rect)
            .onHover { hovering = $0 }
    }
}

extension View {
    func card() -> some View {
        background(Paint.card)
            .clipShape(.rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Paint.line).allowsHitTesting(false))
    }
}
