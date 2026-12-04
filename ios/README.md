# Cobbler for iPhone

The iOS version of Cobbler: the same spine-alignment tools and maths as the Mac overlay,
as a SwiftUI app that opens the X-ray **inside itself**. iOS has no system-wide overlay, so the
image comes in from Photos, Files, the camera, the clipboard or another app's share sheet, and
every measurement is drawn on top of it and follows the zoom.

- Xcode project: `ios/Cobbler.xcodeproj` · bundle id `local.cobbler.ios` · iOS 17 or later, iPhone and iPad.
- Not a medical device. For reference and education only (the About screen repeats this).

## Run it on your own iPhone (free, no paid developer account)

1. Open `ios/Cobbler.xcodeproj` in Xcode 16 or later.
2. Xcode › Settings › Accounts: add your Apple ID if it is not there yet.
3. Select the **Cobbler** target › **Signing & Capabilities**. Tick *Automatically manage signing*
   and pick your **Personal Team** (the one named after you, not a company).
   If Xcode complains that the bundle id is taken, change `local.cobbler.ios` to anything unique,
   for example `local.cobbler.ios.yourname`.
4. Plug the iPhone in (or pair it over Wi-Fi), choose it in the run-destination menu and press **Run** (⌘R).
   The first time, the iPhone asks to enable **Developer Mode** (Settings › Privacy & Security › Developer Mode,
   then restart) and to trust the Mac.
5. The first launch is blocked with "Untrusted Developer". On the iPhone go to
   Settings › General › **VPN & Device Management**, tap your Apple ID under *Developer App* and **Trust** it.
   Launch Cobbler again.

Free provisioning limits: the app signature expires after **7 days** (plug in and press Run again to refresh),
at most 3 apps signed this way per device, and 10 app ids per week per Apple ID.

## TestFlight and the App Store

Both need an Apple Developer Program membership. Evan's enrollment is in progress; once it is approved,
set the team in Signing & Capabilities to the Program team, bump `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION`
in the project, and use Product › Archive › Distribute App. Nothing in the code needs to change.

## Use

- **Open** (top left): Photos, Files, Camera or Paste. Cobbler is also registered as a viewer for image files,
  so "Open in Cobbler" / "Copy to Cobbler" appears in the Files app and in Mail or Messages attachments.
  The Photos app's own share sheet lists only share *extensions*, which Cobbler does not have yet,
  so from Photos use Cobbler's Open › Photos instead.
- Pick a tool, then **tap** the landmarks. While your finger is down a **loupe** above it shows the exact
  point at 2.5×; the point lands where the crosshair is when you lift, even on top of an existing point.
  A quick tap (no loupe) on an existing point snaps the new point exactly onto it (shared landmarks such as
  the femoral head centre). Dragging a point or label needs the **Move** tool, which shows the same loupe.
- **Pinch** to zoom, drag with **two fingers** to pan, **two-finger double-tap** to fit the image again.
  **Browse** (last item in the tool strip) lets one finger pan without placing points.
- Tools, same clicks and formulas as the Mac app: **Cobb** (4), **Angle** (3), **Slope** (2),
  **Pelvic** (femoral head centre, posterior then anterior S1 corner → PI, PT, SS and the ideal L1PA target
  = 0.5·PI − 21°), **L1PA** and **T4PA** (femoral head centre, vertebral body centre, S1 endplate midpoint;
  L1PA shows the mismatch against the Pelvic target, T4PA shows T4PA − L1PA), **Length**, **Calibrate**
  (two ends of a marker of known length, then its mm), **SVA** (plumb reference, then target; mm offset and side),
  **Move** (drag points and labels, tap a label to rename).
- Calibration is stored in image pixels per mm, so it survives zooming. Angles never need calibration;
  Length and SVA are in image pixels until you calibrate.
- **Results panel**: values sit in a colour-coded list at the right edge, numbered to match the small markers on
  the image, so the X-ray stays uncluttered. Tap a row to select the measurement, tap it again to rename it,
  long-press for Rename / Delete; the header chevron collapses the panel to a column of dots. Markers can be dragged
  like labels. **Text › Values on the image** switches back to Mac-style value pills on the X-ray; exports always
  draw the pills so the shared image is self-contained.
- Action row: **Undo**, **Delete** (selected measurement), **Copy** (all results as text),
  **Hide / Show**, **Text** (label size), **Clear** (asks first; Undo brings everything back).
- **Share** (top right) exports the X-ray with the measurements drawn on it at full image resolution.
- The ideal L1PA target constants `TARGET_L1PA_SLOPE` and `TARGET_L1PA_OFFSET` live at the top of
  `Cobbler/Model.swift`, as in the Mac app.

## Files

| File | What it holds |
| --- | --- |
| `Cobbler/Model.swift` | Tools, measurement model, geometry and the formulas ported from `overlay/main.swift` |
| `Cobbler/Store.swift` | App state: image, measurements, undo, calibration, copy text |
| `Cobbler/Renderer.swift` | Draws measurements and labels (screen and export share the same code) |
| `Cobbler/CanvasView.swift` | UIKit canvas: zoom, pan, touch placement, loupe, dragging |
| `Cobbler/ContentView.swift` | SwiftUI screen: bars, tool strip, pickers, alerts |
| `Cobbler/Pickers.swift` | Photos / Files / camera / paste import and share export |
| `Cobbler/Icons.swift`, `make-icon.swift` | Tool icons and the app icon generator (`swift make-icon.swift`) |

## Command-line build

```bash
xcodebuild -project ios/Cobbler.xcodeproj -scheme Cobbler -sdk iphonesimulator \
  -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO build
```
