// Cobbler for iPhone — main screen: the canvas, the tool palette and the action row, and the import/share flows.

import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var store: Store
    @State private var showPhotos = false
    @State private var photoItem: PhotosPickerItem?
    @State private var showFiles = false
    @State private var showCamera = false
    @State private var showAbout = false
    @State private var share: ShareImage?
    @State private var renameText = ""
    @State private var calibrationText = ""
    @State private var confirmClear = false
    @State private var listCollapsed = false

    private let bg = Color(red: 0.05, green: 0.06, blue: 0.09)
    private var cameraAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        ZStack {
            bg.ignoresSafeArea()
            if store.image == nil { emptyState } else { CanvasView(store: store).ignoresSafeArea() }
            VStack(spacing: 0) {
                topBar
                if store.image != nil, !store.hidden, !store.labelsOnImage, !store.measurements.isEmpty {
                    resultsList.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                } else {
                    Spacer(minLength: 0)
                }
                bottomBar
            }
        }
        .photosPicker(isPresented: $showPhotos, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item = item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = ImageLoading.image(from: data) { store.load(img) }
                else { store.flash("Could not read that photo") }
                photoItem = nil
            }
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image]) { result in
            if case .success(let url) = result { open(url) }
        }
        .onOpenURL { url in open(url) }
        .fullScreenCover(isPresented: $showCamera) { CameraPicker { img in store.load(ImageLoading.downsampled(img)) }.ignoresSafeArea() }
        .sheet(isPresented: $showAbout) { AboutView() }
        .sheet(item: $share) { s in ActivityView(items: [s.image], onDone: { share = nil }).presentationDetents([.medium, .large]) }
        .alert("Rename measurement", isPresented: Binding(get: { store.renameTarget != nil }, set: { if !$0 { store.renameTarget = nil } }), presenting: store.renameTarget) { m in
            TextField("Name", text: $renameText).autocorrectionDisabled()
            Button("Rename") { store.rename(id: m.id, to: renameText); store.renameTarget = nil }
            Button("Cancel", role: .cancel) { store.renameTarget = nil }
        } message: { _ in
            Text("Used on screen and in the copied results, e.g. LL, L4–S1, TK, C2–C7 SVA.")
        }
        .onChange(of: store.renameTarget?.id) { _, id in if id != nil { renameText = store.renameTarget?.label ?? "" } }
        .alert("Calibration", isPresented: Binding(get: { store.calibrationPending != nil }, set: { if !$0, store.calibrationPending != nil { store.applyCalibration(mm: nil) } })) {
            TextField("mm", text: $calibrationText).keyboardType(.decimalPad)
            Button("Apply") { store.applyCalibration(mm: CGFloat(Double(calibrationText.replacingOccurrences(of: ",", with: ".")) ?? 0)); calibrationText = "" }
            Button("Cancel", role: .cancel) { store.applyCalibration(mm: nil); calibrationText = "" }
        } message: {
            let px = store.calibrationPending.map { dist($0[0], $0[1]) } ?? 0
            Text(String(format: "The marked segment is %.0f image pixels long. Enter its real length in millimetres (for example 100 for a 10 cm marker, or 25 for a 25 mm ball).", px))
        }
        .confirmationDialog("Remove all measurements?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear all", role: .destructive) { store.clearAll() }
        } message: { Text("Undo brings them back.") }
    }

    // MARK: pieces

    private var emptyState: some View {
        VStack(spacing: 18) {
            IconArt().frame(width: 84, height: 84).clipShape(RoundedRectangle(cornerRadius: 19))
            Text("Cobbler").font(.largeTitle.bold())
            Text("Open an X-ray, then measure Cobb angles, pelvic parameters, L1PA / T4PA, lengths and SVA on it.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.horizontal, 32)
            VStack(spacing: 10) {
                bigButton("Photos", "photo.on.rectangle") { showPhotos = true }
                bigButton("Files", "folder") { showFiles = true }
                if cameraAvailable { bigButton("Camera", "camera") { showCamera = true } }
                bigButton("Paste image", "doc.on.clipboard") { paste() }
            }
            .padding(.top, 6)
            Text("Also: share an image to Cobbler from another app.").font(.footnote).foregroundStyle(.tertiary)
        }
        .padding(.bottom, 120)
    }
    private func bigButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).frame(maxWidth: 240).padding(.vertical, 10)
        }
        .buttonStyle(.borderedProminent).tint(Color.accentColor.opacity(0.85))
    }

    /// Colour-coded results, one row per measurement, numbered like the markers on the image. Tap a row to select
    /// it, tap the selected row to rename it; long-press for Rename / Delete. The header collapses it to dots only.
    private var resultsList: some View {
        let k = store.labelScale
        return VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.easeInOut(duration: 0.15)) { listCollapsed.toggle() } } label: {
                HStack(spacing: 4) {
                    if !listCollapsed { Text("Results").font(.system(size: 10 * k, weight: .semibold)).foregroundStyle(.white.opacity(0.6)) }
                    Image(systemName: listCollapsed ? "chevron.left" : "chevron.right").font(.system(size: 9 * k, weight: .bold)).foregroundStyle(.white.opacity(0.6))
                }
                .frame(maxWidth: .infinity, alignment: listCollapsed ? .center : .leading)
                .padding(.horizontal, 8).padding(.vertical, 5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(listCollapsed ? "Expand results" : "Collapse results")
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: listCollapsed ? 6 : 4) {
                    ForEach(store.measurements) { m in resultRow(m) }
                }
                .padding(.horizontal, listCollapsed ? 6 : 8).padding(.bottom, 8)
            }
        }
        .frame(width: listCollapsed ? 34 : min(160, 112 + 40 * k))
        .fixedSize(horizontal: false, vertical: true)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(.white.opacity(0.14), lineWidth: 0.5))
        .contentShape(Rectangle())
        .onTapGesture {}   // taps in the gaps stay in the list instead of reaching the canvas
        .padding(.trailing, 6).padding(.top, 6)
    }
    private func resultRow(_ m: Measurement) -> some View {
        let k = store.labelScale
        let selected = store.selectedId == m.id
        let color = Color(uiColor: m.color)
        let lines = listLines(m, in: store.measurements)
        return Button {
            if selected { store.renameTarget = m } else { store.selectedId = m.id }
        } label: {
            HStack(alignment: .top, spacing: 6) {
                ZStack {
                    Circle().fill(color).frame(width: 18 * k, height: 18 * k)
                    Circle().stroke(selected ? Color.white : .black.opacity(0.6), lineWidth: selected ? 2 : 1).frame(width: 18 * k, height: 18 * k)
                    Text("\(store.number(of: m.id))").font(.system(size: 10.5 * k, weight: .bold)).foregroundStyle(.black.opacity(0.85))
                }
                if !listCollapsed {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(m.label).font(.system(size: 10.5 * k, weight: .semibold)).foregroundStyle(color)
                        ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                            Text(line).font(.system(size: (i == 0 ? 13 : 10.5) * k, weight: i == 0 ? .semibold : .regular))
                                .foregroundStyle(i == 0 ? Color.white.opacity(0.95) : color.opacity(0.9))
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                }
            }
            .padding(.vertical, 3).padding(.horizontal, listCollapsed ? 0 : 5)
            .frame(maxWidth: listCollapsed ? nil : .infinity, alignment: .leading)
            .background(selected ? color.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { store.renameTarget = m } label: { Label("Rename", systemImage: "pencil") }
            Button { store.resetLabel(id: m.id, idx: 0) } label: { Label("Reset marker position", systemImage: "arrow.counterclockwise") }
            Button(role: .destructive) { store.selectedId = m.id; store.deleteSelected() } label: { Label("Delete", systemImage: "trash") }
        }
        .accessibilityLabel("\(m.label): " + lines.joined(separator: ", "))
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Menu {
                Button { showPhotos = true } label: { Label("Photos", systemImage: "photo.on.rectangle") }
                Button { showFiles = true } label: { Label("Files", systemImage: "folder") }
                if cameraAvailable { Button { showCamera = true } label: { Label("Camera", systemImage: "camera") } }
                Button { paste() } label: { Label("Paste image", systemImage: "doc.on.clipboard") }
            } label: {
                Label("Open", systemImage: "plus.rectangle.on.folder").labelStyle(.titleAndIcon)
            }
            .buttonStyle(.bordered).tint(.white.opacity(0.9))
            Spacer()
            Text("Cobbler").font(.headline).foregroundStyle(.white.opacity(0.85))
            Spacer()
            Button { exportImage() } label: { Image(systemName: "square.and.arrow.up") }
                .buttonStyle(.bordered).tint(.white.opacity(0.9)).disabled(store.image == nil)
                .accessibilityLabel("Share annotated image")
            Button { showAbout = true } label: { Image(systemName: "info.circle") }
                .buttonStyle(.bordered).tint(.white.opacity(0.9))
                .accessibilityLabel("About")
        }
        .padding(.horizontal, 12).padding(.top, 6)
    }

    private var bottomBar: some View {
        VStack(spacing: 6) {
            Text(store.hint)
                .font(.footnote).foregroundStyle(.white.opacity(0.8))
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity).padding(.horizontal, 10).padding(.top, 8)
                .animation(.none, value: store.hint)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(Tool.allCases) { t in
                        if t == .distance || t == .select { Divider().frame(height: 36).padding(.horizontal, 2) }
                        toolButton(t)
                    }
                    Divider().frame(height: 36).padding(.horizontal, 2)
                    paletteButton("Browse", symbol: "hand.draw", active: store.tool == nil && store.image != nil, help: "Browse: one finger pans, pinch zooms, nothing is placed") { store.tool = nil }
                }
                .padding(.horizontal, 8)
            }
            HStack(spacing: 2) {
                actionButton("Undo", "arrow.uturn.backward", enabled: store.canUndo) { store.undo() }
                actionButton("Delete", "minus.circle", enabled: store.selectedId != nil) { store.deleteSelected() }
                actionButton("Copy", "doc.on.clipboard", enabled: !store.measurements.isEmpty) { store.copyResults() }
                actionButton(store.hidden ? "Show" : "Hide", store.hidden ? "eye" : "eye.slash", enabled: !store.measurements.isEmpty, active: store.hidden) { store.hidden.toggle() }
                Menu {
                    Button { store.labelSize(step: 1) } label: { Label("Larger labels", systemImage: "plus") }
                    Button { store.labelSize(step: -1) } label: { Label("Smaller labels", systemImage: "minus") }
                    Button { store.labelSize(step: 0) } label: { Label("Default size", systemImage: "arrow.counterclockwise") }
                    Text("Current: \(Int((store.labelScale * 100).rounded())) %")
                    Divider()
                    Button { store.labelsOnImage = false } label: { Label("Values in side list", systemImage: store.labelsOnImage ? "list.bullet" : "checkmark") }
                    Button { store.labelsOnImage = true } label: { Label("Values on the image", systemImage: store.labelsOnImage ? "checkmark" : "tag") }
                } label: {
                    actionLabel("Text", "textformat.size", enabled: true, active: false)
                }
                .frame(maxWidth: .infinity)
                actionButton("Clear", "trash", enabled: !store.measurements.isEmpty) { confirmClear = true }
            }
            .padding(.horizontal, 6).padding(.bottom, 4)
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(.white.opacity(0.14), lineWidth: 0.5))
        .padding(.horizontal, 8).padding(.bottom, 4)
        .disabled(store.image == nil)
        .opacity(store.image == nil ? 0.45 : 1)
    }

    private func toolButton(_ t: Tool) -> some View {
        let active = store.tool == t
        return Button {
            store.tool = active ? nil : t
        } label: {
            VStack(spacing: 4) {
                ToolIcon(tool: t)
                Text(t.name).font(.system(size: 11, weight: active ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(width: 58, height: 52)
            .foregroundStyle(active ? Color.accentColor : .white.opacity(0.85))
            .background(active ? Color.accentColor.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t.name)
        .accessibilityHint(t.help)
    }
    private func paletteButton(_ title: String, symbol: String, active: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 18)).frame(width: 24, height: 22)
                Text(title).font(.system(size: 11, weight: active ? .semibold : .regular))
            }
            .frame(width: 58, height: 52)
            .foregroundStyle(active ? Color.accentColor : .white.opacity(0.85))
            .background(active ? Color.accentColor.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain).accessibilityLabel(title).accessibilityHint(help)
    }
    private func actionLabel(_ title: String, _ symbol: String, enabled: Bool, active: Bool) -> some View {
        VStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 17)).frame(height: 20)
            Text(title).font(.system(size: 10.5, weight: active ? .semibold : .regular))
        }
        .frame(maxWidth: .infinity).frame(height: 46)
        .foregroundStyle(active ? Color.accentColor : .white.opacity(enabled ? 0.85 : 0.35))
        .background(active ? Color.accentColor.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 8))
    }
    private func actionButton(_ title: String, _ symbol: String, enabled: Bool, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { actionLabel(title, symbol, enabled: enabled, active: active) }
            .buttonStyle(.plain).disabled(!enabled).accessibilityLabel(title)
    }

    // MARK: actions

    private func open(_ url: URL) {
        if let img = ImageLoading.image(from: url) { store.load(img) } else { store.flash("Could not open that file as an image") }
    }
    private func paste() {
        if let img = UIPasteboard.general.image { store.load(ImageLoading.downsampled(img)) } else { store.flash("No image on the clipboard") }
    }
    private func exportImage() {
        guard let img = Export.annotatedImage(store) else { return }
        share = ShareImage(image: img, text: store.resultsText())
    }
}
