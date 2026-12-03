public enum ResolvedMenuTitle: Equatable, Sendable {
    case literal(String)
    case localizationKey(String)

    fileprivate init(_ properties: MenuItemProperties) {
        if let title = properties.customTitle {
            self = .literal(title)
        } else if let key = properties.localizationKey {
            self = .localizationKey(key)
        } else {
            self = .literal(properties.id)
        }
    }

    public func render(localize: (String) -> String) -> String {
        switch self {
        case .literal(let title): title
        case .localizationKey(let key): localize(key)
        }
    }
}

extension MenuNode {
    public var resolvedTitle: ResolvedMenuTitle { ResolvedMenuTitle(properties) }
}

public enum ResolvedMenuNode: Equatable, Sendable {
    case action(title: ResolvedMenuTitle, icon: IconSpec, tag: Int)
    case group(title: ResolvedMenuTitle, icon: IconSpec, children: [ResolvedMenuNode])
    case separator
}

public struct ResolvedActionInvocation: Equatable, Sendable {
    public let menuItemID: String
    public let definition: ActionDefinition
    /// The selection and item metadata captured when the menu was built.
    public let context: SelectionContext
    /// The template metadata captured for a New File choice, including its ID and relative path.
    public let fileTemplate: FileTemplate?
}

public struct ResolvedMenuSnapshot: Equatable, Sendable {
    public let nodes: [ResolvedMenuNode]
    /// Tags identify actionable leaves within this snapshot.
    public let invocationsByTag: [Int: ResolvedActionInvocation]
}

public enum MenuResolutionEngine {
    /// Resolves the layout and its click targets from in-memory inputs.
    public static func resolve(
        config: RightlyConfig,
        context: SelectionContext,
        surface: MenuSurface = .finderWindow
    ) -> ResolvedMenuSnapshot {
        if surface == .sidebar, !config.settings.enableSidebarMenu {
            return ResolvedMenuSnapshot(nodes: [], invocationsByTag: [:])
        }
        let maximumSubmenuDepth = MenuLayoutEditor.maximumSubmenuDepth
        let enabledTemplates = config.fileTemplates.filter(\.isEnabled)
        lazy var templateTitles = FileTemplate.choiceTitles(for: enabledTemplates)
        var invocations: [Int: ResolvedActionInvocation] = [:]

        func action(
            _ properties: MenuItemProperties,
            definition: ActionDefinition,
            title: ResolvedMenuTitle,
            icon: IconSpec,
            template: FileTemplate? = nil
        ) -> ResolvedMenuNode {
            let tag = invocations.count + 1
            invocations[tag] = ResolvedActionInvocation(
                menuItemID: properties.id, definition: definition, context: context, fileTemplate: template
            )
            return .action(title: title, icon: icon, tag: tag)
        }

        func resolveAction(
            _ node: MenuNode, definition: ActionDefinition, depth: Int
        ) -> ResolvedMenuNode? {
            let properties = node.properties
            let title = node.resolvedTitle
            guard definition == .newFile else {
                return action(properties, definition: definition, title: title, icon: properties.icon)
            }
            guard let first = enabledTemplates.first else { return nil }
            if enabledTemplates.count == 1 {
                return action(properties, definition: definition, title: title, icon: properties.icon, template: first)
            }
            guard depth < maximumSubmenuDepth else { return nil }
            let choices = zip(enabledTemplates, templateTitles).map { template, label in
                action(properties, definition: definition, title: .literal(label), icon: .none, template: template)
            }
            return .group(title: title, icon: properties.icon, children: choices)
        }

        func resolveLevel(_ nodes: [MenuNode], depth: Int) -> [ResolvedMenuNode] {
            var resolved: [ResolvedMenuNode] = []
            var pendingSeparator = false

            for node in nodes {
                let properties = node.properties
                guard properties.isEnabled else { continue }
                if surface == .finderWindow {
                    guard properties.selectionContext.matches(context) else { continue }
                }

                let visible: ResolvedMenuNode
                switch node {
                case let .action(_, definition):
                    guard let action = resolveAction(node, definition: definition, depth: depth) else { continue }
                    visible = action
                case let .group(_, children):
                    guard depth < maximumSubmenuDepth else { continue }
                    let visibleChildren = resolveLevel(children, depth: depth + 1)
                    guard !visibleChildren.isEmpty else { continue }
                    visible = .group(title: node.resolvedTitle, icon: properties.icon, children: visibleChildren)
                case .separator:
                    pendingSeparator = !resolved.isEmpty
                    continue
                }

                if pendingSeparator {
                    resolved.append(.separator)
                    pendingSeparator = false
                }
                resolved.append(visible)
            }

            return resolved
        }

        let nodes = resolveLevel(config[layout: surface], depth: 0)
        return ResolvedMenuSnapshot(nodes: nodes, invocationsByTag: invocations)
    }
}
