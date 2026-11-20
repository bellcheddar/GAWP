// Generates `resources/AppIcon.icns` from GAWP's own icon language.
//
// WRITTEN BECAUSE THE BUNDLE DECLARED AN ICON IT DID NOT HAVE.
// `CFBundleIconFile` named `AppIcon`, the copy in `bundle.sh` ended in
// `|| true`, and `resources/AppIcon.icns` did not exist — so GAWP shipped with
// the generic placeholder and nothing said a word. `|| true` on a copy is a
// guard that cannot fail: the third declaration-with-nothing-behind-it found
// in one sitting.
//
// The mark is the cartoon tool's own ribbon — the same control points as
// `ToolIcons.swift` — because the app's icon should be drawn in the language
// the app itself draws in, and because a ribbon is what GAWP is for.
//
// Run: swift scripts/make-icon.swift
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// GAWP dark chrome and accent, matching `Theme.dark`.
let ground = CGColor(red: 0.086, green: 0.086, blue: 0.094, alpha: 1)
let accent = CGColor(red: 0.388, green: 0.675, blue: 0.980, alpha: 1)

func draw(size s: CGFloat) -> CGImage? {
    guard let ctx = CGContext(
        data: nil, width: Int(s), height: Int(s), bitsPerComponent: 8,
        bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        return nil
    }
    // macOS icons carry their own rounded square; the system does not add it.
    // The 22.37% corner radius is Big Sur's continuous-curve proportion, and
    // the 1/16 inset is the grid every other icon on the dock sits on.
    let inset = s * 0.0625
    let rect = CGRect(x: inset, y: inset,
                      width: s - inset * 2, height: s - inset * 2)
    let plate = CGPath(roundedRect: rect,
                       cornerWidth: rect.width * 0.2237,
                       cornerHeight: rect.width * 0.2237, transform: nil)
    ctx.addPath(plate)
    ctx.setFillColor(ground)
    ctx.fillPath()

    // A FLAT BAND, not a tube.
    //
    // One cubic, not two: chaining through a midpoint gave a caterpillar,
    // because the join had no tangent continuity and each half kinked into
    // the next. A single cubic cannot kink — the same reason the ribbon
    // generator splines a guide path instead of joining per-residue segments.
    //
    // And it is FILLED between two offset copies rather than stroked, so it
    // has a flat face and square ends. A stroked line is a tube, and shipping
    // a tube as the icon of the program whose ribbons were just rebuilt for
    // reading as tubes would be its own small joke at the project's expense.
    func sweep(_ dy: CGFloat) -> (CGPoint, CGPoint, CGPoint, CGPoint) {
        (CGPoint(x: s * 0.22, y: s * 0.30 + dy),
         CGPoint(x: s * 0.70, y: s * 0.26 + dy),
         CGPoint(x: s * 0.30, y: s * 0.74 + dy),
         CGPoint(x: s * 0.78, y: s * 0.70 + dy))
    }
    let half = s * 0.075
    let (lo0, lo1, lo2, lo3) = sweep(-half)
    let (hi0, hi1, hi2, hi3) = sweep(half)
    let p = CGMutablePath()
    p.move(to: lo0)
    p.addCurve(to: lo3, control1: lo1, control2: lo2)
    p.addLine(to: hi3)
    p.addCurve(to: hi0, control1: hi2, control2: hi1)
    p.closeSubpath()
    ctx.addPath(p)
    ctx.setFillColor(accent)
    ctx.fillPath()
    return ctx.makeImage()
}

let fm = FileManager.default
let iconset = URL(fileURLWithPath: "build/AppIcon.iconset")
try? fm.removeItem(at: iconset)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)

// The ten entries `iconutil` requires; a missing one makes it refuse.
let wanted: [(String, CGFloat)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (name, px) in wanted {
    guard let image = draw(size: px) else {
        FileHandle.standardError.write(Data("cannot draw \(name)\n".utf8))
        exit(1)
    }
    let url = iconset.appendingPathComponent("\(name).png")
    guard let dest = CGImageDestinationCreateWithURL(
        url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        exit(1)
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { exit(1) }
}
print("wrote \(wanted.count) sizes to \(iconset.path)")
