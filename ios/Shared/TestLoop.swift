import Foundation

/// The default live source when nothing is plugged in: a stereo loop played round and round.
/// Either the user's own file (see LoopLoader) or an 8 s, 120 bpm loop synthesised at launch: kick / snare / hats,
/// a bass line, and vocoded "ahhh" and "fresh" stabs (an original voice take on a sawtooth carrier, VoiceStabs.swift).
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
        for b in 0..<16 {
            let s0 = Int(Double(b) * beat)
            if b % 2 == 0 || b % 8 == 7 {   // kick
                var ph = 0.0
                for k in 0..<Int(0.35 * sr) { let t = Double(k) / sr
                    ph += 2 * .pi * (48 + 110 * exp(-t * 30)) / sr
                    let v = 0.6 * sin(ph) * exp(-t * 7); add(s0 + k, v, v) }
            }
            if b % 2 == 1 {             // snare
                for k in 0..<Int(0.25 * sr) { let t = Double(k) / sr
                    let v = (0.35 * noise() + 0.25 * sin(2 * .pi * 190 * t)) * exp(-t * 18); add(s0 + k, v * 0.9, v) }
            }
            for h in 0..<2 {            // hats
                let hs = s0 + Int(Double(h) * beat / 2)
                for k in 0..<Int(0.05 * sr) { let t = Double(k) / sr
                    let v = 0.12 * noise() * exp(-t * 90); add(hs + k, v * (h == 0 ? 1 : 0.6), v * (h == 0 ? 0.6 : 1)) }
            }
            let notes = [55.0, 55, 65.4, 49, 55, 55, 73.4, 65.4]   // bass
            var ph = 0.0
            for k in 0..<Int(beat * 0.9) { let t = Double(k) / sr
                ph += 2 * .pi * notes[b % 8] / sr
                let v = 0.22 * tanh(2.5 * sin(ph)) * exp(-t * 2.5); add(s0 + k, v, v) }
        }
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
        // one stab per bar, so the long tails ring out: KAAAHHH · FRESHHH · KAAAHHH · FRESHHH
        stab(0, VoiceStabs.ahhh, 0.6); stab(Int(8 * beat), VoiceStabs.ahhh, 0.6)
        stab(Int(4 * beat) - pickup, VoiceStabs.fresh1, 0.55); stab(Int(12 * beat) - pickup, VoiceStabs.fresh2, 0.55)
        var pk: Float = 0
        for i in 0..<(frames * 2) { pk = max(pk, abs(data[i])) }
        if pk > 0.9 { let g = 0.9 / pk; for i in 0..<(frames * 2) { data[i] *= g } }
        return TestLoop(frames: frames, data: data, name: "Built-in “ahhh / fresh” loop")
    }
    deinit { data.deallocate() }

    func attach(to p: Processor) {
        p.testLoopFrames = 0      // render ignores the loop while it is being swapped
        p.testLoop = data
        p.testLoopFrames = frames
    }
}
