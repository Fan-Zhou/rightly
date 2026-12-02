import RightlyCore
import SwiftUI

struct FileTemplateEditor: View {
    enum Mode: Identifiable {
        case create
        case edit(FileTemplate)

        var id: String {
            switch self {
            case .create: "create"
            case let .edit(template): "edit:\(template.id)"
            }
        }
    }

    let mode: Mode
    let save: (FileTemplateChange) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool
    @State private var name: String
    @State private var filename: String
    @State private var fileExtension = "txt"
    @State private var contents = ""
    @State private var errorMessage: String?

    init(mode: Mode, save: @escaping (FileTemplateChange) throws -> Void) {
        self.mode = mode
        self.save = save
        switch mode {
        case .create:
            _name = State(initialValue: "")
            _filename = State(initialValue: "")
        case let .edit(template):
            _name = State(initialValue: template.name)
            _filename = State(initialValue: template.filename)
        }
    }

    private var isCreating: Bool {
        if case .create = mode { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            (isCreating ? Text("New Blank Template") : Text("Edit File Template"))
                .font(.headline)

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text("Display Name").gridColumnAlignment(.trailing)
                    TextField("Display Name", text: $name, prompt: Text("Python Script"))
                        .labelsHidden()
                        .focused($nameFocused)
                }
                GridRow {
                    if isCreating {
                        Text("File Extension")
                        TextField("File Extension", text: $fileExtension, prompt: Text(verbatim: "txt"))
                            .labelsHidden()
                    } else {
                        Text("Default Filename")
                        TextField("Default Filename", text: $filename)
                            .labelsHidden()
                    }
                }
            }

            if isCreating {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Initial Text (Optional)")
                    TextEditor(text: $contents)
                        .font(.system(.body, design: .monospaced))
                        .padding(4)
                        .frame(height: 110)
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.quaternary))
                        .accessibilityLabel("Initial Text (Optional)")
                }
            }

            if let errorMessage {
                Label {
                    Text(verbatim: errorMessage)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color(nsColor: .systemOrange))
                }
                .font(.callout)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(action: submit) { isCreating ? Text("Create Template") : Text("Save Changes") }
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 430)
        .onAppear { nameFocused = true }
    }

    private func submit() {
        let displayName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let change: FileTemplateChange
        switch mode {
        case .create:
            let entered = fileExtension.trimmingCharacters(in: .whitespacesAndNewlines)
            let suffix = entered.hasPrefix(".") ? String(entered.dropFirst()) : entered
            let newFilename = suffix.isEmpty ? displayName : "\(displayName).\(suffix)"
            change = .add(name: displayName, filename: newFilename, contents: .text(contents))
        case let .edit(template):
            change = .edit(id: template.id, name: displayName, filename: filename)
        }
        do {
            try save(change)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
