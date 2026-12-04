// Cobbler for iPhone — measurement model and maths.
// Ported from the Mac app (overlay/main.swift). The Mac computes angles in AppKit's y-up space; iOS image
// coordinates are y-down, so `compute` flips y before running the same formulas, which keeps the two apps identical.

import UIKit

// MARK: - Geometry

extension CGPoint {
    static func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: CGPoint, k: CGFloat) -> CGPoint { CGPoint(x: a.x * k, y: a.y * k) }
    static prefix func - (a: CGPoint) -> CGPoint { CGPoint(x: -a.x, y: -a.y) }
    var length: CGFloat { hypot(x, y) }
    var unit: CGPoint { let l = max(length, 1e-9); return CGPoint(x: x / l, y: y / l) }
    var perp: CGPoint { CGPoint(x: -y, y: x) }
}
func dot(_ a: CGPoint, _ b: CGPoint) -> CGFloat { a.x * b.x + a.y * b.y }
func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { (a - b).length }
func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
func deg(_ r: CGFloat) -> CGFloat { r * 180 / .pi }
func clamp(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat { min(hi, max(lo, v)) }
func orient(_ v: CGPoint) -> CGPoint { abs(v.x) >= abs(v.y) ? (v.x < 0 ? -v : v) : (v.y < 0 ? -v : v) }
func intersect(_ p: CGPoint, _ d: CGPoint, _ q: CGPoint, _ e: CGPoint) -> CGPoint? {
    let c = d.x * e.y - d.y * e.x
    if abs(c) < 1e-9 { return nil }
    let t = ((q.x - p.x) * e.y - (q.y - p.y) * e.x) / c
    return p + d * t
}
func extended(_ a: CGPoint, _ b: CGPoint, _ f: CGFloat) -> (CGPoint, CGPoint) { let d = b - a; return (a - d * f, b + d * f) }
func bisectorPos(_ c: CGPoint, _ v1: CGPoint, _ v2: CGPoint, _ d: CGFloat) -> CGPoint {
    var b = v1.unit + v2.unit
    if b.length < 1e-6 { b = v1.unit.perp }
    return c + b.unit * d
}
func fmtDeg(_ v: CGFloat) -> String { String(format: "%.1f°", v) }
/// y-down (image) → y-up (the Mac app's space), and back; the flip is its own inverse.
func flipY(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: -p.y) }

// MARK: - Model

enum Tool: Int, CaseIterable, Identifiable {
    case cobb, angle, slope, pelvic, l1pa, t4pa, distance, calibrate, sva, select
    var id: Int { rawValue }
    var name: String { ["Cobb", "Angle", "Slope", "Pelvic", "L1PA", "T4PA", "Length", "Calibrate", "SVA", "Move"][rawValue] }
    var points: Int { [4, 3, 2, 3, 3, 3, 2, 2, 2, 0][rawValue] }
    var isMeasure: Bool { points > 0 }
    var isVertebralPelvicAngle: Bool { self == .l1pa || self == .t4pa }
    /// SF Symbol; Cobb and Pelvic use hand-drawn icons (see Icons.swift).
    var symbol: String { ["angle", "angle", "line.diagonal", "circle.and.line.horizontal", "l.circle", "t.circle", "ruler", "scope", "arrow.down.to.line", "arrow.up.and.down.and.arrow.left.and.right"][rawValue] }
    var help: String {
        ["Cobb angle: 2 taps along the upper endplate, 2 along the lower.",
         "Angle from 3 points: arm, vertex, arm.",
         "Angle of a line to horizontal: T1 slope, sacral slope, endplate tilt.",
         "Pelvic incidence / tilt / sacral slope: femoral head centre, posterior S1 corner, anterior S1 corner. Also shows the ideal L1PA target = 0.5·PI − 21°.",
         "L1 pelvic angle: femoral head centre, centre of the L1 body, midpoint of the S1 superior endplate. Shows L1PA mismatch = measured L1PA − (0.5·PI − 21) when a Pelvic measurement is present.",
         "T4 pelvic angle: femoral head centre, centre of the T4 body, midpoint of the S1 superior endplate. Shows T4–L1PA = measured T4PA − measured L1PA when an L1PA is present.",
         "Length between 2 points: millimetres once calibrated, otherwise image pixels.",
         "Calibrate: tap both ends of a marker of known length (calibration ball, ruler, cm scale), then enter its length in mm.",
         "Sagittal vertical axis: drops a plumb line from a reference point (C7 body centre, or C2 centroid for C2–C7 SVA) and measures the horizontal offset to a target (posterior-superior corner of S1, or of C7).",
         "Move: drag points to adjust, drag value labels to move them, tap a label to rename it."][rawValue]
    }
    var hints: [String] {
        switch self {
        case .l1pa: return ["L1PA: tap the centre of the femoral head (midpoint between both heads if offset)",
                            "L1PA: tap the centre of the L1 vertebral body",
                            "L1PA: tap the midpoint of the S1 superior endplate"]
        case .t4pa: return ["T4PA: tap the centre of the femoral head (midpoint between both heads if offset)",
                            "T4PA: tap the centre of the T4 vertebral body",
                            "T4PA: tap the midpoint of the S1 superior endplate"]
        case .distance: return ["Length: tap the start point", "Length: tap the end point"]
        case .sva: return ["SVA: tap the point the plumb line drops from (centre of the C7 body; C2 centroid for C2–C7 SVA)",
                           "SVA: tap the target point (posterior-superior corner of S1; posterior-superior corner of C7 for C2–C7 SVA)"]
        case .calibrate: return ["Calibration: tap one end of the marker of known length",
                                 "Calibration: tap the other end, then enter its real length in mm"]
        case .select: return ["Move: drag a point or a value label · tap a label to rename it · tap a point to select it, then Delete"]
        case .cobb: return ["Cobb: tap the first point along the UPPER end-vertebra endplate",
                            "Cobb: tap the second point along the upper endplate",
                            "Cobb: tap the first point along the LOWER end-vertebra endplate",
                            "Cobb: tap the second point along the lower endplate"]
        case .angle: return ["Angle: tap the end of the first arm", "Angle: tap the vertex", "Angle: tap the end of the second arm"]
        case .slope: return ["Slope: tap the first point of the line", "Slope: tap the second point of the line"]
        case .pelvic: return ["Pelvic: tap the centre of the femoral head (midpoint between both heads if offset)",
                              "Pelvic: tap the POSTERIOR corner of the S1 superior endplate",
                              "Pelvic: tap the ANTERIOR corner of the S1 superior endplate"]
        }
    }
}

struct Measurement: Identifiable {
    let id: Int
    let tool: Tool
    var pts: [CGPoint]                         // image coordinates (pixels, y-down)
    var label: String
    let color: UIColor
    var labelOffsets: [Int: CGPoint] = [:]     // label index → user-dragged offset (screen points) from its default position
    var mm: CGFloat? = nil                     // calibration measurements: the real length the segment represents
    var named = false                          // true once the user has renamed it; the name is then shown on screen too
}

/// Current calibration (image pixels per millimetre), derived from the most recent completed Calibrate measurement.
/// Unlike the Mac app this is tied to the image, not the screen, so zooming never invalidates it.
var PX_PER_MM: CGFloat? = nil
let LABEL_SCALES: [CGFloat] = [0.8, 0.9, 1.0, 1.15, 1.3, 1.5, 1.75, 2.0]
func fmtLen(_ px: CGFloat) -> String { PX_PER_MM.map { String(format: "%.1f mm", px / $0) } ?? String(format: "%.0f px", px) }

struct Result { var value: String; var detail: String; var nums: [String: CGFloat] }

/// Same formulas as the Mac app, run in its y-up space (points are flipped on entry).
func compute(_ tool: Tool, _ pts: [CGPoint]) -> Result {
    let p = pts.map(flipY)
    switch tool {
    case .cobb:
        let a = orient((p[1] - p[0]).unit), b = orient((p[3] - p[2]).unit)
        let v = deg(acos(clamp(dot(a, b), -1, 1)))
        return Result(value: fmtDeg(v), detail: "", nums: ["cobb": v])
    case .angle:
        let a = (p[0] - p[1]).unit, b = (p[2] - p[1]).unit
        let v = deg(acos(clamp(dot(a, b), -1, 1)))
        return Result(value: fmtDeg(v), detail: "", nums: ["angle": v])
    case .slope:
        let d = p[1] - p[0]
        let v = deg(atan2(abs(d.y), abs(d.x)))
        return Result(value: fmtDeg(v), detail: "to horizontal", nums: ["slope": v])
    case .pelvic:
        let hip = p[0], post = p[1], ant = p[2], M = mid(post, ant)
        let e = (ant - post).unit
        let antDir: CGFloat = (ant.x - post.x) >= 0 ? 1 : -1
        let SS = deg(atan2(post.y - ant.y, abs(ant.x - post.x)))        // + when anterior end is lower
        var n = e.perp; if n.y > 0 { n = -n }                            // normal pointing down into the sacrum
        let u = (hip - M).unit
        let PI = deg(acos(clamp(dot(n, u), -1, 1)))
        let PTm = deg(acos(clamp(-u.y, -1, 1)))                          // from vertical-down
        let hipSide: CGFloat = (hip.x - M.x) == 0 ? antDir : ((hip.x - M.x) > 0 ? 1 : -1)
        let PT = PTm * (hipSide == antDir ? 1 : -1)
        return Result(value: "PI \(fmtDeg(PI))", detail: "PT \(fmtDeg(PT)) · SS \(fmtDeg(SS))", nums: ["PI": PI, "PT": PT, "SS": SS, "targetL1PA": targetL1PA(forPI: PI)])
    case .l1pa, .t4pa:
        // Vertebral pelvic angle: angle at the femoral head centre between the vertebral body centre and the S1 superior endplate midpoint.
        let hip = p[0], body = p[1], s1 = p[2]
        let a = (body - hip).unit, b = (s1 - hip).unit
        let v = deg(acos(clamp(dot(a, b), -1, 1)))
        return Result(value: "\(tool.name): \(fmtDeg(v))", detail: "", nums: ["VPA": v])
    case .distance:
        let d = dist(p[0], p[1])
        return Result(value: fmtLen(d), detail: PX_PER_MM == nil ? "uncalibrated" : String(format: "%.0f px", d), nums: ["px": d])
    case .sva:
        let dx = p[1].x - p[0].x, dy = p[0].y - p[1].y
        let side = abs(dx) < 0.5 ? "plumb passes through the target" : (dx > 0 ? "plumb is left of the target" : "plumb is right of the target")
        return Result(value: "SVA " + fmtLen(abs(dx)), detail: side, nums: ["dx": dx, "dy": dy])
    case .calibrate:
        let d = dist(p[0], p[1])
        return Result(value: String(format: "%.0f px", d), detail: "", nums: ["px": d])
    case .select:
        return Result(value: "", detail: "", nums: [:])
    }
}

/// Ideal L1 pelvic angle target from pelvic incidence: L1PA = 0.5·PI − 21°. Same constants as the Mac app.
let TARGET_L1PA_SLOPE: CGFloat = 0.5, TARGET_L1PA_OFFSET: CGFloat = -21
func targetL1PA(forPI pi: CGFloat) -> CGFloat { TARGET_L1PA_SLOPE * pi + TARGET_L1PA_OFFSET }
func fmtSigned(_ v: CGFloat) -> String { String(format: "%@%.1f°", v >= 0 ? "+" : "−", abs(v)) }

/// PI from the most recent Pelvic measurement in `all`, with that measurement's label.
func pelvicPI(in all: [Measurement]) -> (pi: CGFloat, source: String)? {
    guard let pel = all.last(where: { $0.tool == .pelvic && $0.pts.count == 3 }) else { return nil }
    return (compute(.pelvic, pel.pts).nums["PI"]!, pel.label)
}
/// Most recent measured L1PA in `all` (for T4–L1PA).
func measuredL1PA(in all: [Measurement]) -> (value: CGFloat, source: String)? {
    guard let m = all.last(where: { $0.tool == .l1pa && $0.pts.count == 3 }) else { return nil }
    return (compute(.l1pa, m.pts).nums["VPA"]!, m.label)
}

func describe(_ m: Measurement, in all: [Measurement]) -> String {
    let r = compute(m.tool, m.pts)
    switch m.tool {
    case .pelvic:
        return "\(m.label): \(r.value), \(r.detail), ideal L1PA target \(fmtDeg(targetL1PA(forPI: r.nums["PI"]!)))"
    case .l1pa:
        if let (pi, src) = pelvicPI(in: all) { return "\(m.label): \(fmtDeg(r.nums["VPA"]!)), L1PA mismatch \(fmtSigned(r.nums["VPA"]! - targetL1PA(forPI: pi))) vs \(src)" }
        return "\(m.label): \(fmtDeg(r.nums["VPA"]!)) (no Pelvic measurement for mismatch)"
    case .t4pa:
        if let (l1, src) = measuredL1PA(in: all) { return "\(m.label): \(fmtDeg(r.nums["VPA"]!)), T4–L1PA \(fmtSigned(r.nums["VPA"]! - l1)) vs \(src)" }
        return "\(m.label): \(fmtDeg(r.nums["VPA"]!)) (no L1PA measured for T4–L1PA)"
    case .calibrate: return m.mm.map { "Calibration: \(fmtDeg($0).dropLast()) mm = \(r.value)" } ?? "Calibration: \(r.value) (no length entered)"
    case .distance: return "\(m.label): \(r.value)" + (PX_PER_MM == nil ? " (uncalibrated)" : "")
    case .sva: return "\(m.label): \(r.value), \(r.detail), vertical drop \(fmtLen(abs(r.nums["dy"]!)))" + (PX_PER_MM == nil ? " (uncalibrated)" : "")
    default: return "\(m.label): \(r.value)"
    }
}

/// The lines shown for a measurement in the side list: value first, then any derived values.
func listLines(_ m: Measurement, in all: [Measurement]) -> [String] {
    let r = compute(m.tool, m.pts)
    let others = all.filter { $0.id != m.id }
    switch m.tool {
    case .pelvic:
        return ["PI " + fmtDeg(r.nums["PI"]!), "PT " + fmtDeg(r.nums["PT"]!), "SS " + fmtDeg(r.nums["SS"]!), "L1PA target " + fmtDeg(targetL1PA(forPI: r.nums["PI"]!))]
    case .l1pa:
        if let (pi, _) = pelvicPI(in: others) { return [fmtDeg(r.nums["VPA"]!), "mismatch " + fmtSigned(r.nums["VPA"]! - targetL1PA(forPI: pi))] }
        return [fmtDeg(r.nums["VPA"]!), "needs Pelvic for mismatch"]
    case .t4pa:
        if let (l1, _) = measuredL1PA(in: others) { return [fmtDeg(r.nums["VPA"]!), "T4–L1PA " + fmtSigned(r.nums["VPA"]! - l1)] }
        return [fmtDeg(r.nums["VPA"]!), "needs L1PA for T4–L1PA"]
    case .calibrate: return [m.mm.map { String(format: "%.0f mm = %@", $0, r.value) } ?? r.value]
    case .sva: return [r.value, r.detail]
    default: return [r.value]
    }
}

/// Same colours as the Mac app.
let PALETTE: [UIColor] = [
    UIColor(red: 0.31, green: 0.76, blue: 0.97, alpha: 1), UIColor(red: 1.00, green: 0.84, blue: 0.31, alpha: 1),
    UIColor(red: 0.51, green: 0.78, blue: 0.52, alpha: 1), UIColor(red: 0.94, green: 0.38, blue: 0.57, alpha: 1),
    UIColor(red: 0.73, green: 0.41, blue: 0.78, alpha: 1), UIColor(red: 1.00, green: 0.54, blue: 0.40, alpha: 1),
    UIColor(red: 0.30, green: 0.71, blue: 0.67, alpha: 1), UIColor(red: 0.68, green: 0.84, blue: 0.51, alpha: 1),
]
