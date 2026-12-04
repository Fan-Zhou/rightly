import AppKit
import FinderSync
import RightlyCore

/// Builds a native menu and retains only the click targets for the most recent menu.
final class FinderMenu {
    enum HelperAction: Sendable {
        case ready(ActionExecutionRequest)
        case sidebarDirectory(ActionExecutionRequest, parent: URL)

        /// May access the type database or filesystem. Resolve off the Finder callback thread.
        func resolvedRequest(isPackage: (URL) -> Bool = { url in
            if FinderMenuSnapshot.isDeclaredPackageExtension(url.pathExtension) { return true }
            return (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) == true
        }) -> ActionExecutionRequest {
            switch self {
            case .ready(let request):
                return request
            case .sidebarDirectory(let request, let parent):
                guard isPackage(request.containerURL) else { return request }
                return .init(action: request.action, containerURL: parent, selectedURLs: request.selectedURLs,
                             selectedItemMetadata: [.init(isDirectory: true, isPackage: true)],
                             templateRelativePath: request.templateRelativePath, templateFilename: request.templateFilename)
            }
        }
    }

    private struct PendingInvocation {
        let invocation: ResolvedActionInvocation
        let isSidebarTarget: Bool
    }

    private var lastTag = 0
    private var invocations: [Int: PendingInvocation] = [:]

    static func supports(_ kind: FIMenuKind) -> Bool {
        kind == .contextualMenuForItems
            || kind == .contextualMenuForContainer
            || kind == .contextualMenuForSidebar
    }

    func build(
        _ kind: FIMenuKind, targetedURL: URL?, selectedURLs: [URL], snapshot: FinderMenuSnapshot, action: Selector
    ) -> NSMenu? {
        guard Self.supports(kind) else { return nil }
        invocations.removeAll(keepingCapacity: true)
        guard let context = selectionContext(kind, targetedURL: targetedURL, selectedURLs: selectedURLs,
                                             snapshot: snapshot) else { return nil }
        let surface: MenuSurface = kind == .contextualMenuForSidebar ? .sidebar : .finderWindow
        let resolved = MenuResolutionEngine.resolve(config: snapshot.config, context: context, surface: surface)
        guard !resolved.nodes.isEmpty,
              resolved.invocationsByTag.count <= Int(Int32.max) - lastTag else { return nil }

        // The resolver starts tags at 1 each time. Never reuse a tag across Finder menus.
        let tagOffset = lastTag
        lastTag += resolved.invocationsByTag.count
        for (tag, invocation) in resolved.invocationsByTag {
            invocations[tagOffset + tag] = PendingInvocation(
                invocation: invocation,
                isSidebarTarget: kind == .contextualMenuForSidebar
            )
        }
        return render(resolved.nodes, title: "", snapshot: snapshot, tagOffset: tagOffset, action: action)
    }

    func perform(tag: Int, writeToPasteboard: (String) -> Void, dispatch: (HelperAction) -> Void) {
        guard let pending = invocations[tag] else { return }
        let invocation = pending.invocation
        let container = invocation.context.containerURL
        let items = invocation.context.selectedItems
        let urls = items.map(\.url)

        switch invocation.definition {
        case .copyPath(let shellEscape):
            writeToPasteboard(ActionExecutor.copyPathText(containerURL: container, selectedURLs: urls,
                                                           shellEscape: shellEscape))
        case .copyFilename:
            writeToPasteboard(ActionExecutor.copyFilenameText(selectedURLs: urls))
        case .newFile, .openInTerminal, .openWithApp, .shellScript, .appleScript:
            let metadata = items.map {
                ActionSelectionMetadata(isDirectory: $0.isDirectory, isPackage: $0.isPackage)
            }
            let request = ActionExecutionRequest(
                action: invocation.definition, containerURL: container, selectedURLs: urls,
                selectedItemMetadata: metadata, templateRelativePath: invocation.fileTemplate?.relativePath,
                templateFilename: invocation.fileTemplate?.filename
            )
            if case .openWithApp = invocation.definition {
                // Opening in an app uses the selected URL regardless of its type.
                dispatch(.ready(request))
                return
            }
            if pending.isSidebarTarget,
               let target = items.first, target.isDirectory, !target.isPackage,
               let parent = parentURL(target.url) {
                dispatch(.sidebarDirectory(request, parent: parent))
            } else {
                dispatch(.ready(request))
            }
        }
    }

    private func selectionContext(
        _ kind: FIMenuKind, targetedURL: URL?, selectedURLs: [URL], snapshot: FinderMenuSnapshot
    ) -> SelectionContext? {
        if kind == .contextualMenuForSidebar {
            guard let target = targetedURL, target.isFileURL else { return nil }
            let fileExtension = target.pathExtension
            let isDirectory = target.hasDirectoryPath
            let isPackage = isDirectory && snapshot.isPackage(fileExtension: fileExtension)
            let item = SelectionContext.SelectedItem(
                url: target, isDirectory: isDirectory, isPackage: isPackage, fileExtension: fileExtension
            )
            if isDirectory && !isPackage {
                return .init(containerURL: target, selectedItems: [item])
            }
            guard let container = parentURL(target) else { return nil }
            return .init(containerURL: container, selectedItems: [item])
        }

        let selected = selectedURLs.filter(\.isFileURL)
        let target = targetedURL.flatMap { $0.isFileURL ? $0 : nil }
        if kind == .contextualMenuForContainer {
            // Finder can still report a selection when the user right-clicks the background.
            guard let container = target ?? selected.first.flatMap(parentURL) else { return nil }
            return .init(containerURL: container)
        }

        guard let first = selected.first else { return nil }
        let container: URL?
        if let target, target.hasDirectoryPath, !selected.contains(target) {
            container = target
        } else {
            container = parentURL(target ?? first)
        }
        guard let container else { return nil }
        let items = selected.map { url in
            let fileExtension = url.pathExtension
            let isDirectory = url.hasDirectoryPath
            return SelectionContext.SelectedItem(url: url, isDirectory: isDirectory,
                                                 isPackage: isDirectory && snapshot.isPackage(fileExtension: fileExtension),
                                                 fileExtension: fileExtension)
        }
        return .init(containerURL: container, selectedItems: items)
    }

    private func parentURL(_ url: URL) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return nil }
        // Slice the encoded path so this stays lexical and preserves escaped names and Unicode.
        let path = components.percentEncodedPath
        let itemPath = path.hasSuffix("/") ? path.dropLast() : path[...]
        guard let separator = itemPath.lastIndex(of: "/") else { return nil }
        components.percentEncodedPath = String(itemPath[...separator])
        return components.url
    }

    private func render(
        _ nodes: [ResolvedMenuNode], title: String, snapshot: FinderMenuSnapshot, tagOffset: Int, action: Selector
    ) -> NSMenu {
        let menu = NSMenu(title: title)
        menu.autoenablesItems = false
        for node in nodes {
            let item: NSMenuItem
            switch node {
            case let .action(title, icon, tag):
                item = NSMenuItem(title: snapshot.title(title), action: action, keyEquivalent: "")
                item.tag = tagOffset + tag
                item.image = snapshot.image(icon)
            case let .group(title, icon, children):
                let label = snapshot.title(title)
                item = NSMenuItem(title: label, action: nil, keyEquivalent: "")
                item.image = snapshot.image(icon)
                item.submenu = render(children, title: label, snapshot: snapshot, tagOffset: tagOffset, action: action)
            case .separator:
                item = .separator()
            }
            menu.addItem(item)
        }
        return menu
    }
}
