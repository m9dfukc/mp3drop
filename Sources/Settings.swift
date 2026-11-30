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
