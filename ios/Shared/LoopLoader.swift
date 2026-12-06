import AVFoundation

/// Loads any audio file (wav, aiff, mp3, m4a…) as the loop source, resampled to the engine rate, stereo.
enum LoopLoader {
    static let maxSeconds = 30.0

    static let maxBeatSeconds = 240.0   // a beat file: up to 4 minutes (about 90 MB at 48 kHz)

    static func load(url: URL, sampleRate sr: Double, maxSeconds limit: Double = LoopLoader.maxSeconds) -> TestLoop? {
        guard let f = try? AVAudioFile(forReading: url) else { return loadAsset(url: url, sampleRate: sr, maxSeconds: limit) }
        let inFmt = f.processingFormat
        let inFrames = AVAudioFrameCount(min(Double(f.length), limit * inFmt.sampleRate))
        guard inFrames > 0, let inBuf = AVAudioPCMBuffer(pcmFormat: inFmt, frameCapacity: inFrames) else { return nil }
        do { try f.read(into: inBuf, frameCount: inFrames) } catch { return nil }
        guard let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sr, channels: 2, interleaved: false),
              let conv = AVAudioConverter(from: inFmt, to: target) else { return nil }
        if inFmt.channelCount == 1 { conv.channelMap = [0, 0] }    // mono → both sides
        let cap = AVAudioFrameCount(Double(inBuf.frameLength) * sr / inFmt.sampleRate) + 4096
        guard let outBuf = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: cap) else { return nil }
        var fed = false
        var err: NSError?
        let status = conv.convert(to: outBuf, error: &err) { _, st in
            if fed { st.pointee = .endOfStream; return nil }
            fed = true; st.pointee = .haveData; return inBuf
        }
        guard status != .error, outBuf.frameLength > 0, let ch = outBuf.floatChannelData else { return nil }
        let n = Int(outBuf.frameLength)
        let data = UnsafeMutablePointer<Float>.allocate(capacity: n * 2)
        let r = target.channelCount > 1 ? ch[1] : ch[0]
        for i in 0..<n { data[2 * i] = ch[0][i]; data[2 * i + 1] = r[i] }
        return TestLoop(frames: n, data: data, name: shownName(url))
    }

    /// The name to show for a stored file: without its extension or the "loop-" / "beat-" it is stored under.
    static func shownName(_ url: URL) -> String {
        let n = url.deletingPathExtension().lastPathComponent
        for p in ["loop-", "beat-"] where n.hasPrefix(p) && n.count > p.count { return String(n.dropFirst(p.count)) }
        return n
    }

    /// The sound of a file AVAudioFile can't open (a video): read with an asset reader, resampled to the engine rate, stereo.
    static func loadAsset(url: URL, sampleRate sr: Double, maxSeconds limit: Double) -> TestLoop? {
        let asset = AVURLAsset(url: url)
        let tracks = asset.tracks(withMediaType: .audio)
        guard !tracks.isEmpty, let reader = try? AVAssetReader(asset: asset) else { return nil }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sr, AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ]
        let out = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: settings)
        guard reader.canAdd(out) else { return nil }
        reader.add(out)
        let total = CMTimeGetSeconds(asset.duration)
        let seconds = total.isFinite && total > 0 ? min(limit, total) : limit
        reader.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: seconds, preferredTimescale: 600))
        guard reader.startReading() else { return nil }
        let cap = Int((seconds + 1) * sr)
        let data = UnsafeMutablePointer<Float>.allocate(capacity: cap * 2)
        var n = 0
        while n < cap, let sb = out.copyNextSampleBuffer() {
            guard let bb = CMSampleBufferGetDataBuffer(sb) else { continue }
            let frames = min(CMBlockBufferGetDataLength(bb) / 8, cap - n)   // 2 channels of 32-bit floats
            if frames <= 0 { continue }
            if CMBlockBufferCopyDataBytes(bb, atOffset: 0, dataLength: frames * 8, destination: data + 2 * n) == kCMBlockBufferNoErr { n += frames }
        }
        reader.cancelReading()
        guard n > 0 else { data.deallocate(); return nil }
        return TestLoop(frames: n, data: data, name: shownName(url))
    }

    /// Where the user's chosen loop is kept (a copy inside the app, so it loads on every launch).
    static var storeDir: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("LiveSkratch")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// Copy a picked file into the app (or move it there: a temporary copy of a big video) and return the stored file's name.
    static func importFile(_ url: URL, prefix: String = "loop-", move: Bool = false) -> String? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let name = prefix + url.lastPathComponent
        let dst = storeDir.appendingPathComponent(name)
        // remove older imports
        for f in (try? FileManager.default.contentsOfDirectory(at: storeDir, includingPropertiesForKeys: nil)) ?? []
        where f.lastPathComponent.hasPrefix(prefix) { try? FileManager.default.removeItem(at: f) }
        do {
            if move { try FileManager.default.moveItem(at: url, to: dst) } else { try FileManager.default.copyItem(at: url, to: dst) }
            return name
        } catch { return nil }
    }
}
