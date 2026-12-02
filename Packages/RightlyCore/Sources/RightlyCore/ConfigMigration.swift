import Foundation

enum ConfigMigration {
    private static let steps: [Int: (inout [String: Any]) throws -> Void] = [
        0: addNetworkVolumeSetting,
    ]

    static func migrate(_ data: Data, from version: Int) throws -> RightlyConfig {
        guard var document = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        for sourceVersion in version..<RightlyConfig.currentSchemaVersion {
            guard let step = steps[sourceVersion] else { throw ConfigStoreError.migrationRequired(sourceVersion) }
            try step(&document)
            document["schemaVersion"] = sourceVersion + 1
        }
        return try ConfigFile.decode(JSONSerialization.data(withJSONObject: document))
    }

    // v0 uses the same document structure but predates the network-volume setting.
    private static func addNetworkVolumeSetting(_ document: inout [String: Any]) throws {
        guard var settings = document["settings"] as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        if settings["monitorNetworkVolumes"] == nil {
            settings["monitorNetworkVolumes"] = false
        }
        document["settings"] = settings
    }
}
