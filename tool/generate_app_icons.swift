#!/usr/bin/env swift
// Run from any directory:
// DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift /path/to/hourx-app/tool/generate_app_icons.swift
// Uses the supplied bitmap only. No network, external packages or logo redraw.
import AppKit
import CryptoKit
import Foundation

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let source = root.appendingPathComponent("assets/branding/hourx-app-icon-source.png")
let output = root.appendingPathComponent("output/branding")
let res = root.appendingPathComponent("android/app/src/main/res")
let iconSet = root.appendingPathComponent("ios/Runner/Assets.xcassets/AppIcon.appiconset")
let fm = FileManager.default
let sourceData = try Data(contentsOf: source)
guard let image = NSImage(data: sourceData), let sourceBitmap = NSBitmapImageRep(data: sourceData),
      sourceBitmap.pixelsWide == sourceBitmap.pixelsHigh else {
    fatalError("The durable source must be a square image.")
}
image.size = NSSize(width: sourceBitmap.pixelsWide, height: sourceBitmap.pixelsHigh)
let navy = NSColor(deviceRed: 6.0 / 255, green: 24.0 / 255, blue: 47.0 / 255, alpha: 1)
let adaptiveScale = 0.80
let layerDp = 108.0
let safeRadiusDp = 33.0

func makeBitmap(_ width: Int, _ height: Int, alpha: Bool) -> NSBitmapImageRep {
    // AppKit bitmap drawing contexts need a 32-bit surface. PNG output below
    // strips alpha from opaque surfaces without drawing into an RGB context.
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: width * 4, bitsPerPixel: 32)!
    memset(bitmap.bitmapData!, 0, bitmap.bytesPerRow * height)
    return bitmap
}

func draw(_ bitmap: NSBitmapImageRep, _ body: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGraphicsContext.current?.imageInterpolation = .high
    body()
    NSGraphicsContext.current?.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
}

func render(size: Int, alpha: Bool = false, scale: Double = 1) -> NSBitmapImageRep {
    let bitmap = makeBitmap(size, size, alpha: alpha)
    draw(bitmap) {
        if !alpha {
            navy.setFill()
            NSBezierPath(rect: NSRect(x: 0, y: 0, width: size, height: size)).fill()
        }
        let side = Double(size) * scale
        let inset = (Double(size) - side) / 2
        image.draw(in: NSRect(x: inset, y: inset, width: side, height: side),
            from: .zero, operation: .sourceOver, fraction: 1)
    }
    return bitmap
}

func png(_ bitmap: NSBitmapImageRep, _ path: URL) throws {
    try fm.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
    var opaque = true
    for y in 0..<bitmap.pixelsHigh {
        for x in 0..<bitmap.pixelsWide where rgb(bitmap, x, y).3 != 255 { opaque = false }
    }
    var encoded = bitmap
    if opaque {
        encoded = NSBitmapImageRep(bitmapDataPlanes: nil,
            pixelsWide: bitmap.pixelsWide, pixelsHigh: bitmap.pixelsHigh,
            bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: bitmap.pixelsWide * 3, bitsPerPixel: 24)!
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                let (r, g, b, _) = rgb(bitmap, x, y)
                let offset = y * encoded.bytesPerRow + x * 3
                encoded.bitmapData![offset] = UInt8(r)
                encoded.bitmapData![offset + 1] = UInt8(g)
                encoded.bitmapData![offset + 2] = UInt8(b)
            }
        }
    }
    guard let data = encoded.representation(using: .png, properties: [:]) else {
        fatalError("Cannot encode PNG at \(path.path)")
    }
    try data.write(to: path)
}

func rgb(_ bitmap: NSBitmapImageRep, _ x: Int, _ y: Int) -> (Int, Int, Int, Int) {
    var values = [Int](repeating: 0, count: 4)
    bitmap.getPixel(&values, atX: x, y: y)
    return (values[0], values[1], values[2], bitmap.hasAlpha ? values[3] : 255)
}

// The navy pixels surrounding the supplied artwork are not visible foreground.
// Include antialiased non-background pixels, rather than checking only white cores.
func contentRadius(_ bitmap: NSBitmapImageRep, density: Double) -> Double {
    let centerX = Double(bitmap.pixelsWide) / 2
    let centerY = Double(bitmap.pixelsHigh) / 2
    var furthest = 0.0
    for y in 0..<bitmap.pixelsHigh {
        for x in 0..<bitmap.pixelsWide {
            let (r, g, b, a) = rgb(bitmap, x, y)
            // Compare the actually displayed pixel after compositing. Near-zero
            // alpha RGB noise around the navy source rectangle is not artwork.
            let premultiplied = !bitmap.bitmapFormat.contains(.alphaNonpremultiplied)
            let red = premultiplied ? min(255, r + (6 * (255 - a) + 127) / 255)
                : (r * a + 6 * (255 - a) + 127) / 255
            let green = premultiplied ? min(255, g + (24 * (255 - a) + 127) / 255)
                : (g * a + 24 * (255 - a) + 127) / 255
            let blue = premultiplied ? min(255, b + (47 * (255 - a) + 127) / 255)
                : (b * a + 47 * (255 - a) + 127) / 255
            if max(abs(red - 6), abs(green - 24), abs(blue - 47)) <= 2 { continue }
            let dx = Double(x) + 0.5 - centerX
            let dy = Double(y) + 0.5 - centerY
            furthest = max(furthest, sqrt(dx * dx + dy * dy) / density)
        }
    }
    return furthest
}

try fm.createDirectory(at: output, withIntermediateDirectories: true)
let contents = try JSONSerialization.jsonObject(with: Data(contentsOf: iconSet.appendingPathComponent("Contents.json"))) as! [String: Any]
let slots = contents["images"] as! [[String: String]]
var sizes = [String: Int]()
for slot in slots {
    let side = Double(slot["size"]!.split(separator: "x")[0])!
    let scale = Double(slot["scale"]!.replacingOccurrences(of: "x", with: ""))!
    sizes[slot["filename"]!] = Int((side * scale).rounded())
}
for (name, size) in sizes { try png(render(size: size), iconSet.appendingPathComponent(name)) }

let densities: [(String, Double)] = [("mdpi", 1), ("hdpi", 1.5), ("xhdpi", 2), ("xxhdpi", 3), ("xxxhdpi", 4)]
var checks = [[String: Any]]()
for (name, density) in densities {
    let legacySize = Int(48 * density)
    let legacy = render(size: legacySize)
    for resource in ["hourx_launcher", "ic_launcher"] {
        try png(legacy, res.appendingPathComponent("mipmap-\(name)/\(resource).png"))
    }
    let side = Int(layerDp * density)
    let foreground = render(size: side, alpha: true, scale: adaptiveScale)
    try png(foreground, res.appendingPathComponent("drawable-\(name)/hourx_launcher_foreground.png"))
    let radius = contentRadius(foreground, density: density)
    checks.append(["density": name, "foregroundPixels": side, "legacyPixels": legacySize,
        "contentRadiusDp": radius, "safeRadiusDp": safeRadiusDp, "insideSafeCircle": radius <= safeRadiusDp])
}

// A density-independent legacy vector would shadow the generated bitmap icons.
let oldLegacyOverride = res.appendingPathComponent("mipmap-anydpi/hourx_launcher.xml")
if fm.fileExists(atPath: oldLegacyOverride.path) { try fm.removeItem(at: oldLegacyOverride) }
let colors = """
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="hourx_launcher_background">#06182F</color>
</resources>

"""
let colorsPath = res.appendingPathComponent("values/hourx_launcher_colors.xml")
try fm.createDirectory(at: colorsPath.deletingLastPathComponent(), withIntermediateDirectories: true)
try colors.write(to: colorsPath, atomically: true, encoding: .utf8)
let adaptive = """
<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/hourx_launcher_background" />
    <foreground android:drawable="@drawable/hourx_launcher_foreground" />
</adaptive-icon>

"""
try adaptive.write(to: res.appendingPathComponent("mipmap-anydpi-v26/hourx_launcher.xml"), atomically: true, encoding: .utf8)

let ios = render(size: 1024)
try png(ios, output.appendingPathComponent("ios-icon-1024.png"))
let adaptiveComposite = render(size: 432, scale: adaptiveScale)
try png(adaptiveComposite, output.appendingPathComponent("android-adaptive-layer-432.png"))
let circle = makeBitmap(288, 288, alpha: true)
draw(circle) {
    NSBezierPath(ovalIn: NSRect(x: 0, y: 0, width: 288, height: 288)).addClip()
    let display = NSImage(size: NSSize(width: 432, height: 432))
    display.addRepresentation(adaptiveComposite)
    display.draw(in: NSRect(x: 0, y: 0, width: 288, height: 288),
        from: NSRect(x: 72, y: 72, width: 288, height: 288), operation: .sourceOver, fraction: 1)
}
try png(circle, output.appendingPathComponent("android-adaptive-circle-preview.png"))
let preview = makeBitmap(1000, 370, alpha: false)
draw(preview) {
    NSColor.white.setFill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: 1000, height: 370)).fill()
    let options: [(String, NSImage, Double)] = [
        ("Supplied artwork", image, 25),
        ("iOS / Android legacy", NSImage(data: ios.representation(using: .png, properties: [:])!)!, 360),
        ("Android adaptive circle", NSImage(data: circle.representation(using: .png, properties: [:])!)!, 695)
    ]
    for (label, artwork, x) in options {
        artwork.draw(in: NSRect(x: x, y: 35, width: 280, height: 280), from: .zero, operation: .sourceOver, fraction: 1)
        (label as NSString).draw(in: NSRect(x: x, y: 330, width: 300, height: 28),
            withAttributes: [.font: NSFont.systemFont(ofSize: 17), .foregroundColor: NSColor.black])
    }
}
try png(preview, output.appendingPathComponent("icon-preview.png"))
let sourceHash = SHA256.hash(data: sourceData).map { String(format: "%02x", $0) }.joined()
let report: [String: Any] = [
    "source": source.path, "sourceSha256": sourceHash, "sourcePixels": sourceBitmap.pixelsWide,
    "background": "#06182F", "adaptiveScale": adaptiveScale, "adaptiveLayerDp": layerDp,
    "radiusUsesPixelCentersAndIncludesAntialiasing": true, "iosFiles": sizes.count,
    "iosSlots": slots.count, "iosOpaqueRGB": true, "iosRoundedCornersBakedIn": false,
    "androidDensityChecks": checks, "splashAndBusinessLogosChanged": false
]
let reportData = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
try reportData.write(to: output.appendingPathComponent("icon-generation.json"))
print(String(data: reportData, encoding: .utf8)!)
guard checks.allSatisfy({ $0["insideSafeCircle"] as? Bool == true }) else {
    FileHandle.standardError.write(Data("Adaptive artwork exceeds the 33dp safe circle; coordinate the same adjustment for both apps.\n".utf8))
    exit(1)
}
