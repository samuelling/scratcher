// Linux/macOS command-line tests for the Swift DSP port (mirrors test/test_wow.js, test_pilot.js, test_engine.js).
// Build: swiftc -O ios/Core/*.swift ios/Tests/main.swift -o /tmp/scratcher-tests && /tmp/scratcher-tests

import Foundation

let SR = 48000.0, FSR = 44100.0, L = Int(FSR * 10)
var tab = [Double](repeating: 0, count: L)
for i in 0..<L { tab[i] = 0.89 * Tone.sample(2 * .pi * Tone.f0 * Double(i) / FSR) }
func rd(_ p: Double) -> Double {
    var q = p.truncatingRemainder(dividingBy: Double(L)); if q < 0 { q += Double(L) }
    let i = Int(q), f = q - Double(i); return tab[i] + (tab[(i + 1) % L] - tab[i]) * f
}
var seed: UInt32 = 7
func noise() -> Double { seed = seed &* 1664525 &+ 1013904223; return Double(seed) / 4294967296 - 0.5 }

func runWow(_ vf: (Double) -> Double, _ dur: Double, _ mode: String) -> (Double, Double) {
    let d = ToneDecoder(sr: SR); var P = Double(L) / 2, ph = 0.0, truth = 0.0, p0 = 0.0, t0 = 0.0, maxE = 0.0, bad = 0, n1 = 0
    let warm = Int(0.3 * SR), N = Int(dur * SR) + warm
    for n in 0..<N {
        let v = n < warm ? 1 : vf(Double(n - warm) / SR)
        P += v * FSR / SR
        let x: Double
        if mode == "true" { x = rd(P) } else {
            ph += 2 * .pi * Tone.f0 * abs(v) / SR
            x = 0.89 * exp(Tone.logAmp(2 * .pi * Tone.f0 * P / FSR)) * sin(ph)
        }
        _ = d.process(0.4 * x + noise() * 2e-4); truth += v
        if n == warm { p0 = d.posInt; t0 = truth }
        if n > warm {
            maxE = max(maxE, abs((d.posInt - p0) - (truth - t0)))
            if abs(v) > 0.3 { n1 += 1; if d.dir != (v > 0 ? 1 : -1) { bad += 1 } }
        }
    }
    return (maxE / SR * 1000, 100 * Double(bad) / Double(max(1, n1)))
}

var failures = 0
func check(_ ok: Bool, _ what: String) { if !ok { failures += 1; print("  ✗ FAIL:", what) } }

print("== decoder: true reverse vs WOW-style reverse (max position error ms, % wrong direction)")
let gestures: [(String, (Double) -> Double, Double, Double)] = [   // name, v(t), duration, max allowed error (ms)
    ("steady 1x", { _ in 1 }, 2, 2),
    ("stop & hold", { t in t < 0.5 ? 1 : t < 1.5 ? 0 : 1 }, 2.5, 6),
    ("baby ±1.5 @4Hz", { t in 1.5 * sin(2 * .pi * 4 * t) }, 3, 40),
    ("slow drag ±0.3", { t in 0.3 * (sin(2 * .pi * 0.7 * t) >= 0 ? 1 : -1) }, 3, 40),
    ("fast ±3 @8Hz", { t in 3 * sin(2 * .pi * 8 * t) }, 3, 40),
    ("scribble ±2 @15Hz", { t in 2 * sin(2 * .pi * 15 * t) }, 2, 45),
    ("rewind -2.5x", { t in t < 0.3 ? 1 : t < 1.8 ? -2.5 : 1 }, 2.5, 30),
    ("spinback -6x", { t in t < 0.3 ? 1 : t < 0.8 ? -6 : 1 }, 1.5, 60),
]
for (name, f, dur, lim) in gestures {
    let a = runWow(f, dur, "true"), b = runWow(f, dur, "wow")
    print(String(format: "  %-20@ %6.1fms %5.1f%%    %6.1fms %5.1f%%", name as NSString, a.0, a.1, b.0, b.1))
    check(a.0 < lim && b.0 < lim, "\(name) position error under \(lim) ms")
}

let qtrace = ProcessInfo.processInfo.environment["QTRACE"] != nil
print("== stereo timecode (15% L/R imbalance, 10° phase error, ±20% bit AM, calibrated gate)")
func runQuad(_ vf: (Double) -> Double, _ dur: Double, carrier: Double) -> (Double, Double) {
    let d = QuadDecoder(sr: SR); d.carrierHz = carrier; d.gate = 0.03
    var th = 0.0, truth = 0.0, p0 = 0.0, t0 = 0.0, maxE = 0.0, bad = 0, n1 = 0, amp = 1.0, cyc = 0.0
    let warm = Int(0.2 * SR)
    for n in 0..<(Int(dur * SR) + warm) {
        let v = n < warm ? 1 : vf(Double(n - warm) / SR)
        th += 2 * .pi * carrier * v / SR
        let cc = (th / (2 * .pi)).rounded(.down)
        if cc != cyc { cyc = cc; amp = 1 + 0.2 * (noise() > 0 ? 1 : -1) }
        _ = d.process(0.3 * amp * sin(th) + noise() * 4e-3, 0.3 * amp * 0.85 * cos(th + 0.17) + noise() * 4e-3)   // Serato phase
        truth += v
        if n == warm { p0 = d.posInt; t0 = truth }
        if n > warm {
            maxE = max(maxE, abs((d.posInt - p0) - (truth - t0)))
            if abs(v) > 0.1 { n1 += 1; if d.dir != (v > 0 ? 1 : -1) { bad += 1 } }
            if qtrace && carrier == 2000 && dur == 2.5 && (n - warm) % 2400 == 0 {
                print(String(format: "    t=%.2f v=%.2f dv=%.3f err %.2f ms act %d env %.4f", Double(n - warm) / SR, v, d.v, ((d.posInt - p0) - (truth - t0)) / SR * 1000, d.active ? 1 : 0, d.env))
            }
        }
    }
    return (maxE / SR * 1000, 100 * Double(bad) / Double(max(1, n1)))
}
let slowGestures: [(String, (Double) -> Double, Double, Double)] = [
    ("creep 0.05x", { t in t < 0.3 ? 1 : 0.05 }, 2.5, 0), ("inch ±0.03", { t in 0.03 * (sin(2 * .pi * 0.5 * t) >= 0 ? 1 : -1) }, 3, 0)]
for carrier in [1000.0, 2000.0] {
    for (name, f, dur, _) in gestures + slowGestures {
        let a = runQuad(f, dur, carrier: carrier)
        print(String(format: "  %4.0f Hz %-20@ %6.2f ms %5.1f%%", carrier, name as NSString, a.0, a.1))
        check(a.0 < 6 && a.1 < 1, "timecode \(Int(carrier)) Hz \(name)")
    }
}

print("== pilot fader (control + 18 kHz pilot cut at 10 Hz with 1 ms ramps)")
do {
    let cuts: (Double) -> Double = { t in let u = (t * 20).truncatingRemainder(dividingBy: 2), r = 0.02
        return u < 1 ? (u < r ? u / r : 1) : (u - 1 < r ? 1 - (u - 1) / r : 0) }
    for (name, vf) in [("baby", { (t: Double) in 1.5 * sin(2 * .pi * 4 * t) }), ("fast ±3", { (t: Double) in 3 * sin(2 * .pi * 8 * t) })] {
        let d = ToneDecoder(sr: SR), pr = PilotReader(sr: SR); d.gainFilter = pr
        var th = 0.0, ph = 0.0, truth = 0.0, p0 = 0.0, t0 = 0.0, maxE = 0.0, gErr = 0.0, gN = 0.0
        let warm = Int(0.3 * SR)
        for n in 0..<(Int(3 * SR) + warm) {
            let t = Double(n - warm) / SR, v = n < warm ? 1 : vf(t), f = n < warm ? 1 : cuts(t)
            th += 2 * .pi * Tone.f0 * v / SR; ph += 2 * .pi * 18000 / SR
            _ = d.process(pr.process(0.35 * Tone.sample(th) + 0.35 * f * sin(ph) + noise() * 2e-4)); truth += v
            if n == warm { p0 = d.posInt; t0 = truth }
            if n > warm { maxE = max(maxE, abs((d.posInt - p0) - (truth - t0))); gErr += abs(faderCurve(pr.amp / 0.35, 0.08, 0.45) - f); gN += 1 }
        }
        print(String(format: "  %-10@ position err %5.1f ms, fader mean abs err %.3f", name as NSString, maxE / SR * 1000, gErr / gN))
        check(maxE / SR * 1000 < 40 && gErr / gN < 0.03, "pilot \(name)")
    }
}

print("== processor: virtual platter, calibration, snap-to-live, diagnostic capture")
do {
    let p = Processor(sr: SR)
    p.simOn = true; p.wowRead = .pilot
    let blk = 128
    let outL = UnsafeMutablePointer<Float>.allocate(capacity: blk), outR = UnsafeMutablePointer<Float>.allocate(capacity: blk)
    let live = UnsafeMutablePointer<Float>.allocate(capacity: blk)
    var t = 0.0
    func run(_ seconds: Double) {
        for _ in 0..<Int(seconds * SR / Double(blk)) {
            for i in 0..<blk { live[i] = Float(0.5 * sin(2 * .pi * 220 * t)); t += 1 / SR }
            p.render(frames: blk, ctrl: nil, liveL: live, liveR: live, outL: outL, outR: outR)
        }
    }
    run(1.0)
    p.calibrateRequests += 1; run(1.8)
    if let c = p.calibration {
        print(String(format: "  calibration: speed %.4f spread %.3f dir %.2f pilot %.0f Hz", c.speed, c.spread, c.dir, c.pilotHz))
        check(abs(c.speed - 1) < 0.01 && c.spread < 0.06 && c.dir > 0.9 && abs(c.pilotHz - 18000) < 50, "calibration values")
    } else { check(false, "calibration finished") }
    p.simHand = true; p.simHandV = -1.0; run(0.4)
    print(String(format: "  hand pulls back: dir %d, lag %.0f ms", p.state.dir, p.state.lag / SR * 1000))
    check(p.state.dir == -1, "backward while pulled back")
    p.simHand = false; run(1.5)
    print(String(format: "  released: locked %@, lag %.1f ms", p.state.locked ? "yes" : "no", p.state.lag / SR * 1000))
    check(p.state.locked && p.state.lag / SR * 1000 < 3, "snap back to live")
    p.requestRecording(seconds: 0.5); run(0.7)
    check(p.recording != nil && p.recordingFrames == Int(0.5 * SR), "diagnostic capture")
    var finite = true; for i in 0..<blk where !outL[i].isFinite { finite = false }
    check(finite, "finite output")
}

print("== processor in stereo timecode mode: virtual platter, calibration finds the carrier")
do {
    let p = Processor(sr: SR)
    p.control = .timecode; p.simOn = true; p.wowRead = .pilot
    p.quad.carrierHz = 1000   // the sim plays 1 kHz; calibrating from a 2 kHz guess must find it
    let blk = 128
    let outL = UnsafeMutablePointer<Float>.allocate(capacity: blk), outR = UnsafeMutablePointer<Float>.allocate(capacity: blk)
    func run(_ seconds: Double) { for _ in 0..<Int(seconds * SR / Double(blk)) { p.render(frames: blk, ctrl: nil, liveL: nil, liveR: nil, outL: outL, outR: outR) } }
    run(0.5)
    p.calibrateRequests += 1; run(1.8)
    if let c = p.calibration {
        print(String(format: "  calibration: speed %.4f spread %.3f dir %.2f balance %.2f", c.speed, c.spread, c.dir, c.balance))
        check(abs(c.speed - 1) < 0.01 && c.spread < 0.05 && c.dir > 0.9 && abs(c.balance - 1) < 0.1, "timecode calibration")
    } else { check(false, "timecode calibration finished") }
    p.simHand = true; p.simHandV = -1.0; run(0.3)
    check(p.state.dir == -1 && p.state.v < -0.8, "timecode backward")
    p.simHand = false; run(1.5)
    check(p.state.locked && p.state.lag / SR * 1000 < 3, "timecode snaps back to live")
    // tap pad: cuts by default, opens when touched in the other mode
    p.padStyle = true; p.faderMode = .virtual; p.padOpen = false; run(0.05)
    check(p.state.gain < 0.01, "pad closed silences")
    p.padOpen = true; run(0.05)
    check(p.state.gain > 0.99, "pad open plays")
}

print("== stereo timecode with a pilot its deck's fader cuts (a WOW over USB): found by itself, then the fader cuts")
do {
    let p = Processor(sr: SR)
    p.control = .timecode; p.simOn = false; p.quad.carrierHz = 1000; p.faderMode = .both; p.setPilotFreq(18000)
    let blk = 128
    let cL = UnsafeMutablePointer<Float>.allocate(capacity: blk), cR = UnsafeMutablePointer<Float>.allocate(capacity: blk)
    let outL = UnsafeMutablePointer<Float>.allocate(capacity: blk), outR = UnsafeMutablePointer<Float>.allocate(capacity: blk)
    var n = 0, fg = 0.0
    // open for 1 s, then cut for the second half of every quarter second (1 ms ramps), or no pilot at all
    func run(_ seconds: Double, pilot: Bool, gains: inout [Double]) {
        for _ in 0..<Int(seconds * SR / Double(blk)) {
            for k in 0..<blk {
                let t = Double(n) / SR, open = t < 1 || t.truncatingRemainder(dividingBy: 0.25) < 0.125
                fg = open ? min(1, fg + 1 / 48) : max(0, fg - 1 / 48)
                let th = 2 * Double.pi * 1000 * t, pil = pilot ? 0.25 * fg * sin(2 * Double.pi * 18000 * t) : 0
                cL[k] = Float(0.488 * sin(th) + pil); cR[k] = Float(0.488 * cos(th) + pil); n += 1
            }
            p.render(frames: blk, ctrl: UnsafePointer(cL), ctrlR: UnsafePointer(cR), liveL: nil, liveR: nil, outL: outL, outR: outR)
            gains.append(p.state.gain)
        }
    }
    var g: [Double] = []
    run(0.3, pilot: true, gains: &g); check(!p.tcPilot, "pilot not assumed before a third of a second")
    run(0.6, pilot: true, gains: &g); check(p.tcPilot, "pilot on the timecode found by itself")
    check(p.state.locked && abs(p.state.v - 1) < 0.02, "timecode still tracks with the pilot on it")
    g = []; run(2.1, pilot: true, gains: &g)   // t from 0.9 s: open until 1.0, then cutting
    var openMin = 1.0, cutMax = 0.0
    for (i, v) in g.enumerated() {
        let t = 0.9 + Double(i + 1) * Double(blk) / SR; guard t > 1.25 else { continue }
        let ph = t.truncatingRemainder(dividingBy: 0.25)
        if ph > 0.02 && ph < 0.12 { openMin = min(openMin, v) }
        if ph > 0.135 && ph < 0.245 { cutMax = max(cutMax, v) }
    }
    print(String(format: "  fader open: gain >= %.2f   cut (from 10 ms after the cut): gain <= %.3f", openMin, cutMax))
    check(openMin > 0.99 && cutMax < 0.01, "the deck's fader cuts the sound")
    check(p.state.locked, "platter still tracked through the cuts")
    // a plain timecode deck (no pilot) is never read as having a fader
    let q = Processor(sr: SR); q.control = .timecode; q.simOn = false; q.quad.carrierHz = 1000; q.faderMode = .both; q.wowRead = .pilot
    n = 0; fg = 0; g = []
    for _ in 0..<Int(2 * SR / Double(blk)) {
        for k in 0..<blk { let th = 2 * Double.pi * 1000 * Double(n) / SR; cL[k] = Float(0.4 * sin(th)); cR[k] = Float(0.4 * cos(th)); n += 1 }
        q.render(frames: blk, ctrl: UnsafePointer(cL), ctrlR: UnsafePointer(cR), liveL: nil, liveR: nil, outL: outL, outR: outR)
    }
    check(!q.tcPilot && q.state.gain > 0.99, "plain timecode: no pilot, fader left alone")
    p.control = .wowTone; check(!p.tcPilot, "pilot forgotten when the control signal changes")
}

print("== tape: Record mode, memory length, Loop over the whole tape")
do {
    let sr = 48000.0
    func run(_ e: ScratchEngine, _ secs: Double, _ v: Double) { for _ in 0..<Int(secs * sr) { _ = e.step(0.1, 0.1, v, 1) } }
    // Record: after pulling back, the needle stays where it was left (Live would snap back to now)
    let e = ScratchEngine(sr: sr, seconds: 45); e.mode = .stay
    run(e, 3, 1); run(e, 2, -1); run(e, 3, 1)
    print(String(format: "  record: pulled back, released: lag %.2f s (stays)", e.lag / sr))
    check(abs(e.lag / sr - 4) < 0.1, "Record mode keeps the needle ~4 s behind")
    let s2 = ScratchEngine(sr: sr, seconds: 45); s2.mode = .snap
    run(s2, 3, 1); run(s2, 2, -1); run(s2, 3, 1)
    check(s2.lag / sr < 0.01, "Live mode snaps back to now")
    // memory: you can only go back as far as the tape
    run(e, 60, 1); run(e, 30, -3)
    print(String(format: "  45 s tape, pulled back 2 min: lag %.1f s", e.lag / sr))
    check(e.lag / sr < 45.01 && e.lag / sr > 44.5, "45 s tape stops the needle at 45 s back")
    e.setTape(seconds: 300)
    run(e, 200, 1); run(e, 40, -3)
    print(String(format: "  5 min tape after 200 s, pulled back 160 s: lag %.1f s", e.lag / sr))
    check(abs(e.lag / sr - 160) < 1, "5 min tape reaches 160 s back")
    // Loop over the whole tape, stopping at the ends like a run-out groove
    let f = ScratchEngine(sr: sr, seconds: 45); f.mode = .stay; f.loopWhole = true; f.loopStop = true
    run(f, 10, 1); f.setFrozen(true)
    run(f, 3, 2)
    check(f.lag < 10, "Loop/stop: pushing forward holds the needle at the end")
    run(f, 10, -3)
    print(String(format: "  loop whole tape (10 s recorded), stop ends: back end at %.2f s", f.lag / sr))
    check(abs(f.lag / sr - 10) < 0.01, "Loop/stop: pulling back holds at the start of what was recorded")
    let g = ScratchEngine(sr: sr, seconds: 45); g.loopWhole = true
    run(g, 10, 1); g.setFrozen(true); run(g, 25, -1)
    check(g.lag >= 0 && g.lag / sr <= 10, "Loop/wrap: the needle wraps round the whole tape")
}

print("== gate: a stopped platter with hiss reads 0, slow scratches still track")
do {
    let p = Processor(sr: SR); p.wowRead = .pilot
    let blk = 256, out = UnsafeMutablePointer<Float>.allocate(capacity: blk), out2 = UnsafeMutablePointer<Float>.allocate(capacity: blk)
    let c = UnsafeMutablePointer<Float>.allocate(capacity: blk)
    var theta = 0.0, n = 0
    func run(_ seconds: Double, speed: Double, hiss: Double) -> Double {
        var sum = 0.0, k = 0
        for _ in 0..<Int(seconds * SR / Double(blk)) {
            for i in 0..<blk {
                theta += 2 * .pi * Tone.f0 * speed / SR; n += 1
                c[i] = Float(0.3 * Tone.sample(theta) + 0.2 * sin(2 * .pi * pilotHz * Double(n) / SR) + hiss * Double.random(in: -1...1))
            }
            p.render(frames: blk, ctrl: c, liveL: nil, liveR: nil, outL: out, outR: out2)
            sum += abs(p.state.v); k += 1
        }
        return sum / Double(k)
    }
    p.calibrateRequests += 1; _ = run(2, speed: 1, hiss: 0)
    p.toneRef = p.calibration?.env ?? 0
    _ = run(0.5, speed: 0, hiss: 0.02)
    let still = run(2, speed: 0, hiss: 0.02)          // WOW turned up (tone peaks -10 dBFS), hiss -34 dBFS: the old 10 % gate let this through
    _ = run(0.5, speed: 0.01, hiss: 0.01)
    let slow = run(2, speed: 0.01, hiss: 0.01)
    print(String(format: "  stopped with hiss: |v| %.4f   slow 0.01x: |v| %.4f", still, slow))
    check(still < 0.001, "stopped platter with hiss reads 0")
    check(abs(slow - 0.01) < 0.002, "a 0.01x scratch still tracks")
}

print("== a stopped timecode record whose pilot isn't recognised yet (switched on while stopped) stays stopped")
do {
    let p = Processor(sr: SR)
    p.control = .timecode; p.simOn = false; p.quad.carrierHz = 1000; p.faderMode = .both; p.setPilotFreq(18000)
    let blk = 128
    let cL = UnsafeMutablePointer<Float>.allocate(capacity: blk), cR = UnsafeMutablePointer<Float>.allocate(capacity: blk)
    let outL = UnsafeMutablePointer<Float>.allocate(capacity: blk), outR = UnsafeMutablePointer<Float>.allocate(capacity: blk)
    var n = 0, moved = 0.0, active = 0, blocks = 0
    for _ in 0..<Int(4 * SR / Double(blk)) {
        for k in 0..<blk {   // the record sits at one angle: steady levels, with the 18 kHz pilot on top
            let pil = 0.25 * sin(2 * Double.pi * 18000 * Double(n) / SR)
            cL[k] = Float(0.488 * sin(0.7) + pil); cR[k] = Float(0.488 * cos(0.7) + pil); n += 1
        }
        p.render(frames: blk, ctrl: UnsafePointer(cL), ctrlR: UnsafePointer(cR), liveL: nil, liveR: nil, outL: outL, outR: outR)
        if n > Int(0.5 * SR) { moved = max(moved, abs(p.state.v)); if p.state.active { active += 1 }; blocks += 1 }
    }
    print(String(format: "  |v| at most %.4f, decoder active in %d of %d blocks", moved, active, blocks))
    check(moved < 0.001 && active == 0, "a stopped record with an unrecognised pilot reads as stopped")
}

print("== loop position at the needle (what a video loop's picture follows)")
do {
    let p = Processor(sr: SR)
    p.simOn = true; p.simMotor = true; p.useTestLoop = true; p.faderMode = .virtual
    let N = Int(3 * SR), loop = UnsafeMutablePointer<Float>.allocate(capacity: N * 2)
    for i in 0..<N { let v = Float(i) / Float(N); loop[2 * i] = v; loop[2 * i + 1] = v }   // each frame holds its own place in the loop
    p.testLoop = loop; p.testLoopFrames = N
    let blk = 128
    let outL = UnsafeMutablePointer<Float>.allocate(capacity: blk), outR = UnsafeMutablePointer<Float>.allocate(capacity: blk)
    var worst = 0.0, checked = 0
    func run(_ seconds: Double, hand: Double?, measure: Bool) {
        p.simHand = hand != nil; p.simHandV = hand ?? 0
        for _ in 0..<Int(seconds * SR / Double(blk)) {
            p.render(frames: blk, ctrl: nil, liveL: nil, liveR: nil, outL: outL, outR: outR)
            let st = p.state, place = st.srcPos / Double(N)
            guard measure, place > 0.05, place < 0.95 else { continue }   // away from the loop's seam
            let heard = Double(p.eng.Lb[Int(p.eng.play) % p.eng.len]) / 32767     // the tape under the needle (the output itself has no DC)
            worst = max(worst, abs(heard - place)); checked += 1
        }
    }
    run(5, hand: nil, measure: false)
    run(0.2, hand: -1, measure: false); run(1.2, hand: -1, measure: true)      // pulled back
    run(0.2, hand: 0.5, measure: false); run(1.0, hand: 0.5, measure: true)   // pushed forward at half speed
    print(String(format: "  tape under the needle vs. place reported: off by at most %.4f of the loop, over %d blocks", worst, checked))
    check(checked > 300 && worst < 0.004, "the reported loop position is the sound under the needle")
}

print("== the sound fades out as the record slows to a stop (a held record that trembles is a murmur, not rumble)")
do {
    let e = ScratchEngine(sr: SR, seconds: 45); e.mode = .stay; e.lockEnabled = false
    var sd: UInt32 = 3
    func hiss() -> Float { sd = sd &* 1664525 &+ 1013904223; return Float(sd) / 4294967296 - 0.5 }
    /// Level of the output over `secs` with the record moving at v(t).
    func level(_ secs: Double, _ v: (Double) -> Double) -> Double {
        var sum = 0.0; let n = Int(secs * SR)
        for i in 0..<n { let x = hiss(); let (l, _) = e.step(x, x, v(Double(i) / SR), 1); sum += l * l }
        return (sum / Double(n)).squareRoot()
    }
    _ = level(3, { _ in 1 })
    let playing = level(1, { _ in 1 })
    let half = level(1, { _ in 0.5 }), fifth = level(1, { _ in 0.2 })
    _ = level(1, { _ in 1 })
    let tremble = level(3, { t in 0.03 * sin(2 * Double.pi * 3 * t) })   // held, trembling: up to 3 % of normal speed
    _ = level(0.2, { _ in 0 })
    let still = level(1, { _ in 0 })
    print(String(format: "  against normal play: half speed %.1f dB, a fifth %.1f dB, a trembling held record %.0f dB, stopped %.0f dB",
                 20 * log10(half / playing), 20 * log10(fifth / playing), 20 * log10(tremble / playing), 20 * log10(max(1e-9, still) / playing)))
    check(abs(20 * log10(half / playing)) < 4 && abs(20 * log10(fifth / playing)) < 8, "scratch speeds keep their level")
    check(e.slowG == 0 && tremble < 0.1 * playing, "a trembling held record is at least 20 dB down")
    check(still < 1e-6, "a stopped record is silent")
}

print(failures == 0 ? "\nALL PASS" : "\n\(failures) FAILURE(S)")
exit(failures == 0 ? 0 : 1)
