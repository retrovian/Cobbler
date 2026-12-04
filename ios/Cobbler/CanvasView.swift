// Cobbler for iPhone — the measuring canvas: the X-ray with pinch-zoom and pan, touch placement with a loupe,
// point and label dragging. Measurements live in image pixels, so they follow the zoom.

import SwiftUI
import UIKit

struct CanvasView: UIViewRepresentable {
    @ObservedObject var store: Store
    func makeUIView(context: Context) -> MeasureView { MeasureView(store: store) }
    func updateUIView(_ v: MeasureView, context: Context) { v.syncImage(); v.setNeedsDisplay() }
}

final class MeasureView: UIView, UIGestureRecognizerDelegate {
    unowned let store: Store
    /// View points per image pixel, and the view position of the image origin.
    private(set) var scale: CGFloat = 1
    private(set) var offset: CGPoint = .zero
    private(set) var fitScale: CGFloat = 1
    private var imageVersion = -1
    private var lastBounds: CGRect = .zero

    static let handleHitRadius: CGFloat = 22
    static let loupeRadius: CGFloat = 78, loupeZoom: CGFloat = 3, loupeGap: CGFloat = 36

    init(store: Store) {
        self.store = store
        super.init(frame: .zero)
        backgroundColor = UIColor(red: 0.05, green: 0.06, blue: 0.09, alpha: 1)
        isMultipleTouchEnabled = true
        contentMode = .redraw
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:))); pinch.delegate = self; addGestureRecognizer(pinch)
        let pan2 = UIPanGestureRecognizer(target: self, action: #selector(panned(_:))); pan2.minimumNumberOfTouches = 2; pan2.maximumNumberOfTouches = 2; pan2.delegate = self; addGestureRecognizer(pan2)
        let pan1 = UIPanGestureRecognizer(target: self, action: #selector(panned(_:))); pan1.minimumNumberOfTouches = 1; pan1.maximumNumberOfTouches = 1; pan1.delegate = self; addGestureRecognizer(pan1)
        self.pan1 = pan1
        let dbl = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(_:))); dbl.numberOfTapsRequired = 2; dbl.numberOfTouchesRequired = 2; dbl.delegate = self; addGestureRecognizer(dbl)
    }
    required init?(coder: NSCoder) { fatalError() }
    private weak var pan1: UIPanGestureRecognizer?

    // MARK: image & transform

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds != lastBounds { lastBounds = bounds; fit() }
    }
    func syncImage() {
        if store.imageVersion != imageVersion { imageVersion = store.imageVersion; fit() }
    }
    /// The part of the view not covered by the top bar and the palette: the image is fitted into it.
    var fitArea: CGRect {
        bounds.inset(by: UIEdgeInsets(top: safeAreaInsets.top + MeasureView.topBarHeight, left: 6,
                                      bottom: safeAreaInsets.bottom + MeasureView.bottomBarHeight, right: 6))
    }
    static var topBarHeight: CGFloat = 56, bottomBarHeight: CGFloat = 168
    override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); fit() }
    func fit() {
        guard let img = store.image, bounds.width > 0, bounds.height > 0 else { return }
        let a = fitArea
        guard a.width > 40, a.height > 40 else { return }
        let s = min(a.width / img.size.width, a.height / img.size.height)
        scale = s; fitScale = s; store.fitScale = s
        offset = CGPoint(x: a.midX - img.size.width * s / 2, y: a.midY - img.size.height * s / 2)
        setNeedsDisplay()
    }
    func toView(_ p: CGPoint) -> CGPoint { p * scale + offset }
    func toImage(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - offset.x) / scale, y: (p.y - offset.y) / scale) }
    private func clampOffset() {
        guard let img = store.image else { return }
        let w = img.size.width * scale, h = img.size.height * scale
        let a = fitArea
        // the image centre stays inside the fit area, so part of it is always visible
        offset.x = clamp(offset.x, a.minX - w / 2, a.maxX - w / 2)
        offset.y = clamp(offset.y, a.minY - h / 2, a.maxY - h / 2)
    }
    private func zoom(to newScale: CGFloat, around c: CGPoint) {
        let ip = toImage(c)
        scale = clamp(newScale, fitScale * 0.5, fitScale * 40)
        offset = c - ip * scale
        clampOffset(); setNeedsDisplay()
    }

    // MARK: gestures (zoom & pan)

    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        guard store.image != nil else { return }
        if g.state == .began { cancelPress(); labelDrag = nil }
        if g.state == .changed { zoom(to: scale * g.scale, around: g.location(in: self)); g.scale = 1 }
        if g.state == .ended || g.state == .cancelled, scale < fitScale {
            // zoomed out past the fitted size: settle back to fit
            UIView.animate(withDuration: 0.2) { self.fit() }
        }
    }
    @objc private func panned(_ g: UIPanGestureRecognizer) {
        guard store.image != nil else { return }
        if g.state == .began, g.numberOfTouches >= 2 { cancelPress(); labelDrag = nil }
        if g.state == .changed {
            let t = g.translation(in: self); offset = offset + t; g.setTranslation(.zero, in: self)
            clampOffset(); setNeedsDisplay()
        }
    }
    @objc private func doubleTapped(_ g: UITapGestureRecognizer) {
        // two-finger double tap: fit the image again, or zoom to 3x if already fitted
        guard store.image != nil else { return }
        if abs(scale - fitScale) < 1e-3 { zoom(to: fitScale * 3, around: g.location(in: self)) } else { fit() }
    }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        !(g === pan1 || other === pan1)
    }
    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard g === pan1 else { return true }
        // one-finger panning only while browsing (no tool), or with Move on empty space
        let p = g.location(in: self)
        if store.tool == nil { return true }
        if store.tool == .select { return hitHandle(p) == nil && hitLabel(p) == nil }
        return false
    }

    // MARK: touches (placing, dragging, loupe)

    private struct Press { var start: CGPoint; var handle: (id: Int, idx: Int)?; var moved = false; var snapshotTaken = false; let began = CACurrentMediaTime() }
    /// A press on an existing point that is held at least this long without moving places a new point exactly there
    /// (shared landmarks such as the femoral head centre); a quick tap only selects it, a drag moves it.
    static let reuseHold: TimeInterval = 0.35
    private var press: Press?
    private var labelDrag: (id: Int, idx: Int, startOffset: CGPoint, startTouch: CGPoint, moved: Bool)?
    private var activeTouch: UITouch?
    /// Image point under the finger while placing or dragging a point.
    private var cursor: CGPoint?
    private var magnifying = false
    private var labelRects: [(id: Int, idx: Int, rect: CGRect)] = []
    private let haptic = UIImpactFeedbackGenerator(style: .light)
    /// Debug aid (launch argument -lingerLoupe): keeps the loupe on screen for a moment after the finger lifts,
    /// so it can be screenshotted in the Simulator.
    private static let lingerLoupe = ProcessInfo.processInfo.arguments.contains("-lingerLoupe")

    private var placing: Bool { (store.tool?.isMeasure ?? false) && !store.pending.isEmpty }
    func hitHandle(_ p: CGPoint) -> (id: Int, idx: Int)? {
        var best: (id: Int, idx: Int, d: CGFloat)?
        for m in store.measurements.reversed() {
            for (i, q) in m.pts.enumerated() {
                let d = dist(p, toView(q))
                if d <= MeasureView.handleHitRadius, best == nil || d < best!.d { best = (m.id, i, d) }
            }
        }
        return best.map { ($0.id, $0.idx) }
    }
    func hitLabel(_ p: CGPoint) -> (id: Int, idx: Int)? {
        for l in labelRects.reversed() where l.rect.insetBy(dx: -6, dy: -6).contains(p) { return (l.id, l.idx) }
        return nil
    }
    private func cancelPress() {
        press = nil; activeTouch = nil; cursor = nil
        if magnifying { magnifying = false }
        setNeedsDisplay()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard store.image != nil, !store.hidden else { return }
        if (event?.allTouches?.count ?? 1) > 1 { cancelPress(); labelDrag = nil; return }
        guard let t = touches.first else { return }
        let p = t.location(in: self)
        let tool = store.tool
        if placing {
            activeTouch = t; press = Press(start: p, handle: nil); cursor = toImage(p); magnifying = true
        } else if tool != nil, let h = hitHandle(p), let m = store.measurements.first(where: { $0.id == h.id }) {
            activeTouch = t; press = Press(start: p, handle: h); cursor = m.pts[h.idx]; magnifying = true
            store.selectedId = h.id
        } else if tool != nil, let l = hitLabel(p) {
            activeTouch = t
            let m = store.measurements.first(where: { $0.id == l.id })
            labelDrag = (l.id, l.idx, m?.labelOffsets[l.idx] ?? .zero, p, false)
            store.selectedId = l.id
        } else if let tool = tool, tool.isMeasure {
            activeTouch = t; press = Press(start: p, handle: nil); cursor = toImage(p); magnifying = true
        }
        haptic.prepare()
        setNeedsDisplay()
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = activeTouch, touches.contains(t) else { return }
        let p = t.location(in: self)
        if var pr = press {
            if dist(p, pr.start) > 3 { pr.moved = true }
            if let h = pr.handle, let i = store.measurements.firstIndex(where: { $0.id == h.id }) {
                if !pr.snapshotTaken { store.snapshot(); pr.snapshotTaken = true }
                // the point follows the finger's movement (not its absolute position), so it is not covered by the fingertip
                let delta = (p - pr.start) * (1 / scale)
                let base = store.undoStack.last?.first(where: { $0.id == h.id })?.pts[h.idx] ?? store.measurements[i].pts[h.idx]
                store.measurements[i].pts[h.idx] = base + delta
                cursor = store.measurements[i].pts[h.idx]
            } else {
                cursor = toImage(p)
            }
            press = pr
        }
        if var ld = labelDrag, let i = store.measurements.firstIndex(where: { $0.id == ld.id }) {
            if dist(p, ld.startTouch) > 3 {
                if !ld.moved { store.snapshot() }
                ld.moved = true
                store.measurements[i].labelOffsets[ld.idx] = ld.startOffset + (p - ld.startTouch)
            }
            labelDrag = ld
        }
        setNeedsDisplay()
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = activeTouch, touches.contains(t) else { return }
        let p = t.location(in: self)
        if let pr = press {
            if pr.handle == nil {
                var ip = toImage(p)
                // a quick tap on an existing point mid-measurement reuses its exact location (shared landmarks)
                if !pr.moved, placing, let h = hitHandle(p), let m = store.measurements.first(where: { $0.id == h.id }) { ip = m.pts[h.idx] }
                if let img = store.image { ip.x = clamp(ip.x, 0, img.size.width); ip.y = clamp(ip.y, 0, img.size.height) }
                store.place(ip)
                haptic.impactOccurred()
            } else if let h = pr.handle, !pr.moved, CACurrentMediaTime() - pr.began >= MeasureView.reuseHold,
                      store.tool?.isMeasure == true, let m = store.measurements.first(where: { $0.id == h.id }) {
                store.place(m.pts[h.idx])          // held on an existing point: start the new measurement exactly there
                haptic.impactOccurred()
            }
            if MeasureView.lingerLoupe {
                press = nil; activeTouch = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in if self?.press == nil { self?.cancelPress() } }
            } else {
                cancelPress()
            }
        }
        if let ld = labelDrag {
            if !ld.moved, let m = store.measurements.first(where: { $0.id == ld.id }) { store.renameTarget = m }
            labelDrag = nil
        }
        activeTouch = nil
        setNeedsDisplay()
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        cancelPress(); labelDrag = nil
    }

    // MARK: drawing

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), let img = store.image else { return }
        ctx.interpolationQuality = .high
        img.draw(in: CGRect(origin: offset, size: CGSize(width: img.size.width * scale, height: img.size.height * scale)))
        guard !store.hidden else { labelRects = []; return }

        var r = Renderer(map: { [unowned self] in self.toView($0) }, bounds: bounds)
        r.scale = scale; r.labelScale = store.labelScale; r.selectedId = store.selectedId
        r.allMeasurements = store.measurements; r.faint = magnifying; r.compact = !store.labelsOnImage
        if magnifying { ctx.saveGState(); ctx.setAlpha(0.35); ctx.beginTransparencyLayer(auxiliaryInfo: nil) }
        r.drawAll(store.measurements, pending: [], pendingTool: nil, cursor: nil, previewColor: store.previewColor)
        if magnifying { ctx.endTransparencyLayer(); ctx.restoreGState() }
        labelRects = r.labelRects

        if !store.pending.isEmpty, let tool = store.tool {
            var rp = Renderer(map: { [unowned self] in self.toView($0) }, bounds: bounds)
            rp.scale = scale; rp.labelScale = store.labelScale; rp.allMeasurements = store.measurements
            rp.drawAll([], pending: store.pending, pendingTool: tool, cursor: cursor, previewColor: store.previewColor)
        }
        if magnifying, let cu = cursor { drawLoupe(ctx, at: cu) }
    }

    /// Circular magnifier above the finger: the image at 3x around the point that will be placed, nearby points as
    /// thin rings, the measurement in progress, and a crosshair at the exact point.
    private func drawLoupe(_ ctx: CGContext, at cu: CGPoint) {
        guard let img = store.image else { return }
        let R = MeasureView.loupeRadius, Z = max(scale * MeasureView.loupeZoom, 1)   // 3x the screen, at least 1 pt per image px
        let fv = toView(cu)
        var centre = CGPoint(x: fv.x, y: fv.y - R - MeasureView.loupeGap)
        if centre.y - R < safeAreaInsets.top + MeasureView.topBarHeight { centre.y = fv.y + R + MeasureView.loupeGap }
        centre.x = clamp(centre.x, R + 4, bounds.width - R - 4)
        func lm(_ q: CGPoint) -> CGPoint { centre + (q - cu) * Z }
        let color = press?.handle.flatMap { h in store.measurements.first(where: { $0.id == h.id })?.color } ?? store.previewColor
        let rect = CGRect(x: centre.x - R, y: centre.y - R, width: 2 * R, height: 2 * R)

        ctx.saveGState()
        ctx.addEllipse(in: rect); ctx.clip()
        UIColor(white: 0.08, alpha: 1).setFill(); ctx.fill(rect)
        ctx.interpolationQuality = .high
        img.draw(in: CGRect(origin: lm(.zero), size: CGSize(width: img.size.width * Z, height: img.size.height * Z)))
        var r = Renderer(map: lm, bounds: rect.insetBy(dx: -400, dy: -400))
        r.scale = Z; r.labelScale = store.labelScale; r.allMeasurements = store.measurements
        for m in store.measurements {
            for (i, q) in m.pts.enumerated() where dist(q, cu) * Z < R + 10 {
                if let h = press?.handle, h.id == m.id, h.idx == i { continue }
                r.ringOut(lm(q), 5, m.color.withAlphaComponent(0.9), 1)
            }
        }
        if !store.pending.isEmpty, let tool = store.tool {
            var pts = store.pending
            pts.append(cu)
            // thin preview of the measurement in progress inside the loupe (lines only: labels would be enormous)
            for i in 1..<pts.count { r.strokeOut(lm(pts[i - 1]), lm(pts[i]), color, 1) }
            if tool == .cobb, pts.count >= 2 { let (a, b) = extended(pts[0], pts[1], 0.35); r.strokeOut(lm(a), lm(b), color, 1) }
            for q in store.pending { r.handleOut(lm(q), color, sel: true, hov: false) }
        }
        ctx.restoreGState()
        // crosshair with an open centre, then the exact point
        let g: CGFloat = 7, l: CGFloat = 22
        for (a, b) in [(CGPoint(x: centre.x - l, y: centre.y), CGPoint(x: centre.x - g, y: centre.y)), (CGPoint(x: centre.x + g, y: centre.y), CGPoint(x: centre.x + l, y: centre.y)),
                       (CGPoint(x: centre.x, y: centre.y - l), CGPoint(x: centre.x, y: centre.y - g)), (CGPoint(x: centre.x, y: centre.y + g), CGPoint(x: centre.x, y: centre.y + l))] {
            r.strokeOut(a, b, color, 1.2)
        }
        color.setFill(); ctx.fillEllipse(in: CGRect(x: centre.x - 1.5, y: centre.y - 1.5, width: 3, height: 3))
        ctx.setLineWidth(3); UIColor.black.withAlphaComponent(0.5).setStroke(); ctx.strokeEllipse(in: rect)
        ctx.setLineWidth(1.5); color.setStroke(); ctx.strokeEllipse(in: rect)
        // small marker at the finger itself so the eye connects the two
        ctx.setLineWidth(1); color.withAlphaComponent(0.8).setStroke(); ctx.strokeEllipse(in: CGRect(x: fv.x - 10, y: fv.y - 10, width: 20, height: 20))
    }
}
