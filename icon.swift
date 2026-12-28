// swift icon.swift: rigenera icon.icns da .github/assets/mark.svg.
import AppKit
let mark = NSImage(contentsOfFile: ".github/assets/mark.svg")!, dir = FileManager.default.temporaryDirectory.appending(path: "gabbia.iconset")
try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for pt in [16, 32, 128, 256, 512] { for k in [1, 2] {
    let n = pt * k, r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    let m = Double(n) * 0.098
    mark.draw(in: NSRect(x: m, y: m, width: Double(n) - 2 * m, height: Double(n) - 2 * m))
    try! r.representation(using: .png, properties: [:])!.write(to: dir.appending(path: "icon_\(pt)x\(pt)\(k == 2 ? "@2x" : "").png"))
} }
let p = Process(); p.executableURL = URL(filePath: "/usr/bin/iconutil"); p.arguments = ["-c", "icns", dir.path, "-o", "icon.icns"]; try! p.run(); p.waitUntilExit()
