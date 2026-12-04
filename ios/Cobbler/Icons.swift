// Cobbler for iPhone — hand-drawn tool icons (same designs as the Mac palette: 22×20 grid, drawn here y-down).

import SwiftUI

/// Cobb: two endplate lines converging to the right, with a dashed vertical between them.
struct CobbIcon: View {
    var body: some View {
        Canvas { ctx, size in
            let k = size.width / 22
            func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: (20 - y) * k) }
            let u1 = P(2, 17.5), u2 = P(20.5, 14), l1 = P(2, 2.5), l2 = P(20.5, 6)
            var a = Path(); a.move(to: u1); a.addLine(to: u2)
            var b = Path(); b.move(to: l1); b.addLine(to: l2)
            let st = StrokeStyle(lineWidth: 2.3 * k, lineCap: .round)
            ctx.stroke(a, with: .foreground, style: st); ctx.stroke(b, with: .foreground, style: st)
            let x: CGFloat = 8
            func yOn(_ a: CGPoint, _ b: CGPoint) -> CGFloat { a.y + (b.y - a.y) * (x * k - a.x) / (b.x - a.x) }
            var d = Path(); d.move(to: CGPoint(x: x * k, y: yOn(l1, l2) - 2 * k)); d.addLine(to: CGPoint(x: x * k, y: yOn(u1, u2) + 2 * k))
            ctx.stroke(d, with: .foreground, style: StrokeStyle(lineWidth: 1.7 * k, lineCap: .butt, dash: [1.7 * k, 1.5 * k]))
        }
        .aspectRatio(22 / 20, contentMode: .fit)
    }
}

/// Pelvic: filled sacral wedge (its slanted top edge is the S1 endplate) overlapping the femoral head, head centre marked.
struct PelvicIcon: View {
    var body: some View {
        Canvas { ctx, size in
            let k = size.width / 22
            func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: (20 - y) * k) }
            let a = P(3, 13.5), b = P(12.5, 19), c = P(21.5, 0.5)
            let hip = P(7.5, 6), rad = 5.5 * k
            var wedge = Path(); wedge.move(to: a); wedge.addLine(to: b); wedge.addLine(to: c); wedge.closeSubpath()
            let head = Path(ellipseIn: CGRect(x: hip.x - rad, y: hip.y - rad, width: 2 * rad, height: 2 * rad))
            var clip = Path(CGRect(origin: .zero, size: size)); clip.addPath(head)
            ctx.drawLayer { inner in
                inner.clip(to: clip, style: FillStyle(eoFill: true))     // everything except the femoral head
                inner.fill(wedge, with: .foreground)
                inner.stroke(wedge, with: .foreground, style: StrokeStyle(lineWidth: 1.2 * k, lineJoin: .round))
            }
            ctx.stroke(head, with: .foreground, lineWidth: 1.6 * k)
            let r = 1.7 * k
            ctx.fill(Path(ellipseIn: CGRect(x: hip.x - r, y: hip.y - r, width: 2 * r, height: 2 * r)), with: .foreground)
        }
        .aspectRatio(22 / 20, contentMode: .fit)
    }
}

struct ToolIcon: View {
    let tool: Tool
    var body: some View {
        Group {
            switch tool {
            case .cobb: CobbIcon()
            case .pelvic: PelvicIcon()
            default: Image(systemName: tool.symbol).font(.system(size: 18, weight: .regular))
            }
        }
        .frame(width: 24, height: 22)
    }
}

/// The app icon artwork, drawn live (same design as make-icon.swift) for the About and empty screens.
struct IconArt: View {
    var body: some View {
        Canvas { ctx, size in
            let k = size.width / 1024
            func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: (1024 - y) * k) }   // artwork is y-up
            let rect = CGRect(origin: .zero, size: size)
            ctx.fill(Path(rect), with: .linearGradient(Gradient(colors: [Color(red: 0.13, green: 0.16, blue: 0.23), Color(red: 0.05, green: 0.06, blue: 0.09)]),
                                                       startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: size.width * 0.35, y: size.height)))
            ctx.fill(Path(ellipseIn: CGRect(x: 560 * k - 480 * k, y: (1024 - 470) * k - 480 * k, width: 960 * k, height: 960 * k)),
                     with: .radialGradient(Gradient(colors: [Color(red: 0.31, green: 0.76, blue: 0.97).opacity(0.22), .clear]), center: P(560, 470), startRadius: 0, endRadius: 480 * k))
            let yellow = Color(red: 1.00, green: 0.84, blue: 0.31), cyan = Color(red: 0.31, green: 0.76, blue: 0.97)
            func dir(_ deg: CGFloat) -> CGPoint { CGPoint(x: cos(deg * .pi / 180), y: sin(deg * .pi / 180)) }
            func add(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint { CGPoint(x: a.x + b.x * t, y: a.y + b.y * t) }
            let c1 = CGPoint(x: 470, y: 730), d1 = dir(10), L: CGFloat = 280
            let c2 = CGPoint(x: 470, y: 300), d2 = dir(-22)
            var n1 = CGPoint(x: -d1.y, y: d1.x), n2 = CGPoint(x: -d2.y, y: d2.x)
            if (c2.x - c1.x) * n1.x + (c2.y - c1.y) * n1.y < 0 { n1 = CGPoint(x: -n1.x, y: -n1.y) }
            if (c1.x - c2.x) * n2.x + (c1.y - c2.y) * n2.y < 0 { n2 = CGPoint(x: -n2.x, y: -n2.y) }
            let cr = n1.x * n2.y - n1.y * n2.x
            let t = ((c2.x - c1.x) * n2.y - (c2.y - c1.y) * n2.x) / cr
            let X = add(c1, n1, t)
            func line(_ a: CGPoint, _ b: CGPoint, _ c: Color, _ w: CGFloat, dash: Bool = false) {
                var p = Path(); p.move(to: P(a.x, a.y)); p.addLine(to: P(b.x, b.y))
                ctx.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: w * k, lineCap: .round, dash: dash ? [w * 1.6 * k, w * 1.3 * k] : []))
            }
            line(c1, X, cyan, 24, dash: true); line(c2, X, cyan, 24, dash: true)
            let t1 = atan2(c1.y - X.y, c1.x - X.x), t2 = atan2(c2.y - X.y, c2.x - X.x)
            var dd = t2 - t1; while dd > .pi { dd -= 2 * .pi }; while dd < -.pi { dd += 2 * .pi }
            var arc = Path()
            for i in 0...24 { let a = t1 + dd * CGFloat(i) / 24; let q = CGPoint(x: X.x + 130 * cos(a), y: X.y + 130 * sin(a)); i == 0 ? arc.move(to: P(q.x, q.y)) : arc.addLine(to: P(q.x, q.y)) }
            ctx.stroke(arc, with: .color(cyan), style: StrokeStyle(lineWidth: 24 * k, lineCap: .round))
            line(add(c1, d1, -L), add(c1, d1, L), yellow, 44); line(add(c2, d2, -L), add(c2, d2, L), yellow, 44)
            for p in [add(c1, d1, -L * 0.62), add(c1, d1, L * 0.62), add(c2, d2, -L * 0.62), add(c2, d2, L * 0.62)] {
                let q = P(p.x, p.y), r = 38 * k
                let dot = Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r))
                ctx.fill(dot, with: .color(yellow)); ctx.stroke(dot, with: .color(Color(red: 0.05, green: 0.06, blue: 0.09)), lineWidth: 11 * k)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}
