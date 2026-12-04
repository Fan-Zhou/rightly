import AppKit
import RightlyCore
import SwiftUI
import UniformTypeIdentifiers

struct FileTemplatesView: View {
    @ObservedObject var model: HostWorkbenchModel
    @State private var selection: String?
    @State private var hoveredID: String?
    @FocusState private var listFocused: Bool
    @State private var availableFiles: [String: URL] = [:]
    @State private var editor: FileTemplateEditor.Mode?
    @State private var pendingDeletion: FileTemplate?
    @State private var showingDeletion = false
    @State private var errorMessage: String?

    private var templates: [FileTemplate] { model.config?.fileTemplates ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button {
                    openTemplatesFolder()
                } label: {
                    Label("Open Templates Folder in Finder", systemImage: "folder")
                        .labelStyle(.iconOnly)
                }
                .help("Open Templates Folder in Finder")
                .accessibilityLabel("Open Templates Folder in Finder")
                .disabled(model.store == nil)

                Spacer()
                Button {
                    editor = .create
                } label: {
                    Label("Blank Template…", systemImage: "plus")
                }
                .disabled(!model.canEditConfig)
                Button {
                    importFile()
                } label: {
                    Label("Import File…", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canEditConfig)
            }
            .padding(12)

            Divider()
            templateList
        }
        .onChange(of: templates, initial: true) { _, updated in
            if let selection, !updated.contains(where: { $0.id == selection }) {
                self.selection = updated.first?.id
            }
            refreshFiles()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshFiles()
        }
        .sheet(item: $editor, onDismiss: refreshFiles) { mode in
            FileTemplateEditor(mode: mode) { change in
                try model.updateFileTemplates(change)
                if case .create = mode { selection = templates.last?.id }
            }
        }
        .confirmationDialog("Delete this template?", isPresented: $showingDeletion, presenting: pendingDeletion) { template in
            Button("Delete Template", role: .destructive) {
                perform(.delete(id: template.id))
            }
        } message: { template in
            Text("Remove “\(template.name)” from File Templates and delete its file if no other template uses it.")
        }
        .alert("File Templates", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: errorMessage ?? "")
        }
    }

    private var templateList: some View {
        List(selection: $selection) {
            ForEach(templates) { template in
                row(for: template)
                    .tag(template.id)
                    .moveDisabled(!model.canEditConfig)
            }
            .onMove(perform: move)
        }
        .listStyle(.inset(alternatesRowBackgrounds: true))
        .focused($listFocused)
        .accessibilityLabel("File Templates")
        .accessibilityHint("Use the arrow keys to select templates, Option–Up or Option–Down to reorder, Space to toggle, and Command–Delete to remove.")
        .onChange(of: listFocused) { _, focused in
            if focused && selection == nil { selection = templates.first?.id }
        }
        .onKeyPress(keys: [.upArrow, .downArrow, .space, .delete, .deleteForward], phases: .down, action: handleKey)
        .overlay {
            if templates.isEmpty, model.config != nil {
                ContentUnavailableView("No File Templates", systemImage: "doc.on.doc",
                                       description: Text("Create a blank template or import a file to use it in Finder."))
            }
        }
    }

    private func row(for template: FileTemplate) -> some View {
        let file = availableFiles[template.id]
        let fileExtension = file?.pathExtension ?? template.extension
        let type = UTType(filenameExtension: fileExtension) ?? .data

        let isActive = selection == template.id || hoveredID == template.id

        return HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(for: type))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 30, height: 32)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: template.name)
                    .fontWeight(.medium)
                    .lineLimit(1)
                Text(verbatim: template.filename)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if file == nil {
                    Label("Template File Missing", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.primary, Color(nsColor: .systemOrange))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)

            if file == nil {
                Button("Rebind File…") {
                    rebind(template)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!model.canEditConfig)
            }
            if isActive {
                Button {
                    selection = template.id
                    editor = .edit(template)
                } label: {
                    Label("Edit Template…", systemImage: "pencil")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
                .help("Edit Template…")
                .accessibilityLabel("Edit \(template.name)")
                .disabled(!model.canEditConfig)

                Menu {
                    templateActions(template)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Actions for \(template.name)")
                .accessibilityHint("Opens commands for moving or deleting this template")
                .disabled(!model.canEditConfig)
            }

            Toggle("Enable \(template.name) (\(template.filename))", isOn: Binding(
                get: { template.isEnabled },
                set: { perform(.setEnabled(id: template.id, $0)) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .accessibilityHint("Controls whether this template appears in Finder")
            .disabled(!model.canEditConfig)
        }
        .padding(.vertical, 5)
        .onHover { inside in
            if inside { hoveredID = template.id } else if hoveredID == template.id { hoveredID = nil }
        }
        .contextMenu { templateActions(template) }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func templateActions(_ template: FileTemplate) -> some View {
        if let index = templates.firstIndex(where: { $0.id == template.id }) {
            Button("Move Up", systemImage: "arrow.up") { moveTemplate(at: index, by: -1) }
                .disabled(index == templates.startIndex)
            Button("Move Down", systemImage: "arrow.down") { moveTemplate(at: index, by: 1) }
                .disabled(index + 1 == templates.endIndex)
        }
        Divider()
        Button("Delete Template…", role: .destructive) { confirmDeletion(of: template) }
            .disabled(!model.canEditConfig)
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        guard listFocused, model.canEditConfig, editor == nil, !showingDeletion, errorMessage == nil,
              let index = templates.firstIndex(where: { $0.id == selection }) else { return .ignored }
        let template = templates[index]
        let modifiers = press.modifiers.subtracting([.capsLock, .numericPad])
        switch (press.key, modifiers) {
        case (.upArrow, .option):
            moveTemplate(at: index, by: -1)
        case (.downArrow, .option):
            moveTemplate(at: index, by: 1)
        case (.space, []):
            perform(.setEnabled(id: template.id, !template.isEnabled))
        case (.delete, .command), (.deleteForward, .command):
            confirmDeletion(of: template)
        default:
            return .ignored
        }
        return .handled
    }

    private func moveTemplate(at index: Int, by offset: Int) {
        let destination = index + offset
        guard templates.indices.contains(destination) else { return }
        var order = Array(templates.indices)
        order.swapAt(index, destination)
        perform(.reorder(order))
    }

    private func move(from source: IndexSet, to destination: Int) {
        guard model.canEditConfig else { return }
        var order = Array(templates.indices)
        order.move(fromOffsets: source, toOffset: destination)
        if order != Array(templates.indices) { perform(.reorder(order)) }
    }

    private func confirmDeletion(of template: FileTemplate) {
        selection = template.id
        pendingDeletion = template
        showingDeletion = true
    }

    private func importFile() {
        guard let source = chooseFile(title: "Import File as Template", prompt: "Import") else { return }
        let filename = source.lastPathComponent
        perform(.add(name: (filename as NSString).deletingPathExtension, filename: filename, contents: .file(source)))
        if errorMessage == nil { selection = templates.last?.id }
    }

    private func rebind(_ template: FileTemplate) {
        guard let source = chooseFile(title: "Rebind Template File", prompt: "Rebind") else { return }
        perform(.rebind(id: template.id, source: source))
        selection = template.id
    }

    private func chooseFile(title: LocalizedStringResource, prompt: LocalizedStringResource) -> URL? {
        let panel = NSOpenPanel()
        panel.title = String(localized: title)
        panel.prompt = String(localized: prompt)
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func openTemplatesFolder() {
        do {
            guard let folder = try model.store?.prepareTemplatesDirectory(), NSWorkspace.shared.open(folder) else {
                errorMessage = String(localized: "Rightly could not open the Templates folder in Finder.")
                return
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func perform(_ change: FileTemplateChange) {
        guard model.canEditConfig else { return }
        do {
            try model.updateFileTemplates(change)
        } catch {
            errorMessage = error.localizedDescription
        }
        refreshFiles()
    }

    private func refreshFiles() {
        var files: [String: URL] = [:]
        if let store = model.store {
            for template in templates {
                files[template.id] = try? store.templateFileURL(for: template.relativePath)
            }
        }
        availableFiles = files
    }
}
