import Foundation

public struct AppDiscoveryService {
    static let cmuxBundleIdentifier = "com.cmuxterm.app"
    private static let terminalIdentifiers = [
        "com.mitchellh.ghostty", cmuxBundleIdentifier, "dev.warp.Warp-Stable", AppReference.terminal.bundleIdentifier,
    ]

    private static let editorCandidates: [(key: String, bundleIdentifiers: [String])] = [
        ("openIDEA", ["ai.l0ng.openidea"]),
        ("vscode", ["com.microsoft.VSCode"]),
        ("sublimeText", ["com.sublimetext.4", "com.sublimetext.3"]),
        ("xcode", ["com.apple.dt.Xcode"]),
        ("intellijIDEA", ["com.jetbrains.intellij", "com.jetbrains.intellij.ce"]),
        ("webStorm", ["com.jetbrains.WebStorm"]),
        ("pyCharm", ["com.jetbrains.pycharm", "com.jetbrains.pycharm.ce"]),
        ("goLand", ["com.jetbrains.goland"]),
    ]

    private let environment: any SystemEnvironment

    public init(environment: any SystemEnvironment = MacSystemEnvironment()) {
        self.environment = environment
    }

    public func discoverTerminals() -> [AppReference] {
        Self.terminalIdentifiers.compactMap(installedApp)
    }

    public func officialTerminals() -> [AppReference] {
        Self.terminalIdentifiers.map { installedApp($0) ?? AppReference(bundleIdentifier: $0) }
    }

    public func discoverEditors() -> [AppReference] {
        Self.editorCandidates.compactMap { firstInstalledApp(in: $0.bundleIdentifiers) }
    }

    public static func editorLocalizationKey(for app: AppReference) -> String? {
        editorCandidates.first { $0.bundleIdentifiers.contains(app.bundleIdentifier) }.map { "menu.\($0.key)" }
    }

    public func applicationURL(for app: AppReference) -> URL? {
        if let url = environment.urlForApplication(bundleIdentifier: app.bundleIdentifier) { return url }
        guard let path = app.lastKnownPath, path.hasPrefix("/"), !path.utf8.contains(0) else { return nil }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        guard url.pathExtension.lowercased() == "app",
              (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return nil }
        return url
    }

    public func makeDefaultConfig() -> RightlyConfig {
        let terminal = firstInstalledApp(in: Self.terminalIdentifiers) ?? .terminal
        let editors = discoveredEditorEntries()
        let windowEditors = editors.map { Self.action($0.key, .openWithApp(app: $0.app), icon: .appIcon($0.app)) }
        let sidebarEditors = editors.map {
            Self.action($0.key, id: "sidebar.\($0.key)", .openWithApp(app: $0.app), icon: .appIcon($0.app))
        }
        return Self.defaultConfig(terminal: terminal, editors: windowEditors, sidebarEditors: sidebarEditors)
    }

    func makeDefaultSidebarMenuLayout(terminal: AppReference) -> [MenuNode] {
        let sidebarEditors = discoveredEditorEntries().map {
            Self.action($0.key, id: "sidebar.\($0.key)", .openWithApp(app: $0.app), icon: .appIcon($0.app))
        }
        return Self.defaultSidebarMenuLayout(terminal: terminal, editors: sidebarEditors)
    }

    static func defaultConfig(
        terminal: AppReference = .terminal,
        editors: [MenuNode] = [],
        sidebarEditors: [MenuNode]? = nil
    ) -> RightlyConfig {
        var layout = [
            action("newFile", .newFile, icon: .sfSymbol("doc.badge.plus"),
                   context: .init(targetKinds: [.background, .file], selectionCount: .single)),
            action("openInTerminal", .openInTerminal(app: terminal), icon: .appIcon(terminal),
                   context: .init(selectionCount: .single)),
        ]
        if editors.count == 1 {
            layout.append(contentsOf: editors)
        } else if !editors.isEmpty {
            layout.append(.group(.init(id: "openInEditor", localizationKey: "menu.openInEditor"), children: editors))
        }
        layout.append(action("copyPath", .copyPath(), icon: .sfSymbol("link")))
        layout.append(action("copyFilename", .copyFilename, icon: .sfSymbol("textformat"),
                             context: .init(targetKinds: [.file, .folder])))
        let resolvedSidebarEditors = sidebarEditors ?? editors.map(Self.withSidebarPrefix)
        let sidebarLayout = defaultSidebarMenuLayout(terminal: terminal, editors: resolvedSidebarEditors)
        return RightlyConfig(
            settings: .init(defaultTerminal: terminal),
            menuLayout: layout,
            sidebarMenuLayout: sidebarLayout
        )
    }

    static func defaultSidebarMenuLayout(terminal: AppReference = .terminal, editors: [MenuNode] = []) -> [MenuNode] {
        var layout = [
            action("openInTerminal", id: "sidebar.openInTerminal", .openInTerminal(app: terminal), icon: .appIcon(terminal)),
        ]
        if editors.count == 1 {
            layout.append(contentsOf: editors)
        } else if !editors.isEmpty {
            layout.append(.group(.init(id: "sidebar.openInEditor", localizationKey: "menu.openInEditor"), children: editors))
        }
        layout.append(action("copyPath", id: "sidebar.copyPath", .copyPath(), icon: .sfSymbol("link")))
        return layout
    }

    private func discoveredEditorEntries() -> [(key: String, app: AppReference)] {
        Array(Self.editorCandidates.lazy.compactMap { candidate -> (key: String, app: AppReference)? in
            guard let app = firstInstalledApp(in: candidate.bundleIdentifiers) else { return nil }
            return (candidate.key, app)
        }.prefix(3))
    }

    private static func withSidebarPrefix(_ node: MenuNode) -> MenuNode {
        func prefixed(_ properties: MenuItemProperties) -> MenuItemProperties {
            let id = properties.id.hasPrefix("sidebar.") ? properties.id : "sidebar.\(properties.id)"
            return .init(
                id: id,
                localizationKey: properties.localizationKey,
                customTitle: properties.customTitle,
                icon: properties.icon,
                isEnabled: properties.isEnabled,
                selectionContext: properties.selectionContext
            )
        }
        switch node {
        case let .action(properties, definition):
            return .action(prefixed(properties), definition: definition)
        case let .group(properties, children):
            return .group(prefixed(properties), children: children.map(withSidebarPrefix))
        case let .separator(properties):
            return .separator(prefixed(properties))
        }
    }

    private func firstInstalledApp(in identifiers: [String]) -> AppReference? {
        identifiers.lazy.compactMap(installedApp).first
    }

    private func installedApp(_ bundleIdentifier: String) -> AppReference? {
        guard let url = environment.urlForApplication(bundleIdentifier: bundleIdentifier) else { return nil }
        return AppReference(bundleIdentifier: bundleIdentifier, lastKnownPath: url.path)
    }

    private static func action(
        _ key: String, id: String? = nil, _ definition: ActionDefinition, icon: IconSpec, context: SelectionContextRule = .init()
    ) -> MenuNode {
        .action(.init(id: id ?? key, localizationKey: "menu.\(key)", icon: icon, selectionContext: context),
                definition: definition)
    }
}
