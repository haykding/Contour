import AppKit
import Sparkle

// Stand in for the audio model only in the disposable host.
final class Model: ObservableObject {
    @Published var live = false
}
final class Probe: NSObject, SPUUpdaterDelegate {
    let expected = CommandLine.arguments[1]
    lazy var controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        print("Sparkle found", item.versionString)
        if expected == "install" || expected == "2001" || expected == "4005" { return }
        exit(item.versionString == expected ? 0 : 1)
    }
    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock: @escaping () -> Void) -> Bool {
        print("Ready on quit", item.versionString)
        guard expected == "install" else { exit(1) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { NSApp.terminate(nil) }
        // Observe normal install-on-quit. Returning true claims ownership
        // of immediate installation, which this probe never invokes.
        return false
    }
    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        print("Sparkle error", (error as NSError).code)
        exit(Int(expected) == (error as NSError).code ? 0 : 1)
    }
}

@main struct TestHost {
    static func main() {
        guard Bundle.main.bundleIdentifier?.hasPrefix("local.contour.updateqa.") == true else { exit(2) }
        let app = NSApplication.shared
        // Let Sparkle’s external installer observe a running accessory app.
        guard app.setActivationPolicy(.accessory) else { exit(4) }
        let probe = Probe()
        DispatchQueue.main.async {
            if probe.expected == "controls" {
                let updates = Updates.shared
                updates.start()
                guard !updates.scheduled && !updates.downloads else { exit(1) }
                updates.schedule(true)
                updates.download(true)
                guard updates.scheduled && updates.downloads else { exit(1) }
                updates.schedule(false)
                guard !updates.scheduled && !updates.downloads else { exit(1) }
                updates.schedule(true)
                updates.download(true)
                print("PASS: automatic checks and downloads default off and can be toggled")
                exit(0)
            }
            probe.controller.startUpdater()
            let model = Model()
            let updates = Updates.shared
            updates.model = model
            precondition(updates.updaterShouldRelaunchApplication(probe.controller.updater))
            model.live = true
            precondition(!updates.updaterShouldRelaunchApplication(probe.controller.updater))
            if ["install", "2001", "4005"].contains(probe.expected) {
                probe.controller.updater.checkForUpdatesInBackground()
            } else {
                probe.controller.updater.checkForUpdateInformation()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { exit(3) }
        withExtendedLifetime(probe) { app.run() }
    }
}
