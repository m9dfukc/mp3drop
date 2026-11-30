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
    NSGradient(colors: [NSColor(srgbRed: 0.98, green: 0.36, blue: 0.29, alpha: 1),
                        NSColor(srgbRed: 0.55, green: 0.19, blue: 0.85, alpha: 1)])!.draw(in: path, angle: -60)
    let config = NSImage.SymbolConfiguration(pointSize: s * 0.36, weight: .semibold)
        .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
    if let wave = NSImage(systemSymbolName: "waveform", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
        let w = wave.size
        wave.draw(in: NSRect(x: (s - w.width) / 2, y: s * 0.47, width: w.width, height: w.height))
    }
    let style = NSMutableParagraphStyle(); style.alignment = .center
    let text = NSAttributedString(string: "MP3", attributes: [
        .font: NSFont.systemFont(ofSize: s * 0.17, weight: .heavy),
        .foregroundColor: NSColor.white.withAlphaComponent(0.95), .paragraphStyle: style, .kern: s * 0.01])
    text.draw(in: NSRect(x: 0, y: s * 0.22, width: s, height: s * 0.22))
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
