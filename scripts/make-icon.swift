// Draws the app icon and writes Resources/AppIcon.icns (+ docs/icon.png).
// Usage: swift scripts/make-icon.swift
import AppKit

func drawIcon(size: CGFloat) -> NSImage {
    NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
        let s = size / 1024
        let ctx = NSGraphicsContext.current!.cgContext

        // macOS icon grid: 824pt rounded square centered in 1024
        let inset = 100 * s
        let rect = CGRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
        let bg = NSBezierPath(roundedRect: rect, xRadius: 185 * s, yRadius: 185 * s)
        NSGradient(colors: [NSColor(white: 0.20, alpha: 1), NSColor(white: 0.08, alpha: 1)])!
            .draw(in: bg, angle: -90)

        let c = CGPoint(x: size / 2, y: size / 2)
        let r = 270 * s
        let lw = 56 * s

        // Gauge track
        ctx.setLineCap(.round)
        ctx.setLineWidth(lw)
        ctx.setStrokeColor(NSColor(white: 1, alpha: 0.12).cgColor)
        ctx.addArc(center: c, radius: r, startAngle: 0, endAngle: .pi * 2, clockwise: false)
        ctx.strokePath()

        // Gauge fill (~70%), clockwise from the top
        ctx.setStrokeColor(NSColor(red: 0.36, green: 0.62, blue: 1.0, alpha: 1).cgColor)
        ctx.addArc(center: c, radius: r, startAngle: .pi / 2, endAngle: .pi / 2 - .pi * 2 * 0.7, clockwise: true)
        ctx.strokePath()

        // Four-point sparkle in the middle
        let R = 150 * s, k = 0.22 * R
        let p = NSBezierPath()
        p.move(to: CGPoint(x: c.x, y: c.y + R))
        p.curve(to: CGPoint(x: c.x + R, y: c.y), controlPoint1: CGPoint(x: c.x + k, y: c.y + k), controlPoint2: CGPoint(x: c.x + k, y: c.y + k))
        p.curve(to: CGPoint(x: c.x, y: c.y - R), controlPoint1: CGPoint(x: c.x + k, y: c.y - k), controlPoint2: CGPoint(x: c.x + k, y: c.y - k))
        p.curve(to: CGPoint(x: c.x - R, y: c.y), controlPoint1: CGPoint(x: c.x - k, y: c.y - k), controlPoint2: CGPoint(x: c.x - k, y: c.y - k))
        p.curve(to: CGPoint(x: c.x, y: c.y + R), controlPoint1: CGPoint(x: c.x - k, y: c.y + k), controlPoint2: CGPoint(x: c.x - k, y: c.y + k))
        p.close()
        NSColor.white.setFill()
        p.fill()
        return true
    }
}

func writePNG(_ img: NSImage, px: Int, to url: URL) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: px, height: px)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    img.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
}

let fm = FileManager.default
let root = URL(fileURLWithPath: fm.currentDirectoryPath)
let iconset = root.appendingPathComponent("build/AppIcon.iconset")
try? fm.removeItem(at: iconset)
try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)
try! fm.createDirectory(at: root.appendingPathComponent("Resources"), withIntermediateDirectories: true)
try! fm.createDirectory(at: root.appendingPathComponent("docs"), withIntermediateDirectories: true)

let master = drawIcon(size: 1024)
for base in [16, 32, 128, 256, 512] {
    writePNG(master, px: base, to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    writePNG(master, px: base * 2, to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
writePNG(master, px: 512, to: root.appendingPathComponent("docs/icon.png"))

let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path]
try! p.run(); p.waitUntilExit()
print(p.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns and docs/icon.png" : "iconutil failed")
