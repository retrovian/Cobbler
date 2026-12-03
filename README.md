# Cobbler — spine alignment measurement overlay for macOS

A system-wide angle measurement overlay for macOS. Works on top of any window
(PACS viewer, browser, Preview, Photos): pick a tool from the floating palette,
click points on the X-ray, and the measurement floats on screen.

## Download and install
1. Download the latest `Cobbler-x.y.zip` from the **[Releases](../../releases/latest)** page and unzip it.
2. Drag `Cobbler.app` into your Applications folder and double-click it.
3. **macOS will object the first time** because this preview build is not yet notarized with Apple
   ("Apple could not verify Cobbler"). It is safe to open:
   - macOS 15, 26, 27 and later (everything after 2024): click Done, open System Settings › Privacy & Security, scroll to the Security section,
     click **Open Anyway** next to "Cobbler was blocked", confirm with your password or Touch ID. Once only.
   - Older macOS 13–14: right-click (Control-click) `Cobbler.app` › Open › Open.
4. Cobbler has no Dock icon: look for the angle icon in the menu bar (top right). The floating palette appears
   at the bottom of the screen.
5. Optional: the press-and-hold magnifier shows the X-ray underneath only if Cobbler is allowed under
   System Settings › Privacy & Security › **Screen Recording** (macOS asks the first time; relaunch Cobbler after allowing).

The `READ ME FIRST` text file inside the zip repeats these steps. Runs on Apple silicon and Intel Macs, macOS 13 or later.

## Use
- Palette buttons: **Cobb** (4 clicks: upper endplate x2, lower endplate x2), **Angle** (arm, vertex, arm),
  **Slope** (line vs horizontal), **Pelvic** (femoral head centre, posterior S1 corner, anterior S1 corner → PI / PT / SS,
  plus the ideal L1PA target = 0.5·PI − 21° under the PI value), **L1PA** (femoral head centre, L1 body centre, S1 endplate
  midpoint → L1 pelvic angle; with a Pelvic measurement on screen it also shows L1PA mismatch = measured L1PA − target),
  **T4PA** (same clicks with the T4 body centre → T4 pelvic angle; with an L1PA on screen it also shows T4–L1PA =
  measured T4PA − measured L1PA), **Calibrate** (click both ends of a marker of known length,
  e.g. a cm scale or calibration ball, then enter its length in mm), **Length** (distance between two points, in mm once
  calibrated, otherwise screen pixels), **SVA** (click the reference the plumb line drops from, e.g. C7 body centre or C2
  centroid, then the target, e.g. posterior-superior corner of S1 or of C7 → horizontal offset in mm and which side the plumb
  falls on). Calibration is tied to the current on-screen zoom: re-calibrate after zooming the image.
- While a tool is active the overlay captures the mouse (blue border around the screen). Press **Esc** or click **Release**
  to hand the mouse back to the app underneath. Measurements stay visible.
- **Move** captures the mouse without placing points: drag any point to adjust, drag a value label to move it
  (a dotted leader points back to where it belongs). **Double-click a value label to rename the measurement** (e.g. LL,
  L4–S1, TK, C2–C7 SVA); the name then appears on screen and in the copied results. Right-click a point or label for
  Rename, Reset label position and Delete. ⌘Z undoes. ⌫ deletes the selected measurement. Points and labels can also be
  dragged while a measuring tool is active, but only before the first point of a new measurement is placed. After that,
  clicking on an existing point reuses its exact location for the new measurement (the preview line snaps onto it), so
  shared landmarks such as a common endplate corner can be clicked again without moving them.
- **Copy** puts all values on the clipboard as text. **Hide/Show** toggles visibility. **Clear** removes everything (⌘Z restores).
- **Hold the mouse button** while placing a point to open a magnifier: a 3x loupe follows the cursor, other measurements
  go thin and faint, and the point is placed exactly where you release. While the loupe is open every press places a
  point, even on top of an existing one. The loupe shows the image underneath only if Cobbler has **Screen Recording**
  permission (System Settings › Privacy & Security › Screen Recording, then relaunch Cobbler); macOS asks the first time.
  Without it the loupe still shows the crosshair and nearby points. Requires macOS 14 or later for the image.
- **Text** makes the value labels larger or smaller (also ⌘+ / ⌘− while the overlay has the mouse, ⌘0 for the default, or the menu-bar menu). The size is remembered.
- While the overlay has the mouse, the keys switch tools: C Cobb, A Angle, S Slope, K Pelvic, 1 L1PA, 4 T4PA, L Length, O Calibrate, V SVA, M Move; R (or D) is Release, H hides or shows. No global shortcuts are registered.
- ⇧⌘4 screenshots include the overlay, so you can capture the annotated image.

Measurements are drawn in screen space: if you scroll or zoom the image underneath, they do not follow it.
Lengths need a calibration marker in the image (Calibrate tool); without one they are reported in screen pixels.

## Rebuild
`overlay/build.sh` compiles `overlay/main.swift` with swiftc (Xcode command line tools required).
`Cobbler.app/Contents/MacOS/Cobbler --selftest out.png` renders a test image and prints the computed angles.
`... --icons out.png` renders the palette and every tool icon (plus the Pelvic icon options) for review.

The ideal L1PA target is 0.5·PI − 21°; the constants `TARGET_L1PA_SLOPE` and `TARGET_L1PA_OFFSET` are at the top of
`overlay/main.swift`.

For reference and education only; not a medical device.
