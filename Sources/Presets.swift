import Foundation

/// Tiny two-language string helper (German if the system prefers German, English otherwise).
enum L {
    static let isGerman = Locale.preferredLanguages.first?.hasPrefix("de") ?? false
    static func t(_ en: String, _ de: String) -> String { isGerman ? de : en }
}

/// The two drop zones of the desktop field.
enum Zone { case high, small }

/// An MP3 encoding preset.
enum Preset: Hashable {
    case cbr(Int)      // constant bitrate, joint stereo
    case vbr(Int)      // LAME VBR quality V0 (best) … V9
    case mono(Int)     // constant bitrate, mono
    case fit(Double)   // highest bitrate that keeps the file under N MB

    static let list: [Preset] = [.cbr(320), .vbr(0), .vbr(2), .vbr(5), .cbr(128), .vbr(6), .cbr(96), .vbr(7), .mono(64)]
    static let fitSizes: [Double] = [1, 2, 4, 8]

    static let defaultHigh: Preset = .vbr(0)
    static let defaultSmall: Preset = .vbr(6)

    /// Typical average bitrate of LAME VBR levels.
    private static let vbrAverage = [245, 225, 190, 175, 165, 130, 115, 100, 85, 65]

    var id: String {
        switch self {
        case .cbr(let k): return "cbr\(k)"
        case .vbr(let q): return "v\(q)"
        case .mono(let k): return "mono\(k)"
        case .fit(let mb): return "fit\(mb)"
        }
    }

    init?(id: String) {
        func num(_ prefix: String) -> String? { id.hasPrefix(prefix) ? String(id.dropFirst(prefix.count)) : nil }
        if let s = num("cbr"), let k = Int(s), (8...320).contains(k) { self = .cbr(k) }
        else if let s = num("mono"), let k = Int(s), (8...320).contains(k) { self = .mono(k) }
        else if let s = num("fit"), let mb = Double(s), mb > 0 { self = .fit(mb) }
        else if let s = num("v"), let q = Int(s), (0...9).contains(q) { self = .vbr(q) }
        else { return nil }
    }

    var title: String {
        switch self {
        case .cbr(let k): return "\(k) kbps CBR"
        case .vbr(let q): return "VBR V\(q)  (~\(Preset.vbrAverage[q]) kbps)"
        case .mono(let k): return "\(k) kbps Mono"
        case .fit(let mb): return L.t("Fit under \(Preset.format(mb)) MB", "Passt unter \(Preset.format(mb)) MB")
        }
    }

    var short: String {
        switch self {
        case .cbr(let k): return "\(k)k"
        case .vbr(let q): return "V\(q)"
        case .mono(let k): return "\(k)k mono"
        case .fit(let mb): return "≤\(Preset.format(mb)) MB"
        }
    }

    static func format(_ mb: Double) -> String {
        String(format: "%g", mb)
    }

    /// Picks the highest MP3 bitrate that keeps `seconds` of audio under `mb` megabytes (10^6 bytes).
    /// Below 64 kbps the output switches to mono. Returns nil if even 8 kbps is too large.
    static func bitrateToFit(mb: Double, seconds: Double) -> (kbps: Int, mono: Bool)? {
        guard seconds > 0 else { return nil }
        let budgetBits = mb * 1_000_000 * 8 * 0.97          // 3 % headroom for frame/tag overhead
        let maxKbps = budgetBits / seconds / 1000
        let rates = [8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320]
        guard let k = rates.last(where: { Double($0) <= maxKbps }) else { return nil }
        return (k, k < 64)
    }
}
