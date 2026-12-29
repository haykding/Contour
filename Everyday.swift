import SwiftUI

enum Workspace: String, Codable, CaseIterable {
    case listen = "Listen", calibrate = "Calibrate", expert = "Expert"
    var destination:StudioPage {
        switch self {
        case .listen: .personal
        case .calibrate: .flat
        case .expert: .parametric
        }
    }
    @MainActor static var returning: Bool {
        ["working", "saved", "outputPresets", "workspace"].contains { settings.object(forKey: $0) != nil }
    }
    @MainActor static var initial: Workspace { load("workspace", returning ? .expert : .listen) }
}

struct Audition {
    let candidate: Profile
    let key: EditKey
    let route: UInt32
    var original: UUID?
}

struct GettingStarted: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Listen with Contour").font(.title.bold())
            Text("Choose headphones, adjust your EQ, then compare A and B.")
            Divider()
            Text("1   Choose your headphones").font(.headline)
            Text("Find the exact model and source in Headphones. Pin it with the star or audition it before keeping it.")
            Text("2   Check your output").font(.headline)
            Text(m.device + " · " + String(format: "%.1f kHz", m.rate / 1000)).monospacedDigit()
            Text("Choose your headphones in macOS Sound settings. Turn on Live EQ when ready. If access is denied, allow Contour in Privacy & Security → Screen & System Audio Recording and try again.")
            Text("3   Tune and compare").font(.headline)
            Text("Start with Personal EQ. A higher Q narrows a bell filter. Switch to B to try a variation or use matched bypass to hear the original. LUFS estimates perceived loudness.")
            Text("Open Signal path to check protection and levels. Try a blind comparison in Listening Lab.")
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
            .background(StudioPalette(dark:m.studioDark).panel)
            .tint(StudioPalette(dark:m.studioDark).accent)
    }
}
