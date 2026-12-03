import AppKit
import RightlyCore
import SwiftUI

struct MenuInspectorView: View {
    @ObservedObject var model: HostWorkbenchModel
    let surface: MenuSurface
    let selection: String?
    let openTemplates: () -> Void
    @State private var saveError: String?

    private var layout: MenuLayoutEditor { MenuLayoutEditor(model.config?[layout: surface] ?? []) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Inspector")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            Divider()
            if let selection, let node = layout.item(selection) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if case .separator = node {
                            InspectorSection("Separator") {
                                Text("Separators appear between visible menu items.")
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            appearance(node)
                        }
                        if surface == .finderWindow {
                            Divider()
                            SelectionContextEditor(rule: properties(node, \.selectionContext))
                        }
                        if let action = node.definition {
                            Divider()
                            actionEditor(node, action: action)
                        }
                    }
                    .id("\(surface.rawValue):\(selection)")
                    .disabled(!model.canEditConfig)
                }
            } else {
                ContentUnavailableView("No Menu Item Selected", systemImage: "sidebar.right",
                                       description: Text("Select an item in Menu Layout to inspect it."))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .alert("Couldn’t save Menu Item", isPresented: Binding(
            get: { saveError != nil }, set: { if !$0 { saveError = nil } }
        )) {
            Button("OK", role: .cancel) { saveError = nil }
        } message: {
            Text(verbatim: saveError ?? "")
        }
    }

    private func appearance(_ node: MenuNode) -> some View {
        let title = properties(node, \.customTitle)
        return InspectorSection("Appearance") {
            VStack(alignment: .leading, spacing: 5) {
                Text("Display Name").fontWeight(.medium)
                TextField("Display Name", text: Binding(
                    get: { title.wrappedValue ?? "" },
                    set: { title.wrappedValue = $0.isEmpty ? nil : $0 }
                ), prompt: Text(verbatim: node.defaultTitle))
                .textFieldStyle(.roundedBorder)
                if node.definition?.isCustomAction != true, node.localizationKey != nil, node.customTitle != nil {
                    Button("Restore Default Name") { title.wrappedValue = nil }
                        .controlSize(.small)
                }
            }
            MenuIconPicker(icon: properties(node, \.icon), app: node.definition?.targetApp)
        }
    }

    @ViewBuilder
    private func actionEditor(_ node: MenuNode, action: ActionDefinition) -> some View {
        switch action {
        case .newFile:
            NewFileInspector(title: node.displayTitle, templates: model.config?.fileTemplates.filter(\.isEnabled) ?? [],
                             depth: layout.depth(of: node.id) ?? 0, openTemplates: openTemplates)
        case .copyPath(let shellEscape):
            InspectorSection("Copy Path") {
                Toggle("Shell Escape", isOn: Binding(get: { shellEscape }, set: { enabled in
                    setAction(.copyPath(shellEscape: enabled), for: node.id)
                }))
                Text("Quote each path so it can be pasted as a shell argument.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .copyFilename:
            InspectorSection("Copy Filename") {
                Text("Copies one filename per line to the clipboard.").foregroundStyle(.secondary)
            }
        case .openInTerminal(let app):
            InspectorSection("Open in Terminal") {
                appChooser(app, choices: AppDiscoveryService().officialTerminals()) {
                    setAction(.openInTerminal(app: $0), for: node.id)
                }
            }
        case .openWithApp(let app):
            InspectorSection("Open With App") {
                appChooser(app, choices: AppDiscoveryService().discoverEditors()) {
                    setAction(.openWithApp(app: $0), for: node.id)
                }
            }
        case .shellScript, .appleScript:
            ScriptActionEditor(action: Binding(
                get: { layout.item(node.id)?.definition ?? action }, set: { setAction($0, for: node.id) }
            ))
        }
    }

    private func appChooser(_ app: AppReference, choices: [AppReference], set: @escaping (AppReference) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Menu {
                ForEach(choices, id: \.bundleIdentifier) { choice in
                    Button { set(choice) } label: {
                        let name = choice.installedURL == nil
                            ? String(localized: "\(choice.displayName) (not installed)") : choice.displayName
                        if app.bundleIdentifier == choice.bundleIdentifier {
                            Label(name, systemImage: "checkmark")
                        } else {
                            Text(verbatim: name)
                        }
                    }
                }
                if !choices.isEmpty { Divider() }
                Button("Choose Other Application…") { chooseApplication(set) }
            } label: {
                Text(verbatim: app.displayName)
            }
            .accessibilityLabel("Target Application")
            if app.installedURL == nil {
                Label("App not found. Choose an installed application.", systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func properties<Value>(_ node: MenuNode, _ keyPath: WritableKeyPath<MenuItemProperties, Value>) -> Binding<Value> {
        Binding(get: { layout.item(node.id)?.properties[keyPath: keyPath] ?? node.properties[keyPath: keyPath] },
                set: { value in edit(node.id) { $0.properties[keyPath: keyPath] = value } })
    }

    private func setAction(_ action: ActionDefinition, for id: String) {
        edit(id) { node in
            guard case .action(var properties, let previous) = node else { return }
            if case .appIcon = properties.icon, let target = action.targetApp {
                properties.icon = .appIcon(target)
            }
            if case .openWithApp(let target) = action, previous.targetApp?.bundleIdentifier != target.bundleIdentifier {
                properties.localizationKey = AppDiscoveryService.editorLocalizationKey(for: target) ?? "menu.openWithApp"
            }
            node = .action(properties, definition: action)
        }
    }

    private func edit(_ id: String, _ change: (inout MenuNode) -> Void) {
        do { try model.editMenuLayout(for: surface) { $0.update(id, change) } } catch {
            saveError = error.localizedDescription
        }
    }
}

struct InspectorSection<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
            content
        }
        .font(.callout)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SelectionContextEditor: View {
    @Binding var rule: SelectionContextRule
    @State private var extensionDraft = ""

    var body: some View {
        InspectorSection("Selection Context") {
            VStack(alignment: .leading, spacing: 5) {
                Text("Finder Targets").fontWeight(.medium)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { targetToggles }
                    VStack(alignment: .leading, spacing: 4) { targetToggles }
                }
                Text("macOS packages match as files.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Picker("Selection Count", selection: $rule.selectionCount) {
                Text("Any").tag(SelectionContextRule.SelectionCount.any)
                Text("Single").tag(SelectionContextRule.SelectionCount.single)
                Text("Multiple").tag(SelectionContextRule.SelectionCount.multiple)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Allowed File Extensions").fontWeight(.medium)
                HStack {
                    TextField("Allowed File Extensions", text: $extensionDraft, prompt: Text(verbatim: "md, txt"))
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(addExtensions)
                    Button("Add", systemImage: "plus", action: addExtensions)
                        .labelStyle(.iconOnly)
                        .accessibilityLabel("Add File Extensions")
                        .disabled(parsedExtensions.isEmpty)
                }
                if !rule.fileExtensions.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 65), spacing: 5)], alignment: .leading, spacing: 5) {
                        ForEach(Array(Set(rule.fileExtensions)).sorted(), id: \.self) { value in
                            Button {
                                rule.fileExtensions.removeAll { $0 == value }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(verbatim: value).lineLimit(1)
                                    Image(systemName: "xmark").font(.system(size: 8, weight: .semibold))
                                }
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                            .controlSize(.small)
                            .accessibilityLabel("Remove extension \(value)")
                        }
                    }
                }
                Text("Case-insensitive. Every selected item must match. Leave empty to allow any extension.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var targetToggles: some View {
        target("Folder Background", .background)
        target("Files", .file)
        target("Folders", .folder)
    }

    private func target(_ title: LocalizedStringKey, _ kind: SelectionContextRule.TargetKind) -> some View {
        Toggle(title, isOn: Binding(get: { rule.targetKinds.contains(kind) }, set: { enabled in
            var kinds = Set(rule.targetKinds)
            if enabled { kinds.insert(kind) } else { kinds.remove(kind) }
            rule.targetKinds = SelectionContextRule.TargetKind.allCases.filter { kinds.contains($0) }
        }))
        .toggleStyle(.checkbox)
        .fixedSize()
    }

    private var parsedExtensions: [String] {
        extensionDraft.split { $0.isWhitespace || $0 == "," }
            .map { SelectionContextRule.normalizeFileExtension(String($0)) }
            .filter { !$0.isEmpty && !$0.contains("/") && !$0.contains(".") }
    }

    private func addExtensions() {
        var seen = Set(rule.fileExtensions.map(SelectionContextRule.normalizeFileExtension))
        let additions = parsedExtensions.filter { seen.insert($0).inserted }
        if !additions.isEmpty { rule.fileExtensions.append(contentsOf: additions) }
        if !parsedExtensions.isEmpty { extensionDraft = "" }
    }
}

private struct NewFileInspector: View {
    let title: String
    let templates: [FileTemplate]
    let depth: Int
    let openTemplates: () -> Void

    var body: some View {
        InspectorSection("New File") {
            Text("Enabled templates: \(templates.count)").foregroundStyle(.secondary)
            if depth >= MenuLayoutEditor.maximumSubmenuDepth {
                Label("Move New File up a level to make room for its template submenu.", systemImage: "exclamationmark.triangle")
                    .font(.caption)
            }
            preview
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            Button("New Template…", systemImage: "doc.badge.plus", action: openTemplates)
        }
    }

    @ViewBuilder private var preview: some View {
        if templates.isEmpty {
            Label("Hidden in Finder", systemImage: "eye.slash")
        } else if templates.count == 1 {
            Label { Text(verbatim: title) } icon: { Image(systemName: "doc") }
                .accessibilityHint("Appears directly in the Finder menu")
        } else if depth >= MenuLayoutEditor.maximumSubmenuDepth {
            Label("Hidden in Finder", systemImage: "eye.slash")
        } else {
            HStack {
                Label { Text(verbatim: title) } icon: { Image(systemName: "doc.on.doc") }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).accessibilityHidden(true)
            }
            .accessibilityHint("Opens a submenu of enabled templates")
            let titles = FileTemplate.choiceTitles(for: templates)
            ForEach(templates.indices, id: \.self) { index in
                Label { Text(verbatim: titles[index]).lineLimit(1) } icon: { Image(systemName: "doc") }
                    .padding(.leading, 12)
            }
        }
    }
}
