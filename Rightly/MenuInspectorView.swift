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
                HStack(spacing: 6) {
                    TextField("Display Name", text: Binding(
                        get: { title.wrappedValue ?? "" },
                        set: { title.wrappedValue = $0.isEmpty ? nil : $0 }
                    ), prompt: Text(verbatim: node.defaultTitle))
                    .textFieldStyle(.roundedBorder)
                    if node.definition?.isCustomAction != true, node.localizationKey != nil, node.customTitle != nil {
                        Button {
                            title.wrappedValue = nil
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                        }
                        .controlSize(.small)
                        .accessibilityLabel("Restore Default Name")
                        .help("Restore Default Name")
                    }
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
                            appMenuLabel(choice, title: name)
                        }
                    }
                }
                if !choices.isEmpty { Divider() }
                Button("Choose Other Application…") { chooseApplication(set) }
            } label: {
                appMenuLabel(app, title: app.displayName)
            }
            .accessibilityLabel("Target Application")
            if app.installedURL == nil {
                Label("App not found. Choose an installed application.", systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func appMenuLabel(_ app: AppReference, title: String) -> some View {
        if let url = app.installedURL {
            Label {
                Text(verbatim: title)
            } icon: {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .scaledToFit()
                    .frame(width: 16, height: 16)
            }
        } else {
            Text(verbatim: title)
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
    @State private var showingTargetsInfo = false
    @State private var showingExtensionsInfo = false

    var body: some View {
        InspectorSection("Selection Context") {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text("Finder Targets").fontWeight(.medium)
                    infoButton(isPresented: $showingTargetsInfo,
                               accessibilityLabel: "Finder Targets info",
                               message: "macOS packages match as files.")
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { targetToggles }
                    VStack(alignment: .leading, spacing: 5) { targetToggles }
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("Selection Count").fontWeight(.medium)
                Picker("Selection Count", selection: $rule.selectionCount) {
                    Text("Any").tag(SelectionContextRule.SelectionCount.any)
                    Text("Single").tag(SelectionContextRule.SelectionCount.single)
                    Text("Multiple").tag(SelectionContextRule.SelectionCount.multiple)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text("Allowed File Extensions").fontWeight(.medium)
                    infoButton(isPresented: $showingExtensionsInfo,
                               accessibilityLabel: "Allowed File Extensions info",
                               message: "Case-insensitive. Every selected item must match. Leave empty to allow any extension.")
                }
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
            }
        }
    }

    private func infoButton(isPresented: Binding<Bool>, accessibilityLabel: LocalizedStringKey, message: LocalizedStringKey) -> some View {
        Button {
            isPresented.wrappedValue.toggle()
        } label: {
            Image(systemName: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .help(message)
        .popover(isPresented: isPresented, arrowEdge: .trailing) {
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 220, alignment: .leading)
                .padding(10)
        }
    }

    @ViewBuilder private var targetToggles: some View {
        target("Folder Background", symbol: "rectangle.dashed", .background)
        target("Files", symbol: "doc", .file)
        target("Folders", symbol: "folder", .folder)
    }

    private func target(_ title: LocalizedStringKey, symbol: String, _ kind: SelectionContextRule.TargetKind) -> some View {
        Toggle(isOn: Binding(get: { rule.targetKinds.contains(kind) }, set: { enabled in
            var kinds = Set(rule.targetKinds)
            if enabled { kinds.insert(kind) } else { kinds.remove(kind) }
            rule.targetKinds = SelectionContextRule.TargetKind.allCases.filter { kinds.contains($0) }
        })) {
            Label(title, systemImage: symbol)
        }
        .toggleStyle(.button)
        .controlSize(.small)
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
