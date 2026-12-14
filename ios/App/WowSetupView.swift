import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// One-switch WOW setup: pick the WOW's drive once in Files, then flip between Normal and LiveSkratch.
final class WowSetup: ObservableObject {
    @Published var driveName: String? = nil
    @Published var mode: WowDrive.Mode? = nil
    @Published var values: [String: String] = [:]
    @Published var message: String? = nil
    @Published var ok = true
    @Published var busy = false
    @Published var step: String? = nil   // what the switch is doing right now
    @Published var done = false          // the last switch finished: safe to unplug
    /// Files in samples/ or beats/ that aren't LiveSkratch's: in LiveSkratch mode the WOW would play these instead.
    @Published var leftovers: [String] = []
    private var url: URL? = nil
    private let bookmarkKey = "LiveSkratchWowBookmark"

    init() { restore() }

    private func restore() {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return }
        var stale = false
        guard let u = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale) else { return }
        url = u
        if stale, let fresh = withAccess(u, { try? u.bookmarkData() }) { UserDefaults.standard.set(fresh, forKey: bookmarkKey) }
        refresh()
    }

    /// The user picked a folder: the WOW drive itself, or any folder on it.
    func choose(_ picked: URL) {
        guard picked.startAccessingSecurityScopedResource() else { fail("Couldn't open that folder."); return }
        defer { picked.stopAccessingSecurityScopedResource() }
        do {
            _ = try WowDrive(root: picked)
            UserDefaults.standard.set(try picked.bookmarkData(), forKey: bookmarkKey)
            url = picked
            message = nil; ok = true
            refresh()
        } catch { fail(error.localizedDescription) }
    }

    func refresh() {
        guard let url else { driveName = nil; mode = nil; return }
        withAccess(url) {
            if let d = try? WowDrive(root: url) {
                driveName = url.lastPathComponent; mode = d.mode; values = d.currentValues()
                leftovers = d.mode == .normal ? [] : d.leftovers()
            } else {
                driveName = url.lastPathComponent; mode = nil; values = [:]; leftovers = []
                message = "Can't open the WOW. Plug it in so it shows in Files, then choose it again: after a drive is unplugged, iOS can need you to pick it again."; ok = false
            }
        }
    }

    func setLiveSkratch(_ on: Bool) {
        guard let url else { return }
        let control = Bundle.main.url(forResource: "00-liveskratch-control", withExtension: "wav")
        let pilot = Bundle.main.url(forResource: "00-liveskratch-pilot", withExtension: "wav")
        busy = true; done = false; step = "Switching…"; message = nil
        let report: (String) -> Void = { s in DispatchQueue.main.async { self.step = s } }
        DispatchQueue.global(qos: .userInitiated).async {
            var msg = "", good = true
            self.withAccess(url) {
                do {
                    let d = try WowDrive(root: url)
                    if on {
                        guard let control, let pilot else { throw WowDrive.WowError.missingBundleFile("the tone files") }
                        msg = try d.switchToLiveSkratch(control: control, pilot: pilot, progress: report)
                    } else {
                        msg = try d.switchToNormal(progress: report)
                    }
                } catch WowDrive.WowError.notAWow {
                    msg = "Can't open the WOW. Choose it again below (after unplugging, iOS can need that), then switch."; good = false
                } catch { msg = error.localizedDescription; good = false }
            }
            DispatchQueue.main.async {
                self.busy = false; self.step = nil; self.message = msg; self.ok = good
                self.refresh()
                if good { self.message = msg }
                self.done = good
                // a buzz, so you know it's finished without watching the screen
                UINotificationFeedbackGenerator().notificationOccurred(good ? .success : .error)
            }
        }
    }


    private func fail(_ m: String) { message = m; ok = false }

    @discardableResult
    private func withAccess<T>(_ u: URL, _ body: () -> T) -> T {
        let s = u.startAccessingSecurityScopedResource()
        defer { if s { u.stopAccessingSecurityScopedResource() } }
        return body()
    }
}

struct WowSetupSection: View {
    @StateObject private var wow = WowSetup()
    @State private var picking = false

    var body: some View {
        Section {
            if wow.driveName == nil {
                Button { picking = true } label: { Label("Choose the WOW drive…", systemImage: "externaldrive.badge.plus") }
            } else {
                LabeledContent {
                    Text(wow.driveName ?? "").lineLimit(1).truncationMode(.middle)
                } label: {
                    Label("WOW", systemImage: "externaldrive.fill")
                }
                if let mode = wow.mode {
                    let on = mode != .normal
                    Picker("Mode", selection: Binding(get: { on }, set: { wow.setLiveSkratch($0) })) {
                        Text("Normal").tag(false); Text("LiveSkratch").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .disabled(wow.busy)
                    if on {
                        if wow.leftovers.isEmpty {
                            Label("Only the control tone and the pilot are on the WOW.", systemImage: "checkmark.circle")
                                .font(.footnote).foregroundStyle(.green)
                        } else {
                            Label("Other files are still on the WOW, so it plays them instead of the pilot: " +
                                  wow.leftovers.prefix(4).joined(separator: ", ") + (wow.leftovers.count > 4 ? "…" : ""),
                                  systemImage: "exclamationmark.triangle")
                                .font(.footnote).foregroundStyle(.orange)
                            Button("Put them aside now") { wow.setLiveSkratch(true) }.disabled(wow.busy)
                        }
                    }
                } else {
                    // The saved drive can't be opened (unplugged, or iOS dropped the permission): pick it again here.
                    Button { picking = true } label: { Label("Choose the WOW drive again…", systemImage: "externaldrive.badge.plus") }
                        .disabled(wow.busy)
                }
                HStack {
                    Button("Check again") { wow.refresh() }.buttonStyle(.borderless)
                    Spacer()
                    Button("Change drive…") { picking = true }.buttonStyle(.borderless)
                }
            }
            if wow.busy {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) { ProgressView(); Text(wow.step ?? "Switching…").font(.subheadline) }
                    Text("Don't unplug the WOW yet.").font(.footnote.weight(.semibold)).foregroundStyle(.orange)
                }
            }
            if wow.done && !wow.busy {
                Label("Done: saved on the WOW. Unplug it now, then turn it off and on: it only reads its files when it starts.",
                      systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.green)
            }
            if let m = wow.message {
                Text(m).font(.footnote).foregroundStyle(wow.ok ? .green : .orange)
            }
        } header: {
            Text("WOW setup")
        } footer: {
            Text(wow.driveName == nil
                 ? "Plug the WOW in with USB-C so it shows up in Files, then choose its drive. You only do this once."
                 : wow.mode == .normal
                    ? "Normal: your own beats, samples and settings, with the fader cutting the samples only, so the beat always plays. Switching puts all of them aside in a LiveSkratch folder on the WOW and puts them back when you switch back. A switch takes under a minute, because the WOW saves to its card slowly: wait for Done, then unplug the WOW and restart it."
                    : "LiveSkratch: control tone as the sample, pilot as the beat, fader cuts the beat, effects off. If you hear a drum beat, your own beats are still on it: tap Put them aside now. Wait for Done (under a minute), then unplug the WOW and restart it.")
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { r in
            if case .success(let url) = r { wow.choose(url) }
        }
    }
}

/// Setup → More → Tone files: the control signals as files, to load onto a deck by hand.
struct ToneFilesSection: View {
    var body: some View {
        Section {
            if let u = Bundle.main.url(forResource: "00-liveskratch-control", withExtension: "wav") {
                ShareLink(item: u) { Label("Share the control tone", systemImage: "waveform") }
            }
            if let u = Bundle.main.url(forResource: "00-liveskratch-pilot", withExtension: "wav") {
                ShareLink(item: u) { Label("Share the pilot beat", systemImage: "waveform") }
            }
            if let u = Bundle.main.url(forResource: "00-liveskratch-timecode", withExtension: "wav") {
                ShareLink(item: u) { Label("Share the stereo timecode (SC-1000 / SC-500)", systemImage: "waveform.path") }
            }
        } footer: {
            Text("WOW setup puts the control tone and the pilot on a WOW for you. To load them by hand: the control tone goes in the WOW's samples folder, the pilot in beats. "
                 + "The stereo timecode is for an SC-1000 or SC-500: put it on the deck's USB stick.")
        }
    }
}
