import AppKit
import RightlyCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct GeneralStatusView: View {
    @EnvironmentObject private var updates: HostUpdates
    @ObservedObject var model: HostWorkbenchModel
    @ObservedObject var diagnostics: HostDiagnostics
    @State private var importRequest: ConfigImportRequest?
    @State private var showingFilePanel = false
    @State private var operationError: String?
    @State private var showingHelperInfo = false
    @State private var showingTransferInfo = false

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    FinderExtensionStatus(diagnostics: diagnostics)
                } label: {
                    Label {
                        Text(.init("general.finderExtension", defaultValue: "Finder Extension"))
                    } icon: {
                        Image(systemName: "puzzlepiece.extension")
                    }
                }
                LabeledContent {
                    VStack(alignment: .trailing, spacing: 4) {
                        HStack(spacing: 6) {
                            HelperHealthStatus(diagnostics: diagnostics)
                            if let ping = diagnostics.helperPing {
                                let versionText = Text(.init("general.helper.version", defaultValue: "Version \(ping.version) (\(ping.build)), PID \(String(ping.pid))"))
                                Button {
                                    showingHelperInfo.toggle()
                                } label: {
                                    Image(systemName: "info.circle")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Text(.init("general.helper", defaultValue: "Action Helper")))
                                .help(versionText)
                                .popover(isPresented: $showingHelperInfo, arrowEdge: .trailing) {
                                    versionText
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                        .padding(10)
                                }
                            }
                        }
                        if diagnostics.helperStatus == .enabled {
                            Text(helperRegistrationStatus(diagnostics.helperStatus))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if let error = diagnostics.helperError {
                            Text(verbatim: error)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } label: {
                    Label {
                        Text(.init("general.helper", defaultValue: "Action Helper"))
                    } icon: {
                        Image(systemName: "gearshape.2")
                    }
                }
                if diagnostics.copyURLs.count > 1 {
                    VStack(alignment: .leading, spacing: 6) {
                        Label {
                            Text(.init("general.copies.title", defaultValue: "Multiple copies of Rightly found"))
                        } icon: {
                            Image(systemName: "exclamationmark.triangle").foregroundStyle(Color(nsColor: .systemOrange))
                        }
                        Text(.init("general.copies.description", defaultValue: "Keep one copy in Applications, remove the other copies, and reopen Rightly from Applications."))
                            .foregroundStyle(.secondary)
                        ForEach(diagnostics.copyURLs, id: \.self) { url in
                            Text(verbatim: url.path).textSelection(.enabled)
                        }
                    }
                }
                LabeledContent {
                    FinderRefreshButton(diagnostics: diagnostics)
                        .help(Text(.init("general.finder.refreshHint", defaultValue: "If the menu looks out of date, restart Finder after any file operations finish.")))
                } label: {
                    Label {
                        Text(.init("general.finder.refresh", defaultValue: "Finder menu refresh"))
                    } icon: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                LabeledContent {
                    CheckForUpdatesButton(updates: updates)
                } label: {
                    Label {
                        Text(.init("updates.title", defaultValue: "Software Updates"))
                    } icon: {
                        Image(systemName: "arrow.down.circle")
                    }
                }
            } header: {
                Text(.init("general.status", defaultValue: "Status"))
            }

            Section {
                Toggle(isOn: networkVolumes) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(.init("general.networkVolumes", defaultValue: "Monitor network volumes"))
                            Text(.init("general.networkVolumesHint", defaultValue: "Show Rightly’s menu items on network shares such as SMB, NFS, and AFP."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "network")
                    }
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
                                    terminalLabel(app)
                                }
                            }
                        }
                        Divider()
                        Button(action: chooseTerminal) {
                            Text(.init("general.terminal.choose", defaultValue: "Choose Other App…"))
                        }
                    } label: {
                        if let terminal = model.config?.settings.defaultTerminal {
                            terminalLabel(terminal)
                        } else {
                            Text(.init("general.terminal.unavailable", defaultValue: "Unavailable"))
                        }
                    }
                } label: {
                    Label {
                        Text(.init("general.terminal", defaultValue: "Default terminal"))
                    } icon: {
                        Image(systemName: "terminal")
                    }
                    .help(Text(.init("general.terminal.hint", defaultValue: "Used when adding an Open in Terminal menu item.")))
                }
            } header: {
                Text(.init("general.settings", defaultValue: "Settings"))
            }
            .disabled(!model.canEditConfig || showingFilePanel)

            Section {
                LabeledContent {
                    HStack {
                        Button(action: exportConfig) {
                            Label {
                                Text(.init("config.export", defaultValue: "Export JSON…"))
                            } icon: {
                                Image(systemName: "square.and.arrow.up")
                            }
                        }
                        .disabled(model.config == nil)
                        Button(action: selectImport) {
                            Label {
                                Text(.init("config.import", defaultValue: "Import JSON…"))
                            } icon: {
                                Image(systemName: "square.and.arrow.down")
                            }
                        }
                        .disabled(!model.canEditConfig)
                    }
                    .disabled(showingFilePanel)
                } label: {
                    HStack(spacing: 4) {
                        Label {
                            Text(.init("config.transfer", defaultValue: "Menu layout and settings"))
                        } icon: {
                            Image(systemName: "arrow.up.arrow.down")
                        }
                        let transferHint = Text(.init("config.transferHint", defaultValue: "Export includes template references. The template files stay on this Mac."))
                        Button {
                            showingTransferInfo.toggle()
                        } label: {
                            Image(systemName: "info.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(.init("config.transfer", defaultValue: "Menu layout and settings")))
                        .help(transferHint)
                        .popover(isPresented: $showingTransferInfo, arrowEdge: .trailing) {
                            transferHint
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: 230, alignment: .leading)
                                .padding(10)
                        }
                    }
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
            let url = AppDiscoveryService().applicationURL(for: app)
            return url?.deletingPathExtension().lastPathComponent ?? app.bundleIdentifier
        }
    }

    @ViewBuilder
    private func terminalLabel(_ app: AppReference) -> some View {
        if let url = AppDiscoveryService().applicationURL(for: app) {
            Label {
                Text(verbatim: terminalName(app))
            } icon: {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .scaledToFit()
                    .frame(width: 16, height: 16)
            }
        } else {
            Text(verbatim: terminalName(app))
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
}

private enum FileSelectionError: LocalizedError {
    case invalidApp

    var errorDescription: String? {
        String(localized: "general.terminal.invalidApp", defaultValue: "Choose a valid macOS application bundle.")
    }
}
