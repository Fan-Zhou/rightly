import Foundation

public struct ConfigLoadResult: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case ready
        case missing
        case requiresMigration(version: Int)
        case newerVersion(version: Int)
        case corrupted
        case recovered(backupURL: URL)
    }

    public let config: RightlyConfig
    public let state: State
}

public enum ConfigStoreError: LocalizedError, Equatable {
    case invalidJSONEncoding
    case invalidSchemaVersion(Int)
    case newerSchemaVersion(Int)
    case migrationRequired(Int)
    case invalidTemplatePath(String)
    case configurationChanged

    public var errorDescription: String? {
        switch self {
        case .invalidJSONEncoding:
            String(localized: "The configuration file is not valid JSON.", bundle: .module)
        case let .invalidSchemaVersion(version):
            String(localized: "The configuration has an invalid schema version (\(version)).", bundle: .module)
        case let .newerSchemaVersion(version):
            String(localized: "Update Rightly to use configuration schema version \(version).", bundle: .module)
        case let .migrationRequired(version):
            String(localized: "Rightly could not migrate configuration schema version \(version).", bundle: .module)
        case let .invalidTemplatePath(path):
            String(localized: "Invalid template path: \(path)", bundle: .module)
        case .configurationChanged:
            String(localized: "The configuration changed in another window. Review the latest settings and try again.", bundle: .module)
        }
    }
}

/// Reads only config.json. Load on a background queue at Finder Extension startup and on change notifications.
public struct ConfigSnapshotReader: Sendable {
    private let directoryURL: URL

    public init(directoryURL: URL) {
        self.directoryURL = directoryURL
    }

    public func load() throws -> ConfigLoadResult {
        guard let data = try ConfigFile.read(in: directoryURL) else {
            return Self.fallback(state: .missing)
        }
        return Self.snapshot(from: data)
    }

    static func snapshot(from data: Data) -> ConfigLoadResult {
        do {
            let version = try ConfigFile.version(of: data)
            if version > RightlyConfig.currentSchemaVersion {
                return Self.fallback(state: .newerVersion(version: version))
            }
            if version < RightlyConfig.currentSchemaVersion {
                return Self.fallback(state: .requiresMigration(version: version))
            }
            return ConfigLoadResult(config: try ConfigFile.decode(data), state: .ready)
        } catch {
            return Self.fallback(state: .corrupted)
        }
    }

    private static func fallback(state: ConfigLoadResult.State) -> ConfigLoadResult {
        ConfigLoadResult(config: AppDiscoveryService.defaultConfig(), state: state)
    }
}

enum ConfigFile {
    private struct Header: Decodable { let schemaVersion: Int }

    static func url(in directory: URL) -> URL {
        directory.appendingPathComponent("config.json", isDirectory: false)
    }

    static func read(in directory: URL) throws -> Data? {
        do {
            return try Data(contentsOf: url(in: directory))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        }
    }

    static func version(of data: Data) throws -> Int {
        let version = try JSONDecoder().decode(Header.self, from: data).schemaVersion
        guard version >= 0 else { throw ConfigStoreError.invalidSchemaVersion(version) }
        return version
    }

    static func decode(_ data: Data) throws -> RightlyConfig {
        try requireUTF8(data)
        let config = try JSONDecoder().decode(RightlyConfig.self, from: data)
        for template in config.fileTemplates {
            _ = try TemplatePath.components(of: template.relativePath)
        }
        return config
    }

    static func requireUTF8(_ data: Data) throws {
        // JSONDecoder also accepts UTF-16 and UTF-32. Literal NUL bytes cannot occur in valid UTF-8 JSON.
        guard !data.contains(0), String(data: data, encoding: .utf8) != nil else {
            throw ConfigStoreError.invalidJSONEncoding
        }
    }

    static func encode(_ config: RightlyConfig) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(config)
    }
}
