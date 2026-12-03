import Darwin
import Foundation

public struct ActionExecutor {
    private let environment: any SystemEnvironment
    private let templatesDirectoryURL: URL?

    public init(environment: any SystemEnvironment = MacSystemEnvironment(), templatesDirectoryURL: URL? = nil) {
        self.environment = environment
        self.templatesDirectoryURL = templatesDirectoryURL
    }

    public static func copyPathText(containerURL: URL, selectedURLs: [URL], shellEscape: Bool = false) -> String {
        (selectedURLs.isEmpty ? [containerURL] : selectedURLs).map { url in
            let path = url.path
            return shellEscape ? "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'" : path
        }.joined(separator: "\n")
    }

    public static func copyFilenameText(selectedURLs: [URL]) -> String {
        selectedURLs.map(\.lastPathComponent).joined(separator: "\n")
    }

    public func execute(_ request: ActionExecutionRequest) async -> ActionExecutionResult {
        let start = DispatchTime.now()
        do {
            guard Self.isLocalFileURL(request.containerURL), request.selectedURLs.allSatisfy(Self.isLocalFileURL) else {
                throw ExecutionError.invalidFileURL
            }
            switch request.action {
            case .newFile:
                let created = try createFile(for: request)
                environment.activateFileViewerSelecting([created])
            case .copyPath(let shellEscape):
                let text = Self.copyPathText(containerURL: request.containerURL, selectedURLs: request.selectedURLs,
                                             shellEscape: shellEscape)
                environment.writeToPasteboard(text)
            case .copyFilename:
                environment.writeToPasteboard(Self.copyFilenameText(selectedURLs: request.selectedURLs))
            case .openInTerminal(let app):
                let directory = try targetDirectory(for: request, includingSelectedFolder: true)
                try await openTerminal(app, at: directory)
            case .openWithApp(let app):
                let urls = request.selectedURLs.isEmpty ? [request.containerURL] : request.selectedURLs
                try await environment.open(urls: urls, withApplicationAt: applicationURL(for: app))
            case let .shellScript(interpreter, script, useLoginShell, timeout, mode):
                return try await runScript(script, interpreter: interpreter, flags: useLoginShell ? ["-l"] : [],
                                           timeout: timeout, mode: mode, request: request, start: start)
            case let .appleScript(script, timeout, mode):
                return try await runScript(script, interpreter: "/usr/bin/osascript", flags: [],
                                           timeout: timeout, mode: mode, request: request, start: start)
            }
            return .init(success: true, durationMs: Self.elapsedMilliseconds(since: start))
        } catch {
            environment.postNotification(title: "Rightly", body: error.localizedDescription)
            return .init(success: false, errorMessage: error.localizedDescription, durationMs: Self.elapsedMilliseconds(since: start))
        }
    }

    private static func isLocalFileURL(_ url: URL) -> Bool {
        url.isFileURL && (url.host == nil || url.host == "" || url.host == "localhost") &&
            url.path.hasPrefix("/") && !url.path.utf8.contains(0)
    }

    private func openTerminal(_ app: AppReference, at directory: URL) async throws {
        let application = try applicationURL(for: app)
        do {
            try await environment.open(urls: [directory], withApplicationAt: application)
        } catch {
            guard app.bundleIdentifier == AppDiscoveryService.cmuxBundleIdentifier,
                  Bundle(url: application)?.bundleIdentifier == app.bundleIdentifier else { throw error }
            let cli = application.appendingPathComponent("Contents/Resources/bin/cmux", isDirectory: false)
            try await environment.runCommand(at: cli, arguments: [directory.path])
        }
    }

    private func applicationURL(for app: AppReference) throws -> URL {
        guard let resolved = AppDiscoveryService(environment: environment).applicationURL(for: app) else {
            throw ExecutionError.missingApplication(app.bundleIdentifier)
        }
        return resolved
    }

    private func createFile(for request: ActionExecutionRequest) throws -> URL {
        guard let templatesDirectoryURL, let relativePath = request.templateRelativePath else {
            throw ExecutionError.missingTemplate
        }
        let directory = try targetDirectory(for: request, includingSelectedFolder: false)
        return try TemplatePath.withOpenFile(for: relativePath, in: templatesDirectoryURL) { source, sourceName in
            let filename = request.templateFilename ?? sourceName
            guard try TemplatePath.components(of: filename).count == 1 else {
                throw ConfigStoreError.invalidTemplatePath(filename)
            }
            return try copyTemplate(source, to: directory, filename: filename)
        }
    }

    private func targetDirectory(for request: ActionExecutionRequest, includingSelectedFolder: Bool) throws -> URL {
        guard request.selectedURLs.count <= 1 else { throw ExecutionError.requiresSingleSelection }
        guard let selected = request.selectedURLs.first else { return request.containerURL }
        let metadata: ActionSelectionMetadata
        if let supplied = request.selectedItemMetadata, supplied.count == request.selectedURLs.count {
            metadata = supplied[0]
        } else {
            let values = try selected.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            metadata = .init(isDirectory: values.isDirectory == true, isPackage: values.isPackage == true)
        }
        if metadata.isDirectory, !metadata.isPackage {
            return includingSelectedFolder ? selected : request.containerURL
        }
        return selected.deletingLastPathComponent()
    }

    private func copyTemplate(_ source: Int32, to directory: URL, filename: String) throws -> URL {
        let stagingDirectory = try makeActionDirectory(in: directory)
        defer { try? FileManager.default.removeItem(at: stagingDirectory) }

        let stagingFile = stagingDirectory.appendingPathComponent("template")
        let destination = open(stagingFile.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard destination >= 0 else { throw actionPOSIXError() }
        defer { close(destination) }
        guard fcopyfile(source, destination, nil, copyfile_flags_t(COPYFILE_ALL)) == 0 else {
            throw actionPOSIXError()
        }

        let pathExtension = (filename as NSString).pathExtension
        let stem = (filename as NSString).deletingPathExtension
        let suffix = pathExtension.isEmpty ? "" : ".\(pathExtension)"
        var number = 1
        while true {
            let candidate = number == 1 ? filename : "\(stem) \(number)\(suffix)"
            let url = directory.appendingPathComponent(candidate, isDirectory: false)
            // Publish the completed copy atomically, including on collisions with symlinks.
            let result = stagingFile.withUnsafeFileSystemRepresentation { sourcePath in
                url.withUnsafeFileSystemRepresentation { destinationPath in
                    renamex_np(sourcePath, destinationPath, UInt32(RENAME_EXCL))
                }
            }
            if result == 0 { return url }
            let error = errno
            guard error == EEXIST else { throw actionPOSIXError(error) }
            number += 1
        }
    }

    private func runScript(
        _ script: String, interpreter: String, flags: [String], timeout: Int?, mode: ActionOutputMode,
        request: ActionExecutionRequest, start: DispatchTime
    ) async throws -> ActionExecutionResult {
        let output = try await ActionSubprocess(interpreter: interpreter, flags: flags, source: script,
                                               containerURL: request.containerURL, selectedPaths: request.selectedURLs.map(\.path),
                                               timeoutSeconds: timeout).run()
        let errorMessage: String?
        if output.timedOut {
            errorMessage = String(localized: "The action timed out.", bundle: .module)
        } else if output.exitCode != 0 {
            errorMessage = String(localized: "The action exited with code \(output.exitCode).", bundle: .module)
        } else {
            errorMessage = nil
        }

        if errorMessage == nil, mode == .clipboard { environment.writeToPasteboard(output.stdout) }
        if let errorMessage {
            let detail = Self.summary(of: output.stderr)
            environment.postNotification(title: "Rightly", body: detail.isEmpty ? errorMessage : detail)
        } else if mode == .notify {
            environment.postNotification(title: "Rightly", body: Self.summary(of: output.stdout))
        }
        return .init(success: errorMessage == nil, errorMessage: errorMessage, exitCode: output.exitCode,
                     durationMs: Self.elapsedMilliseconds(since: start), stdout: output.stdout, stderr: output.stderr,
                     timedOut: output.timedOut)
    }

    private static func summary(of output: String) -> String {
        String((output.split(whereSeparator: \.isNewline).first ?? "").prefix(240))
    }

    private static func elapsedMilliseconds(since start: DispatchTime) -> Int {
        Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
    }
}

private enum ExecutionError: LocalizedError {
    case missingTemplate
    case requiresSingleSelection
    case invalidFileURL
    case missingApplication(String)

    var errorDescription: String? {
        switch self {
        case .missingTemplate: return String(localized: "No File Template was specified.", bundle: .module)
        case .requiresSingleSelection: return String(localized: "Choose a single item or open the menu from the directory background.", bundle: .module)
        case .invalidFileURL: return String(localized: "The action requires local file URLs.", bundle: .module)
        case .missingApplication(let identifier): return String(localized: "The application \(identifier) was not found.", bundle: .module)
        }
    }
}
