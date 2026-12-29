import SwiftUI
import Sparkle

// One controller for both menus. Offline QA and unconfigured source builds
// never start a scheduler or read update preferences.
final class Updates: NSObject, ObservableObject, SPUUpdaterDelegate {
    static let shared = Updates()
    private var controller: SPUStandardUpdaterController?
    private var updater: SPUUpdater? { controller?.updater }
    weak var model: Model?
    @Published private(set) var canCheck = false
    @Published private(set) var lastCheck: Date?
    @Published private(set) var scheduled = false
    @Published private(set) var downloads = false

    func start() {
        guard controller == nil, Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
        self.controller = controller
        controller.startUpdater()
        let updater = controller.updater
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        updater.publisher(for: \.lastUpdateCheckDate).assign(to: &$lastCheck)
        updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$scheduled)
        updater.publisher(for: \.automaticallyDownloadsUpdates).assign(to: &$downloads)
    }

    func check() { updater?.checkForUpdates() }
    func schedule(_ enabled: Bool) {
        if !enabled { updater?.automaticallyDownloadsUpdates = false }
        updater?.automaticallyChecksForUpdates = enabled
    }
    func download(_ enabled: Bool) { updater?.automaticallyDownloadsUpdates = enabled }

    func updaterShouldRelaunchApplication(_ updater: SPUUpdater) -> Bool {
        model?.live == false
    }
}

struct UpdateControls: View {
    @ObservedObject var updates = Updates.shared
    @ObservedObject var model: Model

    var body: some View {
        if Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil {
            Button("Check for Updates…") { updates.check() }.disabled(!updates.canCheck)
            Menu("Software Update") {
                Toggle("Check Automatically", isOn: Binding(get: { updates.scheduled }, set:{updates.schedule($0)}))
                Toggle("Download and Install on Quit", isOn: Binding(get: { updates.downloads }, set:{updates.download($0)}))
                    .disabled(!updates.scheduled)
                Text("Last check: " + (updates.lastCheck?.formatted() ?? "Never"))
                if model.live { Text("Turn off Live EQ before restarting.") }
            }
        } else {
            Link("View Releases…", destination: URL(string: "https://github.com/haykding/Contour/releases/latest")!)
        }
    }
}
