import RightlyCore
import SwiftUI

struct MenuInspectorView: View {
    @ObservedObject var model: HostWorkbenchModel
    let selection: String?
    let openTemplates: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(.init("inspector.title", defaultValue: "Inspector"))
                .font(.headline)
            if let selection, let node = find(selection, in: model.config?.menuLayout ?? []) {
                node.title
                if case .action(_, .newFile) = node {
                    Button(action: openTemplates) {
                        Text(.init("inspector.openTemplates", defaultValue: "Open File Templates"))
                    }
                }
            } else {
                Text(.init("inspector.selectItem", defaultValue: "Select a menu item to see its details."))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func find(_ id: String, in nodes: [MenuNode]) -> MenuNode? {
        for node in nodes {
            if node.id == id { return node }
            if let children = node.children, let match = find(id, in: children) { return match }
        }
        return nil
    }
}
