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
