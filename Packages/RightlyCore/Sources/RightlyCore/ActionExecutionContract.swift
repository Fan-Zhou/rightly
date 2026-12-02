import Foundation

/// Requests and replies carry JSON-encoded ActionExecutionRequest and ActionExecutionResult.
@objc public protocol ActionHelperXPCProtocol {
    func execute(_ request: Data, reply: @escaping (Data) -> Void)
    func ping(reply: @escaping (_ version: String, _ build: String, _ pid: Int32) -> Void)
}

public struct ActionSelectionMetadata: Codable, Equatable, Sendable {
    public let isDirectory: Bool
    public let isPackage: Bool

    public init(isDirectory: Bool, isPackage: Bool = false) {
        self.isDirectory = isDirectory
        self.isPackage = isPackage
    }
}

public struct ActionExecutionRequest: Codable, Equatable, Sendable {
    public let action: ActionDefinition
    public let containerURL: URL
    public let selectedURLs: [URL]
    /// Metadata in selection order. Omit it to look up file types at execution time.
    public let selectedItemMetadata: [ActionSelectionMetadata]?
    /// Relative to the executor's Templates directory.
    public let templateRelativePath: String?
    /// Name including the extension. Defaults to the last component of the template path.
    public let templateFilename: String?

    public init(
        action: ActionDefinition, containerURL: URL, selectedURLs: [URL] = [],
        selectedItemMetadata: [ActionSelectionMetadata]? = nil,
        templateRelativePath: String? = nil, templateFilename: String? = nil
    ) {
        self.action = action
        self.containerURL = containerURL
        self.selectedURLs = selectedURLs
        self.selectedItemMetadata = selectedItemMetadata
        self.templateRelativePath = templateRelativePath
        self.templateFilename = templateFilename
    }

    public init(
        action: ActionDefinition, containerURL: URL, selectedURLs: [URL] = [],
        selectedItemMetadata: [ActionSelectionMetadata]? = nil, template: FileTemplate
    ) {
        let filename = template.extension.isEmpty ? template.name : "\(template.name).\(template.extension)"
        self.init(action: action, containerURL: containerURL, selectedURLs: selectedURLs,
                  selectedItemMetadata: selectedItemMetadata, templateRelativePath: template.relativePath,
                  templateFilename: filename)
    }

    /// Recreates Finder's selection or folder-background context for a script test.
    public init?(testing action: ActionDefinition, selectedURLs: [URL], useFolderBackground: Bool = false) {
        guard action.isCustomAction, let first = selectedURLs.first, selectedURLs.allSatisfy(\.isFileURL) else {
            return nil
        }
        if useFolderBackground {
            guard selectedURLs.count == 1,
                  let values = try? first.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]),
                  values.isDirectory == true, values.isPackage != true else { return nil }
            self.init(action: action, containerURL: first)
        } else {
            self.init(action: action, containerURL: first.deletingLastPathComponent(), selectedURLs: selectedURLs)
        }
    }
}

public struct ActionExecutionResult: Codable, Equatable, Sendable {
    public let success: Bool
    public let errorMessage: String?
    public let exitCode: Int32?
    public let durationMs: Int
    public let stdout: String
    public let stderr: String
    public let timedOut: Bool

    public init(
        success: Bool, errorMessage: String? = nil, exitCode: Int32? = nil, durationMs: Int = 0,
        stdout: String = "", stderr: String = "", timedOut: Bool = false
    ) {
        self.success = success
        self.errorMessage = errorMessage
        self.exitCode = exitCode
        self.durationMs = durationMs
        self.stdout = stdout
        self.stderr = stderr
        self.timedOut = timedOut
    }
}
