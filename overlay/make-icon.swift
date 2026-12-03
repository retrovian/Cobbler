// Renders the Cobbler app icon as an .iconset folder (vector-drawn at every size), ready for `iconutil -c icns`.
// Usage: swift make-icon.swift <output.iconset>
import AppKit

func drawIcon(size s: CGFloat) -> NSImage {
    let img = NSImage(size: NSSize(width: s, height: s))
    img.lockFocus()
    guard let ctx = NSGraphicsContext.current?.cgContext else { img.unlockFocus(); return img }
    let k = s / 1024                                   // design in a 1024 grid
    func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }

    // macOS icon squircle: 824 pt of the 1024 canvas, radius ~ 185
    let inset: CGFloat = 100 * k
    let body = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let squircle = NSBezierPath(roundedRect: body, xRadius: 185 * k, yRadius: 185 * k)
    // soft drop shadow (macOS adds its own in most places, keep this subtle)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6 * k), blur: 18 * k, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    NSColor(srgbRed: 0.08, green: 0.09, blue: 0.13, alpha: 1).setFill(); squircle.fill()
    ctx.restoreGState()
    // background gradient
    squircle.addClip()
    let grad = NSGradient(colors: [NSColor(srgbRed: 0.13, green: 0.16, blue: 0.23, alpha: 1),
                                   NSColor(srgbRed: 0.05, green: 0.06, blue: 0.09, alpha: 1)])!
    grad.draw(in: body, angle: -70)
    // faint radiographic glow behind the measurement
    let glow = NSGradient(colors: [NSColor(srgbRed: 0.31, green: 0.76, blue: 0.97, alpha: 0.22), NSColor.clear])!
    glow.draw(fromCenter: P(560, 470), radius: 0, toCenter: P(560, 470), radius: 430 * k, options: [])

    let yellow = NSColor(srgbRed: 1.00, green: 0.84, blue: 0.31, alpha: 1)
    let cyan = NSColor(srgbRed: 0.31, green: 0.76, blue: 0.97, alpha: 1)

    // Two "endplate" lines (upper tilted +10°, lower −22°) like a Cobb measurement
    func line(_ a: CGPoint, _ b: CGPoint, _ c: NSColor, _ w: CGFloat, dash: Bool = false) {
        let p = NSBezierPath(); p.move(to: a); p.line(to: b); p.lineWidth = w * k; p.lineCapStyle = .round
        if dash { p.setLineDash([w * 1.6 * k, w * 1.3 * k], count: 2, phase: 0) }
        c.setStroke(); p.stroke()
    }
    func dir(_ deg: CGFloat) -> CGPoint { CGPoint(x: cos(deg * .pi / 180), y: sin(deg * .pi / 180)) }
    func add(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint { CGPoint(x: a.x + b.x * t, y: a.y + b.y * t) }

    let c1 = P(470, 715), d1 = dir(10), L: CGFloat = 250 * k
    let c2 = P(470, 335), d2 = dir(-22)
    let a1 = add(c1, d1, -L), b1 = add(c1, d1, L)
    let a2 = add(c2, d2, -L), b2 = add(c2, d2, L)

    // perpendiculars from the midpoints toward each other, meeting at X
    var n1 = CGPoint(x: -d1.y, y: d1.x), n2 = CGPoint(x: -d2.y, y: d2.x)
    if (c2.x - c1.x) * n1.x + (c2.y - c1.y) * n1.y < 0 { n1 = CGPoint(x: -n1.x, y: -n1.y) }
    if (c1.x - c2.x) * n2.x + (c1.y - c2.y) * n2.y < 0 { n2 = CGPoint(x: -n2.x, y: -n2.y) }
    let cr = n1.x * n2.y - n1.y * n2.x
    let t = ((c2.x - c1.x) * n2.y - (c2.y - c1.y) * n2.x) / cr
    let X = add(c1, n1, t)

    line(c1, X, cyan, 22, dash: true); line(c2, X, cyan, 22, dash: true)
    // arc at the intersection between the two perpendiculars
    let t1 = atan2(c1.y - X.y, c1.x - X.x) * 180 / .pi, t2 = atan2(c2.y - X.y, c2.x - X.x) * 180 / .pi
    var dd = t2 - t1; while dd > 180 { dd -= 360 }; while dd < -180 { dd += 360 }
    let arc = NSBezierPath(); arc.appendArc(withCenter: X, radius: 120 * k, startAngle: t1, endAngle: t2, clockwise: dd < 0)
    arc.lineWidth = 22 * k; arc.lineCapStyle = .round; cyan.setStroke(); arc.stroke()

    line(a1, b1, yellow, 40); line(a2, b2, yellow, 40)
    // handles at the line ends, as in the app
    for p in [add(c1, d1, -L * 0.62), add(c1, d1, L * 0.62), add(c2, d2, -L * 0.62), add(c2, d2, L * 0.62)] {
        let r = 34 * k
        let dot = NSBezierPath(ovalIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
        yellow.setFill(); dot.fill(); dot.lineWidth = 10 * k; NSColor(srgbRed: 0.05, green: 0.06, blue: 0.09, alpha: 1).setStroke(); dot.stroke()
    }
    img.unlockFocus()
    return img
}

func png(_ img: NSImage, _ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: pixels, height: pixels)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    img.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels), from: .zero, operation: .copy, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let out = CommandLine.arguments.dropFirst().first ?? "Cobbler.iconset"
try? FileManager.default.removeItem(atPath: out)
try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = base * scale
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! png(drawIcon(size: CGFloat(px)), px).write(to: URL(fileURLWithPath: out).appendingPathComponent(name))
    }
}
print("wrote \(out)")
