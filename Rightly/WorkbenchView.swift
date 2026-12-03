import AppKit
import RightlyCore
import SwiftUI

struct WorkbenchView: View {
    private enum Page: CaseIterable, Identifiable {
        case menu, templates, general

        var id: Self { self }

        var title: LocalizedStringResource {
            switch self {
            case .menu: .init("workbench.menu", defaultValue: "Menu Layout")
            case .templates: .init("workbench.templates", defaultValue: "File Templates")
            case .general: .init("workbench.general", defaultValue: "General & Status")
            }
        }

        var symbol: String {
            switch self {
            case .menu: "list.bullet.indent"
            case .templates: "doc.on.doc"
            case .general: "gearshape"
            }
        }
    }

    @ObservedObject var model: HostWorkbenchModel
    @State private var page: Page? = .menu
    @State private var menuSurface: MenuSurface = .finderWindow
    @State private var selectedMenuItemIDs: [MenuSurface: String] = [:]

    private var selectedMenuItemID: Binding<String?> {
        Binding(
            get: { selectedMenuItemIDs[menuSurface] },
            set: { selectedMenuItemIDs[menuSurface] = $0 }
        )
    }

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: $page) { item in
                Label { Text(item.title) } icon: { Image(systemName: item.symbol) }
                    .tag(item)
            }
            .listStyle(.sidebar)
            .safeAreaInset(edge: .bottom) {
                Text(.init("workbench.closeHint", defaultValue: "Rightly quits when you close this window."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .navigationSplitViewColumnWidth(min: 165, ideal: 185, max: 240)
        } detail: {
            VStack(spacing: 0) {
                WorkbenchNotices(model: model, diagnostics: model.diagnostics)
                switch page ?? .menu {
                case .menu:
                    HSplitView {
                        MenuLayoutView(model: model, surface: $menuSurface, selection: selectedMenuItemID)
                            .frame(minWidth: 260, maxHeight: .infinity)
                        MenuInspectorView(model: model, surface: menuSurface, selection: selectedMenuItemIDs[menuSurface]) {
                            page = .templates
                        }
                        .frame(minWidth: 280, idealWidth: 330, maxHeight: .infinity)
                    }
                case .templates:
                    FileTemplatesView(model: model)
                case .general:
                    GeneralStatusView(model: model, diagnostics: model.diagnostics)
                }
            }
            .navigationTitle(Text((page ?? .menu).title))
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        page = .general
                    } label: {
                        FinderExtensionStatus(diagnostics: model.diagnostics, includeName: true)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .accessibilityHint(Text(.init("workbench.finderStatus.help", defaultValue: "Open General & Status")))
                    .help(Text(.init("workbench.finderStatus.help", defaultValue: "Open General & Status")))
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .task {
            model.loadConfiguration()
            await model.diagnostics.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.diagnostics.refresh() }
        }
    }
}

private struct WorkbenchNotices: View {
    @ObservedObject var model: HostWorkbenchModel
    @ObservedObject var diagnostics: HostDiagnostics

    var body: some View {
        ViewThatFits(in: .vertical) {
            notices
            ScrollView { notices }
                .frame(maxHeight: 240)
        }
    }

    private var notices: some View {
        VStack(alignment: .leading, spacing: 10) {
            if diagnostics.needsInstallLocation {
                NoticeRow(symbol: "arrow.down.app") {
                    Text(.init("workbench.installHint", defaultValue: "Move Rightly to Applications before enabling the Finder Extension. Then open Rightly from Applications."))
                }
            }
            if diagnostics.finderRefreshSuggested && diagnostics.extensionEnabled == true {
                NoticeRow(symbol: "arrow.clockwise") {
                    Text(.init("workbench.finderRefresh", defaultValue: "Finder may still be using an earlier copy of the Rightly extension."))
                    FinderRefreshButton(diagnostics: diagnostics)
                }
            }
            if let error = model.configError {
                NoticeRow(symbol: "exclamationmark.triangle") {
                    Text(.init("config.loadError", defaultValue: "Rightly could not load the configuration."))
                    Text(verbatim: error).foregroundStyle(.secondary)
                    Button {
                        model.loadConfiguration()
                    } label: {
                        Text(.init("config.retry", defaultValue: "Retry"))
                    }
                }
            } else if case let .recovered(backupURL) = model.configState {
                NoticeRow(symbol: "exclamationmark.triangle") {
                    Text(.init("config.recovered", defaultValue: "Rightly restored the default configuration. The damaged file was backed up here."))
                    Text(verbatim: backupURL.path).foregroundStyle(.secondary).textSelection(.enabled)
                }
            } else if case let .newerVersion(version) = model.configState {
                NoticeRow(symbol: "lock") {
                    Text(.init("config.newerVersion", defaultValue: "This configuration uses schema version \(version). Rightly is showing defaults in read-only mode. Update Rightly to edit it."))
                }
            }
            OnboardingView(diagnostics: diagnostics)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

private struct NoticeRow<Content: View>: View {
    let symbol: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: symbol).foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) { content }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
    }
}
