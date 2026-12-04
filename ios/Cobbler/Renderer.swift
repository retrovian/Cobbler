// Cobbler for iPhone — draws measurements into a CGContext, on screen (CanvasView) and for export.
// Geometry is in image pixels; `map` converts to output coordinates. Line widths and text are in output units
// scaled by `lineScale`, so they stay the same on screen whatever the zoom.

import UIKit

struct Renderer {
    var map: (CGPoint) -> CGPoint
    var bounds: CGRect                 // output bounds used to keep labels inside
    var lineScale: CGFloat = 1          // 1 = on-screen look; export uses image px per screen point at fit zoom
    var scale: CGFloat = 1              // output units per image pixel (the view zoom on screen, 1 when exporting)
    var labelScale: CGFloat = 1
    var selectedId: Int? = nil
    var hoverHandle: (id: Int, idx: Int)? = nil
    var faint = false                   // while the loupe is open: other measurements thin and faint
    var compact = false                 // completed measurements get a small numbered marker instead of a value pill
    var allMeasurements: [Measurement] = []
    /// Filled while drawing: label rectangles (output coordinates) for hit-testing.
    private(set) var labelRects: [(id: Int, idx: Int, rect: CGRect)] = []

    private var ctx: CGContext { UIGraphicsGetCurrentContext()! }
    private var ls: CGFloat { lineScale * (faint ? 0.5 : 1) }

    // MARK: primitives (output coordinates)

    func strokeOut(_ a: CGPoint, _ b: CGPoint, _ color: UIColor, _ w0: CGFloat = 2, dash: Bool = false) {
        let w = w0 * ls
        let p = UIBezierPath(); p.move(to: a); p.addLine(to: b); p.lineCapStyle = .round
        if dash { p.setLineDash([5 * lineScale, 4 * lineScale], count: 2, phase: 0) }
        p.lineWidth = w + 2 * lineScale; UIColor.black.withAlphaComponent(0.45).setStroke(); p.stroke()
        p.lineWidth = w; color.setStroke(); p.stroke()
    }
    /// Short arc at `c` from direction v1 to direction v2 (output coordinates), built from line segments so it is
    /// independent of the context's y direction.
    func arcOut(_ c: CGPoint, _ v1: CGPoint, _ v2: CGPoint, _ r: CGFloat, _ color: UIColor) {
        let t1 = atan2(v1.y, v1.x), t2 = atan2(v2.y, v2.x)
        var d = t2 - t1; while d > .pi { d -= 2 * .pi }; while d < -.pi { d += 2 * .pi }
        let n = max(8, Int(abs(d) * 20))
        let p = UIBezierPath(); p.lineCapStyle = .round
        for i in 0...n { let t = t1 + d * CGFloat(i) / CGFloat(n); let q = CGPoint(x: c.x + r * cos(t), y: c.y + r * sin(t)); i == 0 ? p.move(to: q) : p.addLine(to: q) }
        p.lineWidth = 3 * ls; UIColor.black.withAlphaComponent(0.45).setStroke(); p.stroke()
        p.lineWidth = 1.3 * ls; color.setStroke(); p.stroke()
    }
    func ringOut(_ c: CGPoint, _ r: CGFloat, _ color: UIColor, _ w: CGFloat) {
        let p = UIBezierPath(ovalIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)); p.lineWidth = w * ls; color.setStroke(); p.stroke()
    }
    func handleOut(_ p: CGPoint, _ color: UIColor, sel: Bool, hov: Bool) {
        let r: CGFloat = (hov ? 7 : (sel ? 5.5 : 4.5)) * lineScale
        let path = UIBezierPath(ovalIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
        color.setFill(); path.fill()
        path.lineWidth = (sel ? 2 : 1.2) * lineScale; (sel ? UIColor.white : UIColor.black.withAlphaComponent(0.8)).setStroke(); path.stroke()
    }

    // MARK: image-space helpers

    func stroke(_ a: CGPoint, _ b: CGPoint, _ c: UIColor, _ w: CGFloat = 2, dash: Bool = false) { strokeOut(map(a), map(b), c, w, dash: dash) }
    /// Arc at image point `c`; directions are the same in image and output space (uniform scale, no rotation);
    /// `r` is in output units.
    func arc(_ c: CGPoint, _ v1: CGPoint, _ v2: CGPoint, _ r: CGFloat, _ color: UIColor) { arcOut(map(c), v1, v2, r, color) }
    /// Output-space point `d` output units from image point `c` along the bisector of v1, v2.
    func bis(_ c: CGPoint, _ v1: CGPoint, _ v2: CGPoint, _ d: CGFloat) -> CGPoint { bisectorPos(map(c), v1, v2, d) }
    /// Output point `v` screen-point-equivalents away from image point `p`.
    func off(_ p: CGPoint, _ v: CGPoint) -> CGPoint { map(p) + v * lineScale }
    /// A constant given in screen points (as in the Mac app), in output units.
    func S(_ v: CGFloat) -> CGFloat { v * lineScale }

    /// Value pill at `anchor` (output coordinates). A moved label gets a dotted leader back to its anchor.
    mutating func label(_ rawText: String, _ anchor: CGPoint, _ color: UIColor, m: Measurement?, idx: Int, sub: String? = nil) {
        if compact, let m = m { if idx == 0 { marker(anchor, color, m: m) }; return }
        let text = (m?.named ?? false) && idx == 0 ? "\(m!.label) · \(rawText)" : rawText
        let offset = (m?.labelOffsets[idx] ?? .zero) * lineScale
        let at = anchor + offset
        let ps = NSMutableParagraphStyle(); ps.alignment = .center
        let k = labelScale * lineScale
        let s = NSMutableAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: 12 * k, weight: .semibold), .foregroundColor: color, .paragraphStyle: ps])
        if let sub = sub {
            s.append(NSAttributedString(string: "\n" + sub, attributes: [.font: UIFont.systemFont(ofSize: 10.5 * k, weight: .medium), .foregroundColor: color.withAlphaComponent(0.9), .paragraphStyle: ps]))
        }
        let sz = s.size(); let w = sz.width + 14 * k, h = sz.height + 6 * k
        let x = clamp(at.x - w / 2, bounds.minX + 4, bounds.maxX - w - 4), y = clamp(at.y - h / 2, bounds.minY + 4, bounds.maxY - h - 4)
        let rect = CGRect(x: x, y: y, width: w, height: h)
        if offset.length > 24 * lineScale {
            let lead = UIBezierPath(); lead.move(to: anchor); lead.addLine(to: CGPoint(x: rect.midX, y: rect.midY))
            lead.setLineDash([2 * lineScale, 3 * lineScale], count: 2, phase: 0); lead.lineWidth = 1 * lineScale; color.withAlphaComponent(0.7).setStroke(); lead.stroke()
        }
        let path = UIBezierPath(roundedRect: rect, cornerRadius: 6 * lineScale)
        UIColor(white: 0.03, alpha: faint ? 0.5 : 0.88).setFill(); path.fill()
        color.setStroke(); path.lineWidth = 1 * ls; path.stroke()
        s.draw(in: CGRect(x: rect.minX + 7 * k, y: rect.minY + 3 * k, width: sz.width, height: sz.height))
        if let m = m { labelRects.append((m.id, idx, rect)) }
    }

    /// Small numbered colour disc at `anchor`: the number matches the measurement's row in the side list.
    /// Draggable like a pill; a moved marker keeps a dotted leader back to its anchor.
    mutating func marker(_ anchor: CGPoint, _ color: UIColor, m: Measurement) {
        let offset = (m.labelOffsets[0] ?? .zero) * lineScale
        let at = anchor + offset
        let k = labelScale * lineScale
        let r = 9.5 * k
        let x = clamp(at.x, bounds.minX + r + 2, bounds.maxX - r - 2), y = clamp(at.y, bounds.minY + r + 2, bounds.maxY - r - 2)
        let rect = CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)
        if offset.length > 24 * lineScale {
            let lead = UIBezierPath(); lead.move(to: anchor); lead.addLine(to: CGPoint(x: x, y: y))
            lead.setLineDash([2 * lineScale, 3 * lineScale], count: 2, phase: 0); lead.lineWidth = 1 * lineScale; color.withAlphaComponent(0.7).setStroke(); lead.stroke()
        }
        let disc = UIBezierPath(ovalIn: rect)
        color.withAlphaComponent(faint ? 0.5 : 1).setFill(); disc.fill()
        disc.lineWidth = (m.id == selectedId ? 2 : 1) * lineScale; (m.id == selectedId ? UIColor.white : UIColor.black.withAlphaComponent(0.7)).setStroke(); disc.stroke()
        let n = (allMeasurements.firstIndex { $0.id == m.id } ?? 0) + 1
        let ps = NSMutableParagraphStyle(); ps.alignment = .center
        let s = NSAttributedString(string: "\(n)", attributes: [.font: UIFont.systemFont(ofSize: 11 * k, weight: .bold), .foregroundColor: UIColor(white: 0.05, alpha: 1), .paragraphStyle: ps])
        let sz = s.size()
        s.draw(in: CGRect(x: x - sz.width / 2, y: y - sz.height / 2, width: sz.width, height: sz.height))
        labelRects.append((m.id, 0, rect))
    }

    // MARK: measurements

    mutating func drawAll(_ measurements: [Measurement], pending: [CGPoint], pendingTool: Tool?, cursor: CGPoint?, previewColor: UIColor) {
        labelRects = []
        for m in measurements {
            drawMeasure(m.tool, m.pts, m.color, complete: m.pts.count == m.tool.points, m: m)
            for (i, q) in m.pts.enumerated() { handleOut(map(q), m.color, sel: m.id == selectedId, hov: hoverHandle?.id == m.id && hoverHandle?.idx == i) }
        }
        if let tool = pendingTool, tool.isMeasure, !pending.isEmpty {
            var pts = pending
            if let cu = cursor { pts.append(cu) }
            drawMeasure(tool, pts, previewColor, complete: pts.count == tool.points, m: nil)
            for q in pending { handleOut(map(q), previewColor, sel: true, hov: false) }
        }
    }

    mutating func drawMeasure(_ tool: Tool, _ P: [CGPoint], _ c: UIColor, complete: Bool, m: Measurement?) {
        let val = complete ? compute(tool, P) : nil
        switch tool {
        case .select: break
        case .cobb:
            if P.count >= 2 { let (a, b) = extended(P[0], P[1], 0.35); stroke(a, b, c) }
            if P.count >= 4 {
                let (a, b) = extended(P[2], P[3], 0.35); stroke(a, b, c)
                let m1 = mid(P[0], P[1]), m2 = mid(P[2], P[3])
                var n1 = (P[1] - P[0]).unit.perp, n2 = (P[3] - P[2]).unit.perp
                if dot(n1, m2 - m1) < 0 { n1 = -n1 }; if dot(n2, m1 - m2) < 0 { n2 = -n2 }
                let L = max(dist(P[0], P[1]), dist(P[2], P[3]))
                if let X = intersect(m1, n1, m2, n2), dot(X - m1, n1) > 0, dot(X - m2, n2) > 0, dist(m1, X) < 5 * L, dist(m2, X) < 5 * L {
                    stroke(m1, X, c, 1, dash: true); stroke(m2, X, c, 1, dash: true)
                    arc(X, m1 - X, m2 - X, S(24), c)
                    if let v = val { label(v.value, bis(X, m1 - X, m2 - X, S(44)), c, m: m, idx: 0) }
                } else {
                    stroke(m1, m1 + n1 * (L * 0.6), c, 1, dash: true); stroke(m2, m2 + n2 * (L * 0.6), c, 1, dash: true)
                    if let v = val { label(v.value, map(mid(m1, m2)), c, m: m, idx: 0) }
                }
            }
        case .angle:
            if P.count >= 2 { stroke(P[0], P[1], c) }
            if P.count >= 3 {
                stroke(P[1], P[2], c)
                let v1 = P[0] - P[1], v2 = P[2] - P[1]
                arc(P[1], v1, v2, S(28), c)
                if let v = val { label(v.value, bis(P[1], v1, v2, S(50)), c, m: m, idx: 0) }
            }
        case .slope:
            if P.count >= 2 {
                let d = P[1] - P[0]; let (a, b) = extended(P[0], P[1], 0.15); stroke(a, b, c)
                let hx = CGPoint(x: d.x >= 0 ? 1 : -1, y: 0); let L = d.length
                stroke(P[0], P[0] + hx * (L * 1.1), c, 1, dash: true)
                let r = min(S(34), L * scale * 0.5)
                arc(P[0], hx, d, r, c)
                if let v = val { label(v.value, bis(P[0], hx, d, r + S(22)), c, m: m, idx: 0) }
            }
        case .sva:
            if P.count >= 2 {
                let ref = P[0], tgt = P[1]
                let corner = CGPoint(x: ref.x, y: tgt.y)
                let up: CGFloat = ref.y < tgt.y ? -1 : 1                   // y-down: direction from the target back toward the reference
                let overshoot = min(S(40), abs(ref.y - tgt.y) * scale * 0.15 + S(12))
                strokeOut(off(ref, CGPoint(x: 0, y: up * 24)), map(corner) + CGPoint(x: 0, y: -up * overshoot), c, 1.3, dash: true)
                stroke(corner, tgt, c)
                strokeOut(off(corner, CGPoint(x: 0, y: -6)), off(corner, CGPoint(x: 0, y: 6)), c, 1.5)
                strokeOut(off(tgt, CGPoint(x: 0, y: -6)), off(tgt, CGPoint(x: 0, y: 6)), c, 1.5)
                ringOut(map(ref), 9 * lineScale, c, 1.2)
                if let v = val { label(v.value, off(mid(corner, tgt), CGPoint(x: 0, y: -up * 18)), c, m: m, idx: 0, sub: v.detail) }
            }
        case .distance, .calibrate:
            if P.count >= 2 {
                let d = P[1] - P[0]; let n = d.unit.perp * 6
                stroke(P[0], P[1], c)
                strokeOut(off(P[0], -n), off(P[0], n), c, 1.5); strokeOut(off(P[1], -n), off(P[1], n), c, 1.5)
                if let v = val {
                    let text = tool == .calibrate ? (m?.mm.map { String(format: "Calibration: %.0f mm = %@", $0, v.value) } ?? "Calibration: " + v.value) : v.value
                    label(text, off(mid(P[0], P[1]), d.unit.perp * 16), c, m: m, idx: 0)
                }
            }
        case .l1pa, .t4pa:
            if P.count >= 1 { ringOut(map(P[0]), 14 * lineScale, c, 1.3) }
            if P.count >= 2 { stroke(P[0], P[1], c) }
            if P.count >= 3 {
                stroke(P[0], P[2], c)
                let v1 = P[1] - P[0], v2 = P[2] - P[0]
                let r = min(S(60), min(v1.length, v2.length) * scale * 0.5)
                arc(P[0], v1, v2, r, c)
                if let v = val {
                    let others = allMeasurements.filter { $0.id != m?.id }
                    var lines: [String] = []
                    if tool == .l1pa {
                        if let (pi, _) = pelvicPI(in: others) { lines.append("L1PA mismatch " + fmtSigned(v.nums["VPA"]! - targetL1PA(forPI: pi))) }
                        else { lines.append("measure Pelvic for mismatch") }
                    } else {
                        if let (l1, _) = measuredL1PA(in: others) { lines.append("T4–L1PA " + fmtSigned(v.nums["VPA"]! - l1)) }
                        else { lines.append("measure L1PA for T4–L1PA") }
                    }
                    label(v.value, bis(P[0], v1, v2, r + S(26)), c, m: m, idx: 0, sub: lines.isEmpty ? nil : lines.joined(separator: "\n"))
                }
            }
        case .pelvic:
            if P.count >= 1 { ringOut(map(P[0]), 14 * lineScale, c, 1.3) }
            if P.count >= 3 {
                let hip = P[0], post = P[1], ant = P[2], M = mid(post, ant)
                let (a, b) = extended(post, ant, 0.3); stroke(a, b, c)
                let e = (ant - post).unit; var n = e.perp; if n.y < 0 { n = -n }     // y-down: into the sacrum = +y
                let R = dist(M, hip)
                let down = CGPoint(x: 0, y: 1)
                stroke(M, hip, c)
                stroke(M, M + n * R, c, 1, dash: true)
                stroke(M, M + down * R, c, 1, dash: true)
                let hw = dist(post, ant) * 0.8
                stroke(M - CGPoint(x: hw, y: 0), M + CGPoint(x: hw, y: 0), c, 1, dash: true)
                let u = hip - M
                let Ro = R * scale   // hip–S1 distance in output units
                arc(M, n, u, Ro * 0.45, c); arc(M, down, u, Ro * 0.7, c)
                if let v = val {
                    label("PI " + fmtDeg(v.nums["PI"]!), bis(M, n, u, Ro * 0.45 + S(18)), c, m: m, idx: 0, sub: "Ideal L1PA target " + fmtDeg(v.nums["targetL1PA"]!))
                    label("PT " + fmtDeg(v.nums["PT"]!), bis(M, down, u, Ro * 0.7 + S(18)), c, m: m, idx: 1)
                    label("SS " + fmtDeg(v.nums["SS"]!), off(ant, e * 34 + CGPoint(x: 0, y: -20)), c, m: m, idx: 2)
                }
            }
        }
    }
}
