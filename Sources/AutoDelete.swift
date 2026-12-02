import AppKit

/// MP3s that go to the Trash after a while (dropped with ⇧, or marked in the menu afterwards).
/// The list survives restarts. A file that was moved, renamed or changed in the meantime is kept.
final class AutoDelete {
    struct Entry: Codable, Equatable {
        var path: String
        var due: Date
        var size: Int64
        var modified: Double
        var url: URL { URL(fileURLWithPath: path) }
    }

    static let shared = AutoDelete()

    /// Called on the main thread with the files that went to the Trash and those that could not.
    var onDeleted: (([URL], [String]) -> Void)?

    private(set) var entries: [Entry] {
        didSet { defaults.set(try? JSONEncoder().encode(entries), forKey: key) }
    }
    private let defaults: UserDefaults
    private let key = "pendingDeletions"
    private var timer: DispatchWorkItem?
    private var finished: [String: Look] = [:]   // latest results as they were right after conversion

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        entries = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    /// Catches up on everything that came due while the app was not running.
    func start() {
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(run),
                                                          name: NSWorkspace.didWakeNotification, object: nil)
        run()
    }

    func due(for url: URL) -> Date? { entries.first { $0.path == url.path }?.due }

    func schedule(_ url: URL, after seconds: TimeInterval) {
        guard case .file(let size, let modified) = AutoDelete.look(at: url.path) else { return }
        var list = entries.filter { $0.path != url.path }
        list.append(Entry(path: url.path, due: Date().addingTimeInterval(seconds), size: size, modified: modified))
        entries = list
        setTimer()
    }

    /// Notes what fresh results look like, so `trashNow` can tell whether they were changed since.
    func remember(_ urls: [URL]) {
        finished = Dictionary(urls.map { ($0.path, AutoDelete.look(at: $0.path)) }, uniquingKeysWith: { $1 })
    }

    /// Moves results to the Trash right away. Same protection as the timed deletion.
    func trashNow(_ urls: [URL]) {
        var deleted: [URL] = [], errors: [String] = [], settled: [URL] = []
        for url in urls {
            let name = url.lastPathComponent, now = AutoDelete.look(at: url.path)
            switch now {
            case .gone:
                settled.append(url)
            case .unreachable:
                errors.append("\(name): " + L.t("not reachable", "nicht erreichbar"))
            case .file:
                settled.append(url)
                guard now == finished[url.path] else {
                    errors.append("\(name): " + L.t("was changed and is kept", "wurde geändert und bleibt erhalten"))
                    continue
                }
                do {
                    try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                    deleted.append(url)
                } catch {
                    errors.append("\(name): \(error.localizedDescription)")
                }
            }
        }
        cancel(settled)
        if !deleted.isEmpty || !errors.isEmpty { onDeleted?(deleted, errors) }
    }

    func cancel(_ urls: [URL]) {
        let paths = Set(urls.map(\.path))
        entries = entries.filter { !paths.contains($0.path) }
        setTimer()
    }

    @objc private func run() {
        let now = Date()
        var rest: [Entry] = [], deleted: [URL] = [], errors: [String] = []
        for entry in entries {
            guard entry.due <= now else { rest.append(entry); continue }
            switch AutoDelete.look(at: entry.path) {
            case .file(let size, let modified):
                guard size == entry.size, modified == entry.modified else { continue }   // changed: keep the file
                do {
                    try FileManager.default.trashItem(at: entry.url, resultingItemURL: nil)
                    deleted.append(entry.url)
                } catch {
                    errors.append("\(entry.url.lastPathComponent): \(error.localizedDescription)")
                }
            case .gone:
                continue                                                                 // moved, renamed or deleted
            case .unreachable:                                                           // e.g. drive not connected: try later
                if now.timeIntervalSince(entry.due) < 30 * 86_400 { rest.append(entry) }
            }
        }
        if rest != entries { entries = rest }
        setTimer()
        if !deleted.isEmpty || !errors.isEmpty { onDeleted?(deleted, errors) }
    }

    private func setTimer() {
        timer?.cancel()
        guard let next = entries.map(\.due).min() else { return }
        let work = DispatchWorkItem { [weak self] in self?.run() }
        timer = work
        // Overdue entries are the unreachable ones: look again every 10 minutes.
        let seconds = next > Date() ? next.timeIntervalSinceNow : min(600, nextUpcoming() ?? 600)
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + max(seconds, 0.1), execute: work)
    }

    private func nextUpcoming() -> TimeInterval? {
        entries.map(\.due.timeIntervalSinceNow).filter { $0 > 0 }.min()
    }

    private enum Look: Equatable { case file(size: Int64, modified: Double), gone, unreachable }

    /// `lstat`, so a symlink put in place of the MP3 is never followed.
    private static func look(at path: String) -> Look {
        var s = stat()
        guard lstat(path, &s) == 0 else {
            guard errno == ENOENT || errno == ENOTDIR else { return .unreachable }
            let folder = (path as NSString).deletingLastPathComponent
            return FileManager.default.fileExists(atPath: folder) ? .gone : .unreachable
        }
        guard s.st_mode & S_IFMT == S_IFREG else { return .gone }
        return .file(size: Int64(s.st_size), modified: Double(s.st_mtimespec.tv_sec) + Double(s.st_mtimespec.tv_nsec) / 1e9)
    }

    // MARK: Labels

    /// "14:32" today, otherwise "9.12."
    static func label(for due: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: L.isGerman ? "de" : "en")
        if Calendar.current.isDateInToday(due) { f.timeStyle = .short } else { f.setLocalizedDateFormatFromTemplate("dM") }
        return f.string(from: due)
    }
}
