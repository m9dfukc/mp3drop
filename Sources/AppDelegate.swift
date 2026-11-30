import AppKit
import ServiceManagement
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate, NSDraggingDestination {
    private var statusItem: NSStatusItem!
    private let fieldView = DropFieldView(frame: .zero)
    private lazy var fieldWindow = DropFieldWindow(field: fieldView)
    private let converter = Converter()
    private var lastOutputs: [URL] = []
    private var resetWork: DispatchWorkItem?

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        setStatusIcon("waveform")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        // Accept files dropped onto the menu bar icon (⌥ = small preset).
        if let window = statusItem.button?.window {
            window.registerForDraggedTypes([.fileURL])
            window.delegate = self
        }

        fieldView.onDrop = { [weak self] urls, zone in self?.convert(urls, zone: zone) }
        fieldView.onOpenPanel = { [weak self] in self?.openFiles() }
        fieldView.menuProvider = { [weak self] in
            let menu = NSMenu()
            self?.populate(menu)
            return menu
        }
        converter.onUpdate = { [weak self] status in self?.apply(status) }

        if Settings.showDesktopField { fieldWindow.orderFront(nil) }
    }

    /// Files dropped on the app icon in Finder or opened via "Open With" (⌥ = small preset).
    func application(_ application: NSApplication, open urls: [URL]) {
        convert(urls, zone: NSEvent.modifierFlags.contains(.option) ? .small : .high)
    }

    /// Launching the app again while it runs brings the desktop field back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Settings.showDesktopField = true
        fieldWindow.orderFront(nil)
        return false
    }

    // MARK: Conversion

    private func convert(_ urls: [URL], zone: Zone) {
        resetWork?.cancel()
        converter.convert(urls, zone: zone)
    }

    private func apply(_ status: Converter.Status) {
        switch status {
        case .working(let done, let total, let fraction):
            fieldView.mode = .working(done: done, total: total, fraction: fraction)
            setStatusIcon("hourglass")

        case .finished(let outputs, let errors):
            if !outputs.isEmpty { lastOutputs = outputs }
            fieldView.mode = outputs.isEmpty ? .idle : .done(outputs)
            setStatusIcon(outputs.isEmpty ? "waveform" : "checkmark.circle")

            let work = DispatchWorkItem { [weak self] in
                guard let self, !self.converter.isBusy else { return }
                self.setStatusIcon("waveform")
            }
            resetWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
            // The finished result stays draggable for 10 minutes, then the field goes back to idle.
            DispatchQueue.main.asyncAfter(deadline: .now() + 600) { [weak self] in
                guard let self, case .done(let shown) = self.fieldView.mode, shown == outputs else { return }
                self.fieldView.mode = .idle
            }
            if !errors.isEmpty { showErrors(errors) }
        }
    }

    private func showErrors(_ errors: [String]) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L.t("Some files could not be converted", "Einige Dateien konnten nicht konvertiert werden")
        let shown = errors.prefix(12).joined(separator: "\n")
        alert.informativeText = errors.count > 12 ? shown + "\n…" : shown
        alert.runModal()
    }

    private func setStatusIcon(_ name: String) {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "MP3Drop")
        image?.isTemplate = true
        statusItem.button?.image = image
    }

    // MARK: Menu-bar icon as drop target (window delegate receives the drag)

    func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        statusItem.button?.highlight(true)
        return .copy
    }

    func draggingExited(_ sender: NSDraggingInfo?) { statusItem.button?.highlight(false) }

    func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        statusItem.button?.highlight(false)
        guard let urls = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return false }
        convert(urls, zone: NSEvent.modifierFlags.contains(.option) ? .small : .high)
        return true
    }

    // MARK: Menu (same content for menu bar icon and right-click on the field)

    func menuNeedsUpdate(_ menu: NSMenu) { populate(menu) }

    private func populate(_ menu: NSMenu) {
        menu.removeAllItems()

        if !lastOutputs.isEmpty {
            let name = lastOutputs.count == 1 ? lastOutputs[0].lastPathComponent
                                              : L.t("\(lastOutputs.count) files", "\(lastOutputs.count) Dateien")
            menu.addItem(item(L.t("Show “\(name)” in Finder", "„\(name)“ im Finder zeigen"), #selector(revealLast)))
            menu.addItem(.separator())
        }

        menu.addItem(submenu(L.t("Top zone (high)", "Zone oben (Hoch)") + ":  " + Settings.highPreset.short,
                             presetMenu(for: .high)))
        menu.addItem(submenu(L.t("Bottom zone (small)", "Zone unten (Klein)") + ":  " + Settings.smallPreset.short,
                             presetMenu(for: .small)))
        menu.addItem(submenu(L.t("Output folder", "Ausgabeordner"), outputMenu()))
        menu.addItem(.separator())

        let field = item(L.t("Show desktop field", "Desktop-Feld anzeigen"), #selector(toggleField))
        field.state = Settings.showDesktopField ? .on : .off
        menu.addItem(field)
        let login = item(L.t("Launch at login", "Bei Anmeldung starten"), #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(item(L.t("Quit MP3Drop", "MP3Drop beenden"), #selector(quit), key: "q"))
    }

    private func presetMenu(for zone: Zone) -> NSMenu {
        let menu = NSMenu()
        let current = Settings.preset(for: zone)
        for preset in Preset.list {
            let i = item(preset.title, #selector(choosePreset(_:)), represented: (zone, preset))
            i.state = preset == current ? .on : .off
            menu.addItem(i)
        }
        menu.addItem(.separator())
        var currentIsListedFit = false
        for mb in Preset.fitSizes {
            let preset = Preset.fit(mb)
            let i = item(preset.title, #selector(choosePreset(_:)), represented: (zone, preset))
            i.state = preset == current ? .on : .off
            currentIsListedFit = currentIsListedFit || preset == current
            menu.addItem(i)
        }
        var customTitle = L.t("Fit under custom size…", "Passt unter eigene Größe…")
        var customOn = false
        if case .fit = current, !currentIsListedFit {
            customTitle = current.title + "…"
            customOn = true
        }
        let custom = item(customTitle, #selector(chooseCustomSize(_:)), represented: zone)
        custom.state = customOn ? .on : .off
        menu.addItem(custom)
        return menu
    }

    private func outputMenu() -> NSMenu {
        let menu = NSMenu()
        let options: [(OutputLocation, String)] = [
            (.downloads, L.t("Downloads", "Downloads")),
            (.desktop, L.t("Desktop", "Schreibtisch")),
            (.source, L.t("Next to original", "Neben Originaldatei")),
        ]
        for (location, title) in options {
            let i = item(title, #selector(chooseOutput(_:)), represented: location.rawValue)
            i.state = Settings.output == location ? .on : .off
            menu.addItem(i)
        }
        menu.addItem(.separator())
        if let folder = Settings.customFolder {
            let i = item(folder.lastPathComponent, #selector(chooseOutput(_:)), represented: OutputLocation.custom.rawValue)
            i.state = Settings.output == .custom ? .on : .off
            i.toolTip = folder.path
            menu.addItem(i)
        }
        menu.addItem(item(L.t("Choose folder…", "Ordner wählen…"), #selector(chooseFolder)))
        return menu
    }

    private func item(_ title: String, _ action: Selector, key: String = "", represented: Any? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        i.representedObject = represented
        return i
    }

    private func submenu(_ title: String, _ menu: NSMenu) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.submenu = menu
        return i
    }

    // MARK: Menu actions

    @objc private func choosePreset(_ sender: NSMenuItem) {
        guard let (zone, preset) = sender.representedObject as? (Zone, Preset) else { return }
        Settings.setPreset(preset, for: zone)
        fieldView.needsDisplay = true
    }

    @objc private func chooseCustomSize(_ sender: NSMenuItem) {
        guard let zone = sender.representedObject as? Zone else { return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L.t("Maximum file size in MB", "Maximale Dateigröße in MB")
        alert.informativeText = L.t("MP3Drop picks the highest bitrate that stays below this size.",
                                    "MP3Drop wählt die höchste Bitrate, die unter dieser Größe bleibt.")
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        if case .fit(let mb) = Settings.preset(for: zone) { input.stringValue = Preset.format(mb) } else { input.stringValue = "3" }
        alert.accessoryView = input
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: L.t("Cancel", "Abbrechen"))
        alert.window.initialFirstResponder = input
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let value = Double(input.stringValue.replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespaces)) ?? 0
        guard value > 0 else { return }
        Settings.setPreset(.fit(value), for: zone)
        fieldView.needsDisplay = true
    }

    @objc private func chooseOutput(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let location = OutputLocation(rawValue: raw) else { return }
        Settings.output = location
    }

    @objc private func chooseFolder() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = L.t("Use Folder", "Ordner verwenden")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Settings.customFolder = url
        Settings.output = .custom
    }

    @objc private func toggleField() {
        Settings.showDesktopField.toggle()
        if Settings.showDesktopField { fieldWindow.orderFront(nil) } else { fieldWindow.orderOut(nil) }
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            showErrors([error.localizedDescription])
        }
    }

    @objc private func revealLast() { NSWorkspace.shared.activateFileViewerSelecting(lastOutputs) }

    @objc private func quit() { NSApp.terminate(nil) }

    private func openFiles() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.audio, .folder]
        panel.prompt = L.t("Convert", "Konvertieren")
        guard panel.runModal() == .OK else { return }
        convert(panel.urls, zone: NSEvent.modifierFlags.contains(.option) ? .small : .high)
    }
}
