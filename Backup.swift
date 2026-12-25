import AppKit
import CryptoKit

// An interchange format only. Keep the installed defaults layout unchanged.
// Include the original bytes so an older library need not be re-encoded.
struct TuningBackup: Codable {
    let version: Int
    let records: [String: Data]
    let draft: Correction
    let inactiveDraft: Correction?
    private struct Envelope: Codable {
        let payload: Data
        let checksum: Data
    }
    private static let keys: Set<String> = [
        "working", "beforeFlat", "saved", "usingB", "otherSlot", "outputPresets",
        "correction", "lastFit", "headphoneFavorites", "workspace", "inlinePersonal",
        "parametricOpen", "showLevels", "meterPre", "meterGR", "matchAB",
        "adaptiveMatch", "extraHeadroom", "limiterEnabled", "truePeak", "limiterCeiling"
    ]
    static let invalid = PresetError("Invalid or unsupported tuning data. Your library was left in place.")
    static func capture(_ model: Model) throws -> Self {
        guard model.transaction == nil, model.scrollingField == nil else {
            throw PresetError("Finish or cancel the current edit before making a backup.")
        }
        guard model.libraryStore.replaceable, model.assignmentStore.replaceable else {
            throw PresetError("Preset data is protected or changed. Check Preset Recovery before continuing.")
        }
        var data = [String: Data]()
        for key in keys where settings.object(forKey: key) != nil {
            guard let bytes = settings.data(forKey: key) else { throw invalid }
            data[key] = bytes
        }
        let copy = Self(version: 1, records: data, draft: model.draft, inactiveDraft: model.otherDraft)
        try copy.validate()
        return copy
    }
    private func decode<T: Codable>(_ key: String, _ type: T.Type) throws -> T? {
        guard let data = records[key] else { return nil }
        if ["working","beforeFlat","lastFit","otherSlot","correction","saved","outputPresets"].contains(key) {
            guard let record: T = decodeRecord(data) else { throw Self.invalid }
            return record
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
    func validate() throws {
        guard version == 1, Set(records.keys).isSubset(of: Self.keys),
              records["working"] != nil, draft.validBackup, inactiveDraft?.validBackup != false else { throw Self.invalid }
        var profiles = try decode("saved", [Profile].self) ?? []
        let usingB = try decode("usingB", Bool.self) ?? false
        let reserved = Set([Profile.flat.name, Profile.hd.name, Profile.fitName])
        guard Set(profiles.map(\.name)).count == profiles.count,
              profiles.allSatisfy({ !reserved.contains($0.name) && !$0.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }),
              records["otherSlot"] != nil || (inactiveDraft == nil && !usingB)
        else { throw Self.invalid }
        for key in ["working", "beforeFlat", "lastFit"] {
            if let p = try decode(key, Profile.self) { profiles.append(p) }
        }
        if let slot = try decode("otherSlot", ComparisonSlot.self) { profiles += [slot.profile, slot.previous] }
        if let links = try decode("outputPresets", [String: OutputPreset].self) {
            guard !links.keys.contains("") else { throw Self.invalid }
            profiles += links.values.map(\.profile)
        }
        guard profiles.allSatisfy(\.validBackup),
              try decode("correction", Correction.self)?.validBackup != false,
              try decode("headphoneFavorites", Set<String>.self)?.allSatisfy({ Headphones.item($0) != nil }) != false,
              (0...6).contains(try decode("extraHeadroom", Double.self) ?? 0),
              (-3...0).contains(try decode("limiterCeiling", Double.self) ?? -0.5) else { throw Self.invalid }
        _ = try decode("workspace", Workspace.self)
        for key in ["usingB", "inlinePersonal", "parametricOpen", "showLevels", "meterPre",
                    "meterGR", "matchAB", "adaptiveMatch", "limiterEnabled", "truePeak"] {
            _ = try decode(key, Bool.self)
        }
    }
    static func read(_ url: URL) throws -> Self {
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw invalid }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let limit = 64 * 1024 * 1024
        guard let bytes = try file.read(upToCount: limit + 1), bytes.count <= limit else { throw invalid }
        let envelope = try PropertyListDecoder().decode(Envelope.self, from: bytes)
        guard Data(SHA256.hash(data: envelope.payload)) == envelope.checksum else { throw invalid }
        let copy = try PropertyListDecoder().decode(Self.self, from: envelope.payload)
        try copy.validate()
        return copy
    }
    func write(_ url: URL, exclusive: Bool = false) throws {
        try validate()
        let payload = try PropertyListEncoder().encode(self)
        let envelope = Envelope(payload: payload, checksum: Data(SHA256.hash(data: payload)))
        let bytes = try PropertyListEncoder().encode(envelope)
        guard bytes.count <= 64 * 1024 * 1024 else { throw Self.invalid }
        // A safety copy must never replace the source, an earlier backup, or an alias.
        try bytes.write(to: url, options: exclusive ? [.withoutOverwriting] : [.atomic])
        let check = try Self.read(url)
        guard check.records == records, check.draft == draft, check.inactiveDraft == inactiveDraft else { throw Self.invalid }
    }
    #if QA
    static var simulateWriteFailure = false
    #endif
    static func replace(_ model: Model, with incoming: Self?, safety: URL) throws {
        guard !model.showingToneShape, !model.live, model.audition == nil, model.transaction == nil, model.scrollingField == nil,
              !model.calibrating, !model.editingFit, model.toneDialog == nil, !model.naming, model.library == nil else {
            throw PresetError("Finish editing and turn off Live EQ before replacing tunings.")
        }
        try incoming?.validate()
        let previous = try capture(model)
        try previous.write(safety, exclusive: true)
        func install(_ records: [String: Data]) {
            for key in keys {
                if let data = records[key] { settings.set(data, forKey: key) }
                else { settings.removeObject(forKey: key) }
            }
        }
        let replacement = incoming?.records ?? [:]
        guard try capture(model).records == previous.records else { throw Self.invalid }
        func matches(_ data: [String: Data]) -> Bool {
            keys.allSatisfy { key in
                if let bytes = data[key] { return settings.data(forKey: key) == bytes }
                return settings.object(forKey: key) == nil
            }
        }
        install(replacement)
        #if QA
        if simulateWriteFailure { settings.set(Data(), forKey: "working") }
        #endif
        guard matches(replacement) else {
            install(previous.records)
            model.libraryStore = PresetStorage("saved")
            model.assignmentStore = PresetStorage("outputPresets")
            guard matches(previous.records) else {
                throw PresetError("Rollback failed. Restore the safety backup at " + safety.path)
            }
            throw PresetError("Could not verify preferences. The safety backup is at " + safety.path)
        }
        model.reloadTunings(incoming)
    }
}

private extension Profile {
    var validBackup: Bool {
        let tone = toneSettings
        return usable && !name.isEmpty && bands.count <= 32 && Set(bands.map(\.id)).count == bands.count &&
            (-48...12).contains(trim) && (32000...768000).contains(fitRate ?? 48000) &&
            (headphoneID == nil || Headphones.item(headphoneID) != nil) &&
            correction?.validBackup != false && (200...4000).contains(tone.midHz) &&
            [tone.bass, tone.mid, tone.treble].allSatisfy { (-9...9).contains($0) } &&
            (0...1023).contains(tone.mutedSlots ?? 0) &&
            bands.allSatisfy {
                (0...3).contains($0.kind) && (0...2).contains($0.channel) &&
                (10...24000).contains($0.hz) && (-24...24).contains($0.gain) && (0.1...30).contains($0.q)
            }
    }
}

private extension Correction {
    var validBackup: Bool {
        let opt = options
        guard (0...100).contains(strength), (0...15).contains(limit), (0...15).contains(cutLimit ?? 0),
              custom.count == 5, custom.allSatisfy({ (-15...15).contains($0) }),
              opt.low >= 20, opt.high <= 20000, opt.low * 1.1 <= opt.high,
              opt.weights.count == 6, opt.weights.allSatisfy({ (0...100).contains($0) }) else { return false }
        guard let c = calibration else { return true }
        if let file=c.imported {
            guard file.valid(file.referenceID),target == .harman,c.consensus.isEmpty else {return false}
        }
        if let regions=c.regions {
            guard regions.count==RegionLimits.names.count,regions.allSatisfy({(0...12).contains($0.tolerance)}) else {return false}
        }
        return (2...20).contains(c.budget) && c.points.count != 1 && c.points.count <= 32 &&
            Set(c.consensus).count == c.consensus.count &&
            c.points.allSatisfy { (20...20000).contains($0.hz) && (-30...20).contains($0.db) } &&
            zip(c.points, c.points.dropFirst()).allSatisfy { $1.hz - $0.hz >= 1 } &&
            c.consensus.allSatisfy { Headphones.item($0) != nil }
    }
}

extension Model {
    @MainActor func manageBackup(restore: Bool = false, reset: Bool = false) {
        do {
            var incoming: TuningBackup?
            var source: URL?
            if restore {
                let panel = NSOpenPanel()
                panel.allowsMultipleSelection = false
                panel.title = "Restore Contour Backup"
                guard panel.runModal() == .OK, let url = panel.url else { return }
                incoming = try TuningBackup.read(url)
                source = url
            }
            if reset || restore {
                let confirm = NSAlert()
                confirm.messageText = reset ? "Reset Contour to factory tunings?" : "Replace tunings from this backup?"
                confirm.informativeText = """
                This replaces both slots and drafts, \(saved.count) presets, \(assignments.count) output assignments, \(favorites.count) favorites, view, matching, meter and protection settings. Edit history clears. Login, updates, global shortcuts and external files stay in place.

                Choose a new filename for a verified backup of your current tunings first.
                """
                confirm.addButton(withTitle: "Cancel")
                confirm.addButton(withTitle: reset ? "Back Up and Reset…" : "Back Up and Restore…")
                guard confirm.runModal() == .alertSecondButtonReturn else { return }
            }
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "Contour-\(Int(Date().timeIntervalSince1970)).contourbackup"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            guard url.resolvingSymlinksInPath() != source?.resolvingSymlinksInPath(),
                  !(reset || restore) || !FileManager.default.fileExists(atPath: url.path) else {
                throw PresetError("Choose a different location for the safety backup.")
            }
            if reset || restore { try TuningBackup.replace(self, with: incoming, safety: url) }
            else { try TuningBackup.capture(self).write(url) }
            message = (reset ? "Reset complete. " : restore ? "Restore complete. " : "") + "Backup verified at " + url.path
        } catch { message = error.localizedDescription }
    }
}
