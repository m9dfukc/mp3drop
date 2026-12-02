import Foundation
import UniformTypeIdentifiers

/// Runs conversions in parallel and reports aggregated progress on the main thread.
final class Converter {
    enum Status {
        case working(done: Int, total: Int, fraction: Double)
        case finished(outputs: [URL], errors: [String])
    }

    var onUpdate: ((Status) -> Void)?
    var onTemporaryOutput: ((URL) -> Void)?   // before the final .finished

    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = max(1, ProcessInfo.processInfo.activeProcessorCount - 2)
        q.qualityOfService = .userInitiated
        return q
    }()

    // Batch state – only touched on the main thread.
    private var total = 0
    private var completed = 0
    private var running: [Int: Double] = [:]
    private var outputs: [URL] = []
    private var errors: [String] = []
    private var reserved = Set<String>()

    var isBusy: Bool { completed < total }

    func convert(_ urls: [URL], zone: Zone, temporary: Bool = false) {
        let files = Converter.collectAudioFiles(urls)
        guard !files.isEmpty else {
            onUpdate?(.finished(outputs: [], errors: [L.t("No audio files found.", "Keine Audiodateien gefunden.")]))
            return
        }
        if !isBusy { total = 0; completed = 0; running = [:]; outputs = []; errors = [] }

        let preset = Settings.preset(for: zone)
        for input in files {
            let output: URL
            do { output = try reserveOutput(for: input, zone: zone) } catch {
                errors.append("\(input.lastPathComponent): \(error.localizedDescription)")
                continue
            }
            total += 1
            let id = total
            running[id] = 0
            queue.addOperation { [weak self] in
                var lastReported = -1.0
                let result = Result {
                    try MP3Encoder.encode(input: input, output: output, preset: preset) { p in
                        guard p - lastReported >= 0.02 else { return }
                        lastReported = p
                        DispatchQueue.main.async {
                            guard let self, self.running[id] != nil else { return }
                            self.running[id] = p
                            self.emit()
                        }
                    }
                }
                DispatchQueue.main.async { self?.finish(id: id, input: input, output: output, temporary: temporary, result: result) }
            }
        }
        if total == 0 { onUpdate?(.finished(outputs: [], errors: errors)) } else { emit() }
    }

    private func finish(id: Int, input: URL, output: URL, temporary: Bool, result: Result<Void, Error>) {
        running[id] = nil
        reserved.remove(output.path)
        completed += 1
        switch result {
        case .success:
            outputs.append(output)
            if temporary { onTemporaryOutput?(output) }
        case .failure(let e): errors.append("\(input.lastPathComponent): \(e.localizedDescription)")
        }
        if isBusy { emit() } else { onUpdate?(.finished(outputs: outputs, errors: errors)) }
    }

    private func emit() {
        guard isBusy else { return }
        let fraction = (Double(completed) + running.values.reduce(0, +)) / Double(max(total, 1))
        onUpdate?(.working(done: completed, total: total, fraction: fraction))
    }

    /// `song.wav` → `song.mp3` (high) or `song-small.mp3` (small); never overwrites, appends " 2", " 3", …
    private func reserveOutput(for input: URL, zone: Zone) throws -> URL {
        let dir = Settings.outputDirectory(for: input)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let base = input.deletingPathExtension().lastPathComponent + (zone == .small ? "-small" : "")
        var candidate = dir.appendingPathComponent(base + ".mp3")
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) || reserved.contains(candidate.path) {
            candidate = dir.appendingPathComponent("\(base) \(n).mp3")
            n += 1
        }
        reserved.insert(candidate.path)
        return candidate
    }

    /// Expands folders recursively and keeps only files macOS identifies as audio.
    static func collectAudioFiles(_ urls: [URL]) -> [URL] {
        var result: [URL] = []
        for url in urls {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                let items = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey],
                                                           options: [.skipsHiddenFiles, .skipsPackageDescendants])
                while let item = items?.nextObject() as? URL {
                    if isAudio(item) { result.append(item) }
                }
            } else if isAudio(url) {
                result.append(url)
            }
        }
        return result
    }

    static func isAudio(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return false }
        return type.conforms(to: .audio)
    }
}
