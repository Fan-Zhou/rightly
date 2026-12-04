import AppKit
import CoreTransferable
import RightlyCore
import SwiftUI
import UniformTypeIdentifiers

struct MenuLayoutView: View {
    private static let disclosureWidth: CGFloat = 28

    @ObservedObject var model: HostWorkbenchModel
    @Binding var surface: MenuSurface
    @Binding var selection: String?
    @FocusState private var treeFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var collapsedGroups: [MenuSurface: Set<String>] = [:]
    @State private var hoveredID: String?
    @State private var dragScope = UUID()
    @State private var saveError: String?

    private var layout: MenuLayoutEditor { MenuLayoutEditor(model.config?[layout: surface] ?? []) }
    private var sidebarMenuEnabled: Bool { model.config?.settings.enableSidebarMenu ?? true }

    private var rows: [Row] {
        func visibleRows(_ nodes: [MenuNode], depth: Int) -> [Row] {
            nodes.flatMap { node -> [Row] in
                let row = Row(node: node, depth: depth)
                guard let children = node.groupChildren, !isCollapsed(node.id) else { return [row] }
                return [row] + visibleRows(children, depth: depth + 1)
            }
        }
        return visibleRows(layout.nodes, depth: 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Picker("Menu Surface", selection: $surface) {
                        Label("Finder Window", systemImage: "macwindow").tag(MenuSurface.finderWindow)
                        Label("Sidebar", systemImage: "sidebar.left").tag(MenuSurface.sidebar)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .accessibilityLabel("Menu Surface")
                    .accessibilityHint("Choose which Finder menu layout to edit")
                    Menu { additions(at: .rootEnd, depth: 0) } label: {
                        Label("Add Menu Item", systemImage: "plus")
                            .labelStyle(.iconOnly)
                    }
                    .fixedSize()
                    .accessibilityLabel("Add Menu Item")
                    .accessibilityHint("Adds a top-level menu item")
                    .help("Add a top-level menu item")
                    .disabled(!model.canEditConfig)
                }
                if surface == .sidebar {
                    Toggle("Enable Sidebar Menu", isOn: Binding(
                        get: { sidebarMenuEnabled },
                        set: { setSidebarMenuEnabled($0) }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .accessibilityHint("Controls whether Rightly appears when right-clicking items in Finder’s sidebar")
                    .disabled(!model.canEditConfig)
                }
            }
            .padding(12)
            Divider()

            if surface == .sidebar, !sidebarMenuEnabled {
                Label("Sidebar context menu is currently off. Your layout is preserved and can still be edited.",
                      systemImage: "eye.slash")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                    .padding([.horizontal, .top], 8)
            }

            let enabledRootCount = layout.nodes.filter(\.isEnabled).count
            if enabledRootCount > 8 {
                Label("\(enabledRootCount) top-level items are enabled. Use Menu Groups to keep the Finder menu short.",
                      systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                    .padding([.horizontal, .top], 8)
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 1) {
                        if rows.isEmpty {
                            Text(surface == .sidebar
                                 ? "Add a menu item to start building your Sidebar menu."
                                 : "Add a menu item to start building your Finder menu.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(6)
                        }
                        ForEach(rows) { row in
                            dropLine(at: .before(row.id), indent: row.depth)
                            itemRow(row)
                                .id(row.id)
                        }
                        dropLine(at: .rootEnd, indent: 0, height: 20)
                    }
                    .padding(8)
                }
                .focusable()
                .focused($treeFocused)
                .accessibilityLabel("Menu Layout")
                .accessibilityHint("Use the arrow keys to select items, Option–Up or Option–Down to reorder, Space to toggle, and Command–Delete to remove.")
                .onChange(of: treeFocused) { _, focused in
                    if focused && selection == nil { selection = rows.first?.id }
                }
                .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, .space, .delete, .deleteForward],
                            phases: [.down, .repeat], action: handleKey)
                .onChange(of: selection) { _, id in
                    if let id {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) { proxy.scrollTo(id) }
                    }
                }
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .alert("Couldn’t update Menu Layout", isPresented: Binding(
            get: { saveError != nil }, set: { if !$0 { saveError = nil } }
        )) {
            Button("OK", role: .cancel) { saveError = nil }
        } message: {
            Text(verbatim: saveError ?? "")
        }
    }

    private func itemRow(_ row: Row) -> some View {
        let selected = selection == row.id
        return HStack(spacing: 6) {
            if row.node.groupChildren != nil {
                Button {
                    setExpanded(isCollapsed(row.id), for: row.id)
                } label: {
                    Image(systemName: isCollapsed(row.id) ? "chevron.right" : "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .frame(width: Self.disclosureWidth, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isCollapsed(row.id)
                                    ? Text("Expand \(row.node.displayTitle)") : Text("Collapse \(row.node.displayTitle)"))
            } else {
                Color.clear.frame(width: Self.disclosureWidth)
            }

            let title = Button {
                select(row.id)
            } label: {
                HStack(spacing: 6) {
                    MenuItemIcon(node: row.node)
                    Text(verbatim: row.node.displayTitle).lineLimit(1)
                }
                .foregroundStyle(row.node.isEnabled ? .primary : .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: row.node.displayTitle))
            .accessibilityValue(rowStatus(row))
            .accessibilityHint("Selects this item for editing in the Inspector")
            .accessibilityAddTraits(selected ? .isSelected : [])

            if model.canEditConfig {
                title.draggable(MenuItemDrag(id: row.id, scope: dragScope, surface: surface))
            } else {
                title
            }

            if let app = row.node.definition?.targetApp, app.installedURL == nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Color(nsColor: .systemOrange))
                    .accessibilityLabel("App not found")
                    .help("App not found. Choose an installed application.")
            }

            if selected || hoveredID == row.id {
                Menu { rowActions(row) } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Actions for \(row.node.displayTitle)")
                .accessibilityHint("Opens commands for moving or deleting this item")
                .disabled(!model.canEditConfig)
            }

            Toggle("Enable \(row.node.displayTitle)", isOn: Binding(
                get: { row.node.isEnabled },
                set: { enabled in updateEnabled(row.id, enabled: enabled) }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            .controlSize(.mini)
            .accessibilityHint("Controls whether this item can appear in Finder")
            .disabled(!model.canEditConfig)
        }
        .padding(.horizontal, 6)
        .frame(height: 28)
        .background {
            if selected {
                let shape = RoundedRectangle(cornerRadius: 5)
                shape.fill(Color(nsColor: .unemphasizedSelectedContentBackgroundColor))
                shape.strokeBorder(Color(nsColor: treeFocused ? .keyboardFocusIndicatorColor : .separatorColor),
                                   lineWidth: contrast == .increased ? 2 : 1)
            } else if hoveredID == row.id {
                RoundedRectangle(cornerRadius: 5).fill(.quaternary)
            }
        }
        .padding(.leading, CGFloat(row.depth) * 16)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { hoveredID = row.id } else if hoveredID == row.id { hoveredID = nil }
        }
        .contextMenu { rowActions(row).disabled(!model.canEditConfig) }
        .accessibilityElement(children: .contain)
        .modifier(MenuDropTarget(destination: row.node.groupChildren != nil ? .inside(row.id) : nil,
                                 enabled: model.canEditConfig, isLine: false, perform: dropItem))
    }

    private func rowStatus(_ row: Row) -> Text {
        if row.node.groupChildren != nil {
            return isCollapsed(row.id) ? Text("Collapsed Menu Group") : Text("Expanded Menu Group")
        }
        return row.node.isEnabled ? Text("Enabled") : Text("Disabled")
    }

    private func dropLine(at destination: MenuLayoutEditor.Destination, indent: Int, height: CGFloat = 5) -> some View {
        Color.clear
            .frame(height: height)
            .contentShape(Rectangle())
            .padding(.leading, CGFloat(indent) * 16 + Self.disclosureWidth + 4)
            .modifier(MenuDropTarget(destination: destination, enabled: model.canEditConfig,
                                     isLine: true, perform: dropItem))
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func rowActions(_ row: Row) -> some View {
        if row.node.groupChildren != nil, row.depth < MenuLayoutEditor.maximumSubmenuDepth {
            Menu("Add to Group") { additions(at: .inside(row.id), depth: row.depth + 1) }
            Divider()
        }
        Button("Move Up", systemImage: "arrow.up") { move(row.id, down: false) }
            .disabled(!layout.canMoveAmongSiblings(row.id, down: false))
        Button("Move Down", systemImage: "arrow.down") { move(row.id, down: true) }
            .disabled(!layout.canMoveAmongSiblings(row.id, down: true))
        if let destination = nestingDestination(for: row, intoGroup: true) {
            Button("Move Into Previous Group", systemImage: "increase.indent") { move(row.id, to: destination) }
        }
        if let destination = nestingDestination(for: row, intoGroup: false) {
            Button("Move Out of Group", systemImage: "decrease.indent") { move(row.id, to: destination) }
        }
        Divider()
        Button("Delete", systemImage: "trash", role: .destructive) { remove(row.id) }
    }

    @ViewBuilder
    private func additions(at destination: MenuLayoutEditor.Destination, depth: Int) -> some View {
        Menu("Built-in Action") {
            Button("New File", systemImage: "doc.badge.plus") {
                add(.action(.init(localizationKey: "menu.newFile", icon: .sfSymbol("doc.badge.plus"),
                                  selectionContext: .init(targetKinds: [.background, .file], selectionCount: .single)),
                            definition: .newFile), at: destination)
            }
            .disabled(depth >= MenuLayoutEditor.maximumSubmenuDepth)
            if depth >= MenuLayoutEditor.maximumSubmenuDepth {
                Text("Add New File one level up to leave room for its template submenu.")
            }
            Button("Copy Path", systemImage: "link") {
                add(.action(.init(localizationKey: "menu.copyPath", icon: .sfSymbol("link")),
                            definition: .copyPath()), at: destination)
            }
            Button("Copy Filename", systemImage: "textformat") {
                add(.action(.init(localizationKey: "menu.copyFilename", icon: .sfSymbol("textformat"),
                                  selectionContext: .init(targetKinds: [.file, .folder])),
                            definition: .copyFilename), at: destination)
            }
            Button("Open in Terminal", systemImage: "terminal") {
                let app = model.config?.settings.defaultTerminal ?? .terminal
                add(.action(.init(localizationKey: "menu.openInTerminal", icon: .appIcon(app),
                                  selectionContext: .init(selectionCount: .single)),
                            definition: .openInTerminal(app: app)), at: destination)
            }
            Button("Open With App…", systemImage: "app") {
                chooseApplication { app in
                    let key = AppDiscoveryService.editorLocalizationKey(for: app) ?? "menu.openWithApp"
                    add(.action(.init(localizationKey: key, icon: .appIcon(app)),
                                definition: .openWithApp(app: app)), at: destination)
                }
            }
        }
        Button("Custom Action", systemImage: "apple.terminal") {
            add(.action(.init(localizationKey: "menu.customAction", icon: .sfSymbol("terminal")),
                        definition: .shellScript(script: "")), at: destination)
        }
        Button("Menu Group", systemImage: "folder") {
            add(.group(.init(localizationKey: "menu.newGroup"), children: []), at: destination)
        }
        .disabled(depth >= MenuLayoutEditor.maximumSubmenuDepth)
        Button("Separator", systemImage: "minus") { add(.separator(.init()), at: destination) }
    }

    @discardableResult
    private func save(_ edit: (inout MenuLayoutEditor) -> Bool) -> Bool {
        do { return try model.editMenuLayout(for: surface, edit) } catch {
            saveError = error.localizedDescription
            return false
        }
    }

    private func setSidebarMenuEnabled(_ enabled: Bool) {
        do { try model.setSidebarMenuEnabled(enabled) } catch {
            saveError = error.localizedDescription
        }
    }

    private func select(_ id: String) {
        selection = id
        treeFocused = true
    }

    private func isCollapsed(_ id: String) -> Bool {
        collapsedGroups[surface]?.contains(id) == true
    }

    private func setCollapsed(_ collapsed: Bool, for id: String) {
        if collapsed {
            collapsedGroups[surface, default: []].insert(id)
        } else {
            collapsedGroups[surface]?.remove(id)
        }
    }

    private func setExpanded(_ expanded: Bool, for id: String) {
        setCollapsed(!expanded, for: id)
        select(id)
    }

    private func add(_ node: MenuNode, at destination: MenuLayoutEditor.Destination) {
        guard save({ $0.insert(node, at: destination) }) else { return }
        if case .inside(let parent) = destination { setCollapsed(false, for: parent) }
        select(node.id)
    }

    private func dropItem(_ items: [MenuItemDrag], at destination: MenuLayoutEditor.Destination) -> Bool {
        guard items.count == 1, let item = items.first,
              item.scope == dragScope, item.surface == surface else { return false }
        if layout.exceedsSubmenuDepth(item.id, at: destination) {
            saveError = String(localized: "Move the item higher in the Menu Layout to leave room for its submenus.")
            return false
        }
        guard save({ $0.move(item.id, to: destination) }) else { return false }
        if case .inside(let parent) = destination { setCollapsed(false, for: parent) }
        select(item.id)
        return true
    }

    private func updateEnabled(_ id: String, enabled: Bool) {
        if save({ $0.update(id) { $0.properties.isEnabled = enabled } }) { selection = id }
    }

    private func move(_ id: String, down: Bool) {
        if save({ $0.moveAmongSiblings(id, down: down) }) { select(id) }
    }

    private func nestingDestination(for row: Row, intoGroup: Bool) -> MenuLayoutEditor.Destination? {
        let visible = rows
        guard let index = visible.firstIndex(where: { $0.id == row.id }) else { return nil }
        let preceding = visible[..<index].last { $0.depth <= row.depth }
        let destination: MenuLayoutEditor.Destination
        if intoGroup {
            guard let preceding, preceding.depth == row.depth, preceding.node.groupChildren != nil else { return nil }
            destination = .inside(preceding.id)
        } else {
            guard let parent = visible[..<index].last(where: { $0.depth < row.depth }) else { return nil }
            destination = .after(parent.id)
        }
        var candidate = layout
        return candidate.move(row.id, to: destination) ? destination : nil
    }

    private func move(_ id: String, to destination: MenuLayoutEditor.Destination) {
        guard save({ $0.move(id, to: destination) }) else { return }
        if case .inside(let parent) = destination { setCollapsed(false, for: parent) }
        select(id)
    }

    private func remove(_ id: String) {
        let previousRows = rows
        let previousIndex = previousRows.firstIndex { $0.id == id } ?? 0
        guard save({ $0.remove(id) != nil }) else { return }
        if let selection, layout.item(selection) != nil { return }
        let remaining = rows
        selection = remaining.isEmpty ? nil : remaining[min(previousIndex, remaining.count - 1)].id
        treeFocused = true
    }

    private func handleKey(_ key: KeyPress) -> KeyPress.Result {
        guard treeFocused, !(NSApp.keyWindow?.firstResponder is NSTextView) else { return .ignored }
        let modifiers = key.modifiers.intersection([.command, .option, .control, .shift])
        switch (key.key, modifiers) {
        case (.upArrow, []), (.downArrow, []):
            let visible = rows
            guard !visible.isEmpty else { return .ignored }
            let down = key.key == .downArrow
            if let index = visible.firstIndex(where: { $0.id == selection }) {
                select(visible[min(max(0, index + (down ? 1 : -1)), visible.count - 1)].id)
            } else {
                select((down ? visible[0] : visible[visible.count - 1]).id)
            }
        case (.rightArrow, []):
            guard let selection, let children = layout.item(selection)?.groupChildren else { return .ignored }
            if isCollapsed(selection) {
                setExpanded(true, for: selection)
            } else if let child = children.first {
                select(child.id)
            }
        case (.leftArrow, []):
            let visible = rows
            guard let index = visible.firstIndex(where: { $0.id == selection }) else { return .ignored }
            let row = visible[index]
            if row.node.groupChildren != nil, !isCollapsed(row.id) {
                setExpanded(false, for: row.id)
            } else if let parent = visible[..<index].last(where: { $0.depth < row.depth }) {
                select(parent.id)
            }
        case (.upArrow, .option), (.downArrow, .option):
            guard model.canEditConfig, let selection else { return .ignored }
            move(selection, down: key.key == .downArrow)
        case (.rightArrow, .option), (.leftArrow, .option):
            guard model.canEditConfig, let row = rows.first(where: { $0.id == selection }),
                  let destination = nestingDestination(for: row, intoGroup: key.key == .rightArrow) else { return .ignored }
            if key.phase == .down { move(row.id, to: destination) }
        case (.space, []):
            guard model.canEditConfig, let selection, let node = layout.item(selection) else { return .ignored }
            if key.phase == .down { updateEnabled(selection, enabled: !node.isEnabled) }
        case (.delete, .command), (.deleteForward, .command):
            guard model.canEditConfig, let selection else { return .ignored }
            if key.phase == .down { remove(selection) }
        default:
            return .ignored
        }
        return .handled
    }

    private struct Row: Identifiable {
        let node: MenuNode
        let depth: Int
        var id: String { node.id }
    }
}

private struct MenuItemDrag: Codable, Transferable {
    let id: String
    let scope: UUID
    let surface: MenuSurface

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "\(RightlyConstants.hostAppBundleID).menu-layout-item", conformingTo: .data))
    }
}

private struct MenuDropTarget: ViewModifier {
    let destination: MenuLayoutEditor.Destination?
    let enabled: Bool
    let isLine: Bool
    let perform: ([MenuItemDrag], MenuLayoutEditor.Destination) -> Bool
    @State private var targeted = false

    func body(content: Content) -> some View {
        if enabled, let destination {
            content
                .overlay {
                    if targeted {
                        if isLine {
                            Capsule().fill(Color.accentColor).frame(height: 2)
                        } else {
                            RoundedRectangle(cornerRadius: 5).strokeBorder(Color.accentColor, lineWidth: 1)
                        }
                    }
                }
                .dropDestination(for: MenuItemDrag.self) { items, _ in
                    perform(items, destination)
                } isTargeted: { targeted = $0 }
        } else {
            content
        }
    }
}
