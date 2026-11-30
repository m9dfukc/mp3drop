import AudioToolbox
import Foundation

struct EncodeError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Decodes any audio file macOS can read (WAV, AIFF, CAF, FLAC, ALAC, MP3, …) with ExtAudioFile
/// and encodes it to MP3 with the statically linked LAME library.
enum MP3Encoder {
    static func encode(input: URL, output: URL, preset: Preset, progress: (Double) -> Void = { _ in }) throws {
        var extRef: ExtAudioFileRef?
        guard ExtAudioFileOpenURL(input as CFURL, &extRef) == noErr, let ext = extRef else {
            throw EncodeError(L.t("Cannot read this file as audio.", "Datei kann nicht als Audio gelesen werden."))
        }
        defer { ExtAudioFileDispose(ext) }

        var fileFormat = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard ExtAudioFileGetProperty(ext, kExtAudioFileProperty_FileDataFormat, &size, &fileFormat) == noErr,
              fileFormat.mSampleRate > 0 else {
            throw EncodeError(L.t("Unsupported audio format.", "Nicht unterstütztes Audioformat."))
        }
        var fileFrames: Int64 = 0
        size = UInt32(MemoryLayout<Int64>.size)
        ExtAudioFileGetProperty(ext, kExtAudioFileProperty_FileLengthFrames, &size, &fileFrames)

        // Decode to interleaved Float32, at most stereo and at most 48 kHz (the MP3 maximum).
        let channels = min(max(Int(fileFormat.mChannelsPerFrame), 1), 2)
        let sampleRate = min(fileFormat.mSampleRate, 48_000)
        var client = AudioStreamBasicDescription(
            mSampleRate: sampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: UInt32(4 * channels), mFramesPerPacket: 1, mBytesPerFrame: UInt32(4 * channels),
            mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 32, mReserved: 0)
        guard ExtAudioFileSetProperty(ext, kExtAudioFileProperty_ClientDataFormat,
                                      UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &client) == noErr else {
            throw EncodeError(L.t("Cannot decode this audio format.", "Dieses Audioformat kann nicht dekodiert werden."))
        }
        let seconds = Double(fileFrames) / fileFormat.mSampleRate
        let expectedFrames = Double(fileFrames) * sampleRate / fileFormat.mSampleRate

        // Configure LAME.
        guard let lame = lame_init() else { throw EncodeError("LAME init failed") }
        defer { lame_close(lame) }
        lame_set_in_samplerate(lame, Int32(sampleRate))
        lame_set_num_channels(lame, Int32(channels))
        lame_set_quality(lame, 2)                    // high-quality noise shaping / psychoacoustics
        lame_set_write_id3tag_automatic(lame, 0)     // no tags, keeps output minimal
        lame_set_bWriteVbrTag(lame, 1)               // Xing/LAME header → correct duration & seeking
        let stereoMode = channels == 1 ? MONO : JOINT_STEREO

        switch preset {
        case .vbr(let q):
            lame_set_VBR(lame, vbr_default)
            lame_set_VBR_quality(lame, Float(q))
            lame_set_mode(lame, stereoMode)
        case .cbr(let k):
            lame_set_VBR(lame, vbr_off)
            lame_set_brate(lame, Int32(k))
            lame_set_mode(lame, stereoMode)
        case .mono(let k):
            lame_set_VBR(lame, vbr_off)
            lame_set_brate(lame, Int32(k))
            lame_set_mode(lame, MONO)
        case .fit(let mb):
            guard fileFrames > 0 else {
                throw EncodeError(L.t("Unknown duration – cannot fit to size.", "Unbekannte Länge – Zielgröße nicht berechenbar."))
            }
            guard let fit = Preset.bitrateToFit(mb: mb, seconds: seconds) else {
                throw EncodeError(L.t("Too long to fit under \(Preset.format(mb)) MB.",
                                      "Zu lang für unter \(Preset.format(mb)) MB."))
            }
            lame_set_VBR(lame, vbr_off)
            lame_set_brate(lame, Int32(fit.kbps))
            lame_set_mode(lame, fit.mono ? MONO : stereoMode)
        }
        guard lame_init_params(lame) >= 0 else { throw EncodeError("LAME rejected the encoder settings") }

        // Write to a hidden temp file next to the target, then move into place.
        let temp = output.deletingLastPathComponent()
            .appendingPathComponent(".\(output.lastPathComponent).\(UUID().uuidString.prefix(8)).part")
        let fd = open(temp.path, O_WRONLY | O_CREAT | O_EXCL, 0o644)
        guard fd >= 0 else {
            let reason = String(cString: strerror(errno))
            throw EncodeError(L.t("Cannot write to \(output.deletingLastPathComponent().path) (\(reason)).",
                                  "Kann nicht nach \(output.deletingLastPathComponent().path) schreiben (\(reason))."))
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        var success = false
        defer {
            try? handle.close()
            if !success { try? FileManager.default.removeItem(at: temp) }
        }

        let chunk = 16_384
        var pcm = [Float](repeating: 0, count: chunk * channels)
        var mp3 = [UInt8](repeating: 0, count: chunk * 5 / 4 + 7200)
        var framesDone = 0.0

        while true {
            var frames = UInt32(chunk)
            let status = pcm.withUnsafeMutableBytes { raw -> OSStatus in
                var list = AudioBufferList(
                    mNumberBuffers: 1,
                    mBuffers: AudioBuffer(mNumberChannels: UInt32(channels), mDataByteSize: UInt32(raw.count),
                                          mData: raw.baseAddress))
                return ExtAudioFileRead(ext, &frames, &list)
            }
            guard status == noErr else { throw EncodeError(L.t("Read error (\(status)).", "Lesefehler (\(status)).")) }
            if frames == 0 { break }

            let written = pcm.withUnsafeBufferPointer { p in
                mp3.withUnsafeMutableBufferPointer { m in
                    channels == 2
                        ? lame_encode_buffer_interleaved_ieee_float(lame, p.baseAddress, Int32(frames), m.baseAddress, Int32(m.count))
                        : lame_encode_buffer_ieee_float(lame, p.baseAddress, p.baseAddress, Int32(frames), m.baseAddress, Int32(m.count))
                }
            }
            guard written >= 0 else { throw EncodeError("LAME encode error \(written)") }
            try handle.write(contentsOf: mp3[0..<Int(written)])

            framesDone += Double(frames)
            if expectedFrames > 0 { progress(min(framesDone / expectedFrames, 1)) }
        }

        let flushed = mp3.withUnsafeMutableBufferPointer { lame_encode_flush(lame, $0.baseAddress, Int32($0.count)) }
        if flushed > 0 { try handle.write(contentsOf: mp3[0..<Int(flushed)]) }

        // Rewrite the first frame with the final Xing/LAME tag (needed for VBR duration).
        let tagSize = mp3.withUnsafeMutableBufferPointer { lame_get_lametag_frame(lame, $0.baseAddress, $0.count) }
        if tagSize > 0 && tagSize <= mp3.count {
            try handle.seek(toOffset: 0)
            try handle.write(contentsOf: mp3[0..<tagSize])
        }
        try handle.close()
        try FileManager.default.moveItem(at: temp, to: output)
        success = true
        progress(1)
    }
}
