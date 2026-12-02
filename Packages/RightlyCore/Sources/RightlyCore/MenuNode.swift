import Foundation

public enum IconSpec: Codable, Equatable, Sendable {
    case none
    case sfSymbol(String)
    case appIcon(AppReference)
}

public enum ActionOutputMode: String, Codable, CaseIterable, Sendable {
    case silent
    case notify
    case clipboard
}

public enum ActionDefinition: Codable, Equatable, Sendable {
    case newFile
    case copyPath(shellEscape: Bool = false)
    case copyFilename
    case openInTerminal(app: AppReference)
    case openWithApp(app: AppReference)
    case shellScript(
        interpreter: String = "/bin/zsh", script: String, useLoginShell: Bool = false,
        timeoutSeconds: Int? = 30, outputMode: ActionOutputMode = .silent
    )
    case appleScript(script: String, timeoutSeconds: Int? = 30, outputMode: ActionOutputMode = .silent)

    public var isCustomAction: Bool {
        switch self {
        case .shellScript, .appleScript: return true
        default: return false
        }
    }
}

public struct SelectionContextRule: Codable, Equatable, Sendable {
    public enum TargetKind: String, Codable, CaseIterable, Sendable {
        case background
        case file
        case folder
    }

    public enum SelectionCount: String, Codable, CaseIterable, Sendable {
        case any
        case single
        case multiple
    }

    public var targetKinds: [TargetKind]
    /// Applies only when Finder items are selected.
    public var selectionCount: SelectionCount
    public var fileExtensions: [String]

    public init(
        targetKinds: [TargetKind] = TargetKind.allCases,
        selectionCount: SelectionCount = .any,
        fileExtensions: [String] = []
    ) {
        self.targetKinds = targetKinds
        self.selectionCount = selectionCount
        self.fileExtensions = fileExtensions
    }
}

public struct MenuItemProperties: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public var localizationKey: String?
    public var customTitle: String?
    public var icon: IconSpec
    public var isEnabled: Bool
    public var selectionContext: SelectionContextRule

    public init(
        id: String = UUID().uuidString,
        localizationKey: String? = nil,
        customTitle: String? = nil,
        icon: IconSpec = .none,
        isEnabled: Bool = true,
        selectionContext: SelectionContextRule = .init()
    ) {
        self.id = id
        self.localizationKey = localizationKey
        self.customTitle = customTitle
        self.icon = icon
        self.isEnabled = isEnabled
        self.selectionContext = selectionContext
    }
}

public enum MenuNode: Codable, Equatable, Identifiable, Sendable {
    case action(MenuItemProperties, definition: ActionDefinition)
    case group(MenuItemProperties, children: [MenuNode])
    case separator(MenuItemProperties)

    public var properties: MenuItemProperties {
        get {
            switch self {
            case let .action(properties, _), let .group(properties, _), let .separator(properties): return properties
            }
        }
        set {
            switch self {
            case let .action(_, definition): self = .action(newValue, definition: definition)
            case let .group(_, children): self = .group(newValue, children: children)
            case .separator: self = .separator(newValue)
            }
        }
    }

    public var id: String { properties.id }
    public var localizationKey: String? { properties.localizationKey }
    public var customTitle: String? { properties.customTitle }
    public var icon: IconSpec { properties.icon }
    public var isEnabled: Bool { properties.isEnabled }
    public var selectionContext: SelectionContextRule { properties.selectionContext }

    private enum CodingKeys: String, CodingKey { case kind, definition, children }
    private enum Kind: String, Codable { case action, group, separator }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let properties = try MenuItemProperties(from: decoder)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .action:
            self = .action(properties, definition: try container.decode(ActionDefinition.self, forKey: .definition))
        case .group:
            self = .group(properties, children: try container.decode([MenuNode].self, forKey: .children))
        case .separator:
            self = .separator(properties)
        }
    }

    public func encode(to encoder: Encoder) throws {
        try properties.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .action(_, definition):
            try container.encode(Kind.action, forKey: .kind)
            try container.encode(definition, forKey: .definition)
        case let .group(_, children):
            try container.encode(Kind.group, forKey: .kind)
            try container.encode(children, forKey: .children)
        case .separator:
            try container.encode(Kind.separator, forKey: .kind)
        }
    }
}
