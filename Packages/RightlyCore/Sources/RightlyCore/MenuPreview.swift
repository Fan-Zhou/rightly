import Foundation

public enum MenuPreviewScenario: String, CaseIterable, Identifiable, Equatable, Sendable {
    case background
    case singleFile
    case multipleFiles
    case singleFolder
    case multipleFolders
    case mixedSelection

    public var id: String { rawValue }

    public var supportsFileExtension: Bool {
        self == .singleFile || self == .multipleFiles
    }

    public func selectionContext(fileExtension: String = "") -> SelectionContext {
        let container = URL(fileURLWithPath: "/Preview", isDirectory: true)
        let trimmed = fileExtension.trimmingCharacters(in: .whitespacesAndNewlines)
        let ext = trimmed.isEmpty ? "" : SelectionContextRule.normalizeFileExtension(trimmed)
        let suffix = ext.isEmpty ? "" : ".\(ext)"

        func file(_ name: String, ext: String = "") -> SelectionContext.SelectedItem {
            SelectionContext.SelectedItem(
                url: container.appendingPathComponent(name),
                isDirectory: false,
                isPackage: false,
                fileExtension: ext
            )
        }

        func folder(_ name: String) -> SelectionContext.SelectedItem {
            SelectionContext.SelectedItem(
                url: container.appendingPathComponent(name, isDirectory: true),
                isDirectory: true,
                isPackage: false,
                fileExtension: ""
            )
        }

        switch self {
        case .background:
            return SelectionContext(containerURL: container)
        case .singleFile:
            return SelectionContext(containerURL: container, selectedItems: [file("Document\(suffix)", ext: ext)])
        case .multipleFiles:
            return SelectionContext(
                containerURL: container,
                selectedItems: [file("Document-1\(suffix)", ext: ext), file("Document-2\(suffix)", ext: ext)]
            )
        case .singleFolder:
            return SelectionContext(containerURL: container, selectedItems: [folder("Folder")])
        case .multipleFolders:
            return SelectionContext(containerURL: container, selectedItems: [folder("Folder-1"), folder("Folder-2")])
        case .mixedSelection:
            return SelectionContext(containerURL: container, selectedItems: [file("Document"), folder("Folder")])
        }
    }
}

extension SelectionContext {
    public static func sidebarPreview() -> SelectionContext {
        let folder = URL(fileURLWithPath: "/Preview/Projects", isDirectory: true)
        return SelectionContext(
            containerURL: folder,
            selectedItems: [.init(url: folder, isDirectory: true, isPackage: false, fileExtension: "")]
        )
    }
}

public enum SelectionContextMismatch: Equatable, Sendable {
    case targetKind
    case selectionCount
    case fileExtension
}

public enum HiddenMenuItemReason: Equatable, Sendable {
    case sidebarMenuDisabled
    case disabled
    case selectionContextMismatch(SelectionContextMismatch)
    case noEnabledFileTemplates
    case submenuDepthExceeded
    case emptyGroup
}

public struct HiddenMenuItem: Equatable, Identifiable, Sendable {
    public let menuItemID: String
    public let title: ResolvedMenuTitle
    public let groupPath: [ResolvedMenuTitle]
    public let reason: HiddenMenuItemReason

    public var id: String { menuItemID }

    public init(
        menuItemID: String,
        title: ResolvedMenuTitle,
        groupPath: [ResolvedMenuTitle] = [],
        reason: HiddenMenuItemReason
    ) {
        self.menuItemID = menuItemID
        self.title = title
        self.groupPath = groupPath
        self.reason = reason
    }
}

public struct MenuPreviewResult: Equatable, Sendable {
    public let snapshot: ResolvedMenuSnapshot
    public let hiddenItems: [HiddenMenuItem]
}

extension MenuResolutionEngine {
    public static func preview(
        config: RightlyConfig,
        context: SelectionContext,
        surface: MenuSurface = .finderWindow
    ) -> MenuPreviewResult {
        let snapshot = resolve(config: config, context: context, surface: surface)
        var hidden: [HiddenMenuItem] = []

        if surface == .sidebar, !config.settings.enableSidebarMenu {
            for node in config[layout: .sidebar] {
                if case .separator = node { continue }
                hidden.append(HiddenMenuItem(menuItemID: node.id, title: node.resolvedTitle, reason: .sidebarMenuDisabled))
            }
            return MenuPreviewResult(snapshot: snapshot, hiddenItems: hidden)
        }

        let maximumSubmenuDepth = MenuLayoutEditor.maximumSubmenuDepth
        let enabledTemplateCount = config.fileTemplates.lazy.filter(\.isEnabled).count

        @discardableResult
        func inspect(_ nodes: [MenuNode], depth: Int, groupPath: [ResolvedMenuTitle]) -> Bool {
            var hasVisibleNode = false

            for node in nodes {
                if case .separator = node { continue }
                let properties = node.properties

                guard properties.isEnabled else {
                    hidden.append(HiddenMenuItem(
                        menuItemID: properties.id, title: node.resolvedTitle, groupPath: groupPath, reason: .disabled
                    ))
                    continue
                }

                if surface == .finderWindow, let mismatch = properties.selectionContext.mismatch(for: context) {
                    hidden.append(HiddenMenuItem(
                        menuItemID: properties.id,
                        title: node.resolvedTitle,
                        groupPath: groupPath,
                        reason: .selectionContextMismatch(mismatch)
                    ))
                    continue
                }

                switch node {
                case let .action(_, definition):
                    if definition == .newFile {
                        if enabledTemplateCount == 0 {
                            hidden.append(HiddenMenuItem(
                                menuItemID: properties.id,
                                title: node.resolvedTitle,
                                groupPath: groupPath,
                                reason: .noEnabledFileTemplates
                            ))
                            continue
                        }
                        if enabledTemplateCount > 1 && depth >= maximumSubmenuDepth {
                            hidden.append(HiddenMenuItem(
                                menuItemID: properties.id,
                                title: node.resolvedTitle,
                                groupPath: groupPath,
                                reason: .submenuDepthExceeded
                            ))
                            continue
                        }
                    }
                    hasVisibleNode = true

                case let .group(_, children):
                    guard depth < maximumSubmenuDepth else {
                        hidden.append(HiddenMenuItem(
                            menuItemID: properties.id,
                            title: node.resolvedTitle,
                            groupPath: groupPath,
                            reason: .submenuDepthExceeded
                        ))
                        continue
                    }
                    let childVisible = inspect(children, depth: depth + 1, groupPath: groupPath + [node.resolvedTitle])
                    if childVisible {
                        hasVisibleNode = true
                    } else {
                        hidden.append(HiddenMenuItem(
                            menuItemID: properties.id,
                            title: node.resolvedTitle,
                            groupPath: groupPath,
                            reason: .emptyGroup
                        ))
                    }

                case .separator:
                    break
                }
            }

            return hasVisibleNode
        }

        inspect(config[layout: surface], depth: 0, groupPath: [])
        return MenuPreviewResult(snapshot: snapshot, hiddenItems: hidden)
    }
}
