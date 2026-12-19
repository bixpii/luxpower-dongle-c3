#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SWIFT_SRC="$SCRIPT_DIR/LuxPowerDongleFlasher.swift"
APP_NAME="LuxPower Dongle Flasher.app"
OUT_APP="${1:-/Applications/$APP_NAME}"

rm -rf "$OUT_APP"
mkdir -p "$OUT_APP/Contents/MacOS" "$OUT_APP/Contents/Resources"

swiftc -O -framework Cocoa "$SWIFT_SRC" -o "$OUT_APP/Contents/MacOS/LuxPowerDongleFlasher"

# Generate custom AppIcon.icns from tools/app-icon-master.png (with macOS squircle rounding)
ICON_MASTER="$SCRIPT_DIR/app-icon-master.png"
ICONSET_DIR="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"
swift - "$ICONSET_DIR" "$ICON_MASTER" <<'SWIFT'
import Cocoa
let dir = CommandLine.arguments[1]
let masterPath = CommandLine.arguments[2]
let masterImg = NSImage(contentsOfFile: masterPath)
let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"), (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"), (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"), (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"), (1024, "icon_512x512@2x.png")
]
for (px, name) in sizes {
    let s = CGFloat(px)
    let img = NSImage(size: NSSize(width: s, height: s))
    img.lockFocus()
    let rect = NSRect(x: s*0.06, y: s*0.06, width: s*0.88, height: s*0.88)
    let path = NSBezierPath(roundedRect: rect, xRadius: s*0.21, yRadius: s*0.21)
    NSGraphicsContext.current?.saveGraphicsState()
    path.addClip()
    if let master = masterImg {
        master.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
    } else {
        let grad = NSGradient(colors: [
            NSColor(calibratedRed: 0.08, green: 0.38, blue: 0.92, alpha: 1.0),
            NSColor(calibratedRed: 0.05, green: 0.16, blue: 0.42, alpha: 1.0)
        ])!
        grad.draw(in: path, angle: -90)
    }
    NSGraphicsContext.current?.restoreGraphicsState()
    NSColor.white.withAlphaComponent(0.18).setStroke()
    path.lineWidth = max(1.0, s * 0.012)
    path.stroke()
    img.unlockFocus()
    if let tiff = img.tiffRepresentation,
       let rep = NSBitmapImageRep(data: tiff),
       let png = rep.representation(using: .png, properties: [:]) {
        try? png.write(to: URL(fileURLWithPath: "\(dir)/\(name)"))
    }
}
SWIFT
iconutil -c icns "$ICONSET_DIR" -o "$OUT_APP/Contents/Resources/AppIcon.icns" || true

cat > "$OUT_APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>LuxPowerDongleFlasher</string>
  <key>CFBundleIdentifier</key>
  <string>com.bixpii.luxpower-dongle-flasher</string>
  <key>CFBundleName</key>
  <string>LuxPower Dongle Flasher</string>
  <key>CFBundleDisplayName</key>
  <string>LuxPower Dongle Flasher</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleVersion</key>
  <string>1.2.0</string>
  <key>CFBundleShortVersionString</key>
  <string>1.2.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
EOF

echo "Built native Swift macOS app v1.2.0: $OUT_APP"
