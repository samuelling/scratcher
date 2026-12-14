import SwiftUI

// MARK: - Help content

enum HelpTopic: String, Identifiable {
    case scratch, setup, feel
    var id: String { rawValue }
}

struct HelpSection: Identifiable {
    let title: String
    let items: [HelpItem]
    var id: String { title }
    init(_ title: String, _ items: [HelpItem]) { self.title = title; self.items = items }
}

struct HelpItem: Identifiable {
    let icon: String, title: String, text: String
    var links: [(String, String)] = []   // (label, URL)
    var id: String { title }
}

enum HelpText {
    static func title(_ t: HelpTopic) -> String {
        switch t { case .scratch: return "The Scratch screen"; case .setup: return "Setup"; case .feel: return "Feel" }
    }

    static func sections(_ t: HelpTopic, plugin: Bool) -> [HelpSection] {
        switch t {
        case .scratch:
            return [
                HelpSection("Watching", [
                    HelpItem(icon: "opticaldisc", title: "Platter",
                             text: "Turns with your WOW's platter. With the on-screen platter as your deck (Setup, step 1), drag it with your finger to scratch."),
                    HelpItem(icon: "gauge.with.dots.needle.33percent", title: "Speed, direction, behind live",
                             text: "Speed is in multiples of normal (1× = motor speed). Behind live is how far the needle sits behind the audio coming in right now."),
                    HelpItem(icon: "waveform", title: "Tape strip",
                             text: "What you can reach on the tape, now on the right. Tap it to switch between a 10-second zoom that follows the needle and the whole tape. The red line is the needle; in Loop, the dashed box is the stretch you're scratching."),
                    HelpItem(icon: "checkmark.circle", title: "Status badges",
                             text: "Tone: the WOW's control tone is coming in. 1×: the platter is at normal speed, so playback locks to live. Calibrated: the app has measured your WOW."),
                ]),
                HelpSection("Playing", [
                    HelpItem(icon: "hand.tap", title: "Fader pad",
                             text: "An on-screen cut switch, like a PT01's: touch it to chop the sound, in rhythm with your scratches. It works together with the WOW's own fader: sound plays only when both are open. In Feel you can make touching open the sound instead, or switch to a slider."),
                    HelpItem(icon: "dot.radiowaves.right", title: "Live",
                             text: "Live: after a scratch the needle jumps back to now once you let go and the platter is back at normal speed (never while your hand is on the on-screen platter). For cutting up whatever is playing right now."),
                    HelpItem(icon: "record.circle", title: "Record",
                             text: "Record: like a normal record. The needle stays wherever you leave it and plays on from there, anywhere on the tape (45 s to 5 min back, set in Feel)."),
                    HelpItem(icon: "repeat", title: "Loop",
                             text: "Loop: the tape stops recording and holds still, so you can scratch the same stretch again and again, up to the whole tape. Tap Live or Record to carry on."),
                    HelpItem(icon: "forward.end.fill", title: "Now",
                             text: "Jumps the needle to right now, in any mode."),
                ]),
            ]
        case .setup:
            var sections: [HelpSection] = []
            if plugin {
                sections.append(HelpSection("In AUM or another host", [
                    HelpItem(icon: "cable.connector", title: "Inputs",
                             text: "Make a stereo channel from two interface inputs: one carries the WOW, the other the audio you want to scratch. Insert LiveSkratch on it and choose which side the WOW is on."),
                    HelpItem(icon: "music.note.list", title: "Beat to scratch over",
                             text: "Put the beat on its own channel in your host (a drum machine plugin, a beat app or a file player) and mix it with LiveSkratch's channel there. It doesn't go through LiveSkratch, so it is never on the tape or cut by the fader."),
                    HelpItem(icon: "pianokeys", title: "MIDI",
                             text: "Crossfader, Cut, Loop (freeze), Jump to now, Output gain and Source are plugin parameters: map them to MIDI in your host."),
                ]))
            } else {
                sections.append(HelpSection("Sound in and out", [
                    HelpItem(icon: "cable.connector", title: "Inputs",
                             text: "Plug the WOW into one input of your audio interface and the audio you want to scratch into another. Then pick them in step 3: the WOW input, and Live input L and R (the same channel twice for a mono source). Only the inputs your deck and source use are shown."),
                    HelpItem(icon: "speaker.wave.3", title: "WOW volume up",
                             text: "Turn the WOW's own volume most of the way up, then set the mixer channel's gain so the WOW in meter reads strongly (about halfway or more) without clipping. Too quiet, and LiveSkratch hears hiss and bleed from your other sources over the tone: playback wobbles, scratches spin out, and calibration says Speed unsteady."),
                    HelpItem(icon: "music.note.list", title: "Beat to scratch over",
                             text: "Under More. Play along with other apps (on by default) keeps a beat app playing while you scratch: start the beat in that app, then come back to LiveSkratch. Or bring a beat in on spare interface inputs (a drum machine, another phone), or load a file (up to 4 minutes, looped). The beat plays straight through at its own level, never on the tape and never through the fader. Out: with LiveSkratch, or its own output pair. With the built-in mic, wear headphones, or the mic hears the beat and it ends up on the tape."),
                    HelpItem(icon: "speaker.wave.2", title: "Output",
                             text: "Pick an output your interface doesn't mix with its own direct monitoring, or turn direct monitoring off, so you hear only the scratch and not the raw tone."),
                    HelpItem(icon: "pause.circle", title: "Off screen",
                             text: "LiveSkratch never listens in the background. Switch apps or lock the phone and it stops the inputs and the audio, and the mic indicator goes off. Come back and it picks up again. What's on the tape stays."),
                ]))
                sections.append(HelpSection("WOW setup", [
                    HelpItem(icon: "externaldrive", title: "Choose the WOW drive (once)",
                             text: "Plug the WOW into this device with USB-C so it shows up in Files. Tap Choose the WOW drive, then Browse → Locations → the WOW, and tap Open while you're inside it."),
                    HelpItem(icon: "arrow.left.arrow.right", title: "Normal ↔ LiveSkratch",
                             text: "LiveSkratch mode puts your own beats and samples aside on the WOW, loads the control tone and pilot beat, and sets the fader to cut the beat. Normal puts everything back exactly as it was."),
                    HelpItem(icon: "power", title: "Then unplug and restart",
                             text: "A switch takes under a minute: the WOW saves to its card slowly, and unplugging it sooner loses the switch. When it says Done, unplug the WOW (the iPhone has no eject button; Done means it's saved) and turn it off and on: it only reads its files when it starts."),
                    HelpItem(icon: "exclamationmark.triangle", title: "Hear a drum beat?",
                             text: "In LiveSkratch mode the WOW should play no beat you can hear (the pilot is a faint 18 kHz tone). A drum beat means your own beats are still on it, and the app will read them as wild platter movement. WOW setup lists anything left over: tap Put them aside now, then restart the WOW."),
                ]))
                sections.append(HelpSection("Decks and control vinyl", [
                    HelpItem(icon: "opticaldisc", title: "Headache Sound WOW",
                             text: "A motorised pocket scratch box (the Wow & Flutter machine). LiveSkratch's home deck: in LiveSkratch mode it plays the control tone and its fader cuts the pilot. Pick WOW as your deck.",
                             links: [("Features and specs", "https://www.headachesound.com/wow"), ("User manual", "https://www.headachesound.com/wowusermanual"), ("FAQ", "https://www.headachesound.com/wow-faq"), ("Order", "https://www.headachesound.com/woworder")]),
                    HelpItem(icon: "circle.circle", title: "SC-1000 and SC-500",
                             text: "Rasteri's open-source digital scratch instruments: a metal platter and a mini fader, playing sounds from a USB stick. Put the LiveSkratch timecode file on the stick (Setup → More → Tone files) and pick Timecode deck. PortablismGear builds them by hand; you can also build an SC-1000 from the open plans.",
                             links: [("PortablismGear", "https://www.portablismgear.com/collections/digital-scratch-instrument"), ("Open plans", "https://github.com/rasteri/SC1000")]),
                    HelpItem(icon: "record.circle", title: "Serato control vinyl",
                             text: "Timecode records that turn any turntable into a controller here. Use 7-inch on portable decks. Pick Timecode deck. A turntable needs a phono preamp: use your mixer's phono inputs, or a deck with a line out. Traktor control vinyl works too.",
                             links: [("Serato Control Vinyl", "https://serato.com/dj/pro/resources/control-vinyl")]),
                    HelpItem(icon: "suitcase", title: "Portable scratch turntables",
                             text: "Battery decks for scratching anywhere; with a 7-inch control vinyl any of them drives LiveSkratch. Numark PT01 Scratch: the classic, with a built-in scratch switch. Reloop Spin: built-in crossfader and speaker, comes with a 7-inch scratch record. Korg handytraxx play: made for portablism. Headache Sound Omni: a portable deck built for DVS. Not endorsements.",
                             links: [("PT01 Scratch", "https://www.numark.com/product/pt01-scratch"), ("Reloop Spin", "https://www.reloop.com/reloop-spin"), ("handytraxx play", "https://www.korg.com/us/products/dj/handytraxx_play/"), ("Omni", "https://www.headachesound.com/omni")]),
                ]))
                sections.append(HelpSection("Gear", [
                    HelpItem(icon: "cable.connector", title: "What your mixer or interface needs",
                             text: "Four things. It works without a driver (USB class compliant). It sends each input over USB as its own channel, not just its stereo mix. It has enough inputs: 2 or 3 for a WOW (the tone plus your source), 4 for timecode (left and right plus a stereo source). And it plays LiveSkratch's output back out, ideally with a way to keep the raw control signal out of your speakers."),
                    HelpItem(icon: "star", title: "The ideal: Teenage Engineering TX-6",
                             text: "Pocket-sized, battery powered, and it ticks every box. In its 12 out / 2 in USB mode it sends each of its channels to LiveSkratch separately and takes the scratch back into its main mix."),
                    HelpItem(icon: "list.number", title: "TX-6 setup",
                             text: "1. System menu → usb: choose 12 out / 2 in, and set main out source to ext, so the main out plays only what comes back from LiveSkratch. 2. WOW (or timecode deck) into channel 1, the source you'll scratch into another channel. Listen on Main out, not Cue. 3. WOW volume most of the way up and the channel gain set so the WOW in meter reads strongly. On the control channel: fader up and left alone, EQ flat, compressor and filter off, no FX sends (the TX-6 sends to USB after the fader). 4. Here: WOW on input 1 (timecode: L on input 1, R on input 2), Live L and R on that channel's pair (channel 6 is inputs 11 and 12), output 1–2. 5. Calibrate. Menu names can differ between TX-6 firmware versions."),
                    HelpItem(icon: "star", title: "Affordable: Teenage Engineering EP-136 K.O. Sidekick",
                             text: "A pocket two-channel mixer (about $179, on two AAA batteries or USB-C power) that is also a USB audio interface: 8 channels in and 4 out over USB, at 48 kHz. So the WOW (or a timecode deck) on one stereo channel and your source on the other, or on its aux input, can each reach LiveSkratch on their own channels. Not yet tested with LiveSkratch: TE's guide shows which USB channel carries which input; watch the WOW in meter as you pick them here. On an iPhone or iPad, check TE's support pages for iOS first.",
                             links: [("EP-136", "https://teenage.engineering/products/ep-136"), ("Guide", "https://teenage.engineering/guides/ep-136")]),
                    HelpItem(icon: "slider.vertical.3", title: "Mixers like it",
                             text: "Any mixer with a multitrack USB mode works the same way. Switch USB to multitrack, so every channel goes out separately. Send the USB return to the main outs. Keep the raw control signal out of what you hear: if the mixer sends to USB before the fader, just pull the control channel's fader down; if after the fader (like the TX-6), use a main mode that plays only the USB return, or turn direct monitoring off. Keep EQ, compression and effects off the control channel, then pick the channels here."),
                    HelpItem(icon: "list.bullet", title: "Examples that meet the requirements",
                             text: "Not endorsements, and not all tested with LiveSkratch: check the maker's iOS support before you buy. Mixers with multitrack USB: Behringer Flow 8; Zoom LiveTrak L6 (some iPad users report only its master inputs showing up). Recorders and interfaces: Zoom H6essential (6 inputs), MOTU M4 (4 inputs). DJ mixers with class-compliant USB audio, such as the Allen & Heath Xone:96. Battle mixers built for Serato, such as the Pioneer DJM-S5, are unconfirmed on iPhone."),
                    HelpItem(icon: "exclamationmark.triangle", title: "Stereo-only mixers",
                             text: "Phone mixers that send only their stereo mix over USB (the Roland GO:MIXER PRO and PRO-X, for example) can't keep the control signal apart from the music. Workaround with a WOW: pan the WOW hard left and a mono source hard right, then pick input 1 for the WOW and input 2 for both Live L and R."),
                ]))
            }
            var ready: [HelpItem] = [
                HelpItem(icon: "opticaldisc", title: "1 · Your deck",
                         text: "What turns the record. On-screen platter: drag the record on the Scratch screen, no gear needed. WOW: it plays the LiveSkratch tone (it has a mono output). Timecode deck: Serato or Traktor control vinyl or CDs, or the LiveSkratch timecode file played by an SC-1000 / SC-500; it needs two inputs and tracks even more tightly. The steps below show only what your deck needs."),
                HelpItem(icon: "repeat", title: "2 · What you scratch",
                         text: "Loop plays the built-in loop (an “ahhh”, a “fresh”, then a kick, a snare and a hi-hat back to back for scratch drumming), or any audio file you load, so you can practise without other gear. Live input scratches whatever comes in from your interface."),
            ]
            if !plugin {
                ready.append(
                HelpItem(icon: "film", title: "A song or a video",
                         text: "With Loop chosen, load a song from the Music app, or a video from Photos or Files: the first 4 minutes play round and round as the loop. A video's picture shows on the Scratch screen and follows the needle; tap it for full screen. Songs from an Apple Music subscription are copy-protected, so the list leaves them out: it shows the songs you own and have downloaded. Anything saved in Photos or Files can be loaded, a screen recording included."))
            }
            ready += [
                HelpItem(icon: "scope", title: "Calibrate",
                         text: "Do this once per session: WOW in LiveSkratch mode, motor on, hands off, fader open, then tap Calibrate. It measures the WOW's exact speed and levels. The on-screen platter needs no calibrating, so the step isn't shown."),
                HelpItem(icon: "ellipsis.circle", title: "More",
                         text: "The things you don't need every time: a beat to scratch over, the tone files to share, and Diagnostics, which records 10 seconds of what the app hears and plays. Share that if something doesn't sound right."),
            ]
            sections.append(HelpSection("The steps", ready))
            return sections
        case .feel:
            return [
                HelpSection("WOW fader", [
                    HelpItem(icon: "dial.medium", title: "Fader",
                             text: "Which faders control the sound: the WOW's own fader, the on-screen one, both, or neither. With plain timecode there is no deck fader to read, so only the on-screen one cuts; a deck that sends a pilot tone its fader cuts is picked up automatically."),
                    HelpItem(icon: "dot.radiowaves.right", title: "Read WOW fader by",
                             text: "Pilot tone (recommended): the WOW's fader cuts a high pilot beat, so the platter keeps being tracked through every cut. Tone level is for a WOW set up without the pilot."),
                    HelpItem(icon: "line.diagonal", title: "Cut point, Fully open",
                             text: "Where along the WOW fader's travel the sound starts and reaches full volume."),
                    HelpItem(icon: "waveform.path.badge.minus", title: "Tone gate",
                             text: "Below this level the platter counts as stopped. Raise it if a stopped record slowly drifts."),
                ]),
                HelpSection("On-screen fader", [
                    HelpItem(icon: "hand.tap", title: "Tap pad or slider",
                             text: "Tap pad: a cut switch you tap in rhythm. Choose whether touching it cuts or opens the sound."),
                    HelpItem(icon: "slider.horizontal.3", title: "Slider: Cut-in, Curve, Hamster",
                             text: "Cut-in is how far you move before sound starts; Curve is how quickly it reaches full volume; Hamster flips the direction."),
                ]),
                HelpSection("Feel", [
                    HelpItem(icon: "waveform.path", title: "Smoothing",
                             text: "Lower is tighter and more immediate; higher is smoother but slightly laggy."),
                    HelpItem(icon: "arrow.uturn.forward", title: "Live: snap back after",
                             text: "In Live, how long the platter must be back at normal speed before the needle jumps to now. With the on-screen platter it counts from when you let go."),
                    HelpItem(icon: "lock", title: "Lock to exactly 1×",
                             text: "When the platter runs at motor speed, play exactly in time with live audio so it never drifts."),
                    HelpItem(icon: "rectangle.dashed", title: "Memory",
                             text: "How far back you can scratch: 45 s, 2 min or 5 min of what came in (the plugin goes up to 2 min). Changing it starts a fresh tape."),
                    HelpItem(icon: "repeat", title: "Loop length, Loop ends",
                             text: "How much Loop holds, up to the whole tape, and whether the needle wraps round at the ends or stops like a record's run-out groove."),
                ]),
            ]
        }
    }
}

// MARK: - Help sheet

struct HelpSheet: View {
    let topic: HelpTopic
    let plugin: Bool
    var onWalkthrough: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(HelpText.sections(topic, plugin: plugin)) { section in
                    Section(section.title) {
                        ForEach(section.items) { item in
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: item.icon).foregroundStyle(accent).frame(width: 26)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title).font(.subheadline.weight(.semibold))
                                    Text(item.text).font(.footnote).foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    if !item.links.isEmpty {
                                        HelpLinks(links: item.links)
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                if let onWalkthrough, !plugin {
                    Section {
                        Button { onWalkthrough() } label: { Label("Show the first-time walkthrough", systemImage: "play.rectangle") }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(ThemeBackground())
            .navigationTitle(HelpText.title(topic))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }
}

struct HelpButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: "questionmark.circle").font(.title3) }
            .accessibilityLabel("Help")
    }
}

// MARK: - First-time walkthrough

struct WalkthroughPage: Identifiable {
    let icon: String, title: String
    let steps: [String]
    var id: String { title }
}

struct WalkthroughView: View {
    @ObservedObject var model: ScratcherModel
    var onDone: () -> Void
    @State private var page = 0

    private let pages: [WalkthroughPage] = [
        WalkthroughPage(icon: "opticaldisc", title: "Scratch anything, live", steps: [
            "Your deck plays a control signal instead of music: the LiveSkratch tone on a WOW, or Serato / Traktor timecode.",
            "LiveSkratch reads the platter's every move from it and scratches whatever audio is coming in right now: a synth, a mic, a drum machine.",
            "No gear yet? Try the built-in loop with the on-screen platter.",
        ]),
        WalkthroughPage(icon: "opticaldisc", title: "1 · Your deck", steps: [
            "Setup tab, step 1: pick what turns the record. The on-screen platter needs no gear.",
            "With a WOW: plug it into this device with USB-C, then WOW setup → Choose the WOW drive (in Files: Browse → Locations → the WOW, then Open) and flip the switch to LiveSkratch.",
            "Wait for Done (under a minute), then unplug the WOW and restart it. Switch back to Normal the same way whenever you like: your beats and samples come back exactly as they were.",
            "With a timecode deck there is nothing to install.",
        ]),
        WalkthroughPage(icon: "repeat", title: "2 · What you scratch", steps: [
            "Live input: whatever is plugged into your audio interface.",
            "Or a loop: the built-in one, an audio file, a song from your music library, or a video.",
        ]),
        WalkthroughPage(icon: "cable.connector", title: "3 · Sound in and out", steps: [
            "Connect your audio interface.",
            "Deck output → one input (two for a timecode deck). The audio you want to scratch → another input.",
            "Step 3: pick those inputs, and an output.",
        ]),
        WalkthroughPage(icon: "scope", title: "4 · Calibrate", steps: [
            "Start the deck's motor and let it spin.",
            "Hands off the platter, fader open.",
            "Step 4: Calibrate. It takes 1.5 seconds and measures your deck's exact speed and levels.",
        ]),
        WalkthroughPage(icon: "hand.draw.fill", title: "Then scratch", steps: [
            "Scratch tab: move the record and the live audio moves with it.",
            "The WOW's fader and the on-screen pad both cut the sound: tap the pad to chop.",
            "Live snaps back to now after a scratch; Record plays like a normal record from wherever you leave the needle; Loop holds the tape still. Now jumps to the present.",
            "Fine-tune the fader and feel in the Feel tab.",
            "Tap ? on any screen for help.",
        ]),
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("Skip") { onDone() }.foregroundStyle(.secondary)
            }
            .padding()
            TabView(selection: $page) {
                ForEach(Array(pages.enumerated()), id: \.offset) { i, p in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            Image(systemName: p.icon).font(.system(size: 44)).foregroundStyle(accent)
                            Text(p.title.uppercased()).font(Theme.wide(20, .heavy))
                            VStack(alignment: .leading, spacing: 12) {
                                ForEach(p.steps, id: \.self) { s in
                                    HStack(alignment: .top, spacing: 10) {
                                        Circle().fill(accent).frame(width: 6, height: 6).padding(.top, 7)
                                        Text(s).fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                            if i == 0 {
                                Button {
                                    var s = model.settings
                                    s.virtualPlatter = true; s.testLoop = true
                                    model.settings = s
                                    onDone()
                                } label: {
                                    Label("Try it now with the on-screen platter", systemImage: "hand.draw")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .padding(.top, 8)
                            }
                        }
                        .padding(.horizontal, 28)
                        .frame(maxWidth: 520, alignment: .leading)
                        .frame(maxWidth: .infinity)
                    }
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))
            Button {
                if page < pages.count - 1 { withAnimation { page += 1 } } else { onDone() }
            } label: {
                Text(page < pages.count - 1 ? "Next" : "Start scratching")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .padding()
        }
        .background(ThemeBackground())
        .tint(accent)
        .preferredColorScheme(.dark)
    }
}

// Links under a help item ("Features and specs ↗"), wrapping onto more lines as needed.
private struct HelpLinks: View {
    let links: [(String, String)]
    var body: some View {
        FlowRow(spacing: 14, lineSpacing: 4) {
            ForEach(links.indices, id: \.self) { i in
                if let url = URL(string: links[i].1) {
                    Link(links[i].0 + " ↗", destination: url).font(.footnote.weight(.semibold)).foregroundStyle(accent)
                }
            }
        }
        .padding(.top, 3)
    }
}

// A minimal wrapping row (left to right, then down).
private struct FlowRow: Layout {
    var spacing: CGFloat = 8, lineSpacing: CGFloat = 4
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineH: CGFloat = 0, w: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > maxW { x = 0; y += lineH + lineSpacing; lineH = 0 }
            x += s.width + spacing; lineH = max(lineH, s.height); w = max(w, x - spacing)
        }
        return CGSize(width: min(w, maxW), height: y + lineH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX, x + s.width > bounds.maxX { x = bounds.minX; y += lineH + lineSpacing; lineH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; lineH = max(lineH, s.height)
        }
    }
}
