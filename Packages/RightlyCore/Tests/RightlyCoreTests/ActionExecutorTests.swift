import XCTest
import RightlyCore

final class ActionExecutorTests: XCTestCase {
    func testInspectorTestSelectionPassesLiteralPathsToShellAndAppleScript() async throws {
        let root = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("sample ' file.txt")
        try Data().write(to: file)
        let actions: [ActionDefinition] = [
            .shellScript(script: #"printf '%s' "$1""#),
            .appleScript(script: "on run argv\nreturn item 1 of argv\nend run"),
        ]

        for action in actions {
            let request = try XCTUnwrap(ActionExecutionRequest(testing: action, selectedURLs: [file]))
            XCTAssertEqual(request.containerURL.path, root.path)
            let result = await ActionExecutor(environment: RecordingEnvironment()).execute(request)
            XCTAssertEqual(result.exitCode, 0, result.stderr)
            XCTAssertEqual(result.stdout.trimmingCharacters(in: .newlines), file.path)
        }

        let background = try XCTUnwrap(ActionExecutionRequest(testing: actions[0], selectedURLs: [root],
                                                               useFolderBackground: true))
        XCTAssertEqual(background.containerURL, root)
        XCTAssertTrue(background.selectedURLs.isEmpty)
    }

    func testCopyActionsShareTheFinderClipboardFormatting() async {
        let directory = URL(fileURLWithPath: "/example", isDirectory: true)
        let selected = [directory.appendingPathComponent("a b.txt"), directory.appendingPathComponent("it's.md")]
        let environment = RecordingEnvironment()
        let executor = ActionExecutor(environment: environment)

        let pathResult = await executor.execute(.init(action: .copyPath(), containerURL: directory, selectedURLs: selected))
        XCTAssertTrue(pathResult.success)
        XCTAssertEqual(environment.clipboard, "/example/a b.txt\n/example/it's.md")
        XCTAssertEqual(ActionExecutor.copyPathText(containerURL: directory, selectedURLs: []), "/example")
        XCTAssertEqual(
            ActionExecutor.copyPathText(containerURL: directory, selectedURLs: selected, shellEscape: true),
            "'/example/a b.txt'\n'/example/it'\\''s.md'"
        )

        let filenameResult = await executor.execute(.init(action: .copyFilename, containerURL: directory, selectedURLs: selected))
        XCTAssertTrue(filenameResult.success)
        XCTAssertEqual(environment.clipboard, "a b.txt\nit's.md")
        XCTAssertEqual(ActionExecutor.copyFilenameText(selectedURLs: selected), "a b.txt\nit's.md")
    }

    func testNewFileCopiesBinaryBytesBesideSelectionAndSkipsCollisions() async throws {
        let root = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let templates = root.appendingPathComponent("Templates", isDirectory: true)
        let selectedDirectory = root.appendingPathComponent("Selected", isDirectory: true)
        for directory in [templates, selectedDirectory] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        }
        let binary = Data([0, 255, 129, 13, 10])
        try binary.write(to: templates.appendingPathComponent("source.bin"))
        let original = selectedDirectory.appendingPathComponent("Name.bin")
        try Data([42]).write(to: original)
        let environment = RecordingEnvironment()
        let executor = ActionExecutor(environment: environment, templatesDirectoryURL: templates)
        let request = ActionExecutionRequest(
            action: .newFile, containerURL: root, selectedURLs: [original],
            template: .init(name: "Name", extension: "bin", relativePath: "source.bin")
        )
        for filename in ["Name 2.bin", "Name 3.bin"] {
            let result = await executor.execute(request)
            XCTAssertTrue(result.success, result.errorMessage ?? "")
            let created = selectedDirectory.appendingPathComponent(filename)
            XCTAssertEqual(environment.selection, [created])
            XCTAssertEqual(try Data(contentsOf: created), binary)
        }
        XCTAssertEqual(try Data(contentsOf: original), Data([42]))
    }

    func testConcurrentTemplateCopiesPreserveFilesDirectoriesAndSymlinks() async throws {
        let root = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let templates = root.appendingPathComponent("Templates", isDirectory: true)
        try FileManager.default.createDirectory(at: templates, withIntermediateDirectories: false)
        let bytes = Data([0, 99, 20])
        try bytes.write(to: templates.appendingPathComponent("source.bin"))
        let existingDirectory = root.appendingPathComponent("Name.bin", isDirectory: true)
        try FileManager.default.createDirectory(at: existingDirectory, withIntermediateDirectories: false)
        let existingLink = root.appendingPathComponent("Name 2.bin")
        try FileManager.default.createSymbolicLink(atPath: existingLink.path, withDestinationPath: "missing")

        let request = ActionExecutionRequest(action: .newFile, containerURL: root, templateRelativePath: "source.bin",
                                             templateFilename: "Name.bin")
        let copies = await withTaskGroup(of: ActionExecutionResult.self) { group in
            for _ in 0..<12 {
                group.addTask {
                    await ActionExecutor(environment: RecordingEnvironment(), templatesDirectoryURL: templates).execute(request)
                }
            }
            var results: [ActionExecutionResult] = []
            for await result in group { results.append(result) }
            return results
        }
        XCTAssertTrue(copies.allSatisfy(\.success), copies.compactMap(\.errorMessage).joined(separator: "\n"))
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: existingLink.path), "missing")
        XCTAssertTrue(try existingDirectory.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true)
        for number in 3...14 {
            XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("Name \(number).bin")), bytes)
        }
    }

    func testNewFileRejectsUnconfinedTemplatesAndNotifiesOnMissingFiles() async throws {
        let root = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let templates = root.appendingPathComponent("Templates", isDirectory: true)
        try FileManager.default.createDirectory(at: templates, withIntermediateDirectories: false)
        let outside = root.appendingPathComponent("external.txt")
        try Data("external".utf8).write(to: outside)
        try FileManager.default.createSymbolicLink(at: templates.appendingPathComponent("link.txt"), withDestinationURL: outside)
        try FileManager.default.createSymbolicLink(at: templates.appendingPathComponent("linked-dir"), withDestinationURL: root)
        let environment = RecordingEnvironment()
        let executor = ActionExecutor(environment: environment, templatesDirectoryURL: templates)
        for path in ["../external.txt", outside.path, "link.txt", "linked-dir/external.txt", "missing.txt"] {
            let result = await executor.execute(.init(action: .newFile, containerURL: root, templateRelativePath: path,
                                                      templateFilename: "Copied.txt"))
            XCTAssertFalse(result.success, path)
            XCTAssertEqual(environment.notifications.last, result.errorMessage)
        }
        XCTAssertEqual(environment.notifications.count, 5)
        XCTAssertTrue(environment.selection.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Copied.txt").path))
    }

    func testNewFileNotifiesWhenDestinationIsReadOnly() async throws {
        try XCTSkipIf(geteuid() == 0, "Root bypasses directory write permissions")
        let root = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let templates = root.appendingPathComponent("Templates", isDirectory: true)
        let target = root.appendingPathComponent("Read Only", isDirectory: true)
        try FileManager.default.createDirectory(at: templates, withIntermediateDirectories: false)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o555])
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path) }
        try Data().write(to: templates.appendingPathComponent("New.txt"))
        let environment = RecordingEnvironment()
        let executor = ActionExecutor(environment: environment, templatesDirectoryURL: templates)
        let result = await executor.execute(.init(action: .newFile, containerURL: target, templateRelativePath: "New.txt"))
        XCTAssertFalse(result.success)
        XCTAssertNotNil(result.errorMessage)
        XCTAssertEqual(environment.notifications, [result.errorMessage].compactMap { $0 })
        XCTAssertTrue(environment.selection.isEmpty)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: target.path).isEmpty)
    }

    func testAppActionsResolveBundleThenFallbackAndOpenExpectedURLs() async throws {
        let root = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Folder", isDirectory: true)
        let package = root.appendingPathComponent("Selected.app", isDirectory: true)
        let installed = root.appendingPathComponent("Installed.app", isDirectory: true)
        let fallback = root.appendingPathComponent("Fallback.app", isDirectory: true)
        for directory in [folder, package, installed, fallback] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        }
        let file = folder.appendingPathComponent("file.txt")
        try Data().write(to: file)
        let environment = RecordingEnvironment()
        environment.apps["example.app"] = installed
        let executor = ActionExecutor(environment: environment)
        let app = AppReference(bundleIdentifier: "example.app", lastKnownPath: fallback.path)
        for (selection, metadata, expected) in [
            ([], nil, root),
            ([folder], nil, folder),
            ([file], nil, folder),
            ([package], nil, root),
            ([package], [.init(isDirectory: true, isPackage: true)], root),
        ] as [([URL], [ActionSelectionMetadata]?, URL)] {
            let result = await executor.execute(.init(action: .openInTerminal(app: app), containerURL: root,
                                                      selectedURLs: selection, selectedItemMetadata: metadata))
            XCTAssertTrue(result.success, result.errorMessage ?? "")
            XCTAssertEqual(environment.opened.last?.urls, [expected])
            XCTAssertEqual(environment.opened.last?.app.path, installed.path)
        }
        environment.apps.removeAll()
        let result = await executor.execute(.init(action: .openWithApp(app: app), containerURL: root, selectedURLs: [file, folder]))
        XCTAssertTrue(result.success, result.errorMessage ?? "")
        XCTAssertEqual(environment.opened.count, 6)
        XCTAssertEqual(environment.opened.last?.urls, [file, folder])
        XCTAssertEqual(environment.opened.last?.app.path, fallback.path)

        let missing = await executor.execute(.init(action: .openWithApp(app: .init(bundleIdentifier: "missing.app")), containerURL: root))
        XCTAssertFalse(missing.success)
        XCTAssertEqual(environment.notifications.last, missing.errorMessage)
    }

    func testCmuxUsesBundledCLIWhenWorkspaceOpenFails() async throws {
        let directory = URL(fileURLWithPath: "/tmp/a directory ' $(touch injected)", isDirectory: true)
        let app = AppReference(bundleIdentifier: "com.cmuxterm.app", lastKnownPath: "/old/cmux.app")
        let root = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let installed = root.appendingPathComponent("cmux.app", isDirectory: true)
        let contents = installed.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist = ["CFBundleIdentifier": app.bundleIdentifier, "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        let environment = RecordingEnvironment()
        environment.apps[app.bundleIdentifier] = installed
        environment.openError = CocoaError(.fileReadUnknown)

        let request = ActionExecutionRequest(action: .openInTerminal(app: app), containerURL: directory, selectedURLs: [])
        let result = await ActionExecutor(environment: environment).execute(request)

        XCTAssertTrue(result.success, result.errorMessage ?? "")
        XCTAssertEqual(environment.opened.first?.urls, [directory])
        XCTAssertEqual(environment.commands.first?.executable.path, installed.path + "/Contents/Resources/bin/cmux")
        XCTAssertEqual(environment.commands.first?.arguments, [directory.path])
    }

    func testShellReceivesLiteralArgumentsEnvironmentAndChildWorkingDirectory() async throws {
        let root = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("cwd ' $(touch injected)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let files = [directory.appendingPathComponent("a ' $(touch injected).txt"), directory.appendingPathComponent("b c.md")]
        for file in files { try Data().write(to: file) }
        let script = #"""
            printf 'cwd verified' > working-directory-probe
            printf '%s\n' "$RIGHTLY_DIR" "$RIGHTLY_COUNT" "$RIGHTLY_FIRST_PATH" "$RIGHTLY_PATHS"
            printf 'arg=%s\n' "$@"
            printf '%s\n%s\n%s' "$PATH" "$HOME" "$LOGNAME" >&2
            """#
        let environment = RecordingEnvironment()
        let result = await ActionExecutor(environment: environment).execute(.init(
            action: .shellScript(script: script, timeoutSeconds: nil), containerURL: directory, selectedURLs: files
        ))
        XCTAssertTrue(result.success, result.errorMessage ?? "")
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertEqual(result.stdout, ([directory.path, "2", files[0].path, files[0].path, files[1].path]
                                        + files.map { "arg=\($0.path)" }).joined(separator: "\n") + "\n")
        XCTAssertEqual(try String(contentsOf: directory.appendingPathComponent("working-directory-probe"), encoding: .utf8),
                       "cwd verified")
        let home = try XCTUnwrap(NSHomeDirectoryForUser(NSUserName()))
        XCTAssertEqual(result.stderr,
                       "/opt/homebrew/bin:/usr/local/bin:\(home)/.local/bin:/usr/bin:/bin:/usr/sbin:/sbin\n\(home)\n\(NSUserName())")
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("injected").path))
        XCTAssertTrue(environment.notifications.isEmpty)
    }

    func testLoginToggleRunsZshAsANoninteractiveLoginShell() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let executor = ActionExecutor(environment: RecordingEnvironment())
        let script = "[[ -o login ]] && print login; [[ -o interactive ]] || print noninteractive"
        let login = await executor.execute(.init(action: .shellScript(script: script, useLoginShell: true),
                                                 containerURL: directory, selectedURLs: []))
        let standard = await executor.execute(.init(action: .shellScript(script: script),
                                                    containerURL: directory, selectedURLs: []))
        XCTAssertEqual(login.stdout, "login\nnoninteractive\n")
        XCTAssertEqual(standard.stdout, "noninteractive\n")
    }

    func testAppleScriptReceivesLiteralArgumentsAndEnvironmentThroughWireRequest() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = [directory.appendingPathComponent("don't $(whoami).txt"), directory.appendingPathComponent("a b")]
        for file in files { try Data().write(to: file) }
        let script = """
            on run argv
                do shell script "printf 'cwd verified' > applescript-working-directory"
                return (item 1 of argv) & linefeed & (item 2 of argv) & linefeed & ¬
                    (system attribute "RIGHTLY_DIR") & linefeed & (system attribute "RIGHTLY_FIRST_PATH") & linefeed & ¬
                    (system attribute "RIGHTLY_PATHS") & linefeed & (system attribute "RIGHTLY_COUNT")
            end run
            """
        let request = ActionExecutionRequest(action: .appleScript(script: script, outputMode: .clipboard),
                                             containerURL: directory, selectedURLs: files)
        let environment = RecordingEnvironment()
        let received = try JSONDecoder().decode(ActionExecutionRequest.self, from: JSONEncoder().encode(request))
        let executed = await ActionExecutor(environment: environment).execute(received)
        let result = try JSONDecoder().decode(ActionExecutionResult.self, from: JSONEncoder().encode(executed))

        XCTAssertTrue(result.success, result.stderr)
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertEqual(result.stdout, ([files[0].path, files[1].path, directory.path, files[0].path,
                                       files[0].path, files[1].path, "2"]).joined(separator: "\n") + "\n")
        XCTAssertEqual(environment.clipboard, result.stdout)
        XCTAssertEqual(try String(contentsOf: directory.appendingPathComponent("applescript-working-directory"), encoding: .utf8),
                       "cwd verified")
    }

    func testTimeoutKillsDescendantEvenAfterScriptLeaderExits() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let script = #"""
            /bin/sh -c 'printf "%s\n" "$$"; exec /bin/sleep 30' &
            exit 0
            """#
        let environment = RecordingEnvironment()
        let result = await ActionExecutor(environment: environment).execute(.init(
            action: .shellScript(interpreter: "/bin/sh", script: script, timeoutSeconds: 1), containerURL: directory
        ))
        XCTAssertFalse(result.success)
        XCTAssertTrue(result.timedOut)
        XCTAssertLessThan(result.durationMs, 5_000)
        let descendant = try XCTUnwrap(Int32(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)))
        for _ in 0..<100 {
            if kill(descendant, 0) == -1, errno == ESRCH { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Descendant \(descendant) still exists after the action timed out")
    }

    func testClipboardOutputPreservesExistingContentsOnScriptFailureAndTimeout() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        for (command, timedOut) in [("exit 7", false), ("exec /bin/sleep 30", true)] {
            let environment = RecordingEnvironment()
            environment.clipboard = "existing clipboard contents"
            let result = await ActionExecutor(environment: environment).execute(.init(
                action: .shellScript(interpreter: "/bin/sh", script: "printf 'partial output'; \(command)",
                                     timeoutSeconds: timedOut ? 1 : nil, outputMode: .clipboard),
                containerURL: directory
            ))

            XCTAssertFalse(result.success)
            XCTAssertEqual(result.timedOut, timedOut)
            if !timedOut { XCTAssertEqual(result.exitCode, 7) }
            XCTAssertEqual(result.stdout, "partial output")
            XCTAssertEqual(environment.clipboard, "existing clipboard contents", command)
            XCTAssertEqual(environment.notifications, [try XCTUnwrap(result.errorMessage)])
        }
    }

    func testNotificationOutputAndSilentFailureUseFirstLine() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let environment = RecordingEnvironment()
        let executor = ActionExecutor(environment: environment)
        let success = await executor.execute(.init(
            action: .shellScript(script: #"printf 'first line\nsecond line\n'"#, outputMode: .notify), containerURL: directory
        ))
        let failure = await executor.execute(.init(
            action: .shellScript(script: #"printf 'error detail\nmore detail\n' >&2; exit 7"#), containerURL: directory
        ))
        XCTAssertTrue(success.success)
        XCTAssertEqual(success.stdout, "first line\nsecond line\n")
        XCTAssertFalse(failure.success)
        XCTAssertEqual(failure.exitCode, 7)
        XCTAssertEqual(failure.stderr, "error detail\nmore detail\n")
        XCTAssertEqual(environment.notifications, ["first line", "error detail"])
    }

    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        return directory
    }
}

private final class RecordingEnvironment: SystemEnvironment {
    var clipboard: String?
    var selection: [URL] = []
    var apps: [String: URL] = [:]
    var opened: [(urls: [URL], app: URL)] = []
    var openError: Error?
    var commands: [(executable: URL, arguments: [String])] = []
    var notifications: [String] = []

    func urlForApplication(bundleIdentifier: String) -> URL? { apps[bundleIdentifier] }
    func open(urls: [URL], withApplicationAt applicationURL: URL) async throws {
        opened.append((urls, applicationURL))
        if let openError { throw openError }
    }
    func runCommand(at executable: URL, arguments: [String]) async throws {
        commands.append((executable, arguments))
    }
    func activateFileViewerSelecting(_ urls: [URL]) { selection = urls }
    func writeToPasteboard(_ text: String) { clipboard = text }
    func postNotification(title: String, body: String) { notifications.append(body) }
    func postDarwinNotification(_ name: String) {}
}
