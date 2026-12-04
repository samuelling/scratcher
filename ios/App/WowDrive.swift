import Foundation
import Darwin

/// Switches a connected WOW between Normal and LiveSkratch mode by editing its card directly:
/// the same job as wow/scratcher-mode.command, but everything it keeps (the settings backup and your
/// parked beats/samples) lives on the WOW itself in a `LiveSkratch/` folder, so it travels with the device.
struct WowDrive {
    enum Mode: Equatable { case normal, liveSkratch, liveSkratchFromMacScript }
    enum WowError: LocalizedError {
        case notAWow, missingFolders, missingBundleFile(String), noBackup, incomplete(String)
        var errorDescription: String? {
            switch self {
            case .notAWow: return "That folder doesn't look like a WOW (no wow_settings.txt with fader settings)."
            case .missingFolders: return "Found the WOW settings, but no samples/ and beats/ folders next to them."
            case .missingBundleFile(let f): return "The app is missing \(f)."
            case .noBackup: return "No saved Normal settings were found on the WOW."
            case .incomplete(let w): return "The switch didn't finish: \(w). Tap LiveSkratch again to retry."
            }
        }
    }

    static let controlName = "00-liveskratch-control.wav"
    static let pilotName = "00-liveskratch-pilot.wav"
    static let legacyNames = ["00-scratcher-control.wav", "00-scratcher-pilot.wav"]
    static let marker = ".liveskratch-mode"
    static let legacyMarker = ".scratcher-mode"
    static let keepDir = "LiveSkratch"
    /// The four lines LiveSkratch changes. Normal values are restored from the backup.
    static let liveSkratchValues: [(String, String)] = [
        ("fader_left", "beat"), ("fader_right", "beat"), ("delay_strength", "0"), ("reverb_strength", "0")]

    /// Normal mode always gets these, whatever the backup says: the fader cuts the samples and never the beat.
    static let normalValues: [(String, String)] = [("fader_left", "sample"), ("fader_right", "sample")]

    let root: URL
    let settingsName: String
    private var fm: FileManager { .default }

    init(root: URL) throws {
        self.root = root
        guard let s = WowDrive.findSettings(in: root) else { throw WowError.notAWow }
        settingsName = s
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.appendingPathComponent("samples").path, isDirectory: &isDir), isDir.boolValue,
              FileManager.default.fileExists(atPath: root.appendingPathComponent("beats").path, isDirectory: &isDir), isDir.boolValue
        else { throw WowError.missingFolders }
    }

    static func findSettings(in root: URL) -> String? {
        for name in ["wow_settings.txt", "settings.txt", "scsettings.txt"] {
            let u = root.appendingPathComponent(name)
            if let t = (try? String(contentsOf: u, encoding: .utf8)) ?? (try? String(contentsOf: u, encoding: .isoLatin1)),
               t.range(of: "wowmachine", options: .caseInsensitive) != nil || t.range(of: "fader_left") != nil { return name }
        }
        return nil
    }

    var settingsURL: URL { root.appendingPathComponent(settingsName) }
    var keepURL: URL { root.appendingPathComponent(WowDrive.keepDir) }
    var backupURL: URL { keepURL.appendingPathComponent("settings-normal.txt") }

    var mode: Mode {
        if fm.fileExists(atPath: root.appendingPathComponent(WowDrive.marker).path) { return .liveSkratch }
        if fm.fileExists(atPath: root.appendingPathComponent(WowDrive.legacyMarker).path) { return .liveSkratchFromMacScript }
        return .normal
    }

    /// Current values of the lines LiveSkratch touches (for display).
    func currentValues() -> [String: String] {
        guard let t = try? readSettings() else { return [:] }
        var out: [String: String] = [:]
        for (k, _) in WowDrive.liveSkratchValues {
            if let r = t.range(of: "(?m)^\(k)\\s*=\\s*([^\\r\\n]*)", options: .regularExpression) {
                let line = String(t[r]); out[k] = line.split(separator: "=", maxSplits: 1).last.map { $0.trimmingCharacters(in: .whitespaces) }
            }
        }
        return out
    }

    // MARK: switching

    /// What's left in samples/ and beats/ besides the LiveSkratch files: these would play instead of the tone or pilot.
    func leftovers() -> [String] {
        var out: [String] = []
        for sub in ["samples", "beats"] {
            for f in parkable(in: root.appendingPathComponent(sub)) { out.append("\(sub)/\(f.lastPathComponent)") }
        }
        return out
    }

    /// Everything in a folder except dot files and our own tone files: files of any type, and subfolders.
    private func parkable(in dir: URL) -> [URL] {
        ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { !$0.lastPathComponent.hasPrefix(".") && !WowDrive.isOurs($0.lastPathComponent) }
    }

    /// Normal → LiveSkratch, or re-applying LiveSkratch to tidy a WOW that has other files in it.
    /// Every other file and folder in samples/ and beats/ is put aside: the WOW must have only the tone and the pilot.
    @discardableResult
    func switchToLiveSkratch(control: URL, pilot: URL, progress: (String) -> Void = { _ in }) throws -> String {
        guard fm.fileExists(atPath: control.path) else { throw WowError.missingBundleFile(WowDrive.controlName) }
        guard fm.fileExists(atPath: pilot.path) else { throw WowError.missingBundleFile(WowDrive.pilotName) }
        try fm.createDirectory(at: keepURL, withIntermediateDirectories: true)
        progress("Saving your settings…")
        if mode == .normal { try copyReplacing(settingsURL, to: backupURL) }   // never overwrite a Normal backup with LiveSkratch values
        for legacy in WowDrive.legacyNames {   // tone files from the Mac script era
            try? fm.removeItem(at: root.appendingPathComponent("samples").appendingPathComponent(legacy))
            try? fm.removeItem(at: root.appendingPathComponent("beats").appendingPathComponent(legacy))
        }
        var parked = 0
        var toPark: [(String, URL)] = []
        for sub in ["samples", "beats"] {
            try fm.createDirectory(at: keepURL.appendingPathComponent("parked").appendingPathComponent(sub), withIntermediateDirectories: true)
            for f in parkable(in: root.appendingPathComponent(sub)) { toPark.append((sub, f)) }
        }
        for (sub, f) in toPark {
            progress("Putting your files aside: \(parked + 1) of \(toPark.count) (\(sub)/\(f.lastPathComponent))")
            try moveKeepingBoth(f, into: keepURL.appendingPathComponent("parked").appendingPathComponent(sub)); parked += 1
        }
        let ctrlDst = root.appendingPathComponent("samples").appendingPathComponent(WowDrive.controlName)
        let pilotDst = root.appendingPathComponent("beats").appendingPathComponent(WowDrive.pilotName)
        progress("Writing the control tone…")
        try copyReplacing(control, to: ctrlDst)
        progress("Writing the pilot…")
        try copyReplacing(pilot, to: pilotDst)
        progress("Writing the settings…")
        var t = try readSettings()
        for (k, v) in WowDrive.liveSkratchValues { t = WowDrive.setKey(t, k, v) }
        try writeSettings(t)
        try? fm.removeItem(at: root.appendingPathComponent(WowDrive.legacyMarker))
        let markerURL = root.appendingPathComponent(WowDrive.marker)
        try Data(ISO8601DateFormatter().string(from: Date()).utf8).write(to: markerURL)
        cleanDotFiles()
        progress("Writing everything out to the card…")
        syncToCard([ctrlDst, pilotDst, settingsURL, markerURL, backupURL])
        progress("Checking the WOW…")
        try verifyLiveSkratch()
        settle(progress)
        let what = parked > 0 ? " Put \(parked) file\(parked == 1 ? "" : "s") of yours aside in LiveSkratch/parked." : ""
        return "LiveSkratch mode.\(what) Checked: samples has only the control tone, beats only the pilot."
    }

    /// Read the WOW back after switching, so a half-done switch says so instead of looking fine.
    func verifyLiveSkratch() throws {
        var problems: [String] = []
        let left = leftovers()
        if !left.isEmpty { problems.append("still on the WOW: " + left.prefix(6).joined(separator: ", ") + (left.count > 6 ? "…" : "")) }
        if !fm.fileExists(atPath: root.appendingPathComponent("samples").appendingPathComponent(WowDrive.controlName).path) { problems.append("the control tone is missing") }
        if !fm.fileExists(atPath: root.appendingPathComponent("beats").appendingPathComponent(WowDrive.pilotName).path) { problems.append("the pilot is missing") }
        let now = currentValues()
        for (k, v) in WowDrive.liveSkratchValues where now[k] != v { problems.append("\(k) is \(now[k] ?? "missing"), not \(v)") }
        if !problems.isEmpty { throw WowError.incomplete(problems.joined(separator: "; ")) }
    }

    /// LiveSkratch → Normal. Restores the saved settings and every parked file.
    @discardableResult
    func switchToNormal(progress: (String) -> Void = { _ in }) throws -> String {
        var note = ""
        progress("Restoring your settings…")
        if fm.fileExists(atPath: backupURL.path) {
            try copyReplacing(backupURL, to: settingsURL)
        } else {
            note = " The original settings backup is on the Mac that ran the script, so delay and reverb stay at 0."
        }
        // Normal mode: the fader always cuts the samples only, both sides, so the beat always plays.
        var t = try readSettings()
        for (k, v) in WowDrive.normalValues { t = WowDrive.setKey(t, k, v) }
        try writeSettings(t)
        for name in [WowDrive.controlName] + WowDrive.legacyNames {
            try? fm.removeItem(at: root.appendingPathComponent("samples").appendingPathComponent(name))
        }
        for name in [WowDrive.pilotName] + WowDrive.legacyNames {
            try? fm.removeItem(at: root.appendingPathComponent("beats").appendingPathComponent(name))
        }
        var restored = 0
        var moved: [URL] = []
        var back: [(String, URL)] = []
        for sub in ["samples", "beats"] {
            let src = keepURL.appendingPathComponent("parked").appendingPathComponent(sub)
            for f in (try? fm.contentsOfDirectory(at: src, includingPropertiesForKeys: nil)) ?? [] where !f.lastPathComponent.hasPrefix(".") {
                back.append((sub, f))
            }
        }
        for (sub, f) in back {
            progress("Putting your files back: \(restored + 1) of \(back.count) (\(sub)/\(f.lastPathComponent))")
            moved.append(try moveKeepingBoth(f, into: root.appendingPathComponent(sub))); restored += 1
        }
        try? fm.removeItem(at: root.appendingPathComponent(WowDrive.marker))
        try? fm.removeItem(at: root.appendingPathComponent(WowDrive.legacyMarker))
        cleanDotFiles()
        progress("Writing everything out to the card…")
        syncToCard([settingsURL] + moved)
        progress("Checking the WOW…")
        try verifyNormal()
        settle(progress)
        return "Normal mode. Restored your settings" + (restored > 0 ? " and \(restored) file\(restored == 1 ? "" : "s")." : ".") + note
    }

    /// Read the WOW back after switching to Normal, the same check as LiveSkratch's.
    func verifyNormal() throws {
        var problems: [String] = []
        if fm.fileExists(atPath: root.appendingPathComponent("samples").appendingPathComponent(WowDrive.controlName).path) { problems.append("the control tone is still in samples") }
        if fm.fileExists(atPath: root.appendingPathComponent("beats").appendingPathComponent(WowDrive.pilotName).path) { problems.append("the pilot is still in beats") }
        var left = 0
        for sub in ["samples", "beats"] {
            let dir = keepURL.appendingPathComponent("parked").appendingPathComponent(sub)
            left += ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter { !$0.lastPathComponent.hasPrefix(".") }.count
        }
        if left > 0 { problems.append("\(left) of your files are still in LiveSkratch/parked") }
        let now = currentValues()
        for (k, v) in WowDrive.normalValues where now[k] != v { problems.append("\(k) is \(now[k] ?? "missing"), not \(v)") }
        if mode != .normal { problems.append("it still says LiveSkratch") }
        if !problems.isEmpty { throw WowError.incomplete(problems.joined(separator: "; ")) }
    }

    // MARK: helpers

    static func isOurs(_ name: String) -> Bool { name == controlName || name == pilotName || legacyNames.contains(name) }

    /// Set "key = value", keeping column alignment and the line ending.
    static func setKey(_ text: String, _ key: String, _ value: String) -> String {
        let esc = NSRegularExpression.escapedPattern(for: key)
        guard let re = try? NSRegularExpression(pattern: "(?m)^(\(esc)\\s*=\\s*)[^\\r\\n]*") else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return re.stringByReplacingMatches(in: text, range: range, withTemplate: "$1" + NSRegularExpression.escapedTemplate(for: value))
    }

    /// iOS has no eject, and it can keep a USB drive's changes in memory until the drive is released, so unplugging
    /// right after a switch used to lose all of it (Dec 4: the app said Done, the card was untouched). Push everything
    /// out now: each file written, and each folder whose list of files changed (moves and deletes live there), and ask
    /// the drive itself to empty its write cache (F_FULLFSYNC). Then wait a moment and do the folders again.
    private func syncToCard(_ files: [URL]) {
        for u in files + dirs { WowDrive.fullSync(u) }
        Darwin.sync()
    }
    private var dirs: [URL] {
        let parked = keepURL.appendingPathComponent("parked")
        return [root, root.appendingPathComponent("samples"), root.appendingPathComponent("beats"),
                keepURL, parked, parked.appendingPathComponent("samples"), parked.appendingPathComponent("beats")]
    }

    /// Even after all that, the WOW takes its time saving to its card: unplugged at once, it lost everything; after a
    /// minute it kept it all (Dec 4). So hold "don't unplug" for that long, nudging the drive along every few seconds.
    static let settleSeconds = 60
    private func settle(_ progress: (String) -> Void) {
        for left in stride(from: WowDrive.settleSeconds, to: 0, by: -1) {
            progress("Letting the WOW save to its card: \(left) s")
            if left % 10 == 0 { for u in dirs { WowDrive.fullSync(u) }; Darwin.sync() }
            Thread.sleep(forTimeInterval: 1)
        }
    }
    /// fsync a file or folder all the way to the drive. F_FULLFSYNC also flushes the drive's own cache; fall back to fsync.
    static func fullSync(_ u: URL) {
        let fd = open(u.path, O_RDONLY)
        guard fd >= 0 else { return }
        if fcntl(fd, F_FULLFSYNC) == -1 { _ = fsync(fd) }
        close(fd)
    }
    private func readSettings() throws -> String {
        if let t = try? String(contentsOf: settingsURL, encoding: .utf8) { return t }
        return try String(contentsOf: settingsURL, encoding: .isoLatin1)
    }
    private func writeSettings(_ t: String) throws { try Data(t.utf8).write(to: settingsURL) }
    private func copyReplacing(_ src: URL, to dst: URL) throws {
        if fm.fileExists(atPath: dst.path) { try fm.removeItem(at: dst) }
        try fm.copyItem(at: src, to: dst)
    }
    /// Move a file or folder into `dir`. Never overwrites: a name already there gets " 2", " 3"… so none of your files is lost.
    @discardableResult
    private func moveKeepingBoth(_ src: URL, into dir: URL) throws -> URL {
        let dst = WowDrive.freeName(for: src.lastPathComponent, in: dir, fm: fm)
        try fm.moveItem(at: src, to: dst)
        return dst
    }
    static func freeName(for name: String, in dir: URL, fm: FileManager) -> URL {
        var dst = dir.appendingPathComponent(name)
        let ext = (name as NSString).pathExtension, stem = (name as NSString).deletingPathExtension
        var i = 2
        while fm.fileExists(atPath: dst.path) {
            dst = dir.appendingPathComponent(ext.isEmpty ? "\(stem) \(i)" : "\(stem) \(i).\(ext)"); i += 1
        }
        return dst
    }
    /// Remove macOS/iPadOS "._" metadata files the WOW might try to load as audio.
    private func cleanDotFiles() {
        for sub in ["samples", "beats", ""] {
            let dir = sub.isEmpty ? root : root.appendingPathComponent(sub)
            for f in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] where f.lastPathComponent.hasPrefix("._") {
                try? fm.removeItem(at: f)
            }
        }
    }
}
