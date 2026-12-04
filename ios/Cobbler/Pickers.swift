// Cobbler for iPhone — UIKit bridges: camera, share sheet, image loading, annotated export.

import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController(); p.sourceType = .camera; p.delegate = context.coordinator; return p
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coord { Coord(self) }
    final class Coord: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ p: CameraPicker) { parent = p }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { parent.onImage(img) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]
    /// Called when the share sheet closes itself (X, or after an activity): the SwiftUI sheet must be torn down too.
    var onDone: () -> Void = {}
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        vc.completionWithItemsHandler = { _, _, _, _ in onDone() }
        return vc
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

/// Wraps an export so `.sheet(item:)` can present it.
struct ShareImage: Identifiable { let id = UUID(); let image: UIImage; let text: String }

enum ImageLoading {
    /// Longest side kept at or below this many pixels: enough for any X-ray screenshot, and keeps zooming smooth.
    static let maxSide: CGFloat = 4096

    static func image(from data: Data) -> UIImage? {
        guard let img = UIImage(data: data) else { return nil }
        return downsampled(img)
    }
    static func image(from url: URL) -> UIImage? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return image(from: data)
    }
    static func downsampled(_ img: UIImage) -> UIImage {
        let w = img.size.width * img.scale, h = img.size.height * img.scale
        let longest = max(w, h)
        let up = img.normalizedOrientation()
        guard longest > maxSide else { return up }
        let f = maxSide / longest
        let size = CGSize(width: (w * f).rounded(), height: (h * f).rounded())
        let fmt = UIGraphicsImageRendererFormat.default(); fmt.scale = 1
        return UIGraphicsImageRenderer(size: size, format: fmt).image { _ in up.draw(in: CGRect(origin: .zero, size: size)) }
    }
}

enum Export {
    /// The X-ray with the measurements burnt in, at the image's own resolution. Line widths and text are scaled so
    /// the result looks like the screen did at fit-to-screen zoom.
    @MainActor static func annotatedImage(_ store: Store) -> UIImage? {
        guard let img = store.image else { return nil }
        let fmt = UIGraphicsImageRendererFormat.default(); fmt.scale = 1; fmt.opaque = true
        return UIGraphicsImageRenderer(size: img.size, format: fmt).image { _ in
            img.draw(at: .zero)
            guard !store.hidden else { return }
            var r = Renderer(map: { $0 }, bounds: CGRect(origin: .zero, size: img.size))
            r.lineScale = max(1, 1 / max(store.fitScale, 0.01))
            r.scale = 1
            r.labelScale = store.labelScale
            r.allMeasurements = store.measurements
            r.drawAll(store.measurements, pending: [], pendingTool: nil, cursor: nil, previewColor: .white)
        }
    }
}
