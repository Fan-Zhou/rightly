import AppKit
import RightlyCore
import SwiftUI
import UniformTypeIdentifiers

extension MenuNode {
    var groupChildren: [MenuNode]? {
        if case .group(_, let children) = self { return children }
        return nil
    }

    var definition: ActionDefinition? {
        if case .action(_, let definition) = self { return definition }
        return nil
    }

    var defaultTitle: String {
        if case .separator = self { return String(localized: "Separator") }
        return localizationKey.map(localizedMenuTitle) ?? id
    }

    var displayTitle: String {
        if case .separator = self { return defaultTitle }
        return resolvedTitle.render(localize: localizedMenuTitle)
    }
}

private func localizedMenuTitle(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: nil, table: "FinderMenu")
}

extension ResolvedMenuTitle {
    var displayString: String {
        render(localize: localizedMenuTitle)
    }
}

extension ActionDefinition {
    var targetApp: AppReference? {
        switch self {
        case .openInTerminal(let app), .openWithApp(let app): app
        default: nil
        }
    }
}

extension AppReference {
    var installedURL: URL? {
        AppDiscoveryService().applicationURL(for: self)
    }

    var displayName: String {
        if let url = installedURL {
            return Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? url.deletingPathExtension().lastPathComponent
        }
        switch bundleIdentifier {
        case "com.mitchellh.ghostty": return "Ghostty"
        case "com.cmuxterm.app": return "cmux"
        case "dev.warp.Warp-Stable": return "Warp"
        case "com.apple.Terminal": return "Terminal"
        default: return lastKnownPath.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent }
            ?? bundleIdentifier
        }
    }
}

struct MenuItemIcon: View {
    let node: MenuNode

    var body: some View {
        icon
            .frame(width: 16, height: 16)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var icon: some View {
        switch node.icon {
        case .sfSymbol(let symbol):
            Image(systemName: symbol)
        case .appIcon(let app):
            if let url = app.installedURL {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().scaledToFit()
            } else {
                Image(systemName: "app")
            }
        case .none:
            switch node {
            case .group: Image(systemName: "folder")
            case .separator: Image(systemName: "minus")
            case .action: Color.clear
            }
        }
    }
}

@MainActor
func chooseApplication(_ choose: @escaping (AppReference) -> Void) {
    let panel = NSOpenPanel()
    panel.title = String(localized: "Choose an Application")
    panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
    panel.allowedContentTypes = [.applicationBundle]
    panel.canChooseFiles = true
    panel.canChooseDirectories = false
    let completion: (NSApplication.ModalResponse) -> Void = { response in
        guard response == .OK, let url = panel.url else { return }
        guard let identifier = Bundle(url: url)?.bundleIdentifier else {
            let alert = NSAlert()
            alert.messageText = String(localized: "Couldn’t use this application")
            alert.informativeText = String(localized: "Choose an application with a bundle identifier.")
            if let window = NSApp.keyWindow { alert.beginSheetModal(for: window) } else { alert.runModal() }
            return
        }
        choose(AppReference(bundleIdentifier: identifier, lastKnownPath: url.path))
    }
    if let window = NSApp.keyWindow {
        panel.beginSheetModal(for: window, completionHandler: completion)
    } else {
        panel.begin(completionHandler: completion)
    }
}
