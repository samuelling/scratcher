import Foundation

/// The default live source when nothing is plugged in: a stereo loop played round and round.
/// Either the user's own file (see LoopLoader) or an 8 s loop (4 bars at 120 bpm) synthesised at launch: a vocoded
/// "ahhh", a "fresh" (an original voice take on a sawtooth carrier, VoiceStabs.swift), then a kick, a snare and a
/// hi-hat back to back, with nothing under them. Same as the web app's renderTestLoop, sample for sample.
final class TestLoop {
    let frames: Int
    let data: UnsafeMutablePointer<Float>   // interleaved L/R
    let name: String

    init(frames: Int, data: UnsafeMutablePointer<Float>, name: String) { self.frames = frames; self.data = data; self.name = name }

    static func synthetic(sampleRate sr: Double) -> TestLoop {
        let frames = Int(8 * sr)   // 4 bars at 120 bpm
        let data = UnsafeMutablePointer<Float>.allocate(capacity: frames * 2); data.initialize(repeating: 0, count: frames * 2)
        let beat = sr / 2   // 120 bpm
        var seed: UInt32 = 99
        func noise() -> Double { seed = seed &* 1664525 &+ 1013904223; return Double(seed) / 2147483648 - 1 }
        func add(_ i: Int, _ l: Double, _ r: Double) { if i >= 0 && i < frames { data[2 * i] += Float(l); data[2 * i + 1] += Float(r) } }
        // Three things to scratch, each on its own with nothing under it: 1 "ahhh" (bar 1), 2 "fresh" (bar 2),
        // 3 drums (bars 3 and 4): kick, snare, hi-hat back to back, a quarter of a second each, four times over: a small move of
        // the hand goes from one drum to the next, for scratch drumming.
        func kick(_ s0: Int) {
            var ph = 0.0
            for k in 0..<Int(0.3 * sr) { let t = Double(k) / sr
                ph += 2 * .pi * (46 + 120 * exp(-t * 28)) / sr
                let v = 0.85 * sin(ph) * exp(-t * 10); add(s0 + k, v, v) }
        }
        func snare(_ s0: Int) {
            for k in 0..<Int(0.3 * sr) { let t = Double(k) / sr
                let v = (0.5 * noise() + 0.32 * sin(2 * .pi * 185 * t) * exp(-t * 12)) * exp(-t * 15); add(s0 + k, v, v) }
        }
        func hat(_ s0: Int) {   // bright noise (white noise, differenced), ringing a little like an open hat
            var prev = 0.0
            for k in 0..<Int(0.28 * sr) { let t = Double(k) / sr, n = noise()
                let v = 0.45 * (n - prev) * exp(-t * 22); prev = n; add(s0 + k, v, v) }
        }
        for b in stride(from: 8.0, to: 16.0, by: 2.0) { kick(Int(b * beat)); snare(Int((b + 0.5) * beat)); hat(Int((b + 1) * beat)) }
        // vocoded "ahhh" and "fresh" (tools/voice/make_stabs.py): an original voice take on a low sawtooth carrier
        let pcm = VoiceStabs.samples, step = VoiceStabs.sampleRate / sr
        func stab(_ s0: Int, _ part: (Int, Int), _ gain: Double) {
            let (o, n) = part
            guard o + n <= pcm.count else { return }
            for k in 0..<max(0, Int(Double(n - 1) / step)) {   // reads pcm[o + i + 1], so stop one sample short
                let p = Double(k) * step, i = Int(p), f = p - Double(i)
                let v = gain * (Double(pcm[o + i]) * (1 - f) + Double(pcm[o + i + 1]) * f) / 32768
                add(s0 + k, v, v)
            }
        }
        let pickup = Int(0.06 * sr)   // "fresh" starts just before the beat so its vowel lands on it
        stab(0, VoiceStabs.ahhh, 0.6)
        stab(Int(4 * beat) - pickup, VoiceStabs.fresh1, 0.55)
        var pk: Float = 0
        for i in 0..<(frames * 2) { pk = max(pk, abs(data[i])) }
        if pk > 0.9 { let g = 0.9 / pk; for i in 0..<(frames * 2) { data[i] *= g } }
        return TestLoop(frames: frames, data: data, name: "Built-in “ahhh / fresh / drums” loop")
    }
    deinit { data.deallocate() }

    func attach(to p: Processor) {
        p.testLoopFrames = 0      // render ignores the loop while it is being swapped
        p.testLoop = data
        p.testLoopFrames = frames
    }
}
