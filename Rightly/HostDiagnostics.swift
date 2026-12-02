import AppKit
import DiskArbitration
import FinderSync
import RightlyCore
import ServiceManagement

@MainActor
final class HostDiagnostics: ObservableObject {
    @Published private(set) var extensionEnabled: Bool?
    @Published private(set) var helperStatus: SMAppService.Status?
    @Published private(set) var helperPing: ActionHelperPing?
    @Published private(set) var helperError: String?
    @Published private(set) var checkingHelper = false
    @Published private(set) var copyURLs: [URL] = []
    @Published private(set) var restartingFinder = false
    @Published private(set) var finderRefreshSuggested = false

    let needsInstallLocation: Bool

    private let service = SMAppService.agent(plistName: RightlyConstants.launchAgentPlistName)
    private let helper = ActionHelperClient()
    private let hostVersion = ComponentVersion(bundle: .main)
    private let postUpgradeCheck: PostUpgradeCheck?
    private var attemptedRegistration = false

    var helperVersionMismatch: Bool {
        guard let hostVersion, let helperPing else { return false }
        return !hostVersion.matches(version: helperPing.version, build: helperPing.build)
    }

    var isReady: Bool { extensionEnabled == true && helperPing != nil && !helperVersionMismatch }

    init() {
        needsInstallLocation = Self.shouldMoveApp(at: Bundle.main.bundleURL)
        postUpgradeCheck = hostVersion.map { PostUpgradeCheck(build: $0.build, defaults: .standard) }
    }

    func refresh(retryRegistration: Bool = false) async {
        extensionEnabled = FIFinderSyncController.isExtensionEnabled
        let copies = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: RightlyConstants.hostAppBundleID)
        copyURLs = Set((copies + [Bundle.main.bundleURL]).map { $0.resolvingSymlinksInPath().standardizedFileURL })
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }

        guard !checkingHelper else { return }
        checkingHelper = true
        defer { checkingHelper = false }

        await refreshHelper(retryRegistration: retryRegistration)
        if postUpgradeCheck?.isRequired == true, extensionEnabled == true, let hostVersion {
            finderRefreshSuggested = await FinderExtensionRegistration.mayNeedRefresh(expectedVersion: hostVersion)
        }
        if !Task.isCancelled { postUpgradeCheck?.recordLaunch() }
    }

    private func refreshHelper(retryRegistration: Bool) async {
        if retryRegistration || !attemptedRegistration {
            attemptedRegistration = true
            helperError = nil
            do {
                if retryRegistration, helperVersionMismatch, service.status == .enabled {
                    try await service.unregister()
                    try service.register()
                } else if service.status == .notRegistered || service.status == .notFound {
                    try service.register()
                }
            } catch {
                helperError = error.localizedDescription
            }
        }

        helperStatus = service.status
        guard helperStatus == .enabled else {
            helperPing = nil
            return
        }
        do {
            helperPing = try await helper.ping()
            if !helperVersionMismatch { helperError = nil }
        } catch {
            helperPing = nil
            helperError = error.localizedDescription
        }
        helperStatus = service.status
        if helperStatus != .enabled { helperPing = nil }
    }

    func openExtensionSettings() {
        FIFinderSyncController.showExtensionManagementInterface()
    }

    func openHelperSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    // Finder normally relaunches itself. Wait for the old process before opening it explicitly.
    func restartFinder() async throws {
        guard !restartingFinder else { return }
        restartingFinder = true
        defer { restartingFinder = false }

        try await relaunchFinder()
        finderRefreshSuggested = false
    }

    private func relaunchFinder() async throws {
        let workspace = NSWorkspace.shared
        let identifier = "com.apple.finder"
        if let finder = NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first {
            guard finder.terminate() else { throw FinderRestartError.didNotQuit }
            let deadline = ContinuousClock.now + .seconds(5)
            while !finder.isTerminated && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(100))
            }
            guard finder.isTerminated else { throw FinderRestartError.didNotQuit }
        }
        guard NSRunningApplication.runningApplications(withBundleIdentifier: identifier).isEmpty else { return }
        guard let finderURL = workspace.urlForApplication(withBundleIdentifier: identifier) else {
            throw FinderRestartError.notFound
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        _ = try await workspace.openApplication(at: finderURL, configuration: configuration)
    }

    private static func shouldMoveApp(at appURL: URL) -> Bool {
        let app = appURL.resolvingSymlinksInPath().standardizedFileURL
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?
            .resolvingSymlinksInPath().standardizedFileURL
        if let downloads, app.pathComponents.starts(with: downloads.pathComponents) { return true }

        // Gatekeeper may launch an app from a translocated disk image instead of its original path.
        if app.pathComponents.contains("AppTranslocation") { return true }

        guard let volume = try? app.resourceValues(forKeys: [.volumeURLKey]).volume,
              let session = DASessionCreate(kCFAllocatorDefault),
              let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, volume as CFURL),
              let wholeDisk = DADiskCopyWholeDisk(disk),
              let description = DADiskCopyDescription(wholeDisk) as? [String: Any] else { return false }
        return description[kDADiskDescriptionDeviceProtocolKey as String] as? String == "Disk Image"
            || description[kDADiskDescriptionDeviceModelKey as String] as? String == "Disk Image"
    }
}

private enum FinderRestartError: LocalizedError {
    case didNotQuit, notFound

    var errorDescription: String? {
        switch self {
        case .didNotQuit:
            String(localized: "finder.restart.didNotQuit", defaultValue: "Finder did not quit. Finish any file operations and try again.")
        case .notFound:
            String(localized: "finder.restart.notFound", defaultValue: "Rightly could not find Finder to reopen it.")
        }
    }
}
