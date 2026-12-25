import SwiftUI

struct EditState: Equatable {
    var profile: Profile
    var previous: Profile
    var draft: Correction
    var fitted: Profile
}

struct EditKey: Hashable {
    let uid: String
    let rate: Double
    let b: Bool
}

struct EditEntry: Identifiable {
    let id = UUID()
    let name: String
    let before: EditState
    let after: EditState
}

struct EditHistory {
    var past = [EditEntry]()
    var future = [EditEntry]()
    // Output recall or a rate change can replace the tuning without an edit.
    // A regenerated fit reference alone does not invalidate an undo chain.
    mutating func reconcile(with current: EditState) {
        guard let expected = past.last?.after ?? future.last?.before else { return }
        if expected.profile != current.profile || expected.previous != current.previous || expected.draft != current.draft {
            self = EditHistory()
        }
    }
    mutating func append(_ entry: EditEntry) {
        reconcile(with: entry.before)
        past.append(entry)
        if past.count > 100 { past.removeFirst() }
        future.removeAll()
    }
}

extension Model {
    func key(_ b: Bool) -> EditKey {
        EditKey(uid: deviceUID.isEmpty ? "#\(route)" : deviceUID, rate: rate, b: b)
    }
    var state: EditState { EditState(profile: profile, previous: previous, draft: draft, fitted: fitted) }
    var history: EditHistory {
        get { histories[key(usingB)] ?? EditHistory() }
        set { histories[key(usingB)] = newValue }
    }
    func record(_ name: String, from before: EditState) {
        guard recording, transaction == nil, before != state else { return }
        history.append(EditEntry(name: name, before: before, after: state))
        objectWillChange.send()
    }
    func reconcileHistory() {
        histories[key(usingB)]?.reconcile(with: state)
    }
    func beginEdit(_ name: String, continuous: Bool = true) {
        guard recording, transaction == nil else { return }
        scrollingField?.cancelWheel()
        transaction = (name, state, continuous)
    }
    func finishEdit() {
        guard let edit = transaction else { return }
        transaction = nil
        record(edit.name, from: edit.before)
        flushWorking()
    }
    func edit(_ name: String, _ operation: () -> Void) {
        // Nested commands share a snapshot. A command interrupting a gesture
        // must first discard the partial drag and any queued callbacks.
        if transaction?.continuous == true { cancelEdit() }
        guard recording, transaction == nil else { operation(); return }
        beginEdit(name, continuous: false)
        operation()
        finishEdit()
    }
    func withoutHistory(_ operation: () -> Void) {
        let wasRecording = recording
        recording = false
        defer { recording = wasRecording }
        operation()
    }
    func restoreEdit(_ snapshot: EditState) {
        withoutHistory {
            previous = snapshot.previous
            save("beforeFlat", previous)
            draft = snapshot.draft
            fitted = snapshot.fitted
            let changedSource = profile.headphoneID != snapshot.profile.headphoneID
            profile = snapshot.profile
            if changedSource { defaultCurves() }
            if !profile.bands.contains(where: { $0.id == selected }) { selected = profile.bands.first?.id }
        }
    }
    func cancelEdit() {
        if showingToneShape {
            toneSession = UUID()
            showingToneShape = false
        }
        sliderInUse?.abort()
        sliderInUse = nil
        curveSurface?.gesture = nil
        scrollingField?.cancelWheel()
        dragging = nil
        dragAxis = nil
        guard let edit = transaction else { return }
        transaction = nil
        restoreEdit(edit.before)
    }
    func travel(redo: Bool) {
        guard blind==nil, recording, !calibrating, audition == nil else { return }
        if transaction != nil || scrollingField != nil { cancelEdit(); return }
        reconcileHistory()
        if redo {
            guard let entry = history.future.popLast() else { return }
            history.past.append(entry)
            restoreEdit(entry.after)
        } else {
            guard let entry = history.past.popLast() else { return }
            history.future.append(entry)
            restoreEdit(entry.before)
        }
    }
}

struct HistoryPanel: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading) {
            Text("Edit History · " + m.slotName).font(.headline)
            Text(m.device).lineLimit(1)
            List {
                ForEach(m.history.past.reversed()) { entry in Label(entry.name, systemImage: "arrow.uturn.backward") }
                if !m.history.future.isEmpty {
                    Section("Redo") {
                        ForEach(m.history.future.reversed()) { entry in Text(entry.name) }
                    }
                }
            }.overlay { if m.history.past.isEmpty && m.history.future.isEmpty { Text("No edits in this slot") } }
            HStack {
                Button("Undo") { m.travel(redo: false) }.disabled(m.history.past.isEmpty)
                Button("Redo") { m.travel(redo: true) }.disabled(m.history.future.isEmpty)
                Spacer()
                Button("Done") { m.showHistory = false }.keyboardShortcut(.cancelAction)
            }
        }.padding().frame(width: 360, height: 380)
    }
}
