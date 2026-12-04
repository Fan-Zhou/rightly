import AppKit
import RightlyCore
import SwiftUI

struct ScriptActionEditor: View {
    @Binding var action: ActionDefinition
    @Environment(\.isEnabled) private var isEnabled
    @State private var editor = ScriptTextEditor.InsertionTarget()

    private static let variables = ["RIGHTLY_DIR", "RIGHTLY_FIRST_PATH", "RIGHTLY_PATHS", "RIGHTLY_COUNT"]

    var body: some View {
        let settings = ScriptSettings(action)
        InspectorSection("Custom Action") {
            Picker("Script Type", selection: field(\.kind)) {
                Text("Shell").tag(ScriptSettings.Kind.shell)
                Text("AppleScript").tag(ScriptSettings.Kind.appleScript)
            }
            if settings.kind == .shell {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Interpreter").fontWeight(.medium)
                    TextField("Interpreter", text: field(\.interpreter), prompt: Text(verbatim: "/bin/zsh"))
                        .textFieldStyle(.roundedBorder)
                }
                Toggle("Use Login Shell (-l)", isOn: field(\.useLoginShell))
            }
            Text("Script").fontWeight(.medium)
            ScriptTextEditor(text: field(\.source), editable: isEnabled, insertionTarget: editor)
                .frame(height: 142)
                .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(.quaternary).allowsHitTesting(false) }
                .accessibilityLabel("Script source")
            variableButtons(settings.kind)
            (settings.kind == .shell
                ? Text("Use \"$@\" for the selected paths.")
                : Text("Use on run argv to receive the selected paths."))
                .font(.caption)
                .foregroundStyle(.secondary)

            timeoutControl
            Picker("Output", selection: field(\.outputMode)) {
                Label("Silent", systemImage: "speaker.slash").tag(ActionOutputMode.silent)
                Label("System Notification", systemImage: "bell").tag(ActionOutputMode.notify)
                Label("Copy to Clipboard", systemImage: "doc.on.clipboard").tag(ActionOutputMode.clipboard)
            }
        }
        Divider()
        ScriptTestRunner(action: action)
    }

    private func variableButtons(_ kind: ScriptSettings.Kind) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 118), spacing: 5)], alignment: .leading, spacing: 5) {
            ForEach(Self.variables, id: \.self) { name in
                insertionButton(name, insert: kind == .shell ? "\"$\(name)\"" : "(system attribute \"\(name)\")")
            }
            if kind == .shell {
                insertionButton("\"$@\"", insert: "\"$@\"", help: "Use \"$@\" for the selected paths.")
            } else {
                insertionButton("on run argv", insert: "on run argv\n\t\nend run", help: "Use on run argv to receive the selected paths.")
            }
        }
    }

    private func insertionButton(_ title: String, insert: String, help: LocalizedStringKey? = nil) -> some View {
        Button { editor.insert(insert) } label: {
            Text(verbatim: title).lineLimit(1)
                .font(.system(.caption2, design: .monospaced))
        }
        .controlSize(.small)
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .accessibilityHint(help ?? LocalizedStringKey("Insert \(title) at the cursor"))
        .help(help ?? LocalizedStringKey("Insert \(title) at the cursor"))
    }

    private var timeoutControl: some View {
        let timeout = field(\.timeoutSeconds)
        return HStack {
            Toggle("Time Limit", isOn: Binding(
                get: { timeout.wrappedValue != nil }, set: { timeout.wrappedValue = $0 ? 30 : nil }
            ))
            Spacer()
            if timeout.wrappedValue != nil {
                TextField("Timeout in seconds", value: Binding(
                    get: { timeout.wrappedValue ?? 30 }, set: { timeout.wrappedValue = max(1, $0) }
                ), format: .number.grouping(.never))
                .textFieldStyle(.roundedBorder)
                .frame(width: 58)
                Text("s")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("seconds")
            }
        }
    }

    private func field<Value>(_ keyPath: WritableKeyPath<ScriptSettings, Value>) -> Binding<Value> {
        Binding(get: { ScriptSettings(action)[keyPath: keyPath] }, set: { value in
            var settings = ScriptSettings(action)
            settings[keyPath: keyPath] = value
            action = settings.definition
        })
    }
}

private struct ScriptSettings {
    enum Kind { case shell, appleScript }

    var kind = Kind.shell
    var interpreter = "/bin/zsh"
    var source = ""
    var useLoginShell = false
    var timeoutSeconds: Int? = 30
    var outputMode = ActionOutputMode.silent

    init(_ definition: ActionDefinition) {
        switch definition {
        case let .shellScript(interpreter, script, login, timeout, output):
            self.interpreter = interpreter
            source = script
            useLoginShell = login
            timeoutSeconds = timeout
            outputMode = output
        case let .appleScript(script, timeout, output):
            kind = .appleScript
            source = script
            timeoutSeconds = timeout
            outputMode = output
        default: break
        }
    }

    var definition: ActionDefinition {
        switch kind {
        case .shell:
            .shellScript(interpreter: interpreter, script: source, useLoginShell: useLoginShell,
                         timeoutSeconds: timeoutSeconds, outputMode: outputMode)
        case .appleScript:
            .appleScript(script: source, timeoutSeconds: timeoutSeconds, outputMode: outputMode)
        }
    }
}

private struct ScriptTextEditor: NSViewRepresentable {
    @Binding var text: String
    let editable: Bool
    let insertionTarget: InsertionTarget

    final class InsertionTarget {
        weak var textView: NSTextView?

        func insert(_ text: String) {
            guard let textView, textView.isEditable else { return }
            textView.window?.makeFirstResponder(textView)
            textView.insertText(text, replacementRange: textView.selectedRange())
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) { self.text = text }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            if text.wrappedValue != view.string { text.wrappedValue = view.string }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.isRichText = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        view.textContainerInset = NSSize(width: 6, height: 7)
        view.setAccessibilityLabel(String(localized: "Script source"))
        view.delegate = context.coordinator
        insertionTarget.textView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.text = $text
        guard let view = scroll.documentView as? NSTextView else { return }
        view.isEditable = editable
        if view.string != text { view.string = text }
    }
}
