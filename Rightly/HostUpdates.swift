import Combine
import Foundation
import Sparkle
import SwiftUI

@MainActor
final class HostUpdates: ObservableObject {
    @Published private(set) var canCheckForUpdates = false
    private var controller: SPUStandardUpdaterController?
    private var availability: AnyCancellable?

    func start() {
        guard controller == nil,
              let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
              Data(base64Encoded: key)?.count == 32,
              let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String,
              feed != "https://github.com/OWNER/REPO/releases/latest/download/appcast.xml",
              let url = URL(string: feed), url.host != nil else { return }

        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
        self.controller = controller
        let updater = controller.updater
        // Sparkle preferences can override Info.plist defaults. Disable scheduling before starting.
        updater.automaticallyChecksForUpdates = false
        availability = updater.publisher(for: \.canCheckForUpdates, options: [.initial, .new]).sink { [weak self] in
            self?.canCheckForUpdates = $0
        }
        controller.startUpdater()
        if updater.canCheckForUpdates { updater.checkForUpdatesInBackground() }
    }

    func checkForUpdates() {
        guard canCheckForUpdates else { return }
        controller?.checkForUpdates(nil)
    }
}

struct CheckForUpdatesButton: View {
    @ObservedObject var updates: HostUpdates

    var body: some View {
        Button(action: updates.checkForUpdates) {
            Text(.init("updates.check", defaultValue: "Check for Updates…"))
        }
        .disabled(!updates.canCheckForUpdates)
    }
}
