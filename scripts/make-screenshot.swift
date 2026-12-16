// Turns a raw Retina screenshot of the dropdown into a clean README image.
// Usage: swift scripts/make-screenshot.swift <raw.png> docs/screenshot.png
// Expects the raw shot framed like macOS ⌘⇧4: menu bar pill at top-left, dropdown below.
import AppKit

let args = CommandLine.arguments
guard args.count == 3, let src = NSImage(contentsOfFile: args[1]),
      let cg = src.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    print("usage: make-screenshot <raw.png> <out.png>"); exit(1)
}

// Regions in source pixels (top-left origin)
let popRect = CGRect(x: 8, y: 74, width: 668, height: 700)
let pillRect = CGRect(x: 3, y: 9, width: 122, height: 48)

let W = 1200, H = 950
let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

// Background: soft diagonal gradient
let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [
    CGColor(srgbRed: 0.33, green: 0.38, blue: 0.62, alpha: 1),
    CGColor(srgbRed: 0.16, green: 0.18, blue: 0.32, alpha: 1),
] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: CGFloat(H)), end: CGPoint(x: CGFloat(W), y: 0), options: [])

func place(_ r: CGRect, at origin: CGPoint, radius: CGFloat, shadow: CGFloat, border: Bool) {
    let crop = cg.cropping(to: r)!
    // CG origin is bottom-left: convert top-left placement
    let dst = CGRect(x: origin.x, y: CGFloat(H) - origin.y - r.height, width: r.width, height: r.height)
    let path = CGPath(roundedRect: dst, cornerWidth: radius, cornerHeight: radius, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -shadow / 2), blur: shadow, color: CGColor(gray: 0, alpha: 0.45))
    ctx.addPath(path); ctx.setFillColor(CGColor(gray: 0.15, alpha: 1)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    ctx.draw(crop, in: dst)
    ctx.restoreGState()

    if border {
        ctx.addPath(path)
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.18)); ctx.setLineWidth(2); ctx.strokePath()
    }
}

let popX = (CGFloat(W) - popRect.width) / 2
let pillY: CGFloat = 88
place(pillRect, at: CGPoint(x: popX + 4, y: pillY), radius: 24, shadow: 16, border: false)
place(popRect, at: CGPoint(x: popX, y: pillY + pillRect.height + 26), radius: 26, shadow: 50, border: true)

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
print("Wrote \(args[2]) (\(W)x\(H))")
