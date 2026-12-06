import AVFoundation
import AudioToolbox
import Combine
import MediaPlayer

/// The standalone app's audio: RemoteIO with every input and output channel of the interface,
/// the WOW on one input, live audio on one or two others, the result on a chosen output pair.
final class AppHost: ObservableObject, ScratcherHost {
    private(set) var processor: Processor
    let isPlugin = false
    static let settingsKey = "LiveSkratchSettings"

    var settings: ScratcherSettings {
        didSet {
            settings.apply(to: processor)
            settings.save(key: AppHost.settingsKey)
            updateRouting()
            if settings.playAlong != oldValue.playAlong { restart() }   // the session's mixing option only changes on a restart
            else if settings.virtualPlatter != oldValue.virtualPlatter { audioQueue.async { [weak self] in self?.applySessionMode() } }
        }
    }
    @Published private(set) var inputChannelNames: [String] = []
    @Published private(set) var outputPairNames: [String] = ["Outputs 1–2"]
    @Published private(set) var routeDescription = "Starting audio…"
    @Published private(set) var running = false
    @Published private(set) var loopName = ""
    @Published private(set) var beatName = ""
    /// A song or video is being copied in or decoded.
    @Published private(set) var loopBusy = false
    /// The picture of the loop, when the loop is a video (shown at the needle on the Scratch screen).
    let video = VideoFrames()
    private var loopTicket = 0   // only the newest load is installed
    @Published var problem: String? = nil

    private let loops = LoopSlot()
    private var au: AUAudioUnit?
    private var pull: AURenderBlock?
    /// Input buffers owned by us (AVAudioPCMBuffer's buffer-list getter resets the byte sizes, which made every pull fail).
    private var inABL: UnsafeMutableAudioBufferListPointer?
    private var inStore: UnsafeMutablePointer<Float>?
    private var inChans: [UnsafeMutablePointer<Float>] = []
    private let audioQueue = DispatchQueue(label: "liveskratch.audio-setup", qos: .userInitiated)
    private let maxFrames = 4096
    private let outL: UnsafeMutablePointer<Float>, outR: UnsafeMutablePointer<Float>
    // render-thread copies of the routing (plain Ints)
    private var inCh = 0, outCh = 2, rCtrl = 0, rCtrlR = 1, rLiveL = 1, rLiveR = 1, rPair = 0
    // the beat to scratch over: straight from inputs or a file to an output pair, never on the tape or through the fader
    private let beatL: UnsafeMutablePointer<Float>, beatR: UnsafeMutablePointer<Float>
    private var rBeatMode = 0, rBeatL = 2, rBeatR = 3, rBeatPair = -1   // mode: 0 off, 1 inputs, 2 file
    private var rBeatGain: Float = 0.8
    private var beatData: UnsafeMutablePointer<Float>? = nil, beatFrames = 0, beatPos = 0   // render-thread view of the beat file
    private var beatLoop: TestLoop?, beatRetired: TestLoop?    // keep the file alive (and the last one, one swap longer)
    private var observers: [NSObjectProtocol] = []
    /// False while the app is in the background: the mic and the audio session stay off then, and nothing restarts them.
    private var foreground = true

    init() {
        settings = ScratcherSettings.load(key: AppHost.settingsKey)
        processor = Processor(sr: 48000)
        outL = .allocate(capacity: maxFrames); outL.initialize(repeating: 0, count: maxFrames)
        outR = .allocate(capacity: maxFrames); outR.initialize(repeating: 0, count: maxFrames)
        beatL = .allocate(capacity: maxFrames); beatL.initialize(repeating: 0, count: maxFrames)
        beatR = .allocate(capacity: maxFrames); beatR.initialize(repeating: 0, count: maxFrames)
        settings.apply(to: processor)
        loadLoop()
        loadBeat()
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, let raw = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
            if reason == .newDeviceAvailable || reason == .oldDeviceUnavailable || reason == .override { self.restart() }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            if type == .ended { self.restart() }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            self?.restart()
        })
    }
    deinit {
        au?.stopHardware(); au?.deallocateRenderResources(); freeInput()
        outL.deallocate(); outR.deallocate(); beatL.deallocate(); beatR.deallocate()
    }

    // MARK: loop

    /// The built-in loop plays at once; a saved file (up to 4 minutes, perhaps a video) takes its place when it has loaded.
    private func loadLoop() {
        loops.install(TestLoop.synthetic(sampleRate: processor.sr), into: processor)
        loopName = loops.current?.name ?? ""
        guard let name = settings.loopFile else { video.clear(); return }
        loadStored(name) { [weak self] ok in
            if !ok { self?.problem = "Couldn't open your saved loop, so the built-in loop is playing." }
        }
    }
    /// Decode a file kept in the app off the main thread, then install it (and read its picture if it is a video).
    private func loadStored(_ name: String, done: @escaping (Bool) -> Void) {
        let url = LoopLoader.storeDir.appendingPathComponent(name), sr = processor.sr
        loopTicket += 1
        let ticket = loopTicket
        loopBusy = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let l = LoopLoader.load(url: url, sampleRate: sr, maxSeconds: LoopLoader.maxBeatSeconds)
            DispatchQueue.main.async {
                guard let self, ticket == self.loopTicket else { return }
                self.loopBusy = false
                if let l, abs(sr - self.processor.sr) < 1 {
                    self.loops.install(l, into: self.processor)
                    self.loopName = l.name
                    self.video.load(url: url, seconds: Double(l.frames) / sr)
                }
                done(l != nil)
            }
        }
    }
    private func useBuiltIn() {
        loopTicket += 1; loopBusy = false
        video.clear()
        settings.loopFile = nil
        loops.install(TestLoop.synthetic(sampleRate: processor.sr), into: processor)
        loopName = loops.current?.name ?? ""
    }
    func setLoop(file: URL?) { setLoop(file: file, deleteAfter: false) }
    /// Use a file (audio or video) as the loop: copied into the app, then loaded. `deleteAfter`: the file was a temporary copy.
    func setLoop(file: URL?, deleteAfter: Bool) {
        guard let file else { useBuiltIn(); return }
        loopTicket += 1
        let ticket = loopTicket
        loopBusy = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let name = LoopLoader.importFile(file, move: deleteAfter)
            if deleteAfter { try? FileManager.default.removeItem(at: file) }   // still there only if the move failed
            DispatchQueue.main.async {
                guard let self, ticket == self.loopTicket else { return }
                guard let name else { self.useBuiltIn(); self.problem = "That file couldn't be copied."; return }
                self.loadStored(name) { [weak self] ok in
                    guard let self else { return }
                    if ok {
                        self.settings.loopFile = name
                        if !self.settings.testLoop { self.settings.testLoop = true }   // scratch it, not the live input
                        self.problem = nil
                    } else { self.useBuiltIn(); self.problem = "That file has no sound LiveSkratch can read." }
                }
            }
        }
    }
    /// A photo-library or other load is on its way (or gave up).
    func loading(_ on: Bool, problem p: String? = nil) { loopBusy = on; if let p { problem = p } }

    /// Use a song from the music library. Only songs whose sound an app may open: owned or synced ones, downloaded to the phone.
    func setLoop(song: MPMediaItem) {
        guard !song.hasProtectedAsset, let src = song.assetURL else {
            problem = "That song is copy-protected or isn't downloaded, so its sound can't be opened."; return
        }
        let title = (song.title ?? "Song").replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(title + ".m4a")
        try? FileManager.default.removeItem(at: tmp)
        guard let ex = AVAssetExportSession(asset: AVURLAsset(url: src), presetName: AVAssetExportPresetAppleM4A) else {
            problem = "That song couldn't be opened."; return
        }
        ex.outputURL = tmp
        ex.outputFileType = .m4a
        ex.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: LoopLoader.maxBeatSeconds, preferredTimescale: 600))
        loopTicket += 1
        let ticket = loopTicket
        loopBusy = true
        ex.exportAsynchronously { [weak self] in
            let ok = ex.status == .completed
            DispatchQueue.main.async {
                guard let self, ticket == self.loopTicket else { return }
                if ok { self.setLoop(file: tmp, deleteAfter: true) }
                else { self.loopBusy = false; self.problem = "That song couldn't be copied out of the music library." }
            }
        }
    }

    // MARK: beat

    /// Load the saved beat file (off the main thread: a few minutes of audio takes a moment to decode).
    private func loadBeat() {
        guard let name = settings.beatFile else { installBeat(nil); return }
        let url = LoopLoader.storeDir.appendingPathComponent(name), sr = processor.sr
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let l = LoopLoader.load(url: url, sampleRate: sr, maxSeconds: LoopLoader.maxBeatSeconds)
            DispatchQueue.main.async {
                guard let self else { return }
                if l == nil { self.problem = "Couldn't open your saved beat file." }
                self.installBeat(l)
            }
        }
    }
    private func installBeat(_ l: TestLoop?) {
        beatFrames = 0                       // the render thread stops reading before the pointer changes
        beatData = l?.data
        beatPos = 0
        beatRetired = beatLoop; beatLoop = l
        beatFrames = l?.frames ?? 0
        beatName = l?.name ?? ""
    }
    /// Use a file as the beat (copied into the app, played round and round).
    func setBeat(file: URL) {
        guard let name = LoopLoader.importFile(file, prefix: "beat-") else { problem = "That file couldn't be copied."; return }
        settings.beatFile = name
        settings.beatSource = .file
        loadBeat()
    }

    // MARK: start / stop

    /// Audio session and unit setup can block for a while, so it runs on its own queue, never the main thread.
    func start() {
        foreground = true
        if AVAudioApplication.shared.recordPermission == .undetermined {
            AVAudioApplication.requestRecordPermission { [weak self] _ in DispatchQueue.main.async { self?.start() } }
            return
        }
        let micOK = AVAudioApplication.shared.recordPermission == .granted
        audioQueue.async { [weak self] in self?.startOnQueue(micOK: micOK) }
    }
    func stop() { audioQueue.async { [weak self] in self?.stopOnQueue() } }
    /// Off screen: stop the audio unit and hand the session (and the mic) back to iOS, so the mic indicator goes off.
    func enterBackground() {
        foreground = false
        audioQueue.async { [weak self] in
            self?.stopOnQueue()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
    func restart() {
        guard foreground else { return }
        let micOK = AVAudioApplication.shared.recordPermission == .granted
        audioQueue.async { [weak self] in self?.stopOnQueue(); self?.processor.resetPilotDetect(); self?.startOnQueue(micOK: micOK) }   // a different deck may be plugged in: find its pilot again
    }
    private func onMain(_ f: @escaping () -> Void) { DispatchQueue.main.async(execute: f) }

    /// Measurement mode turns off iOS's own sound processing for the whole route: it keeps a control tone or timecode
    /// coming in through the built-in mic clean, but it also takes the speaker's tuning and loudness away from everything
    /// playing, a beat app included (quieter, thinner). So it's on only when a real control signal comes in through
    /// the built-in mic; everything else (an interface, the virtual platter) gets iOS's normal mode.
    private func applySessionMode() {
        let s = AVAudioSession.sharedInstance()
        let virtual = DispatchQueue.main.sync { self.settings.virtualPlatter }
        let builtInMic = s.currentRoute.inputs.contains { $0.portType == .builtInMic }
        let want: AVAudioSession.Mode = (s.category == .playAndRecord && builtInMic && !virtual) ? .measurement : .default
        if s.mode != want { try? s.setMode(want) }
    }

    private func startOnQueue(micOK: Bool) {
        if au != nil { return }
        if !DispatchQueue.main.sync(execute: { self.foreground }) { return }   // went to the background while this was queued
        let s = AVAudioSession.sharedInstance()
        let playAlong = DispatchQueue.main.sync { self.settings.playAlong }
        // Play along: other apps (a beat app, a track) keep playing and mix with LiveSkratch, instead of being stopped.
        var opts: AVAudioSession.CategoryOptions = micOK ? [.defaultToSpeaker, .allowBluetoothA2DP] : []
        if playAlong { opts.insert(.mixWithOthers) }
        do {
            try s.setCategory(micOK ? .playAndRecord : .playback, mode: .default, options: opts)
            try? s.setPreferredSampleRate(48000)
            try? s.setPreferredIOBufferDuration(0.0025)     // ~120 frames: as low as the hardware allows
            try s.setActive(true)
            if micOK { try? s.setPreferredInputNumberOfChannels(s.maximumInputNumberOfChannels) }
            try? s.setPreferredOutputNumberOfChannels(s.maximumOutputNumberOfChannels)
            applySessionMode()
        } catch {
            let m = "Audio session: \(error.localizedDescription)"
            onMain { self.problem = m }; return
        }
        let sr = s.sampleRate
        DispatchQueue.main.sync {        // the UI reads the processor, so it is only ever swapped on the main thread
            if abs(sr - self.processor.sr) > 1 {
                self.processor = Processor(sr: sr)
                self.settings.apply(to: self.processor)
                self.loadLoop()
                self.loadBeat()          // the beat file is resampled to the engine rate too
            }
        }
        inCh = micOK ? s.inputNumberOfChannels : 0
        outCh = max(1, s.outputNumberOfChannels)
        do {
            let desc = AudioComponentDescription(componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_RemoteIO,
                                                 componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
            let unit = try AUAudioUnit(componentDescription: desc)
            if inCh > 0, let f = AppHost.format(sr, inCh) {
                try unit.outputBusses[1].setFormat(f)          // bus 1 out = audio from the inputs, to us
                unit.isInputEnabled = true
                allocateInput(channels: inCh)
            } else { unit.isInputEnabled = false; freeInput() }
            if let f = AppHost.format(sr, outCh) { try unit.inputBusses[0].setFormat(f) }   // bus 0 in = our audio, to the outputs
            unit.isOutputEnabled = true
            unit.maximumFramesToRender = AUAudioFrameCount(maxFrames)
            unit.outputProvider = { [unowned self] flags, ts, frames, _, data in
                self.render(flags, ts, frames, data)
            }
            try unit.allocateRenderResources()
            pull = unit.renderBlock
            let settingsNow = DispatchQueue.main.sync { self.settings }
            updateRouting(settingsNow)
            try unit.startHardware()
            au = unit
            onMain { self.running = true; self.problem = nil }
        } catch {
            let m = "Couldn't start audio: \(error.localizedDescription)"
            onMain { self.problem = m; self.running = false }
        }
        let route = describeRoute(micOK: micOK)
        onMain {
            self.inputChannelNames = route.ins; self.outputPairNames = route.outs; self.routeDescription = route.text
        }
    }

    private func stopOnQueue() {
        au?.stopHardware()
        au?.deallocateRenderResources()
        au = nil; pull = nil
        onMain { self.running = false }
    }

    private func allocateInput(channels n: Int) {
        freeInput()
        let store = UnsafeMutablePointer<Float>.allocate(capacity: n * maxFrames)
        store.initialize(repeating: 0, count: n * maxFrames)
        inStore = store
        inChans = (0..<n).map { store + $0 * maxFrames }
        inABL = AudioBufferList.allocate(maximumBuffers: n)
    }
    private func freeInput() {
        inChans = []
        if let l = inABL { free(l.unsafeMutablePointer) }; inABL = nil
        inStore?.deallocate(); inStore = nil
    }

    static func format(_ sr: Double, _ ch: Int) -> AVAudioFormat? {
        guard let layout = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | UInt32(ch)) else { return nil }
        return AVAudioFormat(standardFormatWithSampleRate: sr, channelLayout: layout)
    }

    private func describeRoute(micOK: Bool) -> (ins: [String], outs: [String], text: String) {
        let r = AVAudioSession.sharedInstance().currentRoute
        var names: [String] = []
        for port in r.inputs { for c in port.channels ?? [] { names.append(c.channelName) } }
        while names.count < inCh { names.append("Input \(names.count + 1)") }
        let insOut = Array(names.prefix(inCh))
        var outs: [String] = []
        for port in r.outputs { for c in port.channels ?? [] { outs.append(c.channelName) } }
        while outs.count < outCh { outs.append("Output \(outs.count + 1)") }
        var pairs: [String] = []
        var i = 0
        while i < outCh {
            pairs.append(i + 1 < outCh ? "\(i + 1)–\(i + 2): \(outs[i]) / \(outs[i + 1])" : "\(i + 1): \(outs[i])"); i += 2
        }
        let ins = r.inputs.map(\.portName).joined(separator: ", "), outn = r.outputs.map(\.portName).joined(separator: ", ")
        let s = AVAudioSession.sharedInstance()
        let text = String(format: "In: %@ (%ld ch) · Out: %@ (%ld ch) · %.0f kHz · %.1f ms buffer",
                                  micOK ? (ins.isEmpty ? "none" : ins) : "microphone access off", inCh,
                                  outn, outCh, s.sampleRate / 1000, s.ioBufferDuration * 1000)
        return (insOut, pairs, text)
    }

    private func updateRouting(_ st: ScratcherSettings? = nil) {
        let st = st ?? settings
        let last = max(0, inCh - 1)
        rCtrl = min(st.ctrlChannel, last)
        rCtrlR = min(st.ctrlChannelR, last)
        rLiveL = min(st.liveLeft, last)
        rLiveR = min(st.liveRight, last)
        rPair = min(st.outPair, max(0, (outCh - 1) / 2))
        // the chosen beat inputs, or the interface's last two if it doesn't have them
        if st.beatLeft <= last && st.beatRight <= last { rBeatL = st.beatLeft; rBeatR = st.beatRight }
        else { rBeatL = max(0, last - 1); rBeatR = last }
        rBeatPair = st.beatPair < 0 ? -1 : min(st.beatPair, max(0, (outCh - 1) / 2))
        rBeatGain = Float(st.beatLevel)
        rBeatMode = st.beatSource == .input ? (inCh > 0 ? 1 : 0) : st.beatSource == .file ? 2 : 0
    }

    // MARK: render (audio thread)

    private func render(_ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, _ ts: UnsafePointer<AudioTimeStamp>,
                        _ frames: AUAudioFrameCount, _ data: UnsafeMutablePointer<AudioBufferList>) -> AUAudioUnitStatus {
        let n = min(Int(frames), maxFrames)
        var ctrl: UnsafePointer<Float>? = nil, ctrlR: UnsafePointer<Float>? = nil
        var liveL: UnsafePointer<Float>? = nil, liveR: UnsafePointer<Float>? = nil
        var inBeatL: UnsafePointer<Float>? = nil, inBeatR: UnsafePointer<Float>? = nil
        if inCh > 0, let list = inABL, let pull, inChans.count == inCh {
            for i in 0..<inCh {
                list[i].mNumberChannels = 1
                list[i].mData = UnsafeMutableRawPointer(inChans[i])
                list[i].mDataByteSize = UInt32(n * MemoryLayout<Float>.size)
            }
            var pf = AudioUnitRenderActionFlags()
            if pull(&pf, ts, AUAudioFrameCount(n), 1, list.unsafeMutablePointer, nil) == noErr {
                // the unit may hand back its own buffers
                func ch(_ i: Int) -> UnsafePointer<Float> {
                    UnsafePointer(list[i].mData?.assumingMemoryBound(to: Float.self) ?? inChans[i])
                }
                ctrl = ch(rCtrl); ctrlR = ch(rCtrlR); liveL = ch(rLiveL); liveR = ch(rLiveR)
                if rBeatMode == 1 { inBeatL = ch(rBeatL); inBeatR = ch(rBeatR) }
            }
        }
        processor.render(frames: n, ctrl: ctrl, ctrlR: ctrlR, liveL: liveL, liveR: liveR, outL: outL, outR: outR)
        // the beat: straight through at its own level, on LiveSkratch's pair (mixed in) or its own
        var beat = false
        let g = rBeatGain
        if g > 0, rBeatMode == 1, let bl = inBeatL, let br = inBeatR {
            for i in 0..<n { beatL[i] = bl[i] * g; beatR[i] = br[i] * g }
            beat = true
        } else if g > 0, rBeatMode == 2, beatFrames > 0, let d = beatData {
            let frames = beatFrames
            var pos = beatPos < frames ? beatPos : 0
            for i in 0..<n {
                beatL[i] = d[2 * pos] * g; beatR[i] = d[2 * pos + 1] * g
                pos += 1; if pos >= frames { pos = 0 }
            }
            beatPos = pos
            beat = true
        }
        let bPair = rBeatPair < 0 ? rPair : rBeatPair
        if beat && bPair == rPair { for i in 0..<n { outL[i] += beatL[i]; outR[i] += beatR[i] } }
        let out = UnsafeMutableAudioBufferListPointer(data)
        for i in 0..<out.count {
            guard let p = out[i].mData?.assumingMemoryBound(to: Float.self) else { continue }
            if i == 2 * rPair { p.update(from: outL, count: n) }
            else if i == 2 * rPair + 1 { p.update(from: outR, count: n) }
            else if beat && i == 2 * bPair { p.update(from: beatL, count: n) }
            else if beat && i == 2 * bPair + 1 { p.update(from: beatR, count: n) }
            else { p.update(repeating: 0, count: n) }
        }
        return noErr
    }
}
