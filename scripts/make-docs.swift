// Renders the README images: the app's own DropFieldView on a simulated desktop.
// Usage: make-docs <frames dir> <states.png> <existing file used as the "temporary MP3">
import AppKit

let framesDir = URL(fileURLWithPath: CommandLine.arguments[1]), statesPath = CommandLine.arguments[2]
let tempFile = URL(fileURLWithPath: CommandLine.arguments[3]), plainFile = URL(fileURLWithPath: "/docs/Demo Mix.mp3")
let app = NSApplication.shared
app.appearance = NSAppearance(named: .aqua)
AutoDelete.shared.schedule(tempFile, after: Settings.deleteDelay)

let ink = NSColor(white: 0.12, alpha: 1), grey = NSColor(white: 0.45, alpha: 1), fps = 15.0

// MARK: Drawing helpers

func image(_ w: CGFloat, _ h: CGFloat, scale: CGFloat, _ draw: () -> Void) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w * scale), pixelsHigh: Int(h * scale), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: w, height: h)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    app.effectiveAppearance.performAsCurrentDrawingAppearance(draw)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

func box(_ r: NSRect, _ radius: CGFloat, _ color: NSColor, shadow: CGFloat = 0) {
    NSGraphicsContext.saveGraphicsState()
    if shadow > 0 {
        let s = NSShadow()
        s.shadowColor = NSColor.black.withAlphaComponent(0.28)
        s.shadowBlurRadius = shadow
        s.shadowOffset = NSSize(width: 0, height: -shadow / 4)
        s.set()
    }
    color.setFill()
    NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
    NSGraphicsContext.restoreGraphicsState()
}

func write(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat, weight: NSFont.Weight = .regular,
           color: NSColor = ink, centered: Bool = true) {
    let str = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
    let t = str.size()
    str.draw(at: NSPoint(x: centered ? x - t.width / 2 : x, y: y - t.height / 2))
}

func field(at o: NSPoint, _ set: (DropFieldView) -> Void) {
    let r = NSRect(origin: o, size: NSSize(width: 112, height: 112))
    box(r, 26, NSColor(white: 0.96, alpha: 1), shadow: 14)
    let v = DropFieldView(frame: NSRect(x: 0, y: 0, width: 112, height: 112))
    set(v)
    NSGraphicsContext.saveGraphicsState()
    let t = NSAffineTransform()
    t.translateX(by: o.x, yBy: o.y)
    t.concat()
    v.draw(v.bounds)
    NSGraphicsContext.restoreGraphicsState()
}

/// Document icon, centered on x, with its name below.
func file(_ name: String, _ kind: String, _ x: CGFloat, _ y: CGFloat, alpha: CGFloat = 1, named: Bool = true) {
    NSGraphicsContext.current!.cgContext.saveGState()
    NSGraphicsContext.current!.cgContext.setAlpha(alpha)
    box(NSRect(x: x - 19, y: y - 24, width: 38, height: 48), 5, .white, shadow: 4)
    write(kind, x, y - 12, size: 8, weight: .bold, color: grey)
    for (i, h) in [8, 16, 22, 12, 18].enumerated() {
        box(NSRect(x: x - 11 + CGFloat(i) * 5, y: y + 5 - CGFloat(h) / 2, width: 2.5, height: CGFloat(h)), 1.2, ink)
    }
    NSGraphicsContext.current!.cgContext.restoreGState()
    if named { write(name, x, y - 34, size: 10) }
}

func window(_ r: NSRect, _ title: String) {
    box(r, 11, NSColor(white: 0.985, alpha: 1), shadow: 18)
    for i in 0..<3 { box(NSRect(x: r.minX + 13 + CGFloat(i) * 15, y: r.maxY - 21, width: 9, height: 9), 4.5, NSColor(white: 0.78, alpha: 1)) }
    write(title, r.midX, r.maxY - 16.5, size: 11, weight: .semibold)
    NSColor(white: 0.88, alpha: 1).setFill()
    NSRect(x: r.minX, y: r.maxY - 34, width: r.width, height: 1).fill()
}

func cursor(_ p: NSPoint) {
    let path = NSBezierPath()
    path.move(to: p)
    for (dx, dy) in [(0.0, -17.0), (4, -13.2), (6.6, -19), (9.2, -17.9), (6.7, -12.2), (12, -12)] {
        path.line(to: NSPoint(x: p.x + dx, y: p.y + dy))
    }
    path.close()
    path.lineJoinStyle = .round
    path.lineWidth = 2
    NSColor.white.setStroke(); path.stroke()
    NSColor.black.setFill(); path.fill()
}

// MARK: Scene (720 × 420 points)

struct Scene {
    var set: (DropFieldView) -> Void = { _ in }
    var mouse = NSPoint(x: 420, y: 130)
    var dragging: String?        // file kind under the cursor
    var uploaded = false
    var shift = false
    var caption = ""
}

let W: CGFloat = 720, H: CGFloat = 420
let fieldAt = NSPoint(x: 40, y: 246)
let wav = NSPoint(x: 296, y: 290), drop = NSPoint(x: 575, y: 283)
let top = NSPoint(x: 142, y: 328), bottom = NSPoint(x: 142, y: 272), mid = NSPoint(x: 120, y: 290), close = NSPoint(x: 132, y: 336)

func draw(_ s: Scene) {
    NSColor(srgbRed: 0.70, green: 0.72, blue: 0.73, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: W, height: H).fill()
    // Menu bar
    NSColor(white: 0.93, alpha: 1).setFill()
    NSRect(x: 0, y: H - 24, width: W, height: 24).fill()
    write("Finder", 18, H - 12, size: 12, weight: .semibold, centered: false)
    for (i, m) in ["File", "Edit", "View"].enumerated() { write(m, 76 + CGFloat(i) * 40, H - 12, size: 12, centered: false) }
    if let icon = NSImage(systemSymbolName: "waveform", accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 12, weight: .medium).applying(.init(paletteColors: [ink]))) {
        icon.draw(in: NSRect(x: W - 118, y: H - 12 - icon.size.height / 2, width: icon.size.width, height: icon.size.height))
    }
    write(AutoDelete.label(for: Date()), W - 48, H - 12, size: 12)

    window(NSRect(x: 226, y: 186, width: 228, height: 182), "Recordings")
    file("Demo Mix.wav", "WAV", wav.x, wav.y - 8)
    file("Live Set.flac", "FLAC", 390, wav.y - 8)

    window(NSRect(x: 480, y: 186, width: 204, height: 182), "Forum: new post")
    let zone = NSBezierPath(roundedRect: NSRect(x: 498, y: 206, width: 168, height: 110), xRadius: 9, yRadius: 9)
    zone.lineWidth = 1.2
    zone.setLineDash([4, 3], count: 2, phase: 0)
    NSColor(white: 0.65, alpha: 1).setStroke()
    zone.stroke()
    if s.uploaded { file("Demo Mix.mp3", "MP3", 582, 270) } else { write("Drop attachment here", 582, 261, size: 11, color: grey) }

    field(at: fieldAt, s.set)

    // Caption
    if !s.caption.isEmpty { write(s.caption, W / 2, 92, size: 20, weight: .semibold) }
    if s.shift {
        box(NSRect(x: 76, y: 176, width: 40, height: 40), 8, .white, shadow: 5)
        write("⇧", 96, 196, size: 20, weight: .medium)
    }
    if let kind = s.dragging { file("", kind, s.mouse.x + 24, s.mouse.y - 14, alpha: 0.85, named: false) }
    cursor(s.mouse)
}

// MARK: Story

var scene = Scene(), count = 0
func frame() {
    let png = image(W, H, scale: 2) { draw(scene) }
    try! png.write(to: framesDir.appendingPathComponent(String(format: "f%04d.png", count)))
    count += 1
}
func hold(_ seconds: Double) { for _ in 0..<max(1, Int(seconds * fps)) { frame() } }
func move(to p: NSPoint, _ seconds: Double, step: () -> Void = {}) {
    let from = scene.mouse, n = max(1, Int(seconds * fps))
    for i in 1...n {
        let t = CGFloat(i) / CGFloat(n), e = t * t * (3 - 2 * t)
        scene.mouse = NSPoint(x: from.x + (p.x - from.x) * e, y: from.y + (p.y - from.y) * e)
        step()
        frame()
    }
}
/// While dragging a file in: the zone under the cursor lights up, as in the app.
func hover(temporary: Bool = false) {
    let m = scene.mouse, r = NSRect(origin: fieldAt, size: NSSize(width: 112, height: 112))
    scene.set = { v in
        guard NSPointInRect(m, r) else { return }
        v.hoverTemporary = temporary
        v.hoverZone = m.y >= r.midY ? .high : .small
    }
}
func convert(to url: URL) {
    for i in 1...Int(1.2 * fps) {
        let f = Double(i) / (1.2 * fps)
        scene.set = { $0.mode = .working(done: 0, total: 1, fraction: f) }
        frame()
    }
    scene.set = { $0.mode = .done([url]) }
}

scene.caption = "Drop audio on the field"
hold(0.7)
move(to: wav, 0.7)
scene.dragging = "WAV"
move(to: bottom, 0.9) { hover() }
scene.caption = "Bottom half: small file"
hold(1.0)
move(to: top, 0.4) { hover() }
scene.caption = "Top half: high quality"
hold(1.0)
scene.dragging = nil
scene.caption = "Converting"
convert(to: plainFile)
scene.caption = "Drag the MP3 straight out"
hold(0.8)
move(to: mid, 0.3)
scene.dragging = "MP3"
move(to: drop, 1.0)
scene.dragging = nil
scene.uploaded = true
hold(1.2)

scene.set = { _ in }
scene.uploaded = false
scene.caption = "Hold ⇧ for a temporary MP3"
move(to: wav, 0.7)
scene.dragging = "WAV"
scene.shift = true
move(to: top, 0.9) { hover(temporary: true) }
hold(1.4)
scene.dragging = nil
scene.shift = false
scene.caption = "Converting"
convert(to: tempFile)
scene.caption = "It moves to the Trash by itself"
hold(1.6)
scene.caption = "Or clear the field yourself"
scene.set = { $0.mode = .done([tempFile]); $0.hovering = true }
move(to: close, 0.5)
hold(0.8)
scene.set = { _ in }
scene.caption = ""
hold(0.5)
move(to: NSPoint(x: 420, y: 130), 0.6)
print("\(count) frames")

// MARK: Still: all states side by side

let states: [(String, (DropFieldView) -> Void)] = [
    ("Idle", { _ in }),
    ("Drop: high", { $0.hoverZone = .high }),
    ("Drop: small", { $0.hoverZone = .small }),
    ("Drop with ⇧", { $0.hoverTemporary = true; $0.hoverZone = .high }),
    ("Converting", { $0.mode = .working(done: 0, total: 1, fraction: 0.62) }),
    ("Done", { $0.mode = .done([plainFile]) }),
    ("Done, temporary", { $0.mode = .done([tempFile]) }),
    ("Clear with ×", { $0.mode = .done([plainFile]); $0.hovering = true }),
]
let cell: CGFloat = 160, rowH: CGFloat = 172
try! image(cell * 4 + 40, rowH * 2 + 30, scale: 2) {
    NSColor(srgbRed: 0.70, green: 0.72, blue: 0.73, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: cell * 4 + 40, height: rowH * 2 + 30), xRadius: 16, yRadius: 16).fill()
    for (i, (name, set)) in states.enumerated() {
        let x = 20 + CGFloat(i % 4) * cell + cell / 2, y = 15 + CGFloat(1 - i / 4) * rowH
        field(at: NSPoint(x: x - 56, y: y + 44), set)
        write(name, x, y + 21, size: 13, weight: .medium)
    }
}.write(to: URL(fileURLWithPath: statesPath))
AutoDelete.shared.cancel([tempFile])
