// Cobbler for iPhone — About sheet: what the tools measure, the formulas, and the disclaimer.

import SwiftUI

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 14) {
                        IconArt().frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 13))
                            .overlay(RoundedRectangle(cornerRadius: 13).stroke(.white.opacity(0.15)))
                        VStack(alignment: .leading) {
                            Text("Cobbler").font(.title2.bold())
                            Text("Spine alignment measurements · version \(version)").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    GroupBox {
                        Text("For reference and education only. Cobbler is not a medical device and has not been evaluated by any regulator. Measurements depend on where points are placed and on image quality; verify them independently before using them in clinical decisions.")
                            .font(.callout)
                    } label: { Label("Disclaimer", systemImage: "exclamationmark.triangle") }

                    section("How it works", """
                    Open an X-ray from Photos, Files, the camera, the clipboard or the share sheet. Pick a tool, then tap the landmarks. While your finger is down a loupe above it shows the exact point; the point lands when you lift, even on top of an existing point (a quick tap on one snaps exactly onto it). Use Move to drag points. Pinch to zoom and drag with two fingers to pan; two-finger double-tap fits the image. Measurements are stored on the image, so they follow the zoom. Values are listed in the colour-coded Results panel at the side; each measurement carries a matching numbered marker on the image. Tap a row to select it, tap it again to rename; Text › Values on the image puts the value labels back on the X-ray.
                    """)
                    section("Tools", """
                    Cobb — 2 taps along the upper endplate, 2 along the lower.
                    Angle — arm, vertex, arm.
                    Slope — a line's angle to horizontal (T1 slope, sacral slope, endplate tilt).
                    Pelvic — femoral head centre, posterior and anterior corners of the S1 endplate → PI, PT, SS, and the ideal L1PA target.
                    L1PA / T4PA — femoral head centre, vertebral body centre, S1 endplate midpoint. L1PA shows the mismatch against the target when a Pelvic measurement exists; T4PA shows T4–L1PA against the measured L1PA.
                    Calibrate — both ends of a marker of known length, then its length in mm. Lengths and SVA are in pixels until calibrated; angles never need calibration.
                    Length — distance between two points.
                    SVA — plumb line from a reference (C7 body centre) to a target (posterior-superior S1 corner): horizontal offset and side.
                    Move — drag points and labels; tap a label to rename the measurement (LL, L4–S1, TK…).
                    """)
                    section("Formulas", """
                    Ideal L1PA target = 0.5 · PI − 21°
                    L1PA mismatch = measured L1PA − target
                    T4–L1PA = measured T4PA − measured L1PA
                    PI = PT + SS (PT negative when the hip centre is posterior to the S1 midpoint)
                    """)
                    section("Source", "Open source: github.com/retrovian/Cobbler. The Mac version floats the same tools over any window.")
                }
                .padding()
            }
            .navigationTitle("About Cobbler")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.large])
        .presentationBackground(Color(red: 0.07, green: 0.08, blue: 0.11))
    }
    private func section(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            Text(text).font(.callout).foregroundStyle(.primary.opacity(0.9))
        }
    }
}
