import AppKit
import RightlyCore

@MainActor
final class HostWorkbenchModel: ObservableObject {
    @Published private(set) var config: RightlyConfig?
    @Published private(set) var configState: ConfigLoadResult.State?
    @Published private(set) var configError: String?

    let diagnostics = HostDiagnostics()
    let store: ConfigStore?

    var canEditConfig: Bool {
        config != nil && !isConfigReadOnly
    }

    var isConfigReadOnly: Bool {
        if case .newerVersion = configState { return true }
        return false
    }

    init() {
        store = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: RightlyConstants.appGroupID)
            .map { ConfigStore(directoryURL: $0) }
    }

    func loadConfiguration() {
        do {
            guard let store else { throw HostConfigError.containerUnavailable }
            let result = try store.load()
            config = result.config
            if result.state != .ready || !isShowingRecovery {
                configState = result.state
            }
            configError = nil
        } catch {
            config = nil
            configError = error.localizedDescription
        }
    }

    func saveConfiguration(_ candidate: RightlyConfig) throws {
        guard let store, let config else { throw HostConfigError.containerUnavailable }
        try writeConfiguration {
            self.config = try store.save(candidate, replacing: config)
        }
    }

    func updateFileTemplates(_ change: FileTemplateChange) throws {
        guard let store, let config else { throw HostConfigError.containerUnavailable }
        do {
            try writeConfiguration {
                self.config = try store.updateFileTemplates(change, replacing: config.fileTemplates)
            }
        } catch FileTemplateError.configurationChanged {
            loadConfiguration()
            throw FileTemplateError.configurationChanged
        }
    }

    @discardableResult
    func editMenuLayout(
        for surface: MenuSurface = .finderWindow,
        _ edit: (inout MenuLayoutEditor) -> Bool
    ) throws -> Bool {
        guard canEditConfig, var candidate = config else { return false }
        var layout = MenuLayoutEditor(candidate[layout: surface])
        guard edit(&layout), layout.nodes != candidate[layout: surface] else { return false }
        candidate[layout: surface] = layout.nodes
        try saveConfiguration(candidate)
        return true
    }

    func setSidebarMenuEnabled(_ enabled: Bool) throws {
        guard canEditConfig, var candidate = config,
              candidate.settings.enableSidebarMenu != enabled else { return }
        candidate.settings.enableSidebarMenu = enabled
        try saveConfiguration(candidate)
    }

    func commitImport(_ review: ConfigImportReview) throws {
        guard let store else { throw HostConfigError.containerUnavailable }
        try writeConfiguration {
            try store.commitImport(review)
            config = review.config
            configState = .ready
        }
    }

    private var isShowingRecovery: Bool {
        if case .recovered = configState { return true }
        return false
    }

    private func writeConfiguration(_ write: () throws -> Void) throws {
        do {
            try write()
        } catch let error as ConfigStoreError {
            switch error {
            case .newerSchemaVersion, .configurationChanged: loadConfiguration()
            default: break
            }
            throw error
        }
    }
}

private enum HostConfigError: LocalizedError {
    case containerUnavailable

    var errorDescription: String? {
        String(localized: "config.containerUnavailable", defaultValue: "Rightly could not access its shared configuration folder.")
    }
}
