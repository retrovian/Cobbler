// Cobbler — a system-wide angle measurement overlay for macOS.
// Floating HUD palette + transparent overlay windows on every screen.
// Pick a tool, click points over any app (PACS viewer, browser, Preview…),
// measurements float on top; Esc returns the mouse to the app underneath.
//
// Build: see build.sh (plain swiftc, no Xcode project needed).

import AppKit
import ScreenCaptureKit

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

// MARK: - Model

enum Tool: Int, CaseIterable {
    case cobb, angle, slope, pelvic, l1pa, t4pa, distance, calibrate, sva, select
    var name: String { ["Cobb", "Angle", "Slope", "Pelvic", "L1PA", "T4PA", "Length", "Calibrate", "SVA", "Move"][rawValue] }
    var points: Int { [4, 3, 2, 3, 3, 3, 2, 2, 2, 0][rawValue] }
    var isMeasure: Bool { points > 0 }
    var isVertebralPelvicAngle: Bool { self == .l1pa || self == .t4pa }
    /// SF Symbol fallback; Cobb and Pelvic use hand-drawn icons (see `icon`).
    var symbol: String { ["angle", "angle", "line.diagonal", "circle.and.line.horizontal", "l.circle", "t.circle", "ruler", "scope", "arrow.down.to.line", "arrow.up.and.down.and.arrow.left.and.right"][rawValue] }
    var icon: NSImage? {
        switch self {
        case .cobb: return cobbIcon()
        case .pelvic: return pelvicIcon(PELVIC_ICON)
        default: return symbolIcon(symbol)
        }
    }
    /// Keys that pick a tool while the overlay owns the mouse (never global). D = Done, H = hide/show.
    var key: String { ["c", "a", "s", "k", "1", "4", "l", "o", "v", "m"][rawValue] }
    var tooltip: String {
        ["Cobb angle: 2 clicks along the upper endplate, 2 along the lower (C)",
         "Angle from 3 points: arm, vertex, arm (A)",
         "Angle of a line to horizontal: T1 slope, sacral slope, endplate tilt (S)",
         "Pelvic incidence / tilt / sacral slope: femoral head centre, posterior S1 corner, anterior S1 corner (K). Also shows the ideal L1PA target = 0.5·PI − 21°",
         "L1 pelvic angle: femoral head centre, centre of the L1 body, midpoint of the S1 superior endplate (1). Shows L1PA mismatch = measured L1PA − (0.5·PI − 21) when a Pelvic measurement is present",
         "T4 pelvic angle: femoral head centre, centre of the T4 body, midpoint of the S1 superior endplate (4). Shows T4–L1PA = measured T4PA − measured L1PA when an L1PA is present",
         "Length between 2 points: millimetres once calibrated, otherwise screen pixels (L)",
         "Calibrate: click both ends of a marker of known length (calibration ball, ruler, cm scale), then enter its length in mm (O). Re-calibrate if you zoom the image",
         "Sagittal vertical axis: drops a plumb line from a reference point (C7 body centre, or C2 centroid for C2–C7 SVA) and measures the horizontal offset to a target (posterior-superior corner of S1, or of C7) (V)",
         "Move: drag points to adjust, drag value labels to move them, double-click a label to rename it, right-click a point or label for more (M)"][rawValue]
    }
    var hints: [String] {
        switch self {
        case .l1pa: return ["L1PA: click the centre of the femoral head (midpoint between both heads if offset)",
                            "L1PA: click the centre of the L1 vertebral body",
                            "L1PA: click the midpoint of the S1 superior endplate"]
        case .t4pa: return ["T4PA: click the centre of the femoral head (midpoint between both heads if offset)",
                            "T4PA: click the centre of the T4 vertebral body",
                            "T4PA: click the midpoint of the S1 superior endplate"]
        case .distance: return ["Length: click the start point", "Length: click the end point"]
        case .sva: return ["SVA: click the point the plumb line drops from (centre of the C7 body; C2 centroid for C2–C7 SVA)",
                           "SVA: click the target point (posterior-superior corner of S1; posterior-superior corner of C7 for C2–C7 SVA)"]
        case .calibrate: return ["Calibration: click one end of the marker of known length",
                                 "Calibration: click the other end, then enter its real length in mm"]
        case .select: return ["Move: drag a point or a value label · double-click a label to rename it · right-click a point or label to rename, reset or delete"]
        case .cobb: return ["Cobb: click the first point along the UPPER end-vertebra endplate",
                            "Cobb: click the second point along the upper endplate",
                            "Cobb: click the first point along the LOWER end-vertebra endplate",
                            "Cobb: click the second point along the lower endplate"]
        case .angle: return ["Angle: click the end of the first arm", "Angle: click the vertex", "Angle: click the end of the second arm"]
        case .slope: return ["Slope: click the first point of the line", "Slope: click the second point of the line"]
        case .pelvic: return ["Pelvic: click the centre of the femoral head (midpoint between both heads if offset)",
                              "Pelvic: click the POSTERIOR corner of the S1 superior endplate",
                              "Pelvic: click the ANTERIOR corner of the S1 superior endplate"]
        }
    }
}

struct Measurement {
    let id: Int
    let tool: Tool
    var pts: [CGPoint]
    var label: String
    let color: NSColor
    var labelOffsets: [Int: CGPoint] = [:]   // label index → user-dragged offset from its default position
    var mm: CGFloat? = nil                     // calibration measurements: the real length the segment represents
    var named = false                          // true once the user has renamed it; the name is then shown on screen too
}

/// Current calibration (screen points per millimetre), derived from the most recent completed Calibrate measurement.
var PX_PER_MM: CGFloat? = nil
/// Label text size, as a multiple of the default (12 pt value, 10.5 pt sub-line). Remembered between launches.
let LABEL_SCALES: [CGFloat] = [0.8, 0.9, 1.0, 1.15, 1.3, 1.5, 1.75, 2.0]
var LABEL_SCALE: CGFloat = {
    let v = UserDefaults.standard.double(forKey: "labelScale"); return LABEL_SCALES.contains(CGFloat(v)) ? CGFloat(v) : 1.0
}()
func fmtLen(_ px: CGFloat) -> String { PX_PER_MM.map { String(format: "%.1f mm", px / $0) } ?? String(format: "%.0f px", px) }

struct Result { var value: String; var detail: String; var nums: [String: CGFloat] }

/// Angles are computed in AppKit's y-up coordinate space.
func compute(_ tool: Tool, _ p: [CGPoint]) -> Result {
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

/// Ideal L1 pelvic angle target from pelvic incidence: L1PA = 0.5·PI − 21°.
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

let PALETTE: [NSColor] = [
    NSColor(srgbRed: 0.31, green: 0.76, blue: 0.97, alpha: 1), NSColor(srgbRed: 1.00, green: 0.84, blue: 0.31, alpha: 1),
    NSColor(srgbRed: 0.51, green: 0.78, blue: 0.52, alpha: 1), NSColor(srgbRed: 0.94, green: 0.38, blue: 0.57, alpha: 1),
    NSColor(srgbRed: 0.73, green: 0.41, blue: 0.78, alpha: 1), NSColor(srgbRed: 1.00, green: 0.54, blue: 0.40, alpha: 1),
    NSColor(srgbRed: 0.30, green: 0.71, blue: 0.67, alpha: 1), NSColor(srgbRed: 0.68, green: 0.84, blue: 0.51, alpha: 1),
]

// MARK: - Overlay view (one per screen)

final class OverlayView: NSView {
    weak var controller: Controller?
    var measurements: [Measurement] = [] { didSet { controller?.recalibrate(); needsDisplay = true } }
    var pending: [CGPoint] = [] { didSet { needsDisplay = true; controller?.refreshHint() } }
    var selectedId: Int?
    var hoverHandle: (id: Int, idx: Int)?
    var cursor: CGPoint?
    var dragging: (id: Int, idx: Int)?
    var draggingLabel: (id: Int, idx: Int, startOffset: CGPoint, startMouse: CGPoint)?
    var labelRects: [(id: Int, idx: Int, rect: CGRect)] = []
    var hoverLabel: (id: Int, idx: Int)?
    var undoStack: [[Measurement]] = []
    var drawing = false { didSet { window?.invalidateCursorRects(for: self); needsDisplay = true } }
    var annotationsHidden = false { didSet { needsDisplay = true } }
    var previewColor: NSColor = PALETTE[0]

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var tracking: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect, .cursorUpdate], owner: self, userInfo: nil)
        addTrackingArea(t); tracking = t
    }
    var baseCursor: NSCursor { (controller?.tool?.isMeasure ?? false) ? .crosshair : .arrow }
    override func resetCursorRects() { if drawing { addCursorRect(bounds, cursor: baseCursor) } }
    override func cursorUpdate(with event: NSEvent) { if drawing { baseCursor.set() } else { super.cursorUpdate(with: event) } }

    func snapshot() { undoStack.append(measurements); if undoStack.count > 50 { undoStack.removeFirst() } }
    func hitHandle(_ p: CGPoint) -> (id: Int, idx: Int)? {
        for m in measurements.reversed() { for (i, q) in m.pts.enumerated() where dist(p, q) <= 9 { return (m.id, i) } }
        return nil
    }
    func hitLabel(_ p: CGPoint) -> (id: Int, idx: Int)? {
        for l in labelRects.reversed() where l.rect.insetBy(dx: -3, dy: -3).contains(p) { return (l.id, l.idx) }
        return nil
    }
    private func loc(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
    /// True once the first point of a measurement is down: from then on existing points and labels are not draggable,
    /// and clicking on an existing point places the new point exactly there (snaps) instead of starting a drag.
    var placing: Bool { (controller?.tool?.isMeasure ?? false) && !pending.isEmpty }
    func snapped(_ p: CGPoint) -> CGPoint {
        guard placing, let h = hitHandle(p), let m = measurements.first(where: { $0.id == h.id }) else { return p }
        return m.pts[h.idx]
    }

    // Press-and-hold magnifier: the point is placed where the button is released. A press that moves at once on an
    // existing point (before the hold delay) drags that point instead, as before.
    var press: (start: CGPoint, handle: (id: Int, idx: Int)?)?
    var pressTimer: Timer?
    var magnifying = false { didSet { needsDisplay = true } }
    let loupe = Loupe()
    static let holdDelay: TimeInterval = 0.22
    static let loupeRadius: CGFloat = 84, loupeZoom: CGFloat = 3

    func place(_ p: CGPoint) {
        guard let c = controller, let tool = c.tool, tool.isMeasure else { return }
        pending.append(p); cursor = p
        if pending.count >= tool.points { c.finalize(on: self, tool: tool) }
    }
    func beginMagnify() {
        pressTimer?.invalidate(); pressTimer = nil
        guard press != nil, !magnifying else { return }
        magnifying = true
        loupe.prepare(for: window, controller: controller)
        captureLoupe()
    }
    func captureLoupe() {
        guard magnifying, let cu = cursor, let win = window else { return }
        let r = OverlayView.loupeRadius / OverlayView.loupeZoom
        loupe.capture(around: CGPoint(x: win.frame.minX + cu.x, y: win.frame.minY + cu.y), radius: r, scale: win.backingScaleFactor) { [weak self] in self?.needsDisplay = true }
    }
    func cancelPress() {
        pressTimer?.invalidate(); pressTimer = nil; press = nil
        if magnifying { magnifying = false; loupe.image = nil }
    }

    override func mouseDown(with e: NSEvent) {
        guard drawing, let c = controller, let tool = c.tool else { return }
        if c.palette.isVisible, c.palette.frame.contains(NSEvent.mouseLocation) { c.palette.orderFrontRegardless(); return }
        let p = loc(e)
        if placing || tool.isMeasure && hitLabel(p) == nil && hitHandle(p) == nil || !placing && hitHandle(p) != nil {
            // a measuring press: wait for release (quick click) or for the hold delay (magnifier)
            press = (p, placing ? nil : hitHandle(p)); cursor = p
            let t = Timer(timeInterval: OverlayView.holdDelay, repeats: false) { [weak self] _ in self?.beginMagnify() }
            RunLoop.main.add(t, forMode: .common); pressTimer = t
            return
        }
        if let l = hitLabel(p), let i = measurements.firstIndex(where: { $0.id == l.id }) {
            snapshot(); selectedId = l.id
            if e.clickCount == 2 { c.rename(on: self, id: l.id); return }
            draggingLabel = (l.id, l.idx, measurements[i].labelOffsets[l.idx] ?? .zero, p); NSCursor.closedHand.set(); needsDisplay = true; return
        }
        if !tool.isMeasure { selectedId = nil; needsDisplay = true; return }
        pending.append(p); cursor = p
        if pending.count >= tool.points { c.finalize(on: self, tool: tool) }
    }
    override func mouseDragged(with e: NSEvent) {
        let p = loc(e); cursor = p
        if let pr = press {
            if magnifying { captureLoupe(); needsDisplay = true; return }
            if dist(p, pr.start) > 3 {
                pressTimer?.invalidate(); pressTimer = nil
                if let h = pr.handle {      // moved early on an existing point: drag it, as before
                    press = nil; snapshot(); dragging = h; selectedId = h.id; NSCursor.closedHand.set()
                } else { beginMagnify(); return }
            } else { return }
        }
        if let d = dragging, let i = measurements.firstIndex(where: { $0.id == d.id }) { measurements[i].pts[d.idx] = p; if measurements[i].tool == .calibrate { controller?.recalibrate() } }
        if let d = draggingLabel, let i = measurements.firstIndex(where: { $0.id == d.id }) { measurements[i].labelOffsets[d.idx] = d.startOffset + (p - d.startMouse) }
        needsDisplay = true
    }
    override func mouseUp(with e: NSEvent) {
        if let pr = press {
            let p = loc(e)
            let wasMagnifying = magnifying
            cancelPress()
            if wasMagnifying { place(p) }                                  // precise: exactly where the button was released
            else if let h = pr.handle { selectedId = h.id }                // quick click on an existing point: select it
            else { place(snapped(p)) }                                      // quick click: place (snaps onto an existing point mid-measurement)
        }
        dragging = nil; draggingLabel = nil; updateHoverCursor(); needsDisplay = true
    }
    func updateHoverCursor() {
        guard drawing else { return }
        if !placing && (hoverHandle != nil || hoverLabel != nil) { NSCursor.openHand.set() } else { baseCursor.set() }
    }
    override func mouseMoved(with e: NSEvent) {
        let p = loc(e)
        hoverHandle = hitHandle(p)                       // while placing this only highlights the snap target
        hoverLabel = hoverHandle == nil && !placing ? hitLabel(p) : nil
        cursor = snapped(p)                              // preview line jumps onto the existing point
        updateHoverCursor()
        if drawing { needsDisplay = true }
    }
    override func mouseExited(with e: NSEvent) { cursor = nil; hoverHandle = nil; hoverLabel = nil; needsDisplay = true }
    override func rightMouseDown(with e: NSEvent) {
        // Right-click a point or a value label for Rename / Reset label position / Delete.
        guard drawing else { return }
        let p = loc(e)
        var id: Int?; var labelIdx: Int?
        if let h = hitHandle(p) { id = h.id } else if let l = hitLabel(p) { id = l.id; labelIdx = l.idx }
        guard let mid = id else { return }
        selectedId = mid; needsDisplay = true
        let menu = NSMenu()
        let rename = NSMenuItem(title: "Rename…", action: #selector(menuRename(_:)), keyEquivalent: ""); rename.target = self; rename.representedObject = mid; menu.addItem(rename)
        if let li = labelIdx, measurements.first(where: { $0.id == mid })?.labelOffsets[li] != nil {
            let reset = NSMenuItem(title: "Reset label position", action: #selector(menuResetLabel(_:)), keyEquivalent: ""); reset.target = self; reset.representedObject = [mid, li]; menu.addItem(reset)
        }
        menu.addItem(.separator())
        let del = NSMenuItem(title: "Delete measurement", action: #selector(menuDelete(_:)), keyEquivalent: ""); del.target = self; del.representedObject = mid; menu.addItem(del)
        NSMenu.popUpContextMenu(menu, with: e, for: self)
    }
    @objc func menuRename(_ item: NSMenuItem) { if let id = item.representedObject as? Int { controller?.rename(on: self, id: id) } }
    @objc func menuDelete(_ item: NSMenuItem) { if let id = item.representedObject as? Int { selectedId = id; controller?.deleteSelected() } }
    @objc func menuResetLabel(_ item: NSMenuItem) {
        guard let a = item.representedObject as? [Int], a.count == 2, let i = measurements.firstIndex(where: { $0.id == a[0] }) else { return }
        snapshot(); measurements[i].labelOffsets[a[1]] = nil; needsDisplay = true
    }

    override func keyDown(with e: NSEvent) {
        guard let c = controller else { return }
        let flags = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        switch e.keyCode {
        case 53: c.escape(); return                 // Esc
        case 51, 117: c.deleteSelected(); return    // Backspace / Delete
        default: break
        }
        let ch = e.charactersIgnoringModifiers?.lowercased() ?? ""
        if flags.contains(.command) {
            if ch == "z" { c.undo(); return }
            if ch == "c" { c.copyResults(); return }
            if ch == "=" || ch == "+" { c.labelSize(step: 1); return }
            if ch == "-" { c.labelSize(step: -1); return }
            if ch == "0" { c.labelSize(step: 0); return }
            super.keyDown(with: e); return
        }
        if flags.isSubset(of: [.shift]) {
            if let t = Tool.allCases.first(where: { $0.key == ch }) { c.tool = t; return }
            if ch == "d" || ch == "r" { c.tool = nil; return }
            if ch == "h" { c.toggleHidden(); return }
        }
        super.keyDown(with: e)
    }

    // MARK: drawing

    override func draw(_ dirtyRect: NSRect) {
        guard !annotationsHidden else { return }
        if drawing {
            let b = bounds.insetBy(dx: 1.5, dy: 1.5)
            let p = NSBezierPath(rect: b); p.lineWidth = 3
            NSColor.controlAccentColor.withAlphaComponent(0.55).setStroke(); p.stroke()
        }
        labelRects = []
        let ctx = NSGraphicsContext.current?.cgContext
        if magnifying { ctx?.saveGState(); ctx?.setAlpha(0.3); ctx?.beginTransparencyLayer(auxiliaryInfo: nil); lineScale = 0.5 }   // other measurements thin and faint
        for m in measurements {
            let sel = m.id == selectedId
            drawMeasure(m.tool, m.pts, m.color, complete: m.pts.count == m.tool.points, m: m)
            for (i, q) in m.pts.enumerated() { handle(q, m.color, sel: sel, hov: hoverHandle?.id == m.id && hoverHandle?.idx == i) }
        }
        if magnifying { lineScale = 1; ctx?.endTransparencyLayer(); ctx?.restoreGState() }
        if drawing, let tool = controller?.tool, tool.isMeasure, !pending.isEmpty {
            var pts = pending
            if let cu = cursor, dragging == nil { pts.append(cu) }
            drawMeasure(tool, pts, previewColor, complete: pts.count == tool.points, m: nil)
            for q in pending { handle(q, previewColor, sel: true, hov: false) }
        }
        if magnifying, let cu = cursor { drawLoupe(at: cu) }
    }

    /// Circular magnifier centred on the cursor: the screen underneath at 3x, existing points as thin rings,
    /// the measurement in progress, and a crosshair at the exact point that will be placed.
    func drawLoupe(at cu: CGPoint) {
        let R = OverlayView.loupeRadius, Z = OverlayView.loupeZoom
        let rect = CGRect(x: cu.x - R, y: cu.y - R, width: 2 * R, height: 2 * R)
        func map(_ q: CGPoint) -> CGPoint { CGPoint(x: cu.x + (q.x - cu.x) * Z, y: cu.y + (q.y - cu.y) * Z) }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(ovalIn: rect).addClip()
        NSColor(white: 0.08, alpha: 1).setFill(); rect.fill()
        if let img = loupe.image, let ctx = NSGraphicsContext.current?.cgContext {
            ctx.interpolationQuality = .high; ctx.draw(img, in: rect)
        } else {
            let ps = NSMutableParagraphStyle(); ps.alignment = .center
            NSAttributedString(string: "needs Screen Recording\npermission (see README)", attributes: [.font: NSFont.systemFont(ofSize: 9.5), .foregroundColor: NSColor(white: 0.7, alpha: 1), .paragraphStyle: ps])
                .draw(in: CGRect(x: rect.minX + 10, y: rect.minY + 28, width: rect.width - 20, height: 26))
        }
        for m in measurements {
            for q in m.pts where dist(q, cu) < R / Z + 6 {
                let mq = map(q); let ring = NSBezierPath(ovalIn: CGRect(x: mq.x - 5, y: mq.y - 5, width: 10, height: 10))
                ring.lineWidth = 1; m.color.withAlphaComponent(0.9).setStroke(); ring.stroke()
            }
        }
        if !pending.isEmpty {
            let pts = pending.map(map) + [cu]
            for i in 1..<pts.count { stroke(pts[i - 1], pts[i], previewColor, 1) }
            for q in pending { let mq = map(q); handle(mq, previewColor, sel: true, hov: false) }
        }
        NSGraphicsContext.restoreGraphicsState()
        // crosshair with an open centre, then the exact point
        let g: CGFloat = 7, l: CGFloat = 22
        for (a, b) in [(CGPoint(x: cu.x - l, y: cu.y), CGPoint(x: cu.x - g, y: cu.y)), (CGPoint(x: cu.x + g, y: cu.y), CGPoint(x: cu.x + l, y: cu.y)),
                       (CGPoint(x: cu.x, y: cu.y - l), CGPoint(x: cu.x, y: cu.y - g)), (CGPoint(x: cu.x, y: cu.y + g), CGPoint(x: cu.x, y: cu.y + l))] {
            stroke(a, b, previewColor, 1.2)
        }
        let c = NSBezierPath(ovalIn: CGRect(x: cu.x - 1.5, y: cu.y - 1.5, width: 3, height: 3)); previewColor.setFill(); c.fill()
        let border = NSBezierPath(ovalIn: rect); border.lineWidth = 3; NSColor.black.withAlphaComponent(0.5).setStroke(); border.stroke()
        border.lineWidth = 1.5; previewColor.setStroke(); border.stroke()
    }

    var lineScale: CGFloat = 1
    func stroke(_ a: CGPoint, _ b: CGPoint, _ color: NSColor, _ w0: CGFloat = 2, dash: Bool = false) {
        let w = w0 * lineScale
        let p = NSBezierPath(); p.move(to: a); p.line(to: b); p.lineCapStyle = .round
        if dash { p.setLineDash([5, 4], count: 2, phase: 0) }
        p.lineWidth = w + 2; NSColor.black.withAlphaComponent(0.45).setStroke(); p.stroke()
        p.lineWidth = w; color.setStroke(); p.stroke()
    }
    func arcBetween(_ c: CGPoint, _ v1: CGPoint, _ v2: CGPoint, _ r: CGFloat, _ color: NSColor) {
        let t1 = deg(atan2(v1.y, v1.x)), t2 = deg(atan2(v2.y, v2.x))
        var d = t2 - t1; while d > 180 { d -= 360 }; while d < -180 { d += 360 }
        let p = NSBezierPath(); p.appendArc(withCenter: c, radius: r, startAngle: t1, endAngle: t2, clockwise: d < 0)
        p.lineWidth = 3; NSColor.black.withAlphaComponent(0.45).setStroke(); p.stroke()
        p.lineWidth = 1.3; color.setStroke(); p.stroke()
    }
    func handle(_ p: CGPoint, _ color: NSColor, sel: Bool, hov: Bool) {
        let r: CGFloat = hov ? 6.5 : (sel ? 5.5 : 4.5)
        let path = NSBezierPath(ovalIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
        color.setFill(); path.fill()
        path.lineWidth = sel ? 2 : 1.2; (sel ? NSColor.white : NSColor.black.withAlphaComponent(0.8)).setStroke(); path.stroke()
    }
    /// Draws a value pill. `m`/`idx` identify the label so it can be dragged; a moved label gets a dotted leader back to its anchor.
    func label(_ rawText: String, _ anchor: CGPoint, _ color: NSColor, m: Measurement?, idx: Int, sub: String? = nil) {
        let text = (m?.named ?? false) && idx == 0 ? "\(m!.label) · \(rawText)" : rawText
        let offset = m?.labelOffsets[idx] ?? .zero
        let at = anchor + offset
        let ps = NSMutableParagraphStyle(); ps.alignment = .center
        let k = LABEL_SCALE
        let s = NSMutableAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 12 * k, weight: .semibold), .foregroundColor: color, .paragraphStyle: ps])
        if let sub = sub {
            s.append(NSAttributedString(string: "\n" + sub, attributes: [.font: NSFont.systemFont(ofSize: 10.5 * k, weight: .medium), .foregroundColor: color.withAlphaComponent(0.9), .paragraphStyle: ps]))
        }
        let sz = s.size(); let w = sz.width + 14 * k, h = sz.height + 6 * k
        let x = clamp(at.x - w / 2, 4, bounds.width - w - 4), y = clamp(at.y - h / 2, 4, bounds.height - h - 4)
        let rect = CGRect(x: x, y: y, width: w, height: h)
        if offset.length > 24 {
            let lead = NSBezierPath(); lead.move(to: anchor); lead.line(to: CGPoint(x: rect.midX, y: rect.midY))
            lead.setLineDash([2, 3], count: 2, phase: 0); lead.lineWidth = 1; color.withAlphaComponent(0.7).setStroke(); lead.stroke()
        }
        let hov = m != nil && hoverLabel?.id == m!.id && hoverLabel?.idx == idx
        let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        NSColor(white: hov ? 0.12 : 0.03, alpha: 0.88).setFill(); path.fill()
        color.setStroke(); path.lineWidth = hov ? 1.8 : 1; path.stroke()
        s.draw(in: CGRect(x: rect.minX + 7 * k, y: rect.minY + 3 * k, width: sz.width, height: sz.height))
        if let m = m { labelRects.append((m.id, idx, rect)) }
    }

    func drawMeasure(_ tool: Tool, _ P: [CGPoint], _ c: NSColor, complete: Bool, m: Measurement?) {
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
                    arcBetween(X, m1 - X, m2 - X, 24, c)
                    if let v = val { label(v.value, bisectorPos(X, m1 - X, m2 - X, 44), c, m: m, idx: 0) }
                } else {
                    stroke(m1, m1 + n1 * (L * 0.6), c, 1, dash: true); stroke(m2, m2 + n2 * (L * 0.6), c, 1, dash: true)
                    if let v = val { label(v.value, mid(m1, m2), c, m: m, idx: 0) }
                }
            }
        case .angle:
            if P.count >= 2 { stroke(P[0], P[1], c) }
            if P.count >= 3 {
                stroke(P[1], P[2], c)
                let v1 = P[0] - P[1], v2 = P[2] - P[1]
                arcBetween(P[1], v1, v2, 28, c)
                if let v = val { label(v.value, bisectorPos(P[1], v1, v2, 50), c, m: m, idx: 0) }
            }
        case .slope:
            if P.count >= 2 {
                let d = P[1] - P[0]; let (a, b) = extended(P[0], P[1], 0.15); stroke(a, b, c)
                let hx = CGPoint(x: d.x >= 0 ? 1 : -1, y: 0); let L = d.length
                stroke(P[0], P[0] + hx * (L * 1.1), c, 1, dash: true)
                let r = min(34, L * 0.5)
                arcBetween(P[0], hx, d, r, c)
                if let v = val { label(v.value, bisectorPos(P[0], hx, d, r + 22), c, m: m, idx: 0) }
            }
        case .sva:
            if P.count >= 2 {
                let ref = P[0], tgt = P[1]
                let corner = CGPoint(x: ref.x, y: tgt.y)
                let up: CGFloat = tgt.y < ref.y ? 1 : -1                   // direction from target back toward the reference
                let overshoot = min(40, abs(ref.y - tgt.y) * 0.15 + 12)
                stroke(ref + CGPoint(x: 0, y: up * 24), corner - CGPoint(x: 0, y: up * overshoot), c, 1.3, dash: true)
                stroke(corner, tgt, c)
                stroke(corner - CGPoint(x: 0, y: 6), corner + CGPoint(x: 0, y: 6), c, 1.5)
                stroke(tgt - CGPoint(x: 0, y: 6), tgt + CGPoint(x: 0, y: 6), c, 1.5)
                let ring = NSBezierPath(ovalIn: CGRect(x: ref.x - 9, y: ref.y - 9, width: 18, height: 18)); ring.lineWidth = 1.2; c.setStroke(); ring.stroke()
                if let v = val { label(v.value, mid(corner, tgt) - CGPoint(x: 0, y: up * 18), c, m: m, idx: 0, sub: v.detail) }
            }
        case .distance, .calibrate:
            if P.count >= 2 {
                let d = P[1] - P[0]; let n = d.unit.perp * 6
                stroke(P[0], P[1], c); stroke(P[0] - n, P[0] + n, c, 1.5); stroke(P[1] - n, P[1] + n, c, 1.5)
                if let v = val {
                    let text = tool == .calibrate ? (m?.mm.map { String(format: "Calibration: %.0f mm = %@", $0, v.value) } ?? "Calibration: " + v.value) : v.value
                    label(text, mid(P[0], P[1]) + d.unit.perp * 16, c, m: m, idx: 0)
                }
            }
        case .l1pa, .t4pa:
            if P.count >= 1 {
                let ring = NSBezierPath(ovalIn: CGRect(x: P[0].x - 14, y: P[0].y - 14, width: 28, height: 28)); ring.lineWidth = 1.3
                c.setStroke(); ring.stroke()
            }
            if P.count >= 2 { stroke(P[0], P[1], c) }
            if P.count >= 3 {
                stroke(P[0], P[2], c)
                let v1 = P[1] - P[0], v2 = P[2] - P[0]
                let r = min(60, min(v1.length, v2.length) * 0.5)
                arcBetween(P[0], v1, v2, r, c)
                if let v = val {
                    let others = measurements.filter { $0.id != m?.id }
                    var lines: [String] = []
                    if tool == .l1pa {
                        if let (pi, _) = pelvicPI(in: others) { lines.append("L1PA mismatch " + fmtSigned(v.nums["VPA"]! - targetL1PA(forPI: pi))) }
                        else { lines.append("measure Pelvic for mismatch") }
                    } else {
                        if let (l1, _) = measuredL1PA(in: others) { lines.append("T4–L1PA " + fmtSigned(v.nums["VPA"]! - l1)) }
                        else { lines.append("measure L1PA for T4–L1PA") }
                    }
                    label(v.value, bisectorPos(P[0], v1, v2, r + 26), c, m: m, idx: 0, sub: lines.isEmpty ? nil : lines.joined(separator: "\n"))
                }
            }
        case .pelvic:
            if P.count >= 1 {
                let ring = NSBezierPath(ovalIn: CGRect(x: P[0].x - 14, y: P[0].y - 14, width: 28, height: 28)); ring.lineWidth = 1.3
                c.setStroke(); ring.stroke()
            }
            if P.count >= 3 {
                let hip = P[0], post = P[1], ant = P[2], M = mid(post, ant)
                let (a, b) = extended(post, ant, 0.3); stroke(a, b, c)
                let e = (ant - post).unit; var n = e.perp; if n.y > 0 { n = -n }
                let R = dist(M, hip)
                stroke(M, hip, c)
                stroke(M, M + n * R, c, 1, dash: true)
                stroke(M, M + CGPoint(x: 0, y: -R), c, 1, dash: true)
                let hw = dist(post, ant) * 0.8
                stroke(M - CGPoint(x: hw, y: 0), M + CGPoint(x: hw, y: 0), c, 1, dash: true)
                let u = hip - M
                arcBetween(M, n, u, R * 0.45, c); arcBetween(M, CGPoint(x: 0, y: -1), u, R * 0.7, c)
                if let v = val {
                    label("PI " + fmtDeg(v.nums["PI"]!), bisectorPos(M, n, u, R * 0.45 + 18), c, m: m, idx: 0, sub: "Ideal L1PA target " + fmtDeg(v.nums["targetL1PA"]!))
                    label("PT " + fmtDeg(v.nums["PT"]!), bisectorPos(M, CGPoint(x: 0, y: -1), u, R * 0.7 + 18), c, m: m, idx: 1)
                    label("SS " + fmtDeg(v.nums["SS"]!), ant + e * 34 + CGPoint(x: 0, y: 20), c, m: m, idx: 2)
                }
            }
        }
    }
}

final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}


// MARK: - Palette icons (template images, tinted by the button)

let ICON_SIZE = NSSize(width: 22, height: 20)

func symbolIcon(_ name: String) -> NSImage? {
    NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 17, weight: .regular))
}
func templateIcon(_ draw: @escaping (NSRect) -> Void) -> NSImage {
    let img = NSImage(size: ICON_SIZE, flipped: false) { r in NSColor.black.set(); draw(r); return true }
    img.isTemplate = true
    img.alignmentRect = NSRect(x: 0, y: 4, width: ICON_SIZE.width, height: 12)   // same 12 pt alignment band as the SF Symbols beside it
    return img
}
func stroke(_ pts: [CGPoint], width: CGFloat, dash: [CGFloat]? = nil) {
    let p = NSBezierPath(); p.lineWidth = width; p.lineCapStyle = .round; p.lineJoinStyle = .round
    if let d = dash { p.setLineDash(d, count: d.count, phase: 0) }
    p.move(to: pts[0]); for q in pts.dropFirst() { p.line(to: q) }
    p.stroke()
}
func arc(center c: CGPoint, radius r: CGFloat, from a: CGFloat, to b: CGFloat, width: CGFloat) {
    let p = NSBezierPath(); p.lineWidth = width; p.lineCapStyle = .round
    p.appendArc(withCenter: c, radius: r, startAngle: a, endAngle: b); p.stroke()
}
func circle(center c: CGPoint, radius r: CGFloat, width: CGFloat) {
    let p = NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)); p.lineWidth = width; p.stroke()
}
func dot(_ c: CGPoint, _ r: CGFloat) { NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)).fill() }

/// Cobb: two endplate lines converging to the right, with a dashed vertical between them.
func cobbIcon() -> NSImage {
    templateIcon { _ in
        let u1 = CGPoint(x: 2, y: 17.5), u2 = CGPoint(x: 20.5, y: 14)     // upper endplate, tilting down to the right
        let l1 = CGPoint(x: 2, y: 2.5),  l2 = CGPoint(x: 20.5, y: 6)      // lower endplate, tilting up to the right
        stroke([u1, u2], width: 2.3); stroke([l1, l2], width: 2.3)
        let x: CGFloat = 8
        func yOn(_ a: CGPoint, _ b: CGPoint) -> CGFloat { a.y + (b.y - a.y) * (x - a.x) / (b.x - a.x) }
        let p = NSBezierPath(); p.lineWidth = 1.7; p.lineCapStyle = .butt
        p.setLineDash([1.7, 1.5], count: 2, phase: 0)
        p.move(to: CGPoint(x: x, y: yOn(l1, l2) + 2)); p.line(to: CGPoint(x: x, y: yOn(u1, u2) - 2))
        p.stroke()
    }
}

enum PelvicIconStyle: Int, CaseIterable {
    case sacrum, incidence, tilt, pelvis
    var name: String { ["Sacrum + femoral head", "PI diagram", "PT diagram", "Pelvis outline"][rawValue] }
}
var PELVIC_ICON: PelvicIconStyle = .sacrum

/// Pelvic: options rendered by `--icons`; the one in PELVIC_ICON is used in the palette.
func pelvicIcon(_ style: PelvicIconStyle) -> NSImage? {
    switch style {
    case .sacrum:
        // filled sacral wedge (its slanted top edge is the S1 endplate) overlapping the femoral head, with the head centre marked
        return templateIcon { r in
            let a = CGPoint(x: 3, y: 13.5), b = CGPoint(x: 12.5, y: 19), c = CGPoint(x: 21.5, y: 0.5)
            let hip = CGPoint(x: 7.5, y: 6), rad: CGFloat = 5.5
            let wedge = NSBezierPath(); wedge.move(to: a); wedge.line(to: b); wedge.line(to: c); wedge.close()
            wedge.lineJoinStyle = .round; wedge.lineWidth = 1.2
            // fill the wedge everywhere except inside the femoral head (even-odd clip = canvas minus the circle)
            NSGraphicsContext.saveGraphicsState()
            let clip = NSBezierPath(rect: r); clip.appendOval(in: NSRect(x: hip.x - rad, y: hip.y - rad, width: 2 * rad, height: 2 * rad))
            clip.windingRule = .evenOdd; clip.addClip()
            wedge.fill(); wedge.stroke()
            NSGraphicsContext.restoreGraphicsState()
            circle(center: hip, radius: rad, width: 1.6)
            dot(hip, 1.7)
        }
    case .incidence:
        // S1 endplate (top right), perpendicular from its midpoint, line to the femoral head, PI arc between them
        return templateIcon { _ in
            let e1 = CGPoint(x: 10, y: 17), e2 = CGPoint(x: 20.5, y: 13.3)
            let m = CGPoint(x: (e1.x + e2.x) / 2, y: (e1.y + e2.y) / 2)
            let dx = e2.x - e1.x, dy = e2.y - e1.y, len = hypot(dx, dy)
            let n = CGPoint(x: dy / len, y: -dx / len)                       // downward normal
            let perpEnd = CGPoint(x: m.x + n.x * 11.5, y: m.y + n.y * 11.5)
            let hip = CGPoint(x: 5, y: 4.5)
            stroke([e1, e2], width: 2.3)
            stroke([m, perpEnd], width: 1.3, dash: [1.8, 1.6])
            stroke([m, hip], width: 1.4)
            circle(center: hip, radius: 3, width: 1.6)
            let a = atan2(n.y, n.x) * 180 / .pi, b = atan2(hip.y - m.y, hip.x - m.x) * 180 / .pi
            arc(center: m, radius: 5.5, from: min(a, b), to: max(a, b), width: 1.3)
        }
    case .tilt:
        // femoral head (bottom left), vertical reference, line to the S1 midpoint with the endplate, PT arc at the hip
        return templateIcon { _ in
            let hip = CGPoint(x: 5.5, y: 5), s1 = CGPoint(x: 16.5, y: 14.5)
            circle(center: hip, radius: 3, width: 1.6)
            stroke([CGPoint(x: hip.x, y: hip.y + 3), CGPoint(x: hip.x, y: 19.5)], width: 1.3, dash: [1.8, 1.6])
            stroke([hip, s1], width: 1.4)
            let d = CGPoint(x: 0.944, y: -0.33)
            stroke([CGPoint(x: s1.x - d.x * 5, y: s1.y - d.y * 5), CGPoint(x: s1.x + d.x * 5, y: s1.y + d.y * 5)], width: 2.3)
            let b = atan2(s1.y - hip.y, s1.x - hip.x) * 180 / .pi
            arc(center: hip, radius: 7.5, from: b, to: 90, width: 1.3)
        }
    case .pelvis:
        // schematic pelvis: two iliac wings, sacrum between, femoral heads below
        return templateIcon { _ in
            let p = NSBezierPath(); p.lineWidth = 1.7; p.lineCapStyle = .round; p.lineJoinStyle = .round
            p.move(to: CGPoint(x: 1.5, y: 17)); p.curve(to: CGPoint(x: 8.5, y: 7.5), controlPoint1: CGPoint(x: 1, y: 11), controlPoint2: CGPoint(x: 4.5, y: 8))
            p.move(to: CGPoint(x: 20.5, y: 17)); p.curve(to: CGPoint(x: 13.5, y: 7.5), controlPoint1: CGPoint(x: 21, y: 11), controlPoint2: CGPoint(x: 17.5, y: 8))
            p.move(to: CGPoint(x: 1.5, y: 17)); p.curve(to: CGPoint(x: 8.5, y: 13), controlPoint1: CGPoint(x: 4, y: 18.5), controlPoint2: CGPoint(x: 7, y: 16))
            p.move(to: CGPoint(x: 20.5, y: 17)); p.curve(to: CGPoint(x: 13.5, y: 13), controlPoint1: CGPoint(x: 18, y: 18.5), controlPoint2: CGPoint(x: 15, y: 16))
            p.move(to: CGPoint(x: 8.5, y: 13)); p.line(to: CGPoint(x: 11, y: 5)); p.line(to: CGPoint(x: 13.5, y: 13))
            p.stroke()
            circle(center: CGPoint(x: 5.5, y: 4), radius: 2.3, width: 1.6); circle(center: CGPoint(x: 16.5, y: 4), radius: 2.3, width: 1.6)
        }
    }
}

// MARK: - Loupe (captures the screen below the overlay; needs Screen Recording permission)

final class Loupe {
    var image: CGImage?
    private var busy = false
    private var warned = false
    private var scDisplay: AnyObject?      // SCDisplay (macOS 14+)
    private var scFilter: AnyObject?       // SCContentFilter

    /// Called once when magnifying starts: checks permission, resolves the display and the content filter.
    func prepare(for window: NSWindow?, controller: Controller?) {
        guard let window = window else { return }
        if !CGPreflightScreenCaptureAccess() {
            if !warned {
                warned = true
                CGRequestScreenCaptureAccess()
                controller?.flash("To see the X-ray inside the magnifier, allow Screen Recording for Cobbler in System Settings › Privacy & Security, then relaunch Cobbler")
            }
            return
        }
        if #available(macOS 14.0, *) {
            let displayID = (window.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDirectDisplayID($0.uint32Value) }
            SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { [weak self] content, _ in
                guard let self = self, let content = content, let d = content.displays.first(where: { $0.displayID == displayID }) ?? content.displays.first else { return }
                let me = content.applications.filter { $0.processID == getpid() }
                DispatchQueue.main.async { self.scDisplay = d; self.scFilter = SCContentFilter(display: d, excludingApplications: me, exceptingWindows: []) }
            }
        }
    }

    /// `center` in AppKit global points (y-up); grabs a square of `radius` points around it at `scale` px/pt.
    func capture(around center: CGPoint, radius r: CGFloat, scale: CGFloat, done: @escaping () -> Void) {
        guard CGPreflightScreenCaptureAccess() else { return }
        let primaryH = NSScreen.screens.first?.frame.height ?? 0
        let gRect = CGRect(x: center.x - r, y: primaryH - (center.y + r), width: 2 * r, height: 2 * r)   // CG coordinates: y-down from the top of the primary display
        if #available(macOS 14.0, *), let d = scDisplay as? SCDisplay, let f = scFilter as? SCContentFilter {
            guard !busy else { return }
            busy = true
            let cfg = SCStreamConfiguration()
            cfg.sourceRect = CGRect(x: gRect.minX - d.frame.minX, y: gRect.minY - d.frame.minY, width: gRect.width, height: gRect.height)
            cfg.width = Int(gRect.width * scale); cfg.height = Int(gRect.height * scale)
            cfg.showsCursor = false; cfg.captureResolution = .best
            SCScreenshotManager.captureImage(contentFilter: f, configuration: cfg) { [weak self] img, _ in
                DispatchQueue.main.async { self?.busy = false; if let img = img { self?.image = img }; done() }
            }
        }
        // macOS 13 has no screenshot API left in current SDKs: the loupe then shows the crosshair and magnified points only.
    }
}

// MARK: - Controller

final class Controller: NSObject, NSApplicationDelegate {
    var overlays: [(window: OverlayWindow, view: OverlayView)] = []
    var palette: NSPanel!
    var hint: NSTextField!
    var toolButtons: [Tool: NSButton] = [:]
    var pointerButton: NSButton!
    var hideButton: NSButton!
    var statusItem: NSStatusItem!
    var previousApp: NSRunningApplication?
    var hidden = false
    var idCounter = 0, total = 0
    var counts: [Tool: Int] = [:]

    var tool: Tool? { didSet { applyMode() } }

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.accessory)
        buildOverlays(); buildPalette(); buildStatusItem()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.buildOverlays() }
        refreshHint()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // Overlays
    func buildOverlays() {
        let old = overlays.map { $0.view.measurements }
        for o in overlays { o.window.orderOut(nil) }
        overlays = []
        for (i, screen) in NSScreen.screens.enumerated() {
            let w = OverlayWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false
            w.level = .floating; w.ignoresMouseEvents = true; w.hidesOnDeactivate = false
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            w.isReleasedWhenClosed = false; w.acceptsMouseMovedEvents = true; w.animationBehavior = .none
            w.isExcludedFromWindowsMenu = true
            let v = OverlayView(frame: NSRect(origin: .zero, size: screen.frame.size)); v.controller = self
            v.annotationsHidden = hidden
            if i < old.count { v.measurements = old[i] }
            w.contentView = v; w.makeFirstResponder(v); w.orderFrontRegardless()
            overlays.append((w, v))
        }
        if tool != nil { applyMode() }
    }

    func applyMode() {
        if tool != nil {
            if previousApp == nil, let f = NSWorkspace.shared.frontmostApplication, f != NSRunningApplication.current { previousApp = f }
            for o in overlays { o.window.ignoresMouseEvents = false; o.view.drawing = true; o.view.pending = []; o.view.cancelPress(); o.view.previewColor = nextColor(); o.window.orderFrontRegardless() }
            NSApp.activate(ignoringOtherApps: true)
            let mouse = NSEvent.mouseLocation
            if let target = overlays.first(where: { $0.window.frame.contains(mouse) }) ?? overlays.first {
                target.window.makeKeyAndOrderFront(nil); target.window.makeFirstResponder(target.view)
            }
            palette.orderFrontRegardless()
            // Belt and braces: if the level were ever equal, keep the palette ordered above every overlay.
            for o in overlays { palette.order(.above, relativeTo: o.window.windowNumber) }
        } else {
            for o in overlays { o.window.ignoresMouseEvents = true; o.view.drawing = false; o.view.pending = []; o.view.hoverHandle = nil; o.view.cancelPress() }
            if let prev = previousApp { prev.activate(options: []); previousApp = nil }
        }
        updatePaletteState(); refreshHint()
    }

    func nextColor() -> NSColor { PALETTE[total % PALETTE.count] }
    func finalize(on view: OverlayView, tool: Tool) {
        view.snapshot()
        idCounter += 1; total += 1; counts[tool, default: 0] += 1
        var m = Measurement(id: idCounter, tool: tool, pts: view.pending, label: "\(tool.name) \(counts[tool]!)", color: tool == .calibrate ? .white : nextColor())
        if tool == .calibrate {
            for o in overlays { o.view.measurements.removeAll { $0.tool == .calibrate } }
            m.label = "Calibration"
            view.pending = []
            guard let mm = askCalibrationLength(px: dist(m.pts[0], m.pts[1])) else { recalibrate(); refreshHint(); return }
            m.mm = mm
        }
        view.measurements.append(m); view.pending = []; view.selectedId = m.id
        for o in overlays { o.view.previewColor = nextColor() }
        refreshHint()
    }
    func rename(on view: OverlayView, id: Int) {
        guard let i = view.measurements.firstIndex(where: { $0.id == id }) else { return }
        let a = NSAlert(); a.messageText = "Rename measurement"
        a.informativeText = "Used on screen and in the copied results, e.g. LL, L4–S1, TK, C2–C7 SVA."
        a.addButton(withTitle: "Rename"); a.addButton(withTitle: "Cancel")
        let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24)); f.stringValue = view.measurements[i].label
        a.accessoryView = f; a.window.initialFirstResponder = f
        a.window.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 2)
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let name = f.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        view.snapshot(); view.measurements[i].label = name; view.measurements[i].named = true
        view.needsDisplay = true; refreshHint()
    }
    func askCalibrationLength(px: CGFloat) -> CGFloat? {
        let a = NSAlert(); a.messageText = "Calibration"
        a.informativeText = String(format: "The marked segment is %.0f screen pixels long. Enter its real length in millimetres (for example 100 for a 10 cm marker, or 25 for a 25 mm ball).", px)
        a.addButton(withTitle: "Apply"); a.addButton(withTitle: "Cancel")
        let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 140, height: 24)); f.placeholderString = "mm"; f.alignment = .center
        a.accessoryView = f; a.window.initialFirstResponder = f
        a.window.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 2)
        let r = a.runModal()
        guard r == .alertFirstButtonReturn else { return nil }
        let v = CGFloat((f.stringValue.replacingOccurrences(of: ",", with: ".") as NSString).doubleValue)
        guard v > 0 else { flash("No length entered; calibration discarded"); return nil }
        return v
    }
    func recalibrate() {
        var all: [Measurement] = []
        for o in overlays { all.append(contentsOf: o.view.measurements) }
        let cals: [Measurement] = all.filter { (m: Measurement) -> Bool in m.tool == .calibrate && m.mm != nil && m.pts.count == 2 }
        let cal: Measurement? = cals.max { (a: Measurement, b: Measurement) -> Bool in a.id < b.id }
        var newValue: CGFloat? = nil
        if let c = cal, let mm = c.mm { newValue = dist(c.pts[0], c.pts[1]) / mm }
        if newValue != PX_PER_MM { PX_PER_MM = newValue; for o in overlays { o.view.needsDisplay = true } }
    }
    var keyView: OverlayView? {
        if let k = NSApp.keyWindow as? OverlayWindow, let v = k.contentView as? OverlayView { return v }
        let mouse = NSEvent.mouseLocation
        return overlays.first(where: { $0.window.frame.contains(mouse) })?.view ?? overlays.first?.view
    }
    func escape() {
        if let v = overlays.first(where: { !$0.view.pending.isEmpty })?.view { v.pending = []; return }
        tool = nil
    }
    func deleteSelected() {
        for o in overlays where o.view.selectedId != nil {
            o.view.snapshot(); o.view.measurements.removeAll { $0.id == o.view.selectedId }; o.view.selectedId = nil
        }
        refreshHint()
    }
    @objc func undo() {
        guard let v = keyView else { return }
        if !v.pending.isEmpty { v.pending.removeLast(); return }
        if let s = v.undoStack.popLast() { v.measurements = s; v.selectedId = nil }
        else if let other = overlays.first(where: { !$0.view.undoStack.isEmpty })?.view, let s = other.undoStack.popLast() { other.measurements = s }
        refreshHint()
    }
    @objc func clearAll() {
        for o in overlays { if !o.view.measurements.isEmpty { o.view.snapshot() }; o.view.measurements = []; o.view.pending = []; o.view.selectedId = nil }
        refreshHint()
    }
    @objc func copyResults() {
        let all = overlays.flatMap { $0.view.measurements }.sorted { $0.id < $1.id }
        guard !all.isEmpty else { flash("Nothing to copy yet"); return }
        let text = all.map { describe($0, in: all) }.joined(separator: "\n")
        let pb = NSPasteboard.general; pb.clearContents(); pb.setString(text, forType: .string)
        flash("Copied \(all.count) measurement\(all.count == 1 ? "" : "s")")
    }
    @objc func toggleHidden() {
        hidden.toggle()
        for o in overlays { o.view.annotationsHidden = hidden }
        if hidden, tool != nil { tool = nil }
        updatePaletteState(); refreshHint()
    }
    @objc func togglePalette() { if palette.isVisible { palette.orderOut(nil) } else { palette.orderFrontRegardless() } }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func pointerTapped() { tool = nil }

    // Label text size
    /// step +1 larger, −1 smaller, 0 reset to the default
    func labelSize(step: Int) {
        let i = LABEL_SCALES.firstIndex(of: LABEL_SCALE) ?? 2
        LABEL_SCALE = step == 0 ? 1.0 : LABEL_SCALES[max(0, min(LABEL_SCALES.count - 1, i + step))]
        UserDefaults.standard.set(Double(LABEL_SCALE), forKey: "labelScale")
        for o in overlays { o.view.needsDisplay = true }
        flash("Label text \(Int((LABEL_SCALE * 100).rounded())) %" + (LABEL_SCALE == LABEL_SCALES.last! ? " (largest)" : LABEL_SCALE == LABEL_SCALES.first! ? " (smallest)" : ""))
    }
    @objc func labelsLarger() { labelSize(step: 1) }
    @objc func labelsSmaller() { labelSize(step: -1) }
    @objc func labelsReset() { labelSize(step: 0) }
    func textSizeMenu() -> NSMenu {
        let m = NSMenu()
        m.addItem(withTitle: "Larger labels", action: #selector(labelsLarger), keyEquivalent: "+").keyEquivalentModifierMask = .command
        m.addItem(withTitle: "Smaller labels", action: #selector(labelsSmaller), keyEquivalent: "-").keyEquivalentModifierMask = .command
        m.addItem(withTitle: "Default size", action: #selector(labelsReset), keyEquivalent: "0").keyEquivalentModifierMask = .command
        m.addItem(.separator())
        let cur = m.addItem(withTitle: "Current: \(Int((LABEL_SCALE * 100).rounded())) %", action: nil, keyEquivalent: ""); cur.isEnabled = false
        for i in m.items { i.target = self }
        return m
    }
    @objc func textSizeTapped(_ sender: NSButton) {
        let m = textSizeMenu()
        m.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }
    @objc func toolTapped(_ sender: NSButton) { guard let t = Tool(rawValue: sender.tag) else { return }; tool = t }

    // Hint / flash
    private var flashTimer: Timer?
    func flash(_ s: String) { hint.stringValue = s; flashTimer?.invalidate(); flashTimer = Timer.scheduledTimer(withTimeInterval: 1.8, repeats: false) { [weak self] _ in self?.refreshHint() } }
    func refreshHint() {
        guard hint != nil else { return }
        flashTimer?.invalidate()
        let n = overlays.reduce(0) { $0 + $1.view.measurements.count }
        if hidden { hint.stringValue = "Measurements hidden · click Show to bring them back"; return }
        if let t = tool {
            let step = overlays.map { $0.view.pending.count }.max() ?? 0
            hint.stringValue = t.hints[min(step, max(t.points - 1, 0))] + "   ·   hold the button to magnify   ·   Esc releases the mouse"
        } else {
            let cal = PX_PER_MM.map { String(format: "   ·   calibrated %.2f px/mm", $0) } ?? ""
            hint.stringValue = (n == 0
                ? "Choose a tool, then click points on the X-ray in any window. Esc hands the mouse back when you are done."
                : "\(n) measurement\(n == 1 ? "" : "s") on screen. Use Move to drag points or labels; double-click a label to rename it (e.g. LL, L4–S1).") + cal
        }
    }

    // Palette
    var buttonKeys: [ObjectIdentifier: String] = [:]
    func makeButton(_ image: NSImage?, _ title: String, key: String, _ action: Selector, tip: String) -> NSButton {
        let b = NSButton(frame: .zero); b.translatesAutoresizingMaskIntoConstraints = false
        b.image = image; image?.accessibilityDescription = title
        b.imagePosition = .imageAbove; b.isBordered = false; b.setButtonType(.momentaryChange); b.bezelStyle = .regularSquare
        (b.cell as? NSButtonCell)?.lineBreakMode = .byWordWrapping
        b.target = self; b.action = action; b.toolTip = tip
        b.wantsLayer = true; b.layer?.cornerRadius = 8
        b.setContentCompressionResistancePriority(.defaultLow, for: .vertical); b.setContentHuggingPriority(.defaultLow, for: .vertical)
        b.widthAnchor.constraint(equalToConstant: 66).isActive = true; b.heightAnchor.constraint(equalToConstant: 72).isActive = true
        buttonKeys[ObjectIdentifier(b)] = key
        style(b, title: title, active: false)
        return b
    }
    func makeButton(_ symbol: String, _ title: String, key: String = "", _ action: Selector, tip: String) -> NSButton {
        makeButton(symbolIcon(symbol), title, key: key, action, tip: tip)
    }
    /// Name on one line, the shortcut key (dimmer, smaller) on the line below; a blank key keeps the icons aligned.
    func style(_ b: NSButton, title: String, active: Bool) {
        let ps = NSMutableParagraphStyle(); ps.alignment = .center
        let ks = NSMutableParagraphStyle(); ks.alignment = .center; ks.paragraphSpacingBefore = 3
        let color: NSColor = active ? .controlAccentColor : NSColor.white.withAlphaComponent(0.85)
        let key = buttonKeys[ObjectIdentifier(b)] ?? ""
        let t = NSMutableAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 12, weight: active ? .semibold : .regular), .foregroundColor: color, .paragraphStyle: ps])
        t.append(NSAttributedString(string: "\n" + (key.isEmpty ? " " : key), attributes: [.font: NSFont.monospacedSystemFont(ofSize: 10.5, weight: .medium), .foregroundColor: color.withAlphaComponent(active ? 0.9 : 0.6), .paragraphStyle: ks]))
        b.attributedTitle = t
        b.contentTintColor = color
        b.layer?.backgroundColor = active ? NSColor.controlAccentColor.withAlphaComponent(0.22).cgColor : NSColor.clear.cgColor
    }
    func separator() -> NSView { let s = NSBox(); s.boxType = .separator; s.translatesAutoresizingMaskIntoConstraints = false; s.heightAnchor.constraint(equalToConstant: 44).isActive = true; return s }

    func buildPalette() {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 600, height: 84), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true
        p.isMovableByWindowBackground = true; p.hidesOnDeactivate = false; p.isFloatingPanel = true; p.becomesKeyOnlyIfNeeded = true
        // Set the level AFTER isFloatingPanel (that setter resets the level to .floating): the palette must always sit above the overlays.
        p.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.appearance = NSAppearance(named: .darkAqua); p.isReleasedWhenClosed = false
        let fx = NSVisualEffectView(); fx.material = .hudWindow; fx.blendingMode = .behindWindow; fx.state = .active
        fx.wantsLayer = true; fx.layer?.cornerRadius = 14; fx.layer?.masksToBounds = true
        fx.layer?.borderWidth = 0.5; fx.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        p.contentView = fx

        let row = NSStackView(); row.orientation = .horizontal; row.spacing = 2; row.translatesAutoresizingMaskIntoConstraints = false
        for t in Tool.allCases {
            if t == .select || t == .distance { row.addArrangedSubview(separator()) }
            let b = makeButton(t.icon, t.name, key: t.key.uppercased(), #selector(toolTapped(_:)), tip: t.tooltip); b.tag = t.rawValue; toolButtons[t] = b; row.addArrangedSubview(b)
        }
        pointerButton = makeButton(symbolIcon("macwindow.and.cursorarrow") ?? symbolIcon("cursorarrow"), "Release", key: "R", #selector(pointerTapped), tip: "Release the mouse to the app underneath; the measurements stay on screen (R, D or Esc)")
        row.addArrangedSubview(pointerButton)
        row.addArrangedSubview(makeButton("arrow.uturn.backward", "Undo", key: "⌘Z", #selector(undo), tip: "Undo last point or measurement (⌘Z)"))
        row.addArrangedSubview(makeButton("doc.on.clipboard", "Copy", key: "⌘C", #selector(copyResults), tip: "Copy all values as text (⌘C while drawing)"))
        hideButton = makeButton("eye.slash", "Hide", key: "H", #selector(toggleHidden), tip: "Hide or show the measurements without deleting them (H)")
        row.addArrangedSubview(hideButton)
        row.addArrangedSubview(makeButton("textformat.size", "Text", key: "⌘+ ⌘−", #selector(textSizeTapped(_:)), tip: "Make the measurement labels larger or smaller (⌘+ / ⌘− while drawing, ⌘0 resets)"))
        row.addArrangedSubview(makeButton("trash", "Clear", #selector(clearAll), tip: "Remove all measurements (⌘Z restores)"))
        row.addArrangedSubview(separator())
        row.addArrangedSubview(makeButton("xmark.circle", "Quit", #selector(quit), tip: "Quit Cobbler"))

        hint = NSTextField(labelWithString: ""); hint.font = .systemFont(ofSize: 11); hint.textColor = NSColor.white.withAlphaComponent(0.75)
        hint.alignment = .center; hint.lineBreakMode = .byTruncatingTail; hint.translatesAutoresizingMaskIntoConstraints = false
        hint.maximumNumberOfLines = 1

        let col = NSStackView(views: [row, hint]); col.orientation = .vertical; col.spacing = 4; col.alignment = .centerX; col.translatesAutoresizingMaskIntoConstraints = false
        fx.addSubview(col)
        NSLayoutConstraint.activate([
            col.topAnchor.constraint(equalTo: fx.topAnchor, constant: 20), col.bottomAnchor.constraint(equalTo: fx.bottomAnchor, constant: -8),
            col.leadingAnchor.constraint(equalTo: fx.leadingAnchor, constant: 10), col.trailingAnchor.constraint(equalTo: fx.trailingAnchor, constant: -10),
            hint.widthAnchor.constraint(equalTo: row.widthAnchor),
        ])
        fx.layoutSubtreeIfNeeded()
        let size = fx.fittingSize
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        p.setFrame(NSRect(x: screen.midX - size.width / 2, y: screen.minY + 48, width: size.width, height: size.height), display: true)
        palette = p; p.orderFrontRegardless()
        updatePaletteState()
    }
    func updatePaletteState() {
        for (t, b) in toolButtons { style(b, title: t.name, active: tool == t) }
        style(pointerButton, title: "Release", active: tool == nil && !hidden)
        hideButton.image = symbolIcon(hidden ? "eye" : "eye.slash")
        style(hideButton, title: hidden ? "Show" : "Hide", active: hidden)
    }

    // Status bar item
    func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "angle", accessibilityDescription: "Cobbler")
        let m = NSMenu()
        m.addItem(withTitle: "Show / Hide Palette", action: #selector(togglePalette), keyEquivalent: "")
        m.addItem(.separator())
        for t in Tool.allCases { let i = m.addItem(withTitle: "\(t.name) tool", action: #selector(menuTool(_:)), keyEquivalent: ""); i.tag = t.rawValue }
        m.addItem(.separator())
        m.addItem(withTitle: "Copy Results", action: #selector(copyResults), keyEquivalent: "")
        m.addItem(withTitle: "Hide / Show Measurements", action: #selector(toggleHidden), keyEquivalent: "")
        m.addItem(withTitle: "Clear All", action: #selector(clearAll), keyEquivalent: "")
        m.addItem(.separator())
        m.addItem(withTitle: "Larger Labels", action: #selector(labelsLarger), keyEquivalent: "")
        m.addItem(withTitle: "Smaller Labels", action: #selector(labelsSmaller), keyEquivalent: "")
        m.addItem(withTitle: "Default Label Size", action: #selector(labelsReset), keyEquivalent: "")
        m.addItem(.separator())
        m.addItem(withTitle: "Quit Cobbler", action: #selector(quit), keyEquivalent: "q")
        for i in m.items { i.target = self }
        statusItem.menu = m
    }
    @objc func menuTool(_ sender: NSMenuItem) { tool = Tool(rawValue: sender.tag) }
}

// MARK: - Self-test (offscreen render, no screen access needed): --selftest <out.png>

func selfTest(_ out: String) {
    let v = OverlayView(frame: NSRect(x: 0, y: 0, width: 1100, height: 800))
    v.appearance = NSAppearance(named: .darkAqua)
    func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    func d(_ a: CGFloat) -> CGFloat { a * .pi / 180 }
    // Cobb: upper endplate tilted +10°, lower −25° → 35°
    let c1 = [P(300 - 120 * cos(d(10)), 650 - 120 * sin(d(10))), P(300 + 120 * cos(d(10)), 650 + 120 * sin(d(10))),
              P(300 - 120 * cos(d(-25)), 350 - 120 * sin(d(-25))), P(300 + 120 * cos(d(-25)), 350 + 120 * sin(d(-25)))]
    // Pelvic (y-up): post (650,400), ant (750,350) → SS 26.6; hip = M + (60,−120) → PT 26.6, PI 53.1
    let pel = [P(700 + 60, 375 - 120), P(650, 400), P(750, 350)]
    let items: [(Tool, [CGPoint])] = [
        (.cobb, c1), (.angle, [P(80, 120), P(80, 220), P(180, 220)]), (.angle, [P(600, 650), P(700, 650), P(800, 750)]),
        (.slope, [P(850, 120), P(850 + 100 * cos(d(30)), 120 + 100 * sin(d(30)))]), (.pelvic, pel),
    ]
    var id = 0
    for (t, pts) in items { id += 1; v.measurements.append(Measurement(id: id, tool: t, pts: pts, label: "\(t.name) \(id)", color: PALETTE[id % PALETTE.count])) }
    v.measurements[0].labelOffsets[0] = CGPoint(x: -160, y: 60)   // exercise a dragged label + leader
    v.measurements[0].label = "LL"; v.measurements[0].named = true  // exercise a renamed measurement
    v.drawing = true
    id += 1; v.measurements.append(Measurement(id: id, tool: .l1pa, pts: [P(760, 255), P(700, 700), P(700, 375)], label: "L1PA \(id)", color: PALETTE[id % PALETTE.count]))
    id += 1; v.measurements.append(Measurement(id: id, tool: .t4pa, pts: [P(300, 100), P(300, 700), P(400, 300)], label: "T4PA \(id)", color: PALETTE[id % PALETTE.count]))
    id += 1; v.measurements.append(Measurement(id: id, tool: .calibrate, pts: [P(500, 60), P(700, 60)], label: "Calibration", color: .white, mm: 100))
    PX_PER_MM = 200 / 100   // what Controller.recalibrate() derives from the measurement above
    id += 1; v.measurements.append(Measurement(id: id, tool: .distance, pts: [P(950, 450), P(1010, 530)], label: "Length \(id)", color: PALETTE[id % PALETTE.count]))
    id += 1; v.measurements.append(Measurement(id: id, tool: .sva, pts: [P(1000, 760), P(1060, 560)], label: "SVA \(id)", color: PALETTE[id % PALETTE.count]))
    for m in v.measurements { print(describe(m, in: v.measurements)) }
    print("expected: Cobb 35.0°, Angle 90.0°, Angle 135.0°, Slope 30.0°, Pelvic PI 53.1° PT 26.6° SS 26.6° ideal L1PA target 5.6°, L1PA 18.9° mismatch +13.3°, T4PA 26.6° T4–L1PA +7.7°, Calibration 100 mm = 200 px, Length 50.0 mm, SVA 30.0 mm plumb left of target, drop 100.0 mm")
    LABEL_SCALE = 1.0
    guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { print("no rep"); exit(1) }
    v.cacheDisplay(in: v.bounds, to: rep)
    let normal = v.labelRects.map { $0.rect.width }.reduce(0, +)
    v.labelRects.removeAll(); LABEL_SCALE = 1.5; v.cacheDisplay(in: v.bounds, to: rep); let big = v.labelRects.map { $0.rect.width }.reduce(0, +)
    v.labelRects.removeAll(); LABEL_SCALE = 1.0
    // render once more, into a fresh bitmap, with the loupe open over the Cobb's lower endplate (no screen image offscreen)
    v.pending = [P(80, 420)]; v.cursor = P(300 - 120 * cos(d(-25)) + 1, 350 - 120 * sin(d(-25)) - 1); v.magnifying = true
    let lrep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: lrep)
    v.magnifying = false; v.pending = []; v.cursor = nil
    func lineAlpha(_ r: NSBitmapImageRep) -> CGFloat {   // alpha of the Cobb upper endplate at its centre
        let sc = CGFloat(r.pixelsWide) / v.bounds.width; var best: CGFloat = 0
        for dy in -3...3 { if let c = r.colorAt(x: Int(300 * sc), y: Int((800 - 650) * sc) + dy) { best = max(best, c.alphaComponent) } }
        return best
    }
    print(String(format: "magnifier check: other measurements drawn at alpha %.2f while magnifying (1.00 normally: %.2f)", lineAlpha(lrep), lineAlpha(rep)))
    if let t = NSImage(size: v.bounds.size, flipped: false, drawingHandler: { r in NSColor(white: 0.25, alpha: 1).setFill(); r.fill(); lrep.draw(in: r); return true }).tiffRepresentation,
       let b = NSBitmapImageRep(data: t), let png = b.representation(using: .png, properties: [:]) {
        try? png.write(to: URL(fileURLWithPath: out.replacingOccurrences(of: ".png", with: "-loupe.png")))
    }
    print(String(format: "label scale check: total label width %.0f px at 100 %%, %.0f px at 150 %% (ratio %.2f)", normal, big, big / normal))
    // composite on a mid-gray "radiograph" background so the labels are visible in the PNG
    let img = NSImage(size: v.bounds.size); img.lockFocus()
    NSColor(white: 0.25, alpha: 1).setFill(); NSRect(origin: .zero, size: v.bounds.size).fill()
    NSImage(size: v.bounds.size, flipped: false) { r in rep.draw(in: r); return true }.draw(in: NSRect(origin: .zero, size: v.bounds.size))
    img.unlockFocus()
    guard let tiff = img.tiffRepresentation, let final = NSBitmapImageRep(data: tiff), let png = final.representation(using: .png, properties: [:]) else { exit(1) }
    try? png.write(to: URL(fileURLWithPath: out))
    print("wrote \(out)")
}


// MARK: - Icon preview (offscreen): --icons <out.png>  — the palette at 2x plus every Pelvic icon option

func tinted(_ img: NSImage, _ color: NSColor, scale: CGFloat) -> NSImage {
    let sz = NSSize(width: img.size.width * scale, height: img.size.height * scale)
    let out = NSImage(size: sz); out.lockFocus()
    NSGraphicsContext.current?.imageInterpolation = .high
    img.draw(in: NSRect(origin: .zero, size: sz)); color.set(); NSRect(origin: .zero, size: sz).fill(using: .sourceAtop)
    out.unlockFocus(); return out
}
func iconPreview(_ out: String) {
    if let ic = pelvicIcon(PELVIC_ICON) {   // the Pelvic icon alone, big, for close inspection
        let big = tinted(ic, .white, scale: 8)
        if let t = big.tiffRepresentation, let r = NSBitmapImageRep(data: t), let d = r.representation(using: .png, properties: [:]) {
            try? d.write(to: URL(fileURLWithPath: out + "-pelvic.png"))
        }
    }
    let c = Controller(); c.buildPalette()
    let fx = c.palette.contentView!
    fx.appearance = NSAppearance(named: .darkAqua)
    let W: CGFloat = max(fx.bounds.width * 2 + 40, 900), rowH: CGFloat = 150
    let H: CGFloat = fx.bounds.height * 2 + 60 + rowH * 2 + 40 + 130
    let img = NSImage(size: NSSize(width: W, height: H)); img.lockFocus()
    NSColor(white: 0.16, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    // palette (2x, as on a Retina display)
    if let rep = fx.bitmapImageRepForCachingDisplay(in: fx.bounds) {
        fx.cacheDisplay(in: fx.bounds, to: rep)
        let pr = NSRect(x: 20, y: H - 20 - fx.bounds.height * 2, width: fx.bounds.width * 2, height: fx.bounds.height * 2)
        NSColor(white: 0.1, alpha: 1).setFill(); NSBezierPath(roundedRect: pr, xRadius: 28, yRadius: 28).fill()
        NSGraphicsContext.current?.imageInterpolation = .high
        rep.draw(in: pr)
    }
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.white]
    // crisp vector render of every tool icon at 2x (Retina) and 4x
    NSGraphicsContext.current?.imageInterpolation = .high
    var ix: CGFloat = 20
    for t in Tool.allCases {
        guard let ic = t.icon else { continue }
        let i4 = tinted(ic, NSColor.white.withAlphaComponent(0.85), scale: 4), i2 = tinted(ic, NSColor.white.withAlphaComponent(0.85), scale: 2)
        i4.draw(at: NSPoint(x: ix, y: 20), from: .zero, operation: .sourceOver, fraction: 1)
        i2.draw(at: NSPoint(x: ix + i4.size.width + 8, y: 20), from: .zero, operation: .sourceOver, fraction: 1)
        ix += i4.size.width + i2.size.width + 40
    }
    let dim: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor(white: 0.6, alpha: 1)]
    NSAttributedString(string: "Pelvic icon options (shown at 1x, 2x and 6x)", attributes: attrs).draw(at: NSPoint(x: 20, y: H - fx.bounds.height * 2 - 60))
    let tint = NSColor.white.withAlphaComponent(0.85)
    for (i, style) in PelvicIconStyle.allCases.enumerated() {
        guard let ic = pelvicIcon(style) else { continue }
        let x = 20 + CGFloat(i % 2) * (W / 2), y = H - fx.bounds.height * 2 - 80 - rowH * CGFloat(i / 2 + 1)
        NSAttributedString(string: "\(["A", "B", "C", "D"][i]). \(style.name)", attributes: attrs).draw(at: NSPoint(x: x, y: y + rowH - 24))
        let big = tinted(ic, tint, scale: 6); big.draw(at: NSPoint(x: x, y: y), from: .zero, operation: .sourceOver, fraction: 1)
        let med = tinted(ic, tint, scale: 2); med.draw(at: NSPoint(x: x + big.size.width + 20, y: y + 60), from: .zero, operation: .sourceOver, fraction: 1)
        let small = tinted(ic, tint, scale: 1); small.draw(at: NSPoint(x: x + big.size.width + 20, y: y + 20), from: .zero, operation: .sourceOver, fraction: 1)
        NSAttributedString(string: "2x", attributes: dim).draw(at: NSPoint(x: x + big.size.width + 70, y: y + 70))
        NSAttributedString(string: "1x", attributes: dim).draw(at: NSPoint(x: x + big.size.width + 70, y: y + 20))
    }
    img.unlockFocus()
    guard let tiff = img.tiffRepresentation, let final = NSBitmapImageRep(data: tiff), let png = final.representation(using: .png, properties: [:]) else { exit(1) }
    try? png.write(to: URL(fileURLWithPath: out))
    print("wrote \(out)")
}

// MARK: - Entry

let app = NSApplication.shared
if let i = CommandLine.arguments.firstIndex(of: "--selftest"), i + 1 < CommandLine.arguments.count {
    selfTest(CommandLine.arguments[i + 1]); exit(0)
}
if let i = CommandLine.arguments.firstIndex(of: "--icons"), i + 1 < CommandLine.arguments.count {
    iconPreview(CommandLine.arguments[i + 1]); exit(0)
}
let controller = Controller()
app.delegate = controller
app.run()
