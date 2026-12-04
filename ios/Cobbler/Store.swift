// Cobbler for iPhone — app state: the X-ray, the measurements, the active tool, undo, calibration, label size.

import SwiftUI
import UIKit

@MainActor
final class Store: ObservableObject {
    @Published var image: UIImage? { didSet { imageVersion += 1 } }
    @Published private(set) var imageVersion = 0
    @Published var measurements: [Measurement] = [] { didSet { recalibrate() } }
    @Published var pending: [CGPoint] = []
    @Published var tool: Tool? = nil { didSet { pending = []; if tool != nil { hidden = false } } }
    @Published var selectedId: Int? = nil
    @Published var hidden = false { didSet { if hidden { tool = nil } } }
    @Published var labelScale: CGFloat = {
        let v = UserDefaults.standard.double(forKey: "labelScale"); return LABEL_SCALES.contains(CGFloat(v)) ? CGFloat(v) : 1.0
    }() { didSet { UserDefaults.standard.set(Double(labelScale), forKey: "labelScale") } }
    /// false (default): values live in the side list and the image carries only small numbered colour markers;
    /// true: the Mac-style value pills are drawn on the image. Exports always draw the pills.
    @Published var labelsOnImage = UserDefaults.standard.bool(forKey: "labelsOnImage") { didSet { UserDefaults.standard.set(labelsOnImage, forKey: "labelsOnImage") } }
    @Published var flashMessage: String? = nil
    /// Set when the user taps a label (or chooses Rename): the UI shows a rename prompt for this measurement.
    @Published var renameTarget: Measurement? = nil
    /// Set when the second Calibrate point lands: the UI asks for the marker's real length in mm.
    @Published var calibrationPending: [CGPoint]? = nil
    /// Bumps whenever the canvas needs a redraw for a reason SwiftUI would not otherwise notice.
    @Published var redrawTick = 0

    /// View points per image pixel when the image fits the screen; set by the canvas, used to scale exports.
    var fitScale: CGFloat = 1

    private(set) var undoStack: [[Measurement]] = []
    private var idCounter = 0, total = 0, counts: [Tool: Int] = [:]
    var previewColor: UIColor { PALETTE[total % PALETTE.count] }
    var canUndo: Bool { !undoStack.isEmpty || !pending.isEmpty }

    // MARK: image

    func load(_ img: UIImage, replacing: Bool = true) {
        let fixed = img.normalizedOrientation()
        if !measurements.isEmpty { snapshot() }
        measurements = []; pending = []; selectedId = nil; undoStack = []
        image = fixed
        hidden = false
        flash("Loaded \(Int(fixed.size.width))×\(Int(fixed.size.height)) px")
    }

    // MARK: measurements

    func snapshot() { undoStack.append(measurements); if undoStack.count > 50 { undoStack.removeFirst() } }

    /// Adds a point of the measurement in progress; completes it when the tool has enough points.
    func place(_ p: CGPoint) {
        guard let tool = tool, tool.isMeasure else { return }
        pending.append(p)
        if pending.count >= tool.points { finalize(tool: tool, pts: pending) }
    }
    func finalize(tool: Tool, pts: [CGPoint]) {
        if tool == .calibrate { pending = []; calibrationPending = pts; return }
        snapshot()
        idCounter += 1; total += 1; counts[tool, default: 0] += 1
        let m = Measurement(id: idCounter, tool: tool, pts: pts, label: "\(tool.name) \(counts[tool]!)", color: PALETTE[(total - 1) % PALETTE.count])
        measurements.append(m); pending = []; selectedId = m.id
    }
    /// Completes a calibration with the marker length the user entered (nil or ≤ 0 discards it).
    func applyCalibration(mm: CGFloat?) {
        guard let pts = calibrationPending else { return }
        calibrationPending = nil
        guard let mm = mm, mm > 0 else { flash("No length entered; calibration discarded"); return }
        snapshot()
        measurements.removeAll { $0.tool == .calibrate }
        idCounter += 1
        let m = Measurement(id: idCounter, tool: .calibrate, pts: pts, label: "Calibration", color: .white, mm: mm)
        measurements.append(m); selectedId = m.id
        flash(String(format: "Calibrated: %.2f px/mm", PX_PER_MM ?? 0))
    }
    func recalibrate() {
        let cal = measurements.filter { $0.tool == .calibrate && $0.mm != nil && $0.pts.count == 2 }.max { $0.id < $1.id }
        let newValue = cal.flatMap { c in c.mm.map { dist(c.pts[0], c.pts[1]) / $0 } }
        if newValue != PX_PER_MM { PX_PER_MM = newValue }
    }
    func rename(id: Int, to name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, let i = measurements.firstIndex(where: { $0.id == id }) else { return }
        snapshot(); measurements[i].label = n; measurements[i].named = true
    }
    func resetLabel(id: Int, idx: Int) {
        guard let i = measurements.firstIndex(where: { $0.id == id }) else { return }
        snapshot(); measurements[i].labelOffsets[idx] = nil
    }
    func deleteSelected() {
        guard let id = selectedId else { return }
        snapshot(); measurements.removeAll { $0.id == id }; selectedId = nil
    }
    func undo() {
        if !pending.isEmpty { pending.removeLast(); return }
        if let s = undoStack.popLast() { measurements = s; selectedId = nil }
    }
    func clearAll() {
        if !measurements.isEmpty { snapshot() }
        measurements = []; pending = []; selectedId = nil
    }
    /// 1-based position of a measurement in the list (and on its marker).
    func number(of id: Int) -> Int { (measurements.firstIndex { $0.id == id } ?? 0) + 1 }
    func resultsText() -> String {
        let all = measurements.sorted { $0.id < $1.id }
        return all.map { describe($0, in: all) }.joined(separator: "\n")
    }
    func copyResults() {
        guard !measurements.isEmpty else { flash("Nothing to copy yet"); return }
        UIPasteboard.general.string = resultsText()
        flash("Copied \(measurements.count) measurement\(measurements.count == 1 ? "" : "s")")
    }
    func labelSize(step: Int) {
        let i = LABEL_SCALES.firstIndex(of: labelScale) ?? 2
        labelScale = step == 0 ? 1.0 : LABEL_SCALES[max(0, min(LABEL_SCALES.count - 1, i + step))]
        flash("Label text \(Int((labelScale * 100).rounded())) %" + (labelScale == LABEL_SCALES.last! ? " (largest)" : labelScale == LABEL_SCALES.first! ? " (smallest)" : ""))
    }

    // MARK: hint line

    private var flashTask: Task<Void, Never>?
    func flash(_ s: String) {
        flashMessage = s
        flashTask?.cancel()
        flashTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if !Task.isCancelled { self?.flashMessage = nil }
        }
    }
    var hint: String {
        if let f = flashMessage { return f }
        if image == nil { return "Open an X-ray to start measuring." }
        if hidden { return "Measurements hidden · tap Show to bring them back" }
        if let t = tool {
            if t.isMeasure {
                let h = t.hints[min(pending.count, t.points - 1)]
                return pending.isEmpty && !measurements.isEmpty ? h + " · a quick tap on an existing point reuses it" : h
            }
            return t.hints[0]
        }
        let n = measurements.count
        let cal = PX_PER_MM.map { String(format: " · calibrated %.2f px/mm", $0) } ?? ""
        return (n == 0 ? "Choose a tool, then tap points on the X-ray. Pinch to zoom, drag with two fingers to pan."
                       : "\(n) measurement\(n == 1 ? "" : "s"). Move drags points or labels; tap a label to rename it (e.g. LL, L4–S1).") + cal
    }
}

extension UIImage {
    /// Redraws a camera/photo image so its pixel data is upright: measurements are stored in these pixel coordinates.
    func normalizedOrientation() -> UIImage {
        if imageOrientation == .up, scale == 1 { return self }
        let fmt = UIGraphicsImageRendererFormat.default(); fmt.scale = 1; fmt.opaque = false
        return UIGraphicsImageRenderer(size: size, format: fmt).image { _ in draw(in: CGRect(origin: .zero, size: size)) }
    }
}
