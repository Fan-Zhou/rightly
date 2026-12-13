import AppKit
import RightlyCore
import SwiftUI

struct WorkbenchView: View {
    private enum Page: CaseIterable, Identifiable {
        case menu, templates, extensions, general

        var id: Self { self }

        var title: LocalizedStringResource {
            switch self {
            case .menu: .init("workbench.menu", defaultValue: "Menu Layout")
            case .templates: .init("workbench.templates", defaultValue: "File Templates")
            case .extensions: .init("workbench.extensions", defaultValue: "Finder Extensions")
            case .general: .init("workbench.general", defaultValue: "General & Status")
            }
        }

        var symbol: String {
            switch self {
            case .menu: "list.bullet.indent"
            case .templates: "doc.on.doc"
            case .extensions: "puzzlepiece.extension"
            case .general: "gearshape"
            }
        }
    }

    @ObservedObject var model: HostWorkbenchModel
    @StateObject private var extensionsModel = SystemFinderExtensionsModel()
    @AppStorage("workbench.showMenuPreview") private var showMenuPreview = false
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
                            .frame(minWidth: 240, maxHeight: .infinity)
                        MenuInspectorView(model: model, surface: menuSurface, selection: selectedMenuItemIDs[menuSurface]) {
                            page = .templates
                        }
                        .frame(minWidth: 260, idealWidth: 320, maxHeight: .infinity)
                        if showMenuPreview {
                            MenuPreviewView(
                                model: model,
                                surface: menuSurface,
                                selectedMenuItemID: selectedMenuItemIDs[menuSurface]
                            ) { itemID in
                                selectedMenuItemIDs[menuSurface] = itemID
                            }
                            .frame(minWidth: 250, idealWidth: 280, maxHeight: .infinity)
                        }
                    }
                case .templates:
                    FileTemplatesView(model: model)
                case .extensions:
                    SystemFinderExtensionsView(
                        extensionsModel: extensionsModel,
                        diagnostics: model.diagnostics
                    ) {
                        page = .general
                    }
                case .general:
                    GeneralStatusView(model: model, diagnostics: model.diagnostics)
                }
            }
            .navigationTitle(Text((page ?? .menu).title))
            .toolbar {
                if (page ?? .menu) == .menu {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            showMenuPreview.toggle()
                        } label: {
                            Label {
                                Text(.init("workbench.preview", defaultValue: "Preview"))
                            } icon: {
                                Image(systemName: showMenuPreview ? "sidebar.right" : "eye")
                            }
                        }
                        .keyboardShortcut("p", modifiers: [.command, .option])
                        .accessibilityLabel(Text(.init("workbench.preview", defaultValue: "Preview")))
                        .help(Text(.init("workbench.preview.help", defaultValue: "Toggle live context menu preview (⌥⌘P)")))
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    FinderStatusToolbarButton(diagnostics: model.diagnostics) {
                        page = .general
                    }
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

private struct FinderStatusToolbarButton: View {
    @ObservedObject var diagnostics: HostDiagnostics
    let action: () -> Void

    var body: some View {
        let statusView = FinderExtensionStatus(diagnostics: diagnostics, compact: true)
        Button(action: action) {
            statusView
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .accessibilityHint(Text(.init("workbench.finderStatus.help", defaultValue: "Open General & Status")))
        .help(Text(.init("status.extension.label", defaultValue: "Finder Extension: \(String(localized: statusView.statusText))")))
    }
}

private struct WorkbenchNotices: View {
    private enum Notice: Identifiable {
        case installLocation
        case finderRefresh
        case configError(String)
        case configRecovered(URL)
        case configNewerVersion(Int)
        case onboarding

        var id: String {
            switch self {
            case .installLocation: "installLocation"
            case .finderRefresh: "finderRefresh"
            case .configError: "configError"
            case .configRecovered: "configRecovered"
            case .configNewerVersion: "configNewerVersion"
            case .onboarding: "onboarding"
            }
        }
    }

    @ObservedObject var model: HostWorkbenchModel
    @ObservedObject var diagnostics: HostDiagnostics

    private var activeNotices: [Notice] {
        var items: [Notice] = []
        if diagnostics.needsInstallLocation { items.append(.installLocation) }
        if diagnostics.finderRefreshSuggested && diagnostics.extensionEnabled == true { items.append(.finderRefresh) }
        if let error = model.configError {
            items.append(.configError(error))
        } else if case let .recovered(backupURL) = model.configState {
            items.append(.configRecovered(backupURL))
        } else if case let .newerVersion(version) = model.configState {
            items.append(.configNewerVersion(version))
        }
        items.append(.onboarding)
        return items
    }

    var body: some View {
        let items = activeNotices
        if !items.isEmpty {
            ViewThatFits(in: .vertical) {
                noticeStack(items)
                ScrollView { noticeStack(items) }
                    .frame(maxHeight: 240)
            }
        }
    }

    private func noticeStack(_ items: [Notice]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(items) { notice in
                noticeView(for: notice)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private func noticeView(for notice: Notice) -> some View {
        switch notice {
        case .installLocation:
            NoticeRow(symbol: "arrow.down.app") {
                Text(.init("workbench.installHint", defaultValue: "Move Rightly to Applications before enabling the Finder Extension. Then open Rightly from Applications."))
            }
        case .finderRefresh:
            NoticeRow(symbol: "arrow.clockwise") {
                Text(.init("workbench.finderRefresh", defaultValue: "Finder may still be using an earlier copy of the Rightly extension."))
                FinderRefreshButton(diagnostics: diagnostics)
            }
        case let .configError(error):
            NoticeRow(symbol: "exclamationmark.triangle") {
                Text(.init("config.loadError", defaultValue: "Rightly could not load the configuration."))
                Text(verbatim: error).foregroundStyle(.secondary)
                Button {
                    model.loadConfiguration()
                } label: {
                    Text(.init("config.retry", defaultValue: "Retry"))
                }
            }
        case let .configRecovered(backupURL):
            NoticeRow(symbol: "exclamationmark.triangle") {
                Text(.init("config.recovered", defaultValue: "Rightly restored the default configuration. The damaged file was backed up here."))
                Text(verbatim: backupURL.path).foregroundStyle(.secondary).textSelection(.enabled)
            }
        case let .configNewerVersion(version):
            NoticeRow(symbol: "lock") {
                Text(.init("config.newerVersion", defaultValue: "This configuration uses schema version \(version). Rightly is showing defaults in read-only mode. Update Rightly to edit it."))
            }
        case .onboarding:
            OnboardingView(diagnostics: diagnostics)
        }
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
