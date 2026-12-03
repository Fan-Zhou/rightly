import Foundation

/// A dry run of a replace-import. Commit writes this value's exact `json` bytes.
public struct ConfigImportReview: Sendable {
    public struct CustomAction: Equatable, Sendable {
        public let id: String
        public let name: String
        public let definition: ActionDefinition
        public let surface: MenuSurface

        public init(id: String, name: String, definition: ActionDefinition, surface: MenuSurface = .finderWindow) {
            self.id = id
            self.name = name
            self.definition = definition
            self.surface = surface
        }
    }

    public let config: RightlyConfig
    public let json: Data
    public let customActions: [CustomAction]
    public let missingFileTemplates: [FileTemplate]
    public let disableCustomActions: Bool

    private let sourceConfig: RightlyConfig
    private let sourceJSON: Data

    init(
        config: RightlyConfig, json: Data, missingFileTemplates: [FileTemplate], disableCustomActions: Bool
    ) throws {
        sourceConfig = config
        sourceJSON = json
        self.missingFileTemplates = missingFileTemplates
        self.disableCustomActions = disableCustomActions
        customActions = config.menuLayout.flatMap { Self.actions(in: $0, surface: .finderWindow) }
            + config.sidebarMenuLayout.flatMap { Self.actions(in: $0, surface: .sidebar) }

        var candidate = config
        if disableCustomActions {
            candidate.menuLayout = config.menuLayout.map(Self.disablingActions(in:))
            candidate.sidebarMenuLayout = config.sidebarMenuLayout.map(Self.disablingActions(in:))
        }
        self.config = candidate
        self.json = candidate == config ? json : try ConfigFile.encode(candidate)
    }

    /// Applies the review dialog's checkbox to the captured source, even if its file has changed.
    public func withCustomActionsDisabled(_ disabled: Bool) throws -> ConfigImportReview {
        guard disabled != disableCustomActions else { return self }
        return try ConfigImportReview(
            config: sourceConfig, json: sourceJSON, missingFileTemplates: missingFileTemplates, disableCustomActions: disabled
        )
    }

    private static func actions(in node: MenuNode, surface: MenuSurface) -> [CustomAction] {
        switch node {
        case let .action(properties, definition) where definition.isCustomAction:
            return [.init(id: properties.id, name: properties.customTitle ?? properties.localizationKey ?? properties.id,
                          definition: definition, surface: surface)]
        case let .group(_, children):
            return children.flatMap { actions(in: $0, surface: surface) }
        default:
            return []
        }
    }

    private static func disablingActions(in node: MenuNode) -> MenuNode {
        switch node {
        case let .action(properties, definition) where definition.isCustomAction:
            var disabled = properties
            disabled.isEnabled = false
            return .action(disabled, definition: definition)
        case let .group(properties, children):
            return .group(properties, children: children.map(disablingActions(in:)))
        default:
            return node
        }
    }
}
