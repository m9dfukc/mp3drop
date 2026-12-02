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

        applyPlacement()
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    // MARK: Position (see Placement)

    private var moveStart: (mouse: NSPoint, origin: NSPoint)?

    /// Puts the field into its corner. Never changes the saved placement: only the user does that.
    private func applyPlacement() {
        guard moveStart == nil else { return }
        let placement = Settings.placement
        guard let area = placement.screen?.visibleFrame else { return }
        setFrameOrigin(placement.origin(size: frame.size, in: area))
    }

    @objc private func screensChanged() {
        applyPlacement()
        // macOS may still shuffle windows around after this notification, so settle once more.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.applyPlacement() }
    }

    func beginMove() { moveStart = (NSEvent.mouseLocation, frame.origin) }

    func continueMove() {
        guard let start = moveStart else { return }
        let m = NSEvent.mouseLocation
        setFrameOrigin(NSPoint(x: start.origin.x + m.x - start.mouse.x, y: start.origin.y + m.y - start.mouse.y))
    }

    func endMove() {
        guard let start = moveStart else { return }
        moveStart = nil
        guard frame.origin != start.origin else { return }   // a plain click
        let center = NSPoint(x: frame.midX, y: frame.midY)
        let screen = NSScreen.screens.first { NSMouseInRect(center, $0.frame, false) }
            ?? NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? self.screen
        if let screen { Settings.placement = Placement(frame: frame, in: screen.visibleFrame, display: screen.uuid) }
        applyPlacement()   // pulls the field back in if it was dropped past an edge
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
            if case .done = mode {} else { stopFadeTimer() }
            needsDisplay = true
        }
    }
    var onDrop: (([URL], Zone, _ temporary: Bool) -> Void)?
    var onOpenPanel: (() -> Void)?
    var onFlush: (([URL], _ trash: Bool) -> Void)?
    var menuProvider: (() -> NSMenu)?

    private var hoverZone: Zone? { didSet { needsDisplay = true } }
    private var hoverTemporary = false { didSet { if hoverTemporary != oldValue { needsDisplay = true } } }
    private var mouseDownPoint: NSPoint?
    private var hovering = false { didSet { if hovering != oldValue { needsDisplay = true } } }
    private var hoverShift = false { didSet { if hoverShift != oldValue { needsDisplay = true } } }
    private var hoverTimer: Timer?
    private var closePressed = false
    private var lastFlush: TimeInterval = -1
    private var draggedOut = false
    private var dragOutActive = false
    private var fadeWork: DispatchWorkItem?
    private var fadeActivity: NSObjectProtocol?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        registerForDraggedTypes([.fileURL])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Finished result: show, then fade out (held while the mouse is over the field)

    func showResult(_ urls: [URL]) {
        mode = .done(urls)
        stopFadeTimer()
        // Without this, App Nap can hold back the timer while the field is covered by other windows.
        fadeActivity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                             reason: "Fading out the finished result")
        scheduleFade(after: Settings.resultLifetime)
        trackHover()
    }

    private func scheduleFade(after seconds: TimeInterval) {
        let work = DispatchWorkItem { [weak self] in self?.fadeToIdleIfPossible() }
        fadeWork = work
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + seconds, execute: work)
    }

    private func stopFadeTimer() {
        fadeWork?.cancel()
        fadeWork = nil
        if let activity = fadeActivity { ProcessInfo.processInfo.endActivity(activity) }
        fadeActivity = nil
    }

    private func fadeToIdleIfPossible() {
        guard case .done = mode else { return }
        if dragOutActive || isMouseOver { scheduleFade(after: 1.5); return }   // in use: look again shortly
        let fade = CATransition()
        fade.type = .fade
        fade.duration = 0.6
        layer?.add(fade, forKey: "fade")
        mode = .idle
    }

    /// Asks for the actual mouse position. Enter/exit and mouse-up events go missing around drags and covered windows.
    private var isMouseOver: Bool {
        guard let window, window.isVisible else { return false }
        let p = NSEvent.mouseLocation
        return NSMouseInRect(p, window.frame, false)
            && NSWindow.windowNumber(at: p, belowWindowWithWindowNumber: 0) == window.windowNumber
    }

    // MARK: × to clear the field (⇧ = Trash), shown while the mouse is over a finished result

    private static let closeCenter = NSPoint(x: 92, y: 92)
    private static let closeRect = NSRect(x: closeCenter.x - 12, y: closeCenter.y - 12, width: 24, height: 24)

    override func mouseEntered(with event: NSEvent) { trackHover() }
    override func mouseMoved(with event: NSEvent) { trackHover() }

    /// Polls while the mouse is over the field: the window never becomes key, so it gets no ⇧ events,
    /// and exit events go missing around drags.
    private func trackHover() {
        guard hoverTimer == nil, case .done = mode else { return }
        updateHover()
        guard hovering else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            self.updateHover()
            if !self.hovering { t.invalidate(); self.hoverTimer = nil }
        }
        hoverTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func updateHover() {
        if case .done = mode { hovering = isMouseOver } else { hovering = false }
        hoverShift = hovering && DropFieldView.temporaryKeyDown
    }

    // MARK: Drag in

    private func zone(for sender: NSDraggingInfo) -> Zone {
        convert(sender.draggingLocation, from: nil).y >= bounds.midY ? .high : .small
    }

    /// ⇧ while dropping = the MP3 goes to the Trash later. Updates arrive periodically, so this follows the key live.
    static var temporaryKeyDown: Bool { NSEvent.modifierFlags.contains(.shift) }

    private func accepts(_ sender: NSDraggingInfo) -> Bool {
        (sender.draggingSource as? DropFieldView) !== self
            && sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self],
                                                       options: [.urlReadingFileURLsOnly: true])
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard accepts(sender) else { return [] }
        hoverTemporary = DropFieldView.temporaryKeyDown
        hoverZone = zone(for: sender)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard accepts(sender) else { return [] }
        hoverTemporary = DropFieldView.temporaryKeyDown
        hoverZone = zone(for: sender)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { hoverZone = nil }
    override func draggingEnded(_ sender: NSDraggingInfo) { hoverZone = nil }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let zone = zone(for: sender), temporary = DropFieldView.temporaryKeyDown
        hoverZone = nil
        guard let urls = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return false }
        onDrop?(urls, zone, temporary)
        return true
    }

    // MARK: Mouse: move window / drag result out / reveal / open panel

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var fieldWindow: DropFieldWindow? { window as? DropFieldWindow }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = nil
        closePressed = false
        if case .done = mode, DropFieldView.closeRect.contains(convert(event.locationInWindow, from: nil)) {
            closePressed = true
        } else if case .done = mode {
            mouseDownPoint = event.locationInWindow
            draggedOut = false
        } else if event.clickCount == 2 {
            guard event.timestamp - lastFlush > NSEvent.doubleClickInterval else { return }   // double-click on the ×
            onOpenPanel?()
        } else {
            fieldWindow?.beginMove()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        fieldWindow?.continueMove()
        guard case .done(let urls) = mode, let start = mouseDownPoint, !draggedOut else { return }
        let p = event.locationInWindow
        guard hypot(p.x - start.x, p.y - start.y) > 3 else { return }
        draggedOut = true
        dragOutActive = true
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
        fieldWindow?.endMove()
        if closePressed {
            closePressed = false
            guard case .done(let urls) = mode,
                  DropFieldView.closeRect.contains(convert(event.locationInWindow, from: nil)) else { return }
            lastFlush = event.timestamp
            flush(urls, trash: event.modifierFlags.contains(.shift))
            return
        }
        defer { mouseDownPoint = nil }
        guard case .done(let urls) = mode, mouseDownPoint != nil, !draggedOut else { return }
        if event.clickCount == 2 { onOpenPanel?() } else { NSWorkspace.shared.activateFileViewerSelecting(urls) }
    }

    func flush(_ urls: [URL], trash: Bool) {
        mode = .idle
        onFlush?(urls, trash)
    }

    override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? .copy : []
    }

    /// No mouseUp arrives after a drag-out, so the press ends here.
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        dragOutActive = false
        mouseDownPoint = nil
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let w = bounds.width, mid = bounds.midX

        if let hover = hoverZone {
            let half = NSRect(x: 0, y: hover == .high ? bounds.midY : 0, width: w, height: bounds.height / 2)
            let temp = hoverTemporary
            (temp ? NSColor.systemOrange : .controlAccentColor).withAlphaComponent(0.35).setFill()
            NSBezierPath(roundedRect: half.insetBy(dx: 7, dy: 7), xRadius: 18, yRadius: 18).fill()
            if temp {
                label("clock", Settings.format(Settings.deleteDelay), y: bounds.midY, size: 10, weight: .semibold, color: .systemOrange)
            } else {
                NSColor.separatorColor.setFill()
                NSRect(x: 16, y: bounds.midY - 0.5, width: w - 32, height: 1).fill()
            }
            let hi = hover == .high, lo = hover == .small, up: CGFloat = temp ? 14 : 0
            text(L.t("HIGH", "HOCH"), y: 74 + up, size: 11, weight: .bold, color: hi ? .labelColor : .secondaryLabelColor)
            text(Settings.highPreset.short, y: 61 + up, size: 10, color: hi ? .labelColor : .secondaryLabelColor)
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
            if hovering {
                symbol(hoverShift ? "trash.circle.fill" : "xmark.circle.fill", at: DropFieldView.closeCenter, size: 15,
                       color: .white, hoverShift ? .systemOrange : .systemGray)
            }
            symbol("checkmark.circle.fill", at: NSPoint(x: mid, y: 74), size: 26, color: .white, .systemGreen)
            let name = urls.count == 1 ? urls[0].lastPathComponent : L.t("\(urls.count) files", "\(urls.count) Dateien")
            text(name, y: 44, size: 10, weight: .medium, inset: 10)
            let dues = urls.compactMap { AutoDelete.shared.due(for: $0) }
            if let due = dues.min() {
                let share = dues.count < urls.count ? "\(dues.count)/\(urls.count) · " : ""
                label("clock", share + AutoDelete.label(for: due), y: 20, size: 9, weight: .medium, color: .systemOrange)
            } else {
                text(L.t("drag out · click", "rausziehen · klick"), y: 20, size: 9, color: .secondaryLabelColor)
            }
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

    /// Symbol and text side by side, centered.
    private func label(_ name: String, _ s: String, y: CGFloat, size: CGFloat, weight: NSFont.Weight, color: NSColor) {
        let str = NSAttributedString(string: s, attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
        let t = str.size(), icon = size + 1, gap: CGFloat = 3
        let x = bounds.midX - (icon + gap + t.width) / 2
        symbol(name, at: NSPoint(x: x + icon / 2, y: y), size: size, color: color)
        str.draw(at: NSPoint(x: x + icon + gap, y: y - t.height / 2))
    }

    private func symbol(_ name: String, at center: NSPoint, size: CGFloat, color: NSColor...) {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: color))
        guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return }
        let s = img.size
        img.draw(in: NSRect(x: center.x - s.width / 2, y: center.y - s.height / 2, width: s.width, height: s.height))
    }
}
