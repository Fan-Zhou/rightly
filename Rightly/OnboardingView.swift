import ServiceManagement
import SwiftUI

struct OnboardingView: View {
    @ObservedObject var diagnostics: HostDiagnostics
    @State private var showingManualSteps = false

    var body: some View {
        if diagnostics.isReady {
            Label {
                Text(.init("setup.ready", defaultValue: "Setup is complete. You can close this window and use Rightly in Finder."))
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(nsColor: .systemGreen))
            }
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    LabeledContent {
                        HStack {
                            HelperHealthStatus(diagnostics: diagnostics)
                            if diagnostics.helperPing == nil || diagnostics.helperVersionMismatch {
                                Button {
                                    Task { await diagnostics.refresh(retryRegistration: true) }
                                } label: {
                                    if diagnostics.helperVersionMismatch {
                                        Text(.init("setup.helper.repair", defaultValue: "Repair Action Helper"))
                                    } else {
                                        Text(.init("setup.helper.retry", defaultValue: "Retry"))
                                    }
                                }
                                .disabled(diagnostics.checkingHelper)
                            }
                            if diagnostics.helperStatus == .requiresApproval {
                                Button(action: diagnostics.openHelperSettings) {
                                    Text(.init("setup.helper.settings", defaultValue: "Open Login Items"))
                                }
                            }
                        }
                    } label: {
                        Text(.init("setup.helper.step", defaultValue: "1. Action Helper"))
                    }
                    Divider()
                    LabeledContent {
                        HStack {
                            FinderExtensionStatus(diagnostics: diagnostics)
                            if diagnostics.extensionEnabled != true {
                                Button(action: diagnostics.openExtensionSettings) {
                                    Text(.init("setup.extension.settings", defaultValue: "Open Extension Settings"))
                                }
                            }
                        }
                    } label: {
                        Text(.init("setup.extension.step", defaultValue: "2. Enable Finder Extension"))
                    }
                    if diagnostics.extensionEnabled != true {
                        DisclosureGroup(isExpanded: $showingManualSteps) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(.init("setup.extension.path", defaultValue: "macOS 14: System Settings › Privacy & Security › Extensions › Added Extensions. macOS 15 and later: System Settings › General › Login Items & Extensions. Click the info button next to File Providers."))
                                Text(.init("setup.extension.sequoiaHint", defaultValue: "On macOS 15.0 or 15.1, the extension control may be missing. Use Open Extension Settings above, or update to macOS 15.2 or later."))
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)
                        } label: {
                            Label {
                                Text(.init("setup.extension.manualSteps", defaultValue: "Manual setup path"))
                            } icon: {
                                Image(systemName: "info.circle")
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            } label: {
                Text(.init("setup.title", defaultValue: "Set up Rightly"))
            }
            .controlSize(.small)
            .font(.callout)
        }
    }
}

struct FinderExtensionStatus: View {
    @ObservedObject var diagnostics: HostDiagnostics
    var includeName = false
    var compact = false

    var body: some View {
        Label {
            if compact {
                Text(.init("status.extension.compact", defaultValue: "Finder"))
            } else if includeName {
                Text(.init("status.extension.label", defaultValue: "Finder Extension: \(String(localized: status))"))
            } else {
                Text(status)
            }
        } icon: {
            switch diagnostics.extensionEnabled {
            case true?: Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(nsColor: .systemGreen))
            case false?: Image(systemName: "exclamationmark.circle").foregroundStyle(Color(nsColor: .systemOrange))
            case nil: Image(systemName: "ellipsis.circle").foregroundStyle(.secondary)
            }
        }
        .labelStyle(.titleAndIcon)
        .accessibilityLabel(Text(.init("general.finderExtension", defaultValue: "Finder Extension")))
        .accessibilityValue(Text(status))
    }

    var statusText: LocalizedStringResource { status }

    private var status: LocalizedStringResource {
        switch diagnostics.extensionEnabled {
        case true?: .init("status.extension.enabled", defaultValue: "Enabled")
        case false?: .init("status.extension.disabled", defaultValue: "Disabled")
        case nil: .init("status.extension.checking", defaultValue: "Checking…")
        }
    }
}

struct HelperHealthStatus: View {
    @ObservedObject var diagnostics: HostDiagnostics

    var body: some View {
        if diagnostics.helperVersionMismatch {
            Label {
                Text(.init("status.helper.versionMismatch", defaultValue: "Version mismatch"))
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color(nsColor: .systemOrange))
            }
        } else if diagnostics.helperPing != nil {
            Label {
                Text(.init("status.helper.ready", defaultValue: "Ready"))
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(nsColor: .systemGreen))
            }
        } else if diagnostics.checkingHelper || diagnostics.helperStatus == nil {
            Label {
                Text(.init("status.helper.checking", defaultValue: "Checking…"))
            } icon: {
                Image(systemName: "ellipsis.circle").foregroundStyle(.secondary)
            }
        } else if diagnostics.helperStatus == .enabled {
            Label {
                Text(.init("status.helper.unreachable", defaultValue: "Unreachable"))
            } icon: {
                Image(systemName: "exclamationmark.circle").foregroundStyle(Color(nsColor: .systemOrange))
            }
        } else {
            Label {
                Text(helperRegistrationStatus(diagnostics.helperStatus))
            } icon: {
                Image(systemName: "exclamationmark.circle").foregroundStyle(Color(nsColor: .systemOrange))
            }
        }
    }
}

func helperRegistrationStatus(_ status: SMAppService.Status?) -> LocalizedStringResource {
    guard let status else { return .init("status.helper.checking", defaultValue: "Checking…") }
    switch status {
    case .enabled: return .init("status.helper.registered", defaultValue: "Registered")
    case .notRegistered: return .init("status.helper.unregistered", defaultValue: "Not registered")
    case .requiresApproval: return .init("status.helper.approval", defaultValue: "Approval required")
    case .notFound: return .init("status.helper.missing", defaultValue: "Unavailable")
    @unknown default: return .init("status.helper.unknown", defaultValue: "Unknown")
    }
}
