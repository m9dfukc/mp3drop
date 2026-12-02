import AppKit

/// Remembers where the user put the field as "this corner, this far away from it" instead of absolute
/// coordinates, so it lands in the same corner on displays of any size.
struct Placement: Codable, Equatable {
    var left: Bool          // measured from the left edge (else right)
    var top: Bool           // measured from the top edge (else bottom)
    var dx: CGFloat
    var dy: CGFloat
    var display: String?    // UUID of the display the user put it on

    static let initial = Placement(left: true, top: true, dx: 40, dy: 40, display: nil)   // desktop icons live on the right

    init(left: Bool, top: Bool, dx: CGFloat, dy: CGFloat, display: String?) {
        self.left = left; self.top = top; self.dx = dx; self.dy = dy; self.display = display
    }

    /// Anchors `frame` to the nearest corner of `area` (a screen's visible frame).
    init(frame: NSRect, in area: NSRect, display: String?) {
        left = frame.midX <= area.midX
        top = frame.midY >= area.midY
        dx = max(0, left ? frame.minX - area.minX : area.maxX - frame.maxX)
        dy = max(0, top ? area.maxY - frame.maxY : frame.minY - area.minY)
        self.display = display
    }

    /// Reads the frame string AppKit saved in version 1.0 ("x y w h screenX screenY screenW screenH").
    init?(legacyFrame: String) {
        let n = legacyFrame.split(separator: " ").compactMap { Double($0) }
        guard n.count == 8, n[6] > 0, n[7] > 0 else { return nil }
        self.init(frame: NSRect(x: n[0], y: n[1], width: n[2], height: n[3]),
                  in: NSRect(x: n[4], y: n[5], width: n[6], height: n[7]), display: nil)
    }

    /// Window origin for this placement, always fully inside `area`.
    func origin(size: NSSize, in area: NSRect) -> NSPoint {
        let x = left ? area.minX + dx : area.maxX - dx - size.width
        let y = top ? area.maxY - dy - size.height : area.minY + dy
        return NSPoint(x: max(area.minX, min(x, area.maxX - size.width)),
                       y: max(area.minY, min(y, area.maxY - size.height)))
    }

    /// The display the user chose if it is connected, otherwise the primary one (with the menu bar).
    var screen: NSScreen? {
        NSScreen.screens.first { display != nil && $0.uuid == display } ?? NSScreen.screens.first
    }
}

extension NSScreen {
    /// Stable across reconnects, unlike the display ID.
    var uuid: String? {
        guard let id = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
