import AppKit
import RightlyCore
import SwiftUI

struct SystemFinderExtensionsView: View {
    @ObservedObject var extensionsModel: SystemFinderExtensionsModel
    @ObservedObject var diagnostics: HostDiagnostics
    let onManageRightly: () -> Void

    var body: some View {
        Form {
            Section {
                HStack(spacing: 10) {
                    Text(.init("extensions.subtitle", defaultValue: "Manage FinderSync extensions registered on this Mac."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        Task { await extensionsModel.refresh() }
                    } label: {
                        Label {
                            Text(.init("extensions.refresh", defaultValue: "Refresh"))
                        } icon: {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(extensionsModel.isLoading)
                    FinderRefreshButton(diagnostics: diagnostics)
                }

                if let error = extensionsModel.errorMessage {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color(nsColor: .systemOrange))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: error)
                                .font(.callout)
                            HStack(spacing: 8) {
                                Button(.init("extensions.retry", defaultValue: "Retry")) {
                                    Task { await extensionsModel.refresh() }
                                }
                                Button(.init("extensions.openSystemSettings", defaultValue: "Open System Settings")) {
                                    diagnostics.openExtensionSettings()
                                }
                            }
                            .controlSize(.small)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
            }

            if extensionsModel.extensions.isEmpty && extensionsModel.hasLoadedOnce {
                Section {
                    ContentUnavailableView {
                        Label {
                            Text(.init("extensions.empty.title", defaultValue: "No Finder Extensions Found"))
                        } icon: {
                            Image(systemName: "puzzlepiece.extension")
                        }
                    } description: {
                        Text(.init("extensions.empty.description", defaultValue: "No FinderSync extensions are currently registered with macOS."))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                }
            } else {
                if !extensionsModel.enabledExtensions.isEmpty {
                    Section {
                        ForEach(extensionsModel.enabledExtensions) { item in
                            ExtensionRow(
                                item: item,
                                model: extensionsModel,
                                onManageRightly: onManageRightly
                            )
                        }
                    } header: {
                        Text(.init("extensions.section.enabled", defaultValue: "Enabled (\(extensionsModel.enabledExtensions.count))"))
                    }
                }

                if !extensionsModel.disabledExtensions.isEmpty {
                    Section {
                        ForEach(extensionsModel.disabledExtensions) { item in
                            ExtensionRow(
                                item: item,
                                model: extensionsModel,
                                onManageRightly: onManageRightly
                            )
                        }
                    } header: {
                        Text(.init("extensions.section.disabled", defaultValue: "Disabled (\(extensionsModel.disabledExtensions.count))"))
                    }
                }
            }

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(.init("extensions.footer.note", defaultValue: "macOS built-in Finder menu items cannot be hidden by third-party apps. You can manage Finder extensions, Quick Actions, and Services in System Settings."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Button(.init("extensions.footer.finderSettings", defaultValue: "Finder Extensions Settings…")) {
                            diagnostics.openExtensionSettings()
                        }
                        Button(.init("extensions.footer.servicesSettings", defaultValue: "Keyboard Services Settings…")) {
                            extensionsModel.openServicesSettings()
                        }
                    }
                    .controlSize(.small)
                }
                .padding(.vertical, 2)
            } header: {
                Text(.init("extensions.section.system", defaultValue: "System Settings"))
            }
        }
        .formStyle(.grouped)
        .task {
            await extensionsModel.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await extensionsModel.refresh() }
        }
    }
}

private struct ExtensionRow: View {
    let item: SystemFinderExtension
    @ObservedObject var model: SystemFinderExtensionsModel
    let onManageRightly: () -> Void

    private var isBusy: Bool {
        model.inFlightBundleIDs.contains(item.bundleID)
    }

    private var subtitleText: String {
        var parts: [String] = []
        if let host = item.hostAppName, host != item.displayName {
            parts.append(host)
        }
        parts.append(item.revealTargetURL.path)
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: model.icon(for: item))
                .resizable()
                .frame(width: 32, height: 32)
                .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(verbatim: item.displayName)
                        .fontWeight(.medium)
                        .lineLimit(1)

                    if let version = item.version {
                        Text(verbatim: version)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if item.isRightlySelf {
                        BadgePill(
                            text: Text(.init("extensions.badge.currentApp", defaultValue: "Current App")),
                            tint: .accentColor
                        )
                    }

                    if item.hasDuplicateConflict {
                        BadgePill(
                            text: Text(.init("extensions.badge.duplicates", defaultValue: "\(item.duplicateURLs.count) copies")),
                            tint: Color(nsColor: .systemOrange)
                        )
                        .help(item.duplicateURLs.map(\.path).joined(separator: "\n"))
                    }

                    if item.isStalePath {
                        BadgePill(
                            text: Text(.init("extensions.badge.missing", defaultValue: "Missing file")),
                            tint: Color(nsColor: .systemRed)
                        )
                    }
                }

                Text(verbatim: subtitleText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(item.extensionURL.path)
            }

            Spacer(minLength: 8)

            Button {
                model.revealInFinder(item)
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.borderless)
            .disabled(!model.canReveal(item))
            .help(Text(.init("extensions.revealInFinder", defaultValue: "Reveal in Finder")))
            .accessibilityLabel(Text(.init("extensions.revealInFinder", defaultValue: "Reveal in Finder")))

            if item.isRightlySelf {
                Button(.init("extensions.manageInGeneral", defaultValue: "Manage in General")) {
                    onManageRightly()
                }
                .controlSize(.small)
                .help(Text(.init("extensions.selfLockedHint", defaultValue: "Rightly’s own Finder Extension is managed in General & Status.")))
            } else {
                HStack(spacing: 6) {
                    if isBusy {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { item.isEnabled },
                            set: { newValue in
                                Task { await model.setEnabled(newValue, for: item) }
                            }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .disabled(isBusy)
                    .accessibilityLabel(Text(verbatim: item.displayName))
                }
            }
        }
        .padding(.vertical, 2)
    }
}

private struct BadgePill: View {
    let text: Text
    let tint: Color

    var body: some View {
        text
            .font(.caption2.weight(.medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(tint.opacity(0.14), in: Capsule())
    }
}
