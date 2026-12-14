import SwiftUI

@main
struct LiveSkratchApp: App {
    @StateObject private var host = AppHost()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ContentView(host: host)
                .onAppear { if !host.running { host.start() } }
        }
        .onChange(of: phase) { _, p in
            // Never listen in the background: stop and release the mic as soon as the app leaves the screen.
            // (.inactive, e.g. Control Center pulled down, keeps playing; only .background stops.)
            if p == .background { host.enterBackground() }
            if p == .active && !host.running { host.start() }
        }
    }
}

struct ContentView: View {
    @ObservedObject var host: AppHost
    @StateObject private var model: ScratcherModel

    init(host: AppHost) {
        _host = ObservedObject(wrappedValue: host)
        _model = StateObject(wrappedValue: ScratcherModel(host: host))
    }

    var body: some View {
        ScratcherTabs(model: model, problem: host.problem,
                      screen: AnyView(VideoScreen(video: host.video, live: model.live, sampleRate: model.sampleRate)),
                      loopFooter: MediaRows.footer,
                      deckExtra: { WowSetupSection() },
                      sourceExtra: { MediaRows(host: host) },
                      sound: { RoutingSection(host: host, model: model) },
                      more: {
                          NavigationLink {
                              SetupPage(title: "Beat to scratch over") { BeatSection(host: host, model: model) }
                          } label: { Label("Beat to scratch over", systemImage: "music.note.list") }
                          NavigationLink {
                              SetupPage(title: "Tone files") { ToneFilesSection() }
                          } label: { Label("Tone files", systemImage: "waveform") }
                      })
    }
}

struct RoutingSection: View {
    @ObservedObject var host: AppHost
    @ObservedObject var model: ScratcherModel

    var body: some View {
        let deck = model.settings.deck, live = !model.settings.testLoop
        Section {
            // Only the inputs this deck and this source use
            if host.inputChannelNames.isEmpty {
                if deck != .onScreen || live {
                    Text("No inputs yet. Plug in an audio interface, and allow microphone access in Settings.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                if deck == .timecode {
                    channelPicker("Timecode L", \.ctrlChannel)
                    channelPicker("Timecode R", \.ctrlChannelR)
                } else if deck == .wow {
                    channelPicker("WOW input", \.ctrlChannel)
                }
                if live {
                    channelPicker("Live input L", \.liveLeft)
                    channelPicker("Live input R", \.liveRight)
                }
            }
            Picker("Output", selection: clamped(\.outPair, host.outputPairNames.count)) {
                ForEach(Array(host.outputPairNames.enumerated()), id: \.offset) { i, n in Text(n).tag(i) }
            }
            Button("Restart audio") { host.restart() }
        } header: {
            Text("3 · Sound in and out")
        } footer: {
            Text(host.routeDescription + "\nPick an output your interface doesn't mix with its direct monitoring, so you hear only the scratch.")
        }
    }

    /// A picker selection that always names an existing row (saved choices can outnumber the current device's channels).
    private func clamped(_ kp: WritableKeyPath<ScratcherSettings, Int>, _ count: Int) -> Binding<Int> {
        let b = model.binding(kp)
        return Binding(get: { min(b.wrappedValue, max(0, count - 1)) }, set: { b.wrappedValue = $0 })
    }

    private func channelPicker(_ label: String, _ kp: WritableKeyPath<ScratcherSettings, Int>) -> some View {
        Picker(label, selection: clamped(kp, host.inputChannelNames.count)) {
            ForEach(Array(host.inputChannelNames.enumerated()), id: \.offset) { i, n in Text("\(i + 1) · \(n)").tag(i) }
        }
    }
}

/// A beat or track to scratch over: it plays straight through, at its own level, and never goes on the tape.
struct BeatSection: View {
    @ObservedObject var host: AppHost
    @ObservedObject var model: ScratcherModel
    @State private var picking = false

    var body: some View {
        let src = model.settings.beatSource
        Section {
            Toggle("Play along with other apps", isOn: model.binding(\.playAlong))
            Picker("Beat", selection: model.binding(\.beatSource)) {
                Text("Off").tag(BeatSource.off); Text("Inputs").tag(BeatSource.input); Text("File").tag(BeatSource.file)
            }
            .pickerStyle(.segmented)
            if src == .input {
                if host.inputChannelNames.isEmpty {
                    Text("No inputs yet. Plug in an audio interface to bring a beat in on spare inputs.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    channelPicker("Beat L", \.beatLeft, fallback: 0)
                    channelPicker("Beat R", \.beatRight, fallback: 1)
                }
            }
            if src == .file {
                LabeledContent("File") {
                    Text(host.beatName.isEmpty ? "none yet" : host.beatName).lineLimit(1).truncationMode(.middle)
                }
                Button("Load a beat from Files…") { picking = true }
            }
            if src != .off {
                SliderRow(label: "Beat level", value: model.binding(\.beatLevel), range: 0...1.5) { String(format: "%.0f%%", $0 * 100) }
                Picker("Beat out", selection: Binding(get: { min(model.settings.beatPair, host.outputPairNames.count - 1) },
                                                      set: { var s = model.settings; s.beatPair = $0; model.settings = s })) {
                    Text("With LiveSkratch").tag(-1)
                    ForEach(Array(host.outputPairNames.enumerated()), id: \.offset) { i, n in Text(n).tag(i) }
                }
            }
        } footer: {
            Text("Play along keeps a beat app playing while you scratch: start the beat there, then come back. "
                 + "Or bring a beat in on spare inputs, or load a file (up to 4 minutes, looped). "
                 + "The beat plays straight through, not on the tape and not through the fader. "
                 + "With the built-in mic, wear headphones, or the mic hears the beat and it ends up on the tape.")
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.audio]) { r in
            if case .success(let url) = r { host.setBeat(file: url); model.objectWillChange.send() }
        }
    }

    /// Shows what the audio uses: the chosen inputs, or the interface's last two if it doesn't have them (AppHost.updateRouting).
    private func channelPicker(_ label: String, _ kp: WritableKeyPath<ScratcherSettings, Int>, fallback: Int) -> some View {
        let b = model.binding(kp), count = host.inputChannelNames.count
        let fits = model.settings.beatLeft < count && model.settings.beatRight < count
        return Picker(label, selection: Binding(get: { fits ? b.wrappedValue : max(0, count - 2 + fallback) }, set: { b.wrappedValue = $0 })) {
            ForEach(Array(host.inputChannelNames.enumerated()), id: \.offset) { i, n in Text("\(i + 1) · \(n)").tag(i) }
        }
    }
}

#Preview {
    ContentView(host: AppHost())
}
