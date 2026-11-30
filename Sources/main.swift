import AppKit

// Headless mode for scripting and tests:
//   MP3Drop.app/Contents/MacOS/MP3Drop --convert <preset> <input> <output.mp3>
// Presets: cbr320, v0, v2, v5, cbr128, v6, cbr96, v7, mono64, fit<MB> (e.g. fit2.5)
let args = CommandLine.arguments
if args.count >= 2, args[1] == "--convert" {
    guard args.count == 5, let preset = Preset(id: args[2]) else {
        FileHandle.standardError.write("usage: MP3Drop --convert <preset> <input> <output.mp3>\n".data(using: .utf8)!)
        exit(2)
    }
    do {
        try MP3Encoder.encode(input: URL(fileURLWithPath: args[3]), output: URL(fileURLWithPath: args[4]), preset: preset)
        exit(0)
    } catch {
        FileHandle.standardError.write("error: \(error.localizedDescription)\n".data(using: .utf8)!)
        exit(1)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
