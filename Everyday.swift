import SwiftUI

enum Workspace: String, Codable, CaseIterable {
    case listen = "Listen", calibrate = "Calibrate", expert = "Expert"
    static var returning: Bool {
        ["working", "saved", "outputPresets", "workspace"].contains { settings.object(forKey: $0) != nil }
    }
    static var initial: Workspace { load("workspace", returning ? .expert : .listen) }
}

struct Audition {
    let candidate: Profile
    let key: EditKey
    let route: UInt32
    var original: UUID?
}

struct WorkspaceBar: View {
    @ObservedObject var m: Model
    var body: some View {
        HStack(spacing: 10) {
            Picker("View", selection: $m.workspace) {
                ForEach(Workspace.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.labelsHidden().pickerStyle(.segmented).frame(width: 270)
            if m.workspace == .listen {
                Toggle("Graph", isOn: $m.listenGraph).toggleStyle(.checkbox).disabled(m.expanded)
            }
            Button("Headphones…") { m.openLibrary() }
            Menu {
                if let id = m.profile.headphoneID {
                    Button(m.favorites.contains(id) ? "Unpin current headphones" : "Pin current headphones") { m.pin(id) }
                }
                if m.favorites.isEmpty { Text("Pin a model in Headphone presets") }
                ForEach(m.favorites.sorted(), id: \.self) { id in
                    if let item = Headphones.item(id) {
                        Button(item.profile.name) { m.library = LibrarySearch(selected: id) }
                    }
                }
            } label: { Label("Favorites", systemImage: "star") }.fixedSize()
            Spacer(minLength: 0)
            Menu {
                Button("Blind ABX…"){m.blindResult=nil;m.showListening=true}
                Button("Signal Path Inspector…"){m.showPath=true}
            } label: { Image(systemName:"ear") }
                .fixedSize().accessibilityLabel("Precision Listening").help("Blind ABX and Signal Path Inspector")
            if m.dirty {
                Text("Working copy").lineLimit(1).help("Save As keeps a separate preset. Switching presets replaces this copy. Undo brings it back.")
            }
            Button { m.showHistory = true } label: { Image(systemName: "clock.arrow.circlepath") }
                .accessibilityLabel("Edit history").help("Edit history for " + m.slotName)
            Button { m.showGuide = true } label: { Image(systemName: "questionmark.circle") }
                .accessibilityLabel("Getting started").help("Getting started")
        }.controlSize(.small)
    }
}

struct GettingStarted: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Listen with Contour").font(.title.bold())
            Text(m.studio ? "Explore Hybrid Studio with Live EQ off. Switch to Classic at any time from the footer." : "Start in Listen. You can change views without losing your tuning.")
            Divider()
            Text("1   Choose your headphones").font(.headline)
            Text("Find the exact model and source in Headphones. Pin it with the star or audition it before keeping it.")
            Text("2   Check your output").font(.headline)
            Text(m.device + " · " + String(format: "%.1f kHz", m.rate / 1000)).monospacedDigit()
            Text("Choose your headphones in macOS Sound settings. Turn on Live EQ when ready. If access is denied, allow Contour in Privacy & Security → Screen & System Audio Recording and try again.")
            Text("3   Tune and compare").font(.headline)
            Text("Start with Personal EQ. A higher Q narrows a bell filter. Switch to B to try a variation or use matched bypass to hear the original. LUFS estimates perceived loudness.")
            Text(m.studio ? "Open the signal path to check protection and output levels. In Listening Lab, compare A and B without seeing your settings." : "Headroom leaves space for boosts. True peak estimates peaks between samples. Open Protection to adjust both.")
            Link("Installation and permission guide", destination: URL(string: "https://github.com/haykding/Contour/blob/3fb46fa/docs/INSTALL.md")!)
            HStack {
                Button("Skip") { m.showGuide = false }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Choose Headphones…") {
                    m.showGuide = false
                    m.openLibrary()
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 480).fixedSize(horizontal: false, vertical: true)
            .background(m.studio ? StudioPalette(dark:m.studioDark).panel:panel)
            .tint(m.studio ? StudioPalette(dark:m.studioDark).accent:mint)
    }
}

struct LibraryActions: View {
    @ObservedObject var m: Model
    @ObservedObject var search: LibrarySearch
    var body: some View {
        if let preview = m.audition {
            Text(preview.candidate.name).lineLimit(1)
            Text(m.live ? (m.bypassed ? "Matched bypass":"Auditioning") : "Live EQ off").fixedSize()
            Button("Cancel") { m.endAudition() }.keyboardShortcut(.cancelAction)
            Button("Keep") { m.endAudition(keep: true); m.library = nil }.keyboardShortcut(.defaultAction)
        } else {
            if let id = search.selection, let entry = Headphones.item(id) {
                Button { m.pin(id) } label: {
                    Label(m.favorites.contains(id) ? "Unpin" : "Pin", systemImage: m.favorites.contains(id) ? "star.fill" : "star")
                }
                Button("Audition") { m.beginAudition(entry) }.disabled(m.soloID != nil)
                    .help("Preview on the current output. Live EQ remains off until you enable it.")
            }
            Button("Cancel") { m.library = nil }.keyboardShortcut(.cancelAction)
            Button("Apply preset") {
                if let item = Headphones.item(search.selection) { m.choose(item.profile); m.library = nil }
            }.keyboardShortcut(.defaultAction).disabled(search.selection == nil)
        }
    }
}
