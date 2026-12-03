import Foundation

public enum MenuSurface: String, Codable, CaseIterable, Sendable {
    case finderWindow
    case sidebar
}

public struct RightlyConfig: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 2

    public var schemaVersion: Int
    public var settings: RightlySettings
    public var menuLayout: [MenuNode]
    public var sidebarMenuLayout: [MenuNode]
    public var fileTemplates: [FileTemplate]

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        settings: RightlySettings = .init(),
        menuLayout: [MenuNode] = [],
        sidebarMenuLayout: [MenuNode] = [],
        fileTemplates: [FileTemplate] = []
    ) {
        self.schemaVersion = schemaVersion
        self.settings = settings
        self.menuLayout = menuLayout
        self.sidebarMenuLayout = sidebarMenuLayout
        self.fileTemplates = fileTemplates
    }
}

public extension RightlyConfig {
    subscript(layout surface: MenuSurface) -> [MenuNode] {
        get { surface == .finderWindow ? menuLayout : sidebarMenuLayout }
        set {
            switch surface {
            case .finderWindow: menuLayout = newValue
            case .sidebar: sidebarMenuLayout = newValue
            }
        }
    }
}

public struct RightlySettings: Codable, Equatable, Sendable {
    public var monitorNetworkVolumes: Bool
    public var defaultTerminal: AppReference
    public var enableSidebarMenu: Bool

    public init(
        monitorNetworkVolumes: Bool = false,
        defaultTerminal: AppReference = .terminal,
        enableSidebarMenu: Bool = true
    ) {
        self.monitorNetworkVolumes = monitorNetworkVolumes
        self.defaultTerminal = defaultTerminal
        self.enableSidebarMenu = enableSidebarMenu
    }
}

public struct AppReference: Codable, Equatable, Hashable, Sendable {
    public static let terminal = AppReference(bundleIdentifier: "com.apple.Terminal")

    public var bundleIdentifier: String
    public var lastKnownPath: String?

    public init(bundleIdentifier: String, lastKnownPath: String? = nil) {
        self.bundleIdentifier = bundleIdentifier
        self.lastKnownPath = lastKnownPath
    }
}

public struct FileTemplate: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public var name: String
    public var `extension`: String
    public var relativePath: String
    public var isEnabled: Bool
    public var defaultFilename: String?

    public var filename: String {
        defaultFilename ?? (`extension`.isEmpty ? name : "\(name).\(`extension`)")
    }

    /// Keeps user display names and adds the output filename when names collide.
    public static func choiceTitles(for templates: [Self]) -> [String] {
        let names = Dictionary(grouping: templates, by: \.name)
        return templates.map { template in
            guard (names[template.name]?.count ?? 0) > 1 else { return template.name }
            let filename = template.filename
            if filename == template.name || filename == "\(template.name).\(template.extension)" { return filename }
            return "\(template.name) (\(filename))"
        }
    }

    public init(
        id: String = UUID().uuidString, name: String, extension: String, relativePath: String,
        isEnabled: Bool = true, defaultFilename: String? = nil
    ) {
        self.id = id
        self.name = name
        self.extension = `extension`
        self.relativePath = relativePath
        self.isEnabled = isEnabled
        self.defaultFilename = defaultFilename
    }
}
