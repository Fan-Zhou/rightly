import SwiftUI

struct FinderRefreshButton: View {
    @ObservedObject var diagnostics: HostDiagnostics
    @State private var confirming = false
    @State private var restartError: String?

    var body: some View {
        Button {
            confirming = true
        } label: {
            Label {
                Text(.init("finder.refresh.button", defaultValue: "Refresh Finder…"))
            } icon: {
                Image(systemName: "arrow.clockwise")
            }
        }
        .accessibilityHint("Opens a confirmation before restarting Finder")
        .disabled(diagnostics.restartingFinder)
        .confirmationDialog(
            Text(.init("finder.refresh.confirmation", defaultValue: "Restart Finder?")),
            isPresented: $confirming,
            titleVisibility: .visible
        ) {
            Button {
                Task {
                    do { try await diagnostics.restartFinder() }
                    catch { restartError = error.localizedDescription }
                }
            } label: {
                Text(.init("finder.refresh.confirm", defaultValue: "Restart Finder"))
            }
        } message: {
            Text(.init("finder.refresh.message", defaultValue: "Finish any Finder file operations before restarting."))
        }
        .alert(
            Text(.init("finder.refresh.error", defaultValue: "Couldn’t restart Finder")),
            isPresented: Binding(get: { restartError != nil }, set: { if !$0 { restartError = nil } })
        ) {
            Button(role: .cancel) { restartError = nil } label: {
                Text(.init("general.ok", defaultValue: "OK"))
            }
        } message: {
            Text(verbatim: restartError ?? "")
        }
    }
}
