import AppKit
import RightlyCore
import SwiftUI

struct MenuPreviewView: View {
    @ObservedObject var model: HostWorkbenchModel
    let surface: MenuSurface
    let selectedMenuItemID: String?
    let onSelectMenuItem: (String) -> Void

    @State private var scenario: MenuPreviewScenario = .background
    @State private var fileExtension = ""
    @State private var collapsedGroupPaths: Set<String> = []
    @State private var showingHiddenItems = false

    private var previewResult: MenuPreviewResult? {
        guard let config = model.config else { return nil }
        let context = surface == .sidebar
            ? SelectionContext.sidebarPreview()
            : scenario.selectionContext(fileExtension: fileExtension)
        return MenuResolutionEngine.preview(config: config, context: context, surface: surface)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let result = previewResult {
                        menuCard(for: result.snapshot)
                        if !result.hiddenItems.isEmpty {
                            hiddenItemsSection(result.hiddenItems)
                        }
                    }
                }
                .padding(12)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(.init("preview.title", defaultValue: "Menu Preview"))
                    .font(.headline)
                Spacer()
                Text(surface == .sidebar
                     ? LocalizedStringResource("preview.surface.sidebar", defaultValue: "Sidebar")
                     : LocalizedStringResource("preview.surface.finderWindow", defaultValue: "Finder Window"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
            }

            if surface == .finderWindow {
                Picker(selection: $scenario) {
                    ForEach(MenuPreviewScenario.allCases) { item in
                        Text(item.localizedTitle).tag(item)
                    }
                } label: {
                    Text(.init("preview.scenario", defaultValue: "Context"))
                }
                .pickerStyle(.menu)
                .controlSize(.small)

                if scenario.supportsFileExtension {
                    HStack(spacing: 6) {
                        Text(.init("preview.extension.label", defaultValue: "Extension"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField(
                            text: $fileExtension,
                            prompt: Text(.init("preview.extension.placeholder", defaultValue: "e.g. swift, md"))
                        ) {
                            Text(.init("preview.extension.label", defaultValue: "Extension"))
                        }
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .labelsHidden()
                        if !fileExtension.isEmpty {
                            Button {
                                fileExtension = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(.init("preview.extension.clear", defaultValue: "Clear extension")))
                        }
                    }
                }
            } else if model.config?.settings.enableSidebarMenu == false {
                Label {
                    Text(.init("preview.sidebarDisabled", defaultValue: "Sidebar menu is turned off."))
                } icon: {
                    Image(systemName: "eye.slash")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(12)
    }

    private func menuCard(for snapshot: ResolvedMenuSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if snapshot.nodes.isEmpty {
                Text(.init("preview.empty", defaultValue: "No menu items appear in this context."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 20)
                    .padding(.horizontal, 12)
            } else {
                ForEach(Array(snapshot.nodes.enumerated()), id: \.offset) { index, node in
                    PreviewNodeRow(
                        node: node,
                        path: "\(index)",
                        snapshot: snapshot,
                        selectedMenuItemID: selectedMenuItemID,
                        collapsedGroupPaths: $collapsedGroupPaths,
                        onSelectMenuItem: onSelectMenuItem
                    )
                }
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .windowBackgroundColor))
                .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.75)
        )
    }

    private func hiddenItemsSection(_ items: [HiddenMenuItem]) -> some View {
        DisclosureGroup(isExpanded: $showingHiddenItems) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(items) { item in
                    Button {
                        onSelectMenuItem(item.menuItemID)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(verbatim: formattedTitle(for: item))
                                .lineLimit(1)
                                .foregroundStyle(.primary)
                            Spacer(minLength: 4)
                            Text(item.reason.localizedDescription)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.trailing)
                        }
                        .font(.caption)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            item.menuItemID == selectedMenuItemID
                                ? Color(nsColor: .unemphasizedSelectedContentBackgroundColor)
                                : Color.clear,
                            in: RoundedRectangle(cornerRadius: 4)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 4)
        } label: {
            Text(.init("preview.hidden.title", defaultValue: "Hidden Items (\(items.count))"))
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
    }

    private func formattedTitle(for item: HiddenMenuItem) -> String {
        let parts = item.groupPath.map(\.displayString) + [item.title.displayString]
        return parts.joined(separator: " › ")
    }
}

private struct PreviewNodeRow: View {
    let node: ResolvedMenuNode
    let path: String
    let snapshot: ResolvedMenuSnapshot
    let selectedMenuItemID: String?
    @Binding var collapsedGroupPaths: Set<String>
    let onSelectMenuItem: (String) -> Void

    var body: some View {
        switch node {
        case .separator:
            Divider()
                .padding(.vertical, 3)
                .padding(.horizontal, 6)

        case let .action(title, icon, tag):
            let itemID = snapshot.invocationsByTag[tag]?.menuItemID
            let isSelected = itemID != nil && itemID == selectedMenuItemID
            Button {
                if let itemID { onSelectMenuItem(itemID) }
            } label: {
                HStack(spacing: 7) {
                    PreviewIconView(icon: icon, isGroup: false)
                    Text(verbatim: title.displayString)
                        .font(.callout)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    isSelected ? Color(nsColor: .unemphasizedSelectedContentBackgroundColor) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 5)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

        case let .group(title, icon, children):
            let isCollapsed = collapsedGroupPaths.contains(path)
            VStack(alignment: .leading, spacing: 2) {
                Button {
                    if isCollapsed {
                        collapsedGroupPaths.remove(path)
                    } else {
                        collapsedGroupPaths.insert(path)
                    }
                } label: {
                    HStack(spacing: 7) {
                        PreviewIconView(icon: icon, isGroup: true)
                        Text(verbatim: title.displayString)
                            .font(.callout)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if !isCollapsed {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(children.enumerated()), id: \.offset) { index, child in
                            PreviewNodeRow(
                                node: child,
                                path: "\(path).\(index)",
                                snapshot: snapshot,
                                selectedMenuItemID: selectedMenuItemID,
                                collapsedGroupPaths: $collapsedGroupPaths,
                                onSelectMenuItem: onSelectMenuItem
                            )
                        }
                    }
                    .padding(.leading, 14)
                    .overlay(alignment: .leading) {
                        Rectangle()
                            .fill(Color(nsColor: .separatorColor))
                            .frame(width: 1)
                            .padding(.leading, 8)
                            .padding(.vertical, 2)
                    }
                }
            }
        }
    }
}

private struct PreviewIconView: View {
    let icon: IconSpec
    let isGroup: Bool

    var body: some View {
        iconContent
            .frame(width: 15, height: 15)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var iconContent: some View {
        switch icon {
        case .sfSymbol(let symbol):
            Image(systemName: symbol)
        case .appIcon(let app):
            if let url = app.installedURL {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().scaledToFit()
            } else {
                Image(systemName: "app")
            }
        case .none:
            if isGroup {
                Image(systemName: "folder")
            } else {
                Color.clear
            }
        }
    }
}

private extension MenuPreviewScenario {
    var localizedTitle: LocalizedStringResource {
        switch self {
        case .background:
            .init("preview.scenario.background", defaultValue: "Folder Background")
        case .singleFile:
            .init("preview.scenario.singleFile", defaultValue: "Single File")
        case .multipleFiles:
            .init("preview.scenario.multipleFiles", defaultValue: "Multiple Files")
        case .singleFolder:
            .init("preview.scenario.singleFolder", defaultValue: "Single Folder")
        case .multipleFolders:
            .init("preview.scenario.multipleFolders", defaultValue: "Multiple Folders")
        case .mixedSelection:
            .init("preview.scenario.mixedSelection", defaultValue: "Files & Folders")
        }
    }
}

private extension HiddenMenuItemReason {
    var localizedDescription: LocalizedStringResource {
        switch self {
        case .sidebarMenuDisabled:
            .init("preview.hidden.sidebarMenuDisabled", defaultValue: "Sidebar menu off")
        case .disabled:
            .init("preview.hidden.disabled", defaultValue: "Disabled")
        case .selectionContextMismatch(.targetKind):
            .init("preview.hidden.targetKind", defaultValue: "Target type mismatch")
        case .selectionContextMismatch(.selectionCount):
            .init("preview.hidden.selectionCount", defaultValue: "Selection count mismatch")
        case .selectionContextMismatch(.fileExtension):
            .init("preview.hidden.fileExtension", defaultValue: "Extension mismatch")
        case .noEnabledFileTemplates:
            .init("preview.hidden.noTemplates", defaultValue: "No enabled file templates")
        case .submenuDepthExceeded:
            .init("preview.hidden.depthExceeded", defaultValue: "Submenu depth limit")
        case .emptyGroup:
            .init("preview.hidden.emptyGroup", defaultValue: "No visible items in group")
        }
    }
}
