import Foundation

enum OutputLocation: String {
    case downloads, desktop, source, custom
}

/// All persisted preferences (UserDefaults).
enum Settings {
    private static let d = UserDefaults.standard

    static var highPreset: Preset {
        get { d.string(forKey: "presetHigh").flatMap(Preset.init(id:)) ?? Preset.defaultHigh }
        set { d.set(newValue.id, forKey: "presetHigh") }
    }

    static var smallPreset: Preset {
        get { d.string(forKey: "presetSmall").flatMap(Preset.init(id:)) ?? Preset.defaultSmall }
        set { d.set(newValue.id, forKey: "presetSmall") }
    }

    static func preset(for zone: Zone) -> Preset { zone == .high ? highPreset : smallPreset }

    static func setPreset(_ preset: Preset, for zone: Zone) {
        if zone == .high { highPreset = preset } else { smallPreset = preset }
    }

    static var output: OutputLocation {
        get { d.string(forKey: "output").flatMap(OutputLocation.init(rawValue:)) ?? .downloads }
        set { d.set(newValue.rawValue, forKey: "output") }
    }

    static var customFolder: URL? {
        get { d.string(forKey: "customFolder").map { URL(fileURLWithPath: $0, isDirectory: true) } }
        set { d.set(newValue?.path, forKey: "customFolder") }
    }

    static var showDesktopField: Bool {
        get { d.object(forKey: "showDesktopField") as? Bool ?? true }
        set { d.set(newValue, forKey: "showDesktopField") }
    }

    /// Where the user put the desktop field (taken over from the 1.0 frame autosave if there is one).
    static var placement: Placement {
        get {
            if let data = d.data(forKey: "fieldPlacement"), let p = try? JSONDecoder().decode(Placement.self, from: data) { return p }
            return d.string(forKey: "NSWindow Frame MP3DropField").flatMap(Placement.init(legacyFrame:)) ?? .initial
        }
        set { d.set(try? JSONEncoder().encode(newValue), forKey: "fieldPlacement") }
    }

    /// How long a finished result stays in the field (seconds).
    static let resultLifetimes: [TimeInterval] = [60, 300, 900, 3600]
    static var resultLifetime: TimeInterval {
        get { (d.object(forKey: "resultLifetime") as? Double).flatMap { $0 > 0 ? $0 : nil } ?? 300 }
        set { d.set(newValue, forKey: "resultLifetime") }
    }

    /// When temporary MP3s go to the Trash (seconds).
    static let deleteDelays: [TimeInterval] = [600, 3600, 86_400, 7 * 86_400]
    static var deleteDelay: TimeInterval {
        get { (d.object(forKey: "deleteDelay") as? Double).flatMap { $0 > 0 ? $0 : nil } ?? 3600 }
        set { d.set(newValue, forKey: "deleteDelay") }
    }

    static func format(_ seconds: TimeInterval) -> String {
        let s = Int(seconds)
        if s >= 86_400 { let n = s / 86_400; return n == 1 ? L.t("1 day", "1 Tag") : L.t("\(n) days", "\(n) Tage") }
        if s >= 3600 { return L.t("\(s / 3600) h", "\(s / 3600) Std") }
        return "\(s / 60) " + L.t("min", "Min")
    }

    static var downloadsFolder: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    }

    static var desktopFolder: URL {
        FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
    }

    /// Where the MP3 for `input` goes. Falls back to Downloads if a custom folder vanished.
    static func outputDirectory(for input: URL) -> URL {
        switch output {
        case .downloads: return downloadsFolder
        case .desktop: return desktopFolder
        case .source: return input.deletingLastPathComponent()
        case .custom:
            var isDir: ObjCBool = false
            if let folder = customFolder, FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue {
                return folder
            }
            return downloadsFolder
        }
    }
}
