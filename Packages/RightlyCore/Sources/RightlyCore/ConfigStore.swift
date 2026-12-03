import Darwin
import Foundation

/// The Host App owns configuration mutations. Finder Extension uses ConfigSnapshotReader.
public struct ConfigStore {
    public let directoryURL: URL
    public var templatesDirectoryURL: URL { directoryURL.appendingPathComponent("Templates", isDirectory: true) }

    private let environment: any SystemEnvironment

    public init(directoryURL: URL, environment: any SystemEnvironment = MacSystemEnvironment()) {
        self.directoryURL = directoryURL
        self.environment = environment
    }

    public func load() throws -> ConfigLoadResult {
        let (result, didWrite) = try withWriteLock {
            if let data = try ConfigFile.read(in: directoryURL) {
                let snapshot = ConfigSnapshotReader.snapshot(from: data)
                switch snapshot.state {
                case let .requiresMigration(version):
                    return (try migrate(data, from: version), true)
                case .corrupted:
                    return (try recover(), true)
                default:
                    return (snapshot, false)
                }
            }
            let config = try makeSeededConfig()
            try write(config)
            return (ConfigLoadResult(config: config, state: .ready), true)
        }
        if didWrite { notifyConfigurationChanged() }
        return result
    }

    public func save(_ config: RightlyConfig) throws {
        try withWriteLock {
            _ = try readCurrentConfig()
            try requireCurrentVersion(config.schemaVersion)
            try validateTemplatePaths(in: config)
            try write(config)
        }
        notifyConfigurationChanged()
    }

    /// Applies only the fields edited from a loaded snapshot. Competing changes to those fields require a reload.
    @discardableResult
    public func save(_ candidate: RightlyConfig, replacing original: RightlyConfig) throws -> RightlyConfig {
        let (merged, didWrite) = try withWriteLock {
            try requireCurrentVersion(candidate.schemaVersion)
            try requireCurrentVersion(original.schemaVersion)
            guard let current = try readCurrentConfig() else { throw ConfigStoreError.configurationChanged }
            var merged = current

            func merge<Value: Equatable>(_ field: WritableKeyPath<RightlyConfig, Value>) throws {
                let previous = original[keyPath: field]
                let next = candidate[keyPath: field]
                guard previous != next else { return }
                let saved = current[keyPath: field]
                guard saved == previous || saved == next else { throw ConfigStoreError.configurationChanged }
                merged[keyPath: field] = next
            }

            try merge(\.menuLayout)
            try merge(\.sidebarMenuLayout)
            try merge(\.settings.monitorNetworkVolumes)
            try merge(\.settings.defaultTerminal)
            try merge(\.settings.enableSidebarMenu)
            try merge(\.fileTemplates)
            guard merged != current else { return (current, false) }
            if merged.fileTemplates != current.fileTemplates { try validateTemplatePaths(in: merged) }
            try write(merged)
            return (merged, true)
        }
        if didWrite { notifyConfigurationChanged() }
        return merged
    }

    /// Returns the on-disk JSON, including the original bytes of any newer schema.
    public func exportJSON() throws -> Data {
        guard let data = try ConfigFile.read(in: directoryURL) else { throw CocoaError(.fileReadNoSuchFile) }
        try ConfigFile.requireUTF8(data)
        _ = try ConfigFile.version(of: data)
        return data
    }

    /// Reads the source once and prepares the bytes for the Host App's confirmation dialog.
    public func prepareImport(from source: URL, disableCustomActions: Bool = true) throws -> ConfigImportReview {
        let original = try Data(contentsOf: source)
        let version = try ConfigFile.version(of: original)
        let config: RightlyConfig
        let json: Data
        if version < RightlyConfig.currentSchemaVersion {
            try ConfigFile.requireUTF8(original)
            config = try ConfigMigration.migrate(original, from: version, environment: environment)
            json = try ConfigFile.encode(config)
        } else {
            try requireCurrentVersion(version)
            config = try ConfigFile.decode(original)
            json = original
        }
        let missing = try config.fileTemplates.filter { try templateFileURL(for: $0.relativePath) == nil }
        return try ConfigImportReview(config: config, json: json, missingFileTemplates: missing,
                                      disableCustomActions: disableCustomActions)
    }

    /// Call after the user confirms the review. Returns the pre-import backup URL, if there was an existing config.
    @discardableResult
    public func commitImport(_ review: ConfigImportReview) throws -> URL? {
        let backup = try withWriteLock {
            let existing = try ConfigFile.read(in: directoryURL)
            if let existing, let version = try? ConfigFile.version(of: existing), version > RightlyConfig.currentSchemaVersion {
                throw ConfigStoreError.newerSchemaVersion(version)
            }
            try validateTemplatePaths(in: review.config)
            let backup = try existing.map { data in
                let url = backupURL(label: "pre-import")
                try data.write(to: url, options: .atomic)
                return url
            }
            try review.json.write(to: ConfigFile.url(in: directoryURL), options: .atomic)
            return backup
        }
        notifyConfigurationChanged()
        return backup
    }

    /// Returns nil for a missing template. Rejects paths with symbolic links and non-regular files.
    public func templateFileURL(for relativePath: String) throws -> URL? {
        try TemplatePath.fileURL(for: relativePath, in: templatesDirectoryURL)
    }

    public func prepareTemplatesDirectory() throws -> URL {
        try withWriteLock {
            try ensureTemplatesDirectory()
            return templatesDirectoryURL
        }
    }

    /// Use after changes limited to template files. ConfigStore posts this automatically after config writes.
    public func notifyConfigurationChanged() {
        environment.postDarwinNotification(RightlyConstants.configDidChangeNotificationName)
    }

    private func requireCurrentVersion(_ version: Int) throws {
        guard version >= 0 else { throw ConfigStoreError.invalidSchemaVersion(version) }
        guard version <= RightlyConfig.currentSchemaVersion else { throw ConfigStoreError.newerSchemaVersion(version) }
        guard version == RightlyConfig.currentSchemaVersion else { throw ConfigStoreError.migrationRequired(version) }
    }

    private func validateTemplatePaths(in config: RightlyConfig) throws {
        for template in config.fileTemplates {
            _ = try templateFileURL(for: template.relativePath)
        }
    }

    private func migrate(_ data: Data, from version: Int) throws -> ConfigLoadResult {
        let config: RightlyConfig
        do {
            config = try ConfigMigration.migrate(data, from: version, environment: environment)
        } catch ConfigStoreError.migrationRequired(let version) {
            throw ConfigStoreError.migrationRequired(version)
        } catch {
            return try recover()
        }
        let backup = directoryURL.appendingPathComponent("config.v\(version).backup.json")
        try data.write(to: backup, options: .atomic)
        try write(config)
        return ConfigLoadResult(config: config, state: .ready)
    }

    private func recover() throws -> ConfigLoadResult {
        let config = try makeSeededConfig()
        let backup = backupURL(label: "corrupted")
        let file = ConfigFile.url(in: directoryURL)
        try FileManager.default.moveItem(at: file, to: backup)
        do {
            try write(config)
        } catch {
            // If the write failed, leave the original in place so a later load can retry recovery.
            try FileManager.default.moveItem(at: backup, to: file)
            throw error
        }
        return ConfigLoadResult(config: config, state: .recovered(backupURL: backup))
    }

    private func backupURL(label: String) -> URL {
        let timestamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        return directoryURL.appendingPathComponent("config.\(label).\(timestamp)-\(UUID().uuidString).json")
    }

    private func makeSeededConfig() throws -> RightlyConfig {
        var config = AppDiscoveryService(environment: environment).makeDefaultConfig()
        config.fileTemplates = [
            .init(id: "plainText", name: "Untitled", extension: "txt", relativePath: "Untitled.txt"),
            .init(id: "markdown", name: "Untitled", extension: "md", relativePath: "Untitled.md"),
        ]
        try ensureTemplatesDirectory()
        for template in config.fileTemplates where try templateFileURL(for: template.relativePath) == nil {
            let url = templatesDirectoryURL.appendingPathComponent(template.relativePath, isDirectory: false)
            try Data().write(to: url, options: .withoutOverwriting)
        }
        return config
    }

    func ensureTemplatesDirectory() throws {
        if try !TemplatePath.hasType(S_IFDIR, at: templatesDirectoryURL, relativePath: "Templates") {
            try FileManager.default.createDirectory(at: templatesDirectoryURL, withIntermediateDirectories: false)
        }
    }

    func readCurrentConfig() throws -> RightlyConfig? {
        guard let data = try ConfigFile.read(in: directoryURL) else { return nil }
        try requireCurrentVersion(ConfigFile.version(of: data))
        return try ConfigFile.decode(data)
    }

    func write(_ config: RightlyConfig) throws {
        try ConfigFile.encode(config).write(to: ConfigFile.url(in: directoryURL), options: .atomic)
    }

    func withWriteLock<T>(_ work: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        // Lock the directory, which keeps its inode when the config file is atomically replaced.
        guard let directory = directoryURL.withUnsafeFileSystemRepresentation({ opendir($0) }) else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        defer { closedir(directory) }
        let descriptor = dirfd(directory)
        while flock(descriptor, LOCK_EX) == -1 {
            let error = errno
            if error != EINTR { throw NSError(domain: NSPOSIXErrorDomain, code: Int(error)) }
        }
        return try work()
    }
}
