import Foundation

enum ConfigMigration {
    private typealias MigrationStep = (inout [String: Any], any SystemEnvironment) throws -> Void

    private static let steps: [Int: MigrationStep] = [
        0: addNetworkVolumeSetting,
        1: addSidebarMenuLayout,
    ]

    static func migrate(
        _ data: Data,
        from version: Int,
        environment: any SystemEnvironment = MacSystemEnvironment()
    ) throws -> RightlyConfig {
        guard var document = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        for sourceVersion in version..<RightlyConfig.currentSchemaVersion {
            guard let step = steps[sourceVersion] else { throw ConfigStoreError.migrationRequired(sourceVersion) }
            try step(&document, environment)
            document["schemaVersion"] = sourceVersion + 1
        }
        return try ConfigFile.decode(JSONSerialization.data(withJSONObject: document))
    }

    // v0 uses the same document structure but predates the network-volume setting.
    private static func addNetworkVolumeSetting(_ document: inout [String: Any], _: any SystemEnvironment) throws {
        guard var settings = document["settings"] as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        if settings["monitorNetworkVolumes"] == nil {
            settings["monitorNetworkVolumes"] = false
        }
        document["settings"] = settings
    }

    // v1 predates the dedicated Finder sidebar menu layout and its master toggle.
    private static func addSidebarMenuLayout(_ document: inout [String: Any], environment: any SystemEnvironment) throws {
        guard var settings = document["settings"] as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        if settings["enableSidebarMenu"] == nil {
            settings["enableSidebarMenu"] = true
        }
        document["settings"] = settings

        if document["sidebarMenuLayout"] == nil {
            let terminal: AppReference
            if let rawTerminal = settings["defaultTerminal"] {
                guard let terminalObject = rawTerminal as? [String: Any],
                      JSONSerialization.isValidJSONObject(terminalObject) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                let terminalData = try JSONSerialization.data(withJSONObject: terminalObject)
                terminal = try JSONDecoder().decode(AppReference.self, from: terminalData)
            } else {
                terminal = .terminal
            }
            let sidebarLayout = AppDiscoveryService(environment: environment).makeDefaultSidebarMenuLayout(terminal: terminal)
            let layoutData = try JSONEncoder().encode(sidebarLayout)
            document["sidebarMenuLayout"] = try JSONSerialization.jsonObject(with: layoutData)
        }
    }
}
