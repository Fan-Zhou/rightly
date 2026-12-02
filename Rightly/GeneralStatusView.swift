import AppKit
import RightlyCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct GeneralStatusView: View {
    @ObservedObject var model: HostWorkbenchModel
    @ObservedObject var diagnostics: HostDiagnostics
    @State private var importRequest: ConfigImportRequest?
    @State private var showingFilePanel = false
    @State private var operationError: String?

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    FinderExtensionStatus(diagnostics: diagnostics)
                } label: {
                    Text(.init("general.finderExtension", defaultValue: "Finder Extension"))
                }
                LabeledContent {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(helperRegistrationStatus(diagnostics.helperStatus))
                        if let ping = diagnostics.helperPing {
                            Text(.init("general.helper.version", defaultValue: "Version \(ping.version) (\(ping.build)), PID \(String(ping.pid))"))
                                .foregroundStyle(.secondary)
                        } else if let error = diagnostics.helperError {
                            Text(verbatim: error).foregroundStyle(.secondary)
                        } else if diagnostics.checkingHelper {
                            Text(.init("general.helper.pinging", defaultValue: "Checking connection…"))
                                .foregroundStyle(.secondary)
                        }
                    }
                } label: {
                    Text(.init("general.helper", defaultValue: "Action Helper"))
                }
                if diagnostics.copyURLs.count > 1 {
                    VStack(alignment: .leading, spacing: 6) {
                        Label {
                            Text(.init("general.copies.title", defaultValue: "Multiple copies of Rightly found"))
                        } icon: {
                            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                        }
                        Text(.init("general.copies.description", defaultValue: "Keep one copy in Applications, remove the other copies, and reopen Rightly from Applications."))
                            .foregroundStyle(.secondary)
                        ForEach(diagnostics.copyURLs, id: \.self) { url in
                            Text(verbatim: url.path).textSelection(.enabled)
                        }
                    }
                }
                LabeledContent {
                    Button(action: restartFinder) {
                        Text(.init("general.finder.restart", defaultValue: "Restart Finder"))
                    }
                    .disabled(diagnostics.restartingFinder)
                } label: {
                    Text(.init("general.finder.refresh", defaultValue: "Finder menu refresh"))
                    Text(.init("general.finder.refreshHint", defaultValue: "If the menu looks out of date, restart Finder after any file operations finish."))
                }
            } header: {
                Text(.init("general.status", defaultValue: "Status"))
            }

            Section {
                Toggle(isOn: networkVolumes) {
                    Text(.init("general.networkVolumes", defaultValue: "Monitor network volumes"))
                    Text(.init("general.networkVolumesHint", defaultValue: "Show Rightly’s menu items on network shares such as SMB, NFS, and AFP."))
                }
                LabeledContent {
                    Menu {
                        ForEach(AppDiscoveryService().officialTerminals(), id: \.bundleIdentifier) { app in
                            Button {
                                selectTerminal(app)
                            } label: {
                                if app.bundleIdentifier == model.config?.settings.defaultTerminal.bundleIdentifier {
                                    Label(terminalName(app), systemImage: "checkmark")
                                } else {
                                    Text(verbatim: terminalName(app))
                                }
                            }
                        }
                        Divider()
                        Button(action: chooseTerminal) {
                            Text(.init("general.terminal.choose", defaultValue: "Choose Other App…"))
                        }
                    } label: {
                        if let terminal = model.config?.settings.defaultTerminal {
                            Text(verbatim: terminalName(terminal))
                        } else {
                            Text(.init("general.terminal.unavailable", defaultValue: "Unavailable"))
                        }
                    }
                } label: {
                    Text(.init("general.terminal", defaultValue: "Default terminal"))
                    Text(.init("general.terminal.hint", defaultValue: "Used when adding an Open in Terminal menu item."))
                }
            } header: {
                Text(.init("general.settings", defaultValue: "Settings"))
            }
            .disabled(!model.canEditConfig || showingFilePanel)

            Section {
                LabeledContent {
                    HStack {
                        Button(action: exportConfig) {
                            Text(.init("config.export", defaultValue: "Export JSON…"))
                        }
                        .disabled(model.config == nil)
                        Button(action: selectImport) {
                            Text(.init("config.import", defaultValue: "Import JSON…"))
                        }
                        .disabled(!model.canEditConfig)
                    }
                    .disabled(showingFilePanel)
                } label: {
                    Text(.init("config.transfer", defaultValue: "Menu layout and settings"))
                    Text(.init("config.transferHint", defaultValue: "Export includes template references. The template files stay on this Mac."))
                }
            } header: {
                Text(.init("config.section", defaultValue: "Configuration"))
            }
        }
        .formStyle(.grouped)
        .sheet(item: $importRequest) { request in
            ConfigImportSheet(request: request) { disableActions in
                try model.commitImport(request.review.withCustomActionsDisabled(disableActions))
            }
        }
        .alert(
            Text(.init("general.operationError", defaultValue: "Rightly couldn’t complete the operation")),
            isPresented: Binding(get: { operationError != nil }, set: { if !$0 { operationError = nil } })
        ) {
            Button(role: .cancel) { operationError = nil } label: {
                Text(.init("general.ok", defaultValue: "OK"))
            }
        } message: {
            Text(verbatim: operationError ?? "")
        }
    }

    private var networkVolumes: Binding<Bool> {
        Binding(get: { model.config?.settings.monitorNetworkVolumes ?? false }) { monitor in
            guard var config = model.config else { return }
            config.settings.monitorNetworkVolumes = monitor
            perform { try model.saveConfiguration(config) }
        }
    }

    private func selectTerminal(_ app: AppReference) {
        guard var config = model.config else { return }
        config.settings.defaultTerminal = app
        perform { try model.saveConfiguration(config) }
    }

    private func terminalName(_ app: AppReference) -> String {
        switch app.bundleIdentifier {
        case "com.mitchellh.ghostty": return "Ghostty"
        case "com.cmuxterm.app": return "cmux"
        case "dev.warp.Warp-Stable": return "Warp"
        case AppReference.terminal.bundleIdentifier: return "Terminal"
        default:
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleIdentifier)
                ?? app.lastKnownPath.map { URL(fileURLWithPath: $0) }
            return url?.deletingPathExtension().lastPathComponent ?? app.bundleIdentifier
        }
    }

    private func chooseTerminal() {
        let panel = makeOpenPanel(type: .applicationBundle)
        present(panel) { url in
            guard let bundle = Bundle(url: url),
                  let identifier = bundle.bundleIdentifier,
                  bundle.executableURL != nil else { throw FileSelectionError.invalidApp }
            selectTerminal(.init(bundleIdentifier: identifier, lastKnownPath: url.path))
        }
    }

    private func exportConfig() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "config.json"
        present(panel) { url in
            guard let store = model.store else { return }
            try store.exportJSON().write(to: url, options: .atomic)
        }
    }

    private func selectImport() {
        present(makeOpenPanel(type: .json)) { url in
            guard let store = model.store else { return }
            let review = try store.prepareImport(from: url)
            importRequest = ConfigImportRequest(source: url, review: review)
        }
    }

    private func makeOpenPanel(type: UTType) -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [type]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        return panel
    }

    private func present(_ panel: NSSavePanel, useURL: @escaping (URL) throws -> Void) {
        guard let window = NSApp.keyWindow else { return }
        showingFilePanel = true
        panel.beginSheetModal(for: window) { response in
            showingFilePanel = false
            guard response == .OK, let url = panel.url else { return }
            perform { try useURL(url) }
        }
    }

    private func perform(_ action: () throws -> Void) {
        do { try action() } catch { operationError = error.localizedDescription }
    }

    private func restartFinder() {
        Task {
            do { try await diagnostics.restartFinder() } catch { operationError = error.localizedDescription }
        }
    }
}

private enum FileSelectionError: LocalizedError {
    case invalidApp

    var errorDescription: String? {
        String(localized: "general.terminal.invalidApp", defaultValue: "Choose a valid macOS application bundle.")
    }
}
