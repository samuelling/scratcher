import Foundation

/// Everything the user can set. Codable so the app keeps it in UserDefaults and the AUv3 in its preset state.
enum FaderStyle: String, Codable, CaseIterable { case pad, slider }
/// A beat or track that plays straight through, unscratched, to scratch over (app only).
enum BeatSource: String, Codable, CaseIterable { case off, input, file }
/// What turns the record: the choice in Setup's first step.
enum Deck: String, CaseIterable, Identifiable {
    case onScreen, wow, timecode
    var id: String { rawValue }
    var title: String {
        switch self { case .onScreen: return "On-screen platter"; case .wow: return "WOW"; case .timecode: return "Timecode deck" }
    }
    var blurb: String {
        switch self {
        case .onScreen: return "Drag the record on the Scratch screen. No gear needed."
        case .wow: return "The Headache Sound WOW, through an audio interface."
        case .timecode: return "An SC-1000 or SC-500, or Serato / Traktor control vinyl."
        }
    }
    var icon: String {
        switch self { case .onScreen: return "hand.draw"; case .wow: return "opticaldisc"; case .timecode: return "record.circle" }
    }
}

struct ScratcherSettings: Codable, Equatable {
    // feel
    var smoothMs = 2.0
    var returnMode: ReturnMode = .snap
    var snapDelayMs = 180.0
    var lock = true
    var loopSec = 4.0            // Loop length; at the tape length it means the whole tape
    var tapeSec = 45.0           // how much live audio is kept to scratch: 45, 120 or 300 s (plugin: up to 120)
    var loopStop = false         // Loop ends: stop like a run-out groove (false: wrap round)
    var tapeZoom = true          // tape strip: a 10 s window following the needle (false: the whole tape)
    var outGain = 1.0
    // fader
    var faderMode: FaderMode = .both
    var wowRead: WowRead = .pilot
    var faderLo = 0.08, faderHi = 0.45
    var gateDb = -56.0
    var vfX = 0.0, vfCut = 0.05, vfWidth = 0.02
    var hamster = false
    var faderStyle: FaderStyle = .pad
    var padCuts = true           // pad: touching it cuts the sound (false: touching it opens the sound)
    // control signal
    var controlSignal: ControlSignal = .wowTone
    var carrierHz = 1000.0       // stereo timecode carrier (set exactly by calibration)
    var balance = 1.0            // stereo timecode: right-channel gain from calibration
    // calibration
    var flip = false
    var tcSerato = true          // saved after timecode switched to Serato's phase (see decodeLenient)
    var calibrated = false
    var calib = 1.0
    var refLevel = 0.3
    var pilotHz = 18000.0
    var pilotRef = 0.3
    // sources (app)
    var virtualPlatter = false
    var testLoop = true          // play the loop (built-in "ahhh / fresh", or the user's file) as the live source
    var loopFile: String? = nil  // user's loop, stored inside the app (nil = built-in)
    var ctrlChannel = 0          // input channel index carrying the WOW, or timecode left (plugin: 0 = left, 1 = right)
    var ctrlChannelR = 1         // stereo timecode right channel (app)
    var liveLeft = 1, liveRight = 1
    var outPair = 0              // 0 = outputs 1–2, 1 = 3–4, …
    // beat to scratch over (app): never on the tape, never through the fader
    var playAlong = true         // let other apps (beat apps) keep playing alongside LiveSkratch (.mixWithOthers)
    var beatSource: BeatSource = .off
    var beatLeft = 2, beatRight = 3   // input channels for an input beat
    var beatFile: String? = nil  // a beat file stored inside the app
    var beatLevel = 0.8
    var beatPair = -1            // output pair for the beat; -1 = with LiveSkratch

    /// How you scratch (Setup, step 1). It is two older settings seen as one choice: the on-screen platter, or what the control input carries.
    var deck: Deck { virtualPlatter ? .onScreen : (controlSignal == .timecode ? .timecode : .wow) }
    mutating func setDeck(_ d: Deck) {
        switch d {
        case .onScreen: virtualPlatter = true
        case .wow: virtualPlatter = false; setControl(.wowTone)
        case .timecode: virtualPlatter = false; setControl(.timecode)
        }
    }

    /// Change what the control input carries; the old calibration no longer applies.
    mutating func setControl(_ c: ControlSignal) {
        guard c != controlSignal else { return }
        controlSignal = c; calibrated = false; flip = false; calib = 1; balance = 1
        if c == .timecode && ctrlChannelR == ctrlChannel { ctrlChannelR = ctrlChannel + 1 }
    }

    func apply(to p: Processor) {
        p.eng.smoothMs = smoothMs
        p.eng.mode = returnMode
        p.eng.snapDelay = Int(snapDelayMs * 0.001 * p.sr)
        p.eng.lockEnabled = lock
        p.tapeTarget = min(tapeSec, p.maxTape)
        p.eng.setLoopSeconds(min(loopSec, tapeSec))
        p.eng.loopWhole = loopSec >= min(tapeSec, p.maxTape) - 0.01
        p.eng.loopStop = loopStop
        p.eng.outGain = outGain
        p.faderMode = faderMode
        p.wowRead = wowRead
        p.faderLo = faderLo; p.faderHi = faderHi
        p.userGate = pow(10, gateDb / 20)
        p.toneRef = calibrated ? refLevel : 0
        p.vfX = vfX; p.vfCut = vfCut; p.vfWidth = vfWidth; p.vfHamster = hamster
        p.padStyle = faderStyle == .pad
        if faderStyle == .pad { p.padOpen = padCuts }   // resting state: open if the pad cuts, shut if it opens
        p.control = controlSignal
        p.dec.flip = flip
        p.dec.calib = calib
        p.quad.flip = flip
        p.quad.carrierHz = carrierHz
        p.quad.balance = balance
        p.refLevel = refLevel
        let hz = controlSignal == .timecode ? 18000.0 : pilotHz   // a timecode deck's pilot (a WOW over USB) is exactly 18 kHz; the WOW tone's is calibrated
        if abs(p.pilot.freq - hz) > 0.5 { p.setPilotFreq(hz) }
        p.pilotRef = pilotRef
        p.simOn = virtualPlatter
        p.useTestLoop = testLoop
    }
}

extension ScratcherSettings {
    /// Decode saved settings on top of the defaults, so settings saved by an older build (missing keys) still load.
    static func decodeLenient(_ data: Data) -> ScratcherSettings? {
        guard let saved = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let defData = try? JSONEncoder().encode(ScratcherSettings()),
              var base = (try? JSONSerialization.jsonObject(with: defData)) as? [String: Any] else { return nil }
        base.merge(saved) { _, new in new }
        if saved["tcSerato"] == nil, (saved["controlSignal"] as? String) == "timecode" {   // timecode now follows Serato's phase:
            base["flip"] = false; base["calibrated"] = false                                    // a direction saved before that no longer applies
        }
        guard let merged = try? JSONSerialization.data(withJSONObject: base) else { return nil }
        return try? JSONDecoder().decode(ScratcherSettings.self, from: merged)
    }
    static func load(key: String) -> ScratcherSettings {
        guard let d = UserDefaults.standard.data(forKey: key), let s = decodeLenient(d) else { return ScratcherSettings() }
        return s
    }
    func save(key: String) {
        if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: key) }
    }
}
