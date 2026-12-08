// Draws AppIcon.icns. Run: swift make-icon.swift
import AppKit

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}
// The hold, bottom row first. 0 is an empty slot.
let rows = [[0x5F7886, 0x5F7886, 0x5F7886, 0x3F82D0], [0x3F82D0, 0x3F82D0, 0xDB6231, 0xDB6231], [0x2E9C6B, 0xD9A020, 0, 0], [0, 0, 0, 0]]
let set = NSTemporaryDirectory() + "AppIcon.iconset"
try FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = points * scale, s = CGFloat(px) / 1024
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        color(0x10222D).setFill()
        NSBezierPath(roundedRect: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s), xRadius: 185 * s, yRadius: 185 * s).fill()
        for (y, row) in rows.enumerated() {
            for (x, hex) in row.enumerated() {
                color(hex == 0 ? 0x203C4B : hex).setFill()
                NSBezierPath(roundedRect: NSRect(x: (212 + CGFloat(x) * 154) * s, y: (212 + CGFloat(y) * 154) * s, width: 138 * s, height: 138 * s),
                             xRadius: 16 * s, yRadius: 16 * s).fill()
            }
        }
        try image.representation(using: .png, properties: [:])!
            .write(to: URL(fileURLWithPath: "\(set)/icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
    }
}
let tool = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"), arguments: ["-c", "icns", set, "-o", "AppIcon.icns"])
tool.waitUntilExit()
