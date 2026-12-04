import AppKit
import FinderSync
import notify
import os
import RightlyCore

final class FinderSync: FIFinderSync {
    private let menuRenderer = FinderMenu()
    private let refreshQueue = DispatchQueue(label: "com.example.rightly.finder-refresh", qos: .utility)
    private let logger = Logger(subsystem: RightlyConstants.finderExtensionBundleID, category: "FinderSync")
    private let controller = FIFinderSyncController.default()
    private let workspaceNotifications = NSWorkspace.shared.notificationCenter
    private var volumeObservers: [NSObjectProtocol] = []
    private var configNotification: Int32?

    // Only accessed on the refresh queue.
    private var loadedConfig: RightlyConfig?
    // Replaced and used on the Finder callback thread (main).
    private var snapshot: FinderMenuSnapshot?
    private var isLearningPackageExtensions = false

    override init() {
        super.init()
        controller.directoryURLs = [URL(fileURLWithPath: "/", isDirectory: true)]
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            volumeObservers.append(workspaceNotifications.addObserver(forName: name, object: nil, queue: nil) {
                [weak self] _ in
                self?.refreshQueue.async { [weak self] in self?.refreshVolumes() }
            })
        }

        var token: Int32 = 0
        let status = notify_register_dispatch(RightlyConstants.configDidChangeNotificationName, &token, refreshQueue) {
            [weak self] _ in self?.reloadConfig()
        }
        if status == NOTIFY_STATUS_OK {
            configNotification = token
        } else {
            logger.error("Could not subscribe to configuration changes (status \(status))")
        }
        refreshQueue.async { [weak self] in self?.reloadConfig() }
    }

    deinit {
        if let configNotification { notify_cancel(configNotification) }
        for observer in volumeObservers { workspaceNotifications.removeObserver(observer) }
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        guard FinderMenu.supports(menuKind), let snapshot else { return nil }
        let targetedURL = controller.targetedURL()
        if menuKind == .contextualMenuForSidebar {
            guard snapshot.config.settings.enableSidebarMenu else { return nil }
            if let targetedURL, !isLearningPackageExtensions {
                let candidates = snapshot.unclassifiedPackageExtensions(in: [targetedURL])
                if !candidates.isEmpty { learnPackageExtensions(candidates) }
            }
            return menuRenderer.build(menuKind, targetedURL: targetedURL, selectedURLs: [],
                                      snapshot: snapshot, action: #selector(performMenuAction(_:)))
        }
        let selectedURLs = controller.selectedItemURLs() ?? []
        if menuKind == .contextualMenuForItems, !isLearningPackageExtensions {
            let candidates = snapshot.unclassifiedPackageExtensions(in: selectedURLs)
            if !candidates.isEmpty { learnPackageExtensions(candidates) }
        }
        return menuRenderer.build(menuKind, targetedURL: targetedURL,
                                  selectedURLs: selectedURLs, snapshot: snapshot,
                                  action: #selector(performMenuAction(_:)))
    }

    private func learnPackageExtensions(_ candidates: Set<String>) {
        isLearningPackageExtensions = true
        refreshQueue.async { [weak self] in
            let classified = FinderMenuSnapshot.classifyPackageExtensions(candidates)
            DispatchQueue.main.async { [weak self] in
                self?.snapshot?.recordPackageExtensions(classified)
                self?.isLearningPackageExtensions = false
            }
        }
    }

    @objc private func performMenuAction(_ item: NSMenuItem) {
        menuRenderer.perform(tag: item.tag, writeToPasteboard: MacSystemEnvironment().writeToPasteboard,
                             dispatch: sendToHelper)
    }

    private func reloadConfig() {
        let config: RightlyConfig
        if let directory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: RightlyConstants.appGroupID) {
            do {
                config = try ConfigSnapshotReader(directoryURL: directory).load().config
            } catch {
                logger.error("Could not read the shared configuration")
                config = loadedConfig ?? AppDiscoveryService().makeDefaultConfig()
            }
        } else {
            logger.error("Could not open the App Group container")
            config = loadedConfig ?? AppDiscoveryService().makeDefaultConfig()
        }
        let replacement = FinderMenuSnapshot(config: config)
        loadedConfig = config
        let directories = monitoredDirectories(includeNetworkVolumes: config.settings.monitorNetworkVolumes)
        DispatchQueue.main.async { [weak self] in
            self?.snapshot = replacement
            self?.controller.directoryURLs = directories
        }
    }

    private func refreshVolumes() {
        let directories = monitoredDirectories(includeNetworkVolumes: loadedConfig?.settings.monitorNetworkVolumes ?? false)
        DispatchQueue.main.async { [weak self] in self?.controller.directoryURLs = directories }
    }

    private func monitoredDirectories(includeNetworkVolumes: Bool) -> Set<URL> {
        let fileManager = FileManager.default
        // In the sandbox, the process home can be redirected to the extension container.
        let home = fileManager.homeDirectory(forUser: NSUserName()) ?? fileManager.homeDirectoryForCurrentUser
        let library = home.appendingPathComponent("Library", isDirectory: true)
        let mobileDocuments = library.appendingPathComponent("Mobile Documents", isDirectory: true)
        var directories: Set<URL> = [
            URL(fileURLWithPath: "/", isDirectory: true),
            mobileDocuments,
            mobileDocuments.appendingPathComponent("com~apple~CloudDocs", isDirectory: true),
            library.appendingPathComponent("CloudStorage", isDirectory: true),
        ]
        let volumes = fileManager.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeIsLocalKey],
                                                    options: []) ?? []
        directories.formUnion(volumes.filter { url in
            includeNetworkVolumes || (try? url.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal) == true
        })
        return directories
    }

    private func sendToHelper(_ action: FinderMenu.HelperAction) {
        let logger = logger
        Task.detached(priority: .userInitiated) {
            do {
                let request = action.resolvedRequest()
                _ = try await ActionHelperClient().execute(request)
            } catch {
                logger.error("Action Helper transport failed: \(error.localizedDescription, privacy: .private)")
                let message = String(localized: "actionHelper.transportFailure",
                                     defaultValue: "Rightly couldn’t contact the Action Helper. Open Rightly to check its status.",
                                     table: "FinderMenu")
                MacSystemEnvironment(requestNotificationAuthorization: true).postNotification(title: "Rightly", body: message)
            }
        }
    }
}
