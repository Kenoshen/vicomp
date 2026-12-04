import Combine
import Foundation
import Sparkle

/// Sparkle auto-updates: the only network access the app makes. It reads the
/// appcast named by SUFeedURL in Info.plist and sends nothing about the user's
/// data (SUEnableSystemProfiling is off).
@MainActor
final class Updater: ObservableObject {
    private let controller: SPUStandardUpdaterController?
    @Published private(set) var canCheck = false

    init() {
        // Updates need a real app bundle with a signing key; skip them under
        // `swift run` and in builds made before scripts/signing/sparkle-keys.sh.
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        guard Bundle.main.bundleURL.pathExtension == "app", !key.isEmpty, !key.hasPrefix("REPLACE") else {
            controller = nil
            return
        }
        let controller = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        self.controller = controller
        controller.updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
    }

    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }
}
