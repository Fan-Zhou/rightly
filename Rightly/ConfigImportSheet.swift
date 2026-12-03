import RightlyCore
import SwiftUI

struct ConfigImportRequest: Identifiable {
    var id: URL { source }
    let source: URL
    let review: ConfigImportReview
}

struct ConfigImportSheet: View {
    let request: ConfigImportRequest
    let onImport: (Bool) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var disableActions = true
    @State private var importError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(.init("config.review.title", defaultValue: "Replace your configuration?"))
                .font(.title2.bold())
            Text(verbatim: request.source.path)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            Text(.init("config.review.backup", defaultValue: "Rightly will back up your current configuration before importing this file."))
            if !request.review.customActions.isEmpty {
                Label {
                    Text(.init("config.review.scripts", defaultValue: "Review imported Custom Actions"))
                } icon: {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(Color(nsColor: .systemOrange))
                }
                .font(.headline)
                Text(.init("config.review.risk", defaultValue: "Custom Actions can run scripts with your user permissions. Only enable scripts from sources you trust and whose code you have reviewed."))
                let windowLayout = MenuLayoutEditor(request.review.config.menuLayout)
                let sidebarLayout = MenuLayoutEditor(request.review.config.sidebarMenuLayout)
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(request.review.customActions.indices, id: \.self) { index in
                            let action = request.review.customActions[index]
                            let layout = action.surface == .sidebar ? sidebarLayout : windowLayout
                            let title = layout.item(action.id)?.displayTitle ?? action.name
                            Text(verbatim: title)
                                .textSelection(.enabled)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                }
                .frame(minHeight: 40, maxHeight: 165)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                Toggle(isOn: $disableActions) {
                    Text(.init("config.review.disableScripts", defaultValue: "Disable imported scripts until I review and enable them"))
                }
            }
            if !request.review.missingFileTemplates.isEmpty {
                let count = request.review.missingFileTemplates.count
                Text(.init("config.review.missingTemplates", defaultValue: "Missing template files: \(count). Rebind them in File Templates."))
                    .foregroundStyle(.secondary)
            }
            if let importError {
                Label { Text(verbatim: importError) } icon: { Image(systemName: "exclamationmark.circle") }
                    .foregroundStyle(Color(nsColor: .systemRed))
            }
            HStack {
                Spacer()
                Button(role: .cancel) { dismiss() } label: {
                    Text(.init("config.review.cancel", defaultValue: "Cancel"))
                }
                .keyboardShortcut(.cancelAction)
                Button(action: importConfiguration) {
                    Text(.init("config.review.replace", defaultValue: "Replace Configuration"))
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 510)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func importConfiguration() {
        do {
            try onImport(disableActions)
            dismiss()
        } catch {
            importError = error.localizedDescription
        }
    }
}
