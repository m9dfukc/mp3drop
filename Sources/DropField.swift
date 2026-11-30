import AppKit

/// Borderless, desktop-level window that hosts the drop field.
/// It sits above the desktop icons but below all normal windows, on every Space.
final class DropFieldWindow: NSWindow {
    static let side: CGFloat = 112

    init(field: DropFieldView) {
        let rect = NSRect(x: 0, y: 0, width: DropFieldWindow.side, height: DropFieldWindow.side)
        super.init(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]

        let blur = NSVisualEffectView(frame: rect)
        blur.material = .popover
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.maskImage = NSImage(size: rect.size, flipped: false) { r in
            NSBezierPath(roundedRect: r, xRadius: 26, yRadius: 26).fill()
            return true
        }
        field.frame = blur.bounds
        field.autoresizingMask = [.width, .height]
        blur.addSubview(field)
        contentView = blur

        if !setFrameUsingName("MP3DropField") {
            let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            setFrameOrigin(NSPoint(x: screen.minX + 40, y: screen.maxY - rect.height - 40))   // top-left: desktop icons live on the right
        }
        setFrameAutosaveName("MP3DropField")
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The drop field itself: draws its state and handles drag-in, drag-out, click and move.
final class DropFieldView: NSView, NSDraggingSource {
    enum Mode: Equatable {
        case idle
        case working(done: Int, total: Int, fraction: Double)
        case done([URL])
    }

    var mode: Mode = .idle {
        didSet {
            if case .done = mode {} else { fadeWork?.cancel(); fadePending = false }
            needsDisplay = true
        }
    }
    var onDrop: (([URL], Zone) -> Void)?
    var onOpenPanel: (() -> Void)?
    var menuProvider: (() -> NSMenu)?

    /// How long a finished result stays in the field before fading back to idle.
    static let resultLifetime: TimeInterval = 45

    private var hoverZone: Zone? { didSet { needsDisplay = true } }
    private var mouseDownPoint: NSPoint?
    private var draggedOut = false
    private var mouseInside = false
    private var fadeWork: DispatchWorkItem?
    private var fadePending = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        registerForDraggedTypes([.fileURL])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Finished result: show, then fade out (held while the mouse is over the field)

    func showResult(_ urls: [URL]) {
        mode = .done(urls)
        fadeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.fadeToIdleIfPossible() }
        fadeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + DropFieldView.resultLifetime, execute: work)
    }

    private func fadeToIdleIfPossible() {
        guard case .done = mode else { return }
        if mouseInside || mouseDownPoint != nil { fadePending = true; return }
        let fade = CATransition()
        fade.type = .fade
        fade.duration = 0.6
        layer?.add(fade, forKey: "fade")
        mode = .idle
    }

    override func mouseEntered(with event: NSEvent) { mouseInside = true }

    override func mouseExited(with event: NSEvent) {
        mouseInside = false
        guard fadePending else { return }
        fadePending = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.fadeToIdleIfPossible() }
    }

    // MARK: Drag in

    private func zone(for sender: NSDraggingInfo) -> Zone {
        convert(sender.draggingLocation, from: nil).y >= bounds.midY ? .high : .small
    }

    private func accepts(_ sender: NSDraggingInfo) -> Bool {
        (sender.draggingSource as? DropFieldView) !== self
            && sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self],
                                                       options: [.urlReadingFileURLsOnly: true])
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard accepts(sender) else { return [] }
        hoverZone = zone(for: sender)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard accepts(sender) else { return [] }
        hoverZone = zone(for: sender)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { hoverZone = nil }
    override func draggingEnded(_ sender: NSDraggingInfo) { hoverZone = nil }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let zone = zone(for: sender)
        hoverZone = nil
        guard let urls = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return false }
        onDrop?(urls, zone)
        return true
    }

    // MARK: Mouse: move window / drag result out / reveal / open panel

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if case .done = mode {
            mouseDownPoint = event.locationInWindow
            draggedOut = false
        } else if event.clickCount == 2 {
            onOpenPanel?()
        } else {
            window?.performDrag(with: event)   // move the field around
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard case .done(let urls) = mode, let start = mouseDownPoint, !draggedOut else { return }
        let p = event.locationInWindow
        guard hypot(p.x - start.x, p.y - start.y) > 3 else { return }
        draggedOut = true
        let items: [NSDraggingItem] = urls.enumerated().map { i, url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            let o = CGFloat(i) * 6
            item.setDraggingFrame(NSRect(x: bounds.midX - 24 + o, y: bounds.midY - 24 - o, width: 48, height: 48), contents: icon)
            return item
        }
        beginDraggingSession(with: items, event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        defer { mouseDownPoint = nil }
        guard case .done(let urls) = mode, mouseDownPoint != nil, !draggedOut else { return }
        if event.clickCount == 2 { onOpenPanel?() } else { NSWorkspace.shared.activateFileViewerSelecting(urls) }
    }

    override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? .copy : []
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let w = bounds.width, mid = bounds.midX

        if let hover = hoverZone {
            let half = NSRect(x: 0, y: hover == .high ? bounds.midY : 0, width: w, height: bounds.height / 2)
            NSColor.controlAccentColor.withAlphaComponent(0.35).setFill()
            NSBezierPath(roundedRect: half.insetBy(dx: 7, dy: 7), xRadius: 18, yRadius: 18).fill()
            NSColor.separatorColor.setFill()
            NSRect(x: 16, y: bounds.midY - 0.5, width: w - 32, height: 1).fill()
            let hi = hover == .high, lo = hover == .small
            text(L.t("HIGH", "HOCH"), y: 74, size: 11, weight: .bold, color: hi ? .labelColor : .secondaryLabelColor)
            text(Settings.highPreset.short, y: 61, size: 10, color: hi ? .labelColor : .secondaryLabelColor)
            text(L.t("SMALL", "KLEIN"), y: 37, size: 11, weight: .bold, color: lo ? .labelColor : .secondaryLabelColor)
            text(Settings.smallPreset.short, y: 24, size: 10, color: lo ? .labelColor : .secondaryLabelColor)
            return
        }

        switch mode {
        case .idle:
            symbol("waveform", at: NSPoint(x: mid, y: 68), size: 30, color: .labelColor)
            text("MP3", y: 36, size: 13, weight: .semibold)
            text("\(Settings.highPreset.short) · \(Settings.smallPreset.short)", y: 18, size: 9, color: .secondaryLabelColor)

        case .working(let done, let total, let fraction):
            let center = NSPoint(x: mid, y: 64), radius: CGFloat = 26
            let track = NSBezierPath()
            track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
            track.lineWidth = 5
            NSColor.tertiaryLabelColor.setStroke()
            track.stroke()
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: radius, startAngle: 90,
                          endAngle: 90 - 360 * CGFloat(max(0.02, min(fraction, 1))), clockwise: true)
            arc.lineWidth = 5
            arc.lineCapStyle = .round
            NSColor.controlAccentColor.setStroke()
            arc.stroke()
            text("\(Int(fraction * 100))%", y: 64, size: 11, weight: .semibold)
            text(total > 1 ? "\(done)/\(total)" : L.t("converting", "konvertiere"), y: 18, size: 9, color: .secondaryLabelColor)

        case .done(let urls):
            symbol("checkmark.circle.fill", at: NSPoint(x: mid, y: 74), size: 26, color: .systemGreen)
            let name = urls.count == 1 ? urls[0].lastPathComponent : L.t("\(urls.count) files", "\(urls.count) Dateien")
            text(name, y: 44, size: 10, weight: .medium, inset: 10)
            text(L.t("drag out · click", "rausziehen · klick"), y: 20, size: 9, color: .secondaryLabelColor)
        }
    }

    private func text(_ s: String, y: CGFloat, size: CGFloat, weight: NSFont.Weight = .regular,
                      color: NSColor = .labelColor, inset: CGFloat = 6) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingMiddle
        let str = NSAttributedString(string: s, attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: style])
        let h = str.size().height
        str.draw(in: NSRect(x: inset, y: y - h / 2, width: bounds.width - inset * 2, height: h))
    }

    private func symbol(_ name: String, at center: NSPoint, size: CGFloat, color: NSColor) {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return }
        let s = img.size
        img.draw(in: NSRect(x: center.x - s.width / 2, y: center.y - s.height / 2, width: s.width, height: s.height))
    }
}
