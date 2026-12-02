// Renders the app icon and writes an .icns file directly (no iconutil needed).
// Usage: make-icon <output.icns>
import AppKit

let outPath = CommandLine.arguments[1]
func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    // macOS icon grid: 824/1024 body, ~185 corner radius
    let inset = s * 100 / 1024
    let body = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let path = NSBezierPath(roundedRect: body, xRadius: s * 185 / 1024, yRadius: s * 185 / 1024)
    let light = NSColor(srgbRed: 0.95, green: 0.95, blue: 0.94, alpha: 1)
    let ink = NSColor(srgbRed: 0.10, green: 0.10, blue: 0.11, alpha: 1)
    let dim = NSColor(srgbRed: 0.10, green: 0.10, blue: 0.11, alpha: 0.42)
    light.setFill()
    path.fill()
    // A waveform cut along the field's two zones: long bars on top (high), short ones below (small).
    let up: [CGFloat] = [130, 250, 330, 200, 270], down: [CGFloat] = [72, 120, 156, 96, 128]
    let u = s / 1024, barWidth: CGFloat = 76, pitch: CGFloat = 120, gap: CGFloat = 36, cut: CGFloat = 424
    let firstX = 512 - (pitch * CGFloat(up.count - 1) + barWidth) / 2
    func bar(_ x: CGFloat, _ y: CGFloat, _ h: CGFloat, _ color: NSColor) {
        color.setFill()
        let r = NSRect(x: x * u, y: y * u, width: barWidth * u, height: h * u)
        NSBezierPath(roundedRect: r, xRadius: barWidth * u / 2, yRadius: barWidth * u / 2).fill()
    }
    for i in up.indices {
        let x = firstX + CGFloat(i) * pitch
        bar(x, cut + gap / 2, up[i], ink)
        bar(x, cut - gap / 2 - down[i], down[i], dim)
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
// ICNS container: "icns" + total length, then (type, length incl. 8-byte header, PNG data) entries.
let entries: [(String, Int)] = [("icp4", 16), ("icp5", 32), ("ic11", 32), ("icp6", 64), ("ic12", 64),
                                ("ic07", 128), ("ic13", 256), ("ic08", 256), ("ic09", 512)]
func be32(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(v).bigEndian) { Data($0) } }
var body = Data()
for (type, px) in entries {
    let png = render(px)
    body += type.data(using: .ascii)! + be32(png.count + 8) + png
}
let icns = "icns".data(using: .ascii)! + be32(body.count + 8) + body
try! icns.write(to: URL(fileURLWithPath: outPath))
