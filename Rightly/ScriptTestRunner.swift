import AppKit
import RightlyCore
import SwiftUI

struct ScriptTestRunner: View {
    let action: ActionDefinition
    @State private var testURLs: [URL] = []
    @State private var useFolderBackground = false
    @State private var isRunning = false
    @State private var lastRun: Run?

    private var canUseFolderBackground: Bool {
        guard testURLs.count == 1, let first = testURLs.first,
              let values = try? first.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]) else { return false }
        return values.isDirectory == true && values.isPackage != true
    }

    var body: some View {
        InspectorSection("Test Run") {
            HStack {
                Button("Choose Test Items…", systemImage: "folder", action: chooseTestItems)
                    .disabled(isRunning)
                Spacer(minLength: 4)
                if isRunning {
                    ProgressView().controlSize(.small).accessibilityLabel("Running script")
                }
                Button("Run Test", systemImage: "play.fill", action: runTest)
                    .disabled(testURLs.isEmpty || isRunning)
            }
            if let first = testURLs.first {
                Text(verbatim: testURLs.count == 1 ? first.lastPathComponent : String(localized: "\(testURLs.count) items selected"))
                    .lineLimit(1)
                    .help(testURLs.map(\.path).joined(separator: "\n"))
            } else {
                Text("Choose local files or folders for the test.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if canUseFolderBackground {
                Toggle("Use as Folder Background", isOn: $useFolderBackground)
                    .disabled(isRunning)
                    .onChange(of: useFolderBackground) { lastRun = nil }
            }
            if let lastRun, lastRun.action == action {
                resultView(lastRun.result)
            }
        }
    }

    private func chooseTestItems() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Choose Test Items")
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK else { return }
            testURLs = panel.urls
            useFolderBackground = false
            lastRun = nil
        }
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window, completionHandler: finish)
        } else {
            panel.begin(completionHandler: finish)
        }
    }

    private func runTest() {
        guard !isRunning else { return }
        guard let request = ActionExecutionRequest(testing: action, selectedURLs: testURLs,
                                                   useFolderBackground: useFolderBackground) else {
            lastRun = Run(action: action, result: .init(success: false, errorMessage: String(localized: "Choose valid test items.")))
            return
        }
        isRunning = true
        lastRun = nil
        Task {
            let executor = ActionExecutor(environment: MacSystemEnvironment(requestNotificationAuthorization: true))
            let result = await executor.execute(request)
            lastRun = Run(action: request.action, result: result)
            isRunning = false
        }
    }

    private func resultView(_ result: ActionExecutionResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Label(result.exitCode.map { String(localized: "Exit code \($0)") } ?? String(localized: "No exit code"),
                      systemImage: result.success ? "checkmark.circle" : "exclamationmark.circle")
                    .fontWeight(.medium)
                Spacer()
                Text("\(result.durationMs) ms").foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            if let error = result.errorMessage {
                Text(verbatim: error).foregroundStyle(.secondary)
            }
            output("Standard Output", result.stdout)
            output("Standard Error", result.stderr)
        }
        .font(.caption)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
    }

    private func output(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).fontWeight(.semibold)
            if value.isEmpty {
                Text("No output").foregroundStyle(.secondary)
            } else {
                ScrollView {
                    Text(verbatim: value)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 110)
            }
        }
    }

    private struct Run {
        let action: ActionDefinition
        let result: ActionExecutionResult
    }
}
