import AppKit
import RightlyCore
import SwiftUI

@MainActor
final class SystemFinderExtensionsModel: ObservableObject {
    @Published private(set) var extensions: [SystemFinderExtension] = []
    @Published private(set) var isLoading = false
    @Published private(set) var hasLoadedOnce = false
    @Published private(set) var inFlightBundleIDs: Set<String> = []
    @Published var errorMessage: String?

    private let service: SystemFinderExtensionService
    private var iconCache: [URL: NSImage] = [:]

    var enabledExtensions: [SystemFinderExtension] {
        extensions.filter(\.isEnabled)
    }

    var disabledExtensions: [SystemFinderExtension] {
        extensions.filter { !$0.isEnabled }
    }

    init(service: SystemFinderExtensionService = SystemFinderExtensionService()) {
        self.service = service
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer {
            isLoading = false
            hasLoadedOnce = true
        }

        do {
            let latest = try await service.listExtensions()
            extensions = latest
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func setEnabled(_ enabled: Bool, for item: SystemFinderExtension) async {
        guard !item.isRightlySelf, !inFlightBundleIDs.contains(item.bundleID) else { return }
        inFlightBundleIDs.insert(item.bundleID)
        defer { inFlightBundleIDs.remove(item.bundleID) }

        do {
            extensions = try await service.setEnabled(enabled, for: item.bundleID)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
            // Re-sync from system state so the UI toggle never diverges from pluginkit.
            if let latest = try? await service.listExtensions() {
                extensions = latest
            }
        }
    }

    func icon(for item: SystemFinderExtension) -> NSImage {
        let url = item.revealTargetURL
        if let cached = iconCache[url] {
            return cached
        }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        image.size = NSSize(width: 32, height: 32)
        iconCache[url] = image
        return image
    }

    func canReveal(_ item: SystemFinderExtension) -> Bool {
        FileManager.default.fileExists(atPath: item.revealTargetURL.path)
    }

    func revealInFinder(_ item: SystemFinderExtension) {
        guard canReveal(item) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([item.revealTargetURL])
    }

    func openServicesSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.Keyboard-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.keyboard?Shortcuts",
            "x-apple.systempreferences:",
        ]
        for raw in candidates {
            if let url = URL(string: raw), NSWorkspace.shared.open(url) {
                return
            }
        }
    }
}
