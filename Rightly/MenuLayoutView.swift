import AppKit
import RightlyCore
import SwiftUI

struct MenuLayoutView: View {
    @ObservedObject var model: HostWorkbenchModel
    @Binding var selection: String?

    var body: some View {
        List(selection: $selection) {
            OutlineGroup(model.config?.menuLayout ?? [], children: \.children) { node in
                HStack {
                    itemIcon(node)
                        .frame(width: 16, height: 16)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    node.title
                    Spacer(minLength: 8)
                    if !node.isEnabled {
                        Text(.init("layout.item.disabled", defaultValue: "Disabled"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tag(node.id)
            }
        }
    }

    @ViewBuilder
    private func itemIcon(_ node: MenuNode) -> some View {
        switch node.icon {
        case .sfSymbol(let symbol):
            Image(systemName: symbol)
        case .appIcon(let app):
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleIdentifier) {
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

extension MenuNode {
    var children: [Self]? {
        if case let .group(_, children) = self { return children }
        return nil
    }

    var title: Text {
        if let customTitle { return Text(verbatim: customTitle) }
        switch localizationKey {
        case "menu.newFile": return Text(.init("menu.newFile", defaultValue: "New File"))
        case "menu.copyPath": return Text(.init("menu.copyPath", defaultValue: "Copy Path"))
        case "menu.copyFilename": return Text(.init("menu.copyFilename", defaultValue: "Copy Filename"))
        case "menu.openInTerminal": return Text(.init("menu.openInTerminal", defaultValue: "Open in Terminal"))
        case "menu.openInEditor": return Text(.init("menu.openInEditor", defaultValue: "Open in Editor"))
        case "menu.openIDEA": return Text(verbatim: "OpenIDEA")
        case "menu.vscode": return Text(verbatim: "VS Code")
        case "menu.sublimeText": return Text(verbatim: "Sublime Text")
        case "menu.xcode": return Text(verbatim: "Xcode")
        case "menu.intellijIDEA": return Text(verbatim: "IntelliJ IDEA")
        case "menu.webStorm": return Text(verbatim: "WebStorm")
        case "menu.pyCharm": return Text(verbatim: "PyCharm")
        case "menu.goLand": return Text(verbatim: "GoLand")
        default:
            if case .separator = self { return Text(.init("layout.separator", defaultValue: "Separator")) }
            return Text(verbatim: id)
        }
    }
}
