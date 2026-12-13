import Foundation

public enum PluginElectionState: Equatable, Sendable {
    case enabled
    case disabled
    case defaultOff
    case superseded
    case unknown(Character)

    public init(flag: Character) {
        switch flag {
        case "+": self = .enabled
        case "-": self = .disabled
        case " ": self = .defaultOff
        case "=", "!": self = .superseded
        default: self = .unknown(flag)
        }
    }

    public var isEnabled: Bool {
        self == .enabled
    }

    var precedence: Int {
        switch self {
        case .enabled: 4
        case .disabled: 3
        case .defaultOff: 2
        case .superseded: 1
        case .unknown: 0
        }
    }
}

public struct RawFinderSyncRecord: Equatable, Sendable {
    public let election: PluginElectionState
    public let bundleID: String
    public let version: String?
    public let uuid: String
    public let timestamp: String
    public let path: String

    public init(
        election: PluginElectionState,
        bundleID: String,
        version: String?,
        uuid: String,
        timestamp: String,
        path: String
    ) {
        self.election = election
        self.bundleID = bundleID
        self.version = version
        self.uuid = uuid
        self.timestamp = timestamp
        self.path = path
    }
}

public struct SystemFinderExtension: Identifiable, Equatable, Sendable {
    public var id: String { bundleID }
    public let bundleID: String
    public let displayName: String
    public let hostAppName: String?
    public let version: String?
    public let election: PluginElectionState
    public let extensionURL: URL
    public let hostAppURL: URL?
    public let duplicateURLs: [URL]
    public let isRightlySelf: Bool
    public let isStalePath: Bool

    public var isEnabled: Bool { election.isEnabled }
    public var revealTargetURL: URL { hostAppURL ?? extensionURL }
    public var hasDuplicateConflict: Bool { duplicateURLs.count > 1 }

    public init(
        bundleID: String,
        displayName: String,
        hostAppName: String?,
        version: String?,
        election: PluginElectionState,
        extensionURL: URL,
        hostAppURL: URL?,
        duplicateURLs: [URL],
        isRightlySelf: Bool,
        isStalePath: Bool
    ) {
        self.bundleID = bundleID
        self.displayName = displayName
        self.hostAppName = hostAppName
        self.version = version
        self.election = election
        self.extensionURL = extensionURL
        self.hostAppURL = hostAppURL
        self.duplicateURLs = duplicateURLs
        self.isRightlySelf = isRightlySelf
        self.isStalePath = isStalePath
    }
}

public struct SystemFinderExtensionMetadata: Equatable, Sendable {
    public let extensionDisplayName: String?
    public let hostAppDisplayName: String?

    public init(extensionDisplayName: String?, hostAppDisplayName: String?) {
        self.extensionDisplayName = extensionDisplayName
        self.hostAppDisplayName = hostAppDisplayName
    }
}

public enum PluginKitOutputParser {
    public static func parse(_ output: String) -> [RawFinderSyncRecord] {
        var records: [RawFinderSyncRecord] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || isSummaryLine(trimmed) {
                continue
            }
            guard let record = parseLine(line) else { continue }
            records.append(record)
        }
        return records
    }

    private static func isSummaryLine(_ trimmed: String) -> Bool {
        guard trimmed.hasPrefix("("), trimmed.hasSuffix(")") else { return false }
        let inner = trimmed.dropFirst().dropLast()
        return inner.hasSuffix(" plug-in") || inner.hasSuffix(" plug-ins")
    }

    private static func parseLine(_ line: String) -> RawFinderSyncRecord? {
        let fields = line.split(separator: "\t", maxSplits: 3, omittingEmptySubsequences: false)
        guard fields.count == 4 else { return nil }

        let head = String(fields[0])
        guard let flag = head.first else { return nil }
        let identifierToken = head.dropFirst().trimmingCharacters(in: .whitespaces)
        guard !identifierToken.isEmpty else { return nil }

        let (bundleID, version) = splitIdentifierAndVersion(identifierToken)
        guard !bundleID.isEmpty else { return nil }

        let uuid = String(fields[1]).trimmingCharacters(in: .whitespaces)
        let timestamp = String(fields[2]).trimmingCharacters(in: .whitespaces)
        let path = String(fields[3]).trimmingCharacters(in: .whitespaces)
        guard path.hasPrefix("/") else { return nil }

        return RawFinderSyncRecord(
            election: PluginElectionState(flag: flag),
            bundleID: bundleID,
            version: version,
            uuid: uuid,
            timestamp: timestamp,
            path: path
        )
    }

    private static func splitIdentifierAndVersion(_ token: String) -> (String, String?) {
        guard token.hasSuffix(")"), let openParen = token.lastIndex(of: "(") else {
            return (token, nil)
        }
        let bundleID = String(token[..<openParen]).trimmingCharacters(in: .whitespaces)
        let versionStart = token.index(after: openParen)
        let versionEnd = token.index(before: token.endIndex)
        let version = String(token[versionStart..<versionEnd]).trimmingCharacters(in: .whitespaces)
        return (bundleID, version.isEmpty ? nil : version)
    }
}

public enum SystemFinderExtensionCatalog {
    public static func hostAppURL(for extensionURL: URL) -> URL? {
        var current = extensionURL.standardizedFileURL.deletingLastPathComponent()
        while current.path != "/" && !current.path.isEmpty {
            if current.pathExtension.caseInsensitiveCompare("app") == .orderedSame {
                return current
            }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { break }
            current = parent
        }
        return nil
    }

    public static func loadBundleMetadata(extensionURL: URL, hostAppURL: URL?) -> SystemFinderExtensionMetadata {
        SystemFinderExtensionMetadata(
            extensionDisplayName: bundleDisplayName(at: extensionURL),
            hostAppDisplayName: hostAppURL.flatMap { bundleDisplayName(at: $0) }
        )
    }

    private static func bundleDisplayName(at url: URL) -> String? {
        guard let bundle = Bundle(url: url) else { return nil }
        for key in ["CFBundleDisplayName", "CFBundleName"] {
            if let value = bundle.localizedInfoDictionary?[key] as? String, !value.isEmpty {
                return value
            }
            if let value = bundle.infoDictionary?[key] as? String, !value.isEmpty {
                return value
            }
        }
        return nil
    }

    public static func build(
        from records: [RawFinderSyncRecord],
        rightlyBundleID: String = RightlyConstants.finderExtensionBundleID,
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) },
        metadataLoader: (URL, URL?) -> SystemFinderExtensionMetadata = loadBundleMetadata
    ) -> [SystemFinderExtension] {
        let grouped = Dictionary(grouping: records, by: \.bundleID)
        var results: [SystemFinderExtension] = []
        results.reserveCapacity(grouped.count)

        for (bundleID, group) in grouped {
            let candidates = group.map { record -> (record: RawFinderSyncRecord, url: URL, exists: Bool) in
                let url = URL(fileURLWithPath: record.path).standardizedFileURL
                return (record, url, fileExists(url.path))
            }

            guard let primary = candidates.max(by: { lhs, rhs in
                if lhs.exists != rhs.exists { return !lhs.exists && rhs.exists }
                if lhs.record.election.precedence != rhs.record.election.precedence {
                    return lhs.record.election.precedence < rhs.record.election.precedence
                }
                let lhsInApps = lhs.url.path.hasPrefix("/Applications/")
                let rhsInApps = rhs.url.path.hasPrefix("/Applications/")
                if lhsInApps != rhsInApps { return !lhsInApps && rhsInApps }
                return lhs.url.path.localizedStandardCompare(rhs.url.path) == .orderedDescending
            }) else { continue }

            let distinctURLs = Array(Set(candidates.map(\.url)))
                .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
            let hostURL = hostAppURL(for: primary.url)
            let metadata = metadataLoader(primary.url, hostURL)
            let fallbackHostName = hostURL?.deletingPathExtension().lastPathComponent
            let resolvedHostName = metadata.hostAppDisplayName ?? fallbackHostName
            let displayName = metadata.extensionDisplayName ?? resolvedHostName ?? bundleID

            results.append(
                SystemFinderExtension(
                    bundleID: bundleID,
                    displayName: displayName,
                    hostAppName: resolvedHostName,
                    version: primary.record.version,
                    election: primary.record.election,
                    extensionURL: primary.url,
                    hostAppURL: hostURL,
                    duplicateURLs: distinctURLs,
                    isRightlySelf: bundleID == rightlyBundleID,
                    isStalePath: !primary.exists
                )
            )
        }

        return sort(results)
    }

    public static func sort(_ items: [SystemFinderExtension]) -> [SystemFinderExtension] {
        items.sorted { lhs, rhs in
            if lhs.isEnabled != rhs.isEnabled { return lhs.isEnabled && !rhs.isEnabled }
            if lhs.isRightlySelf != rhs.isRightlySelf { return lhs.isRightlySelf && !rhs.isRightlySelf }
            let nameOrder = lhs.displayName.localizedStandardCompare(rhs.displayName)
            if nameOrder != .orderedSame { return nameOrder == .orderedAscending }
            return lhs.bundleID.localizedStandardCompare(rhs.bundleID) == .orderedAscending
        }
    }
}

public protocol PluginKitRunning: Sendable {
    func run(arguments: [String]) async throws -> String
}

public enum SystemFinderExtensionError: LocalizedError, Equatable, Sendable {
    case cannotToggleRightlySelf
    case commandFailed(exitCode: Int32, stderr: String)
    case timedOut
    case launchFailed(String)
    case verificationMismatch(bundleID: String, expectedEnabled: Bool)

    public var errorDescription: String? {
        switch self {
        case .cannotToggleRightlySelf:
            return "Rightly’s own Finder Extension must be managed in General & Status or System Settings."
        case .commandFailed(let exitCode, let stderr):
            let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty
                ? "pluginkit exited with status \(exitCode)."
                : "pluginkit failed (\(exitCode)): \(trimmed)"
        case .timedOut:
            return "Timed out waiting for macOS pluginkit."
        case .launchFailed(let message):
            return "Failed to launch pluginkit: \(message)"
        case .verificationMismatch(_, let expectedEnabled):
            return expectedEnabled
                ? "macOS did not enable this extension. Try changing it in System Settings."
                : "macOS did not disable this extension. Try changing it in System Settings."
        }
    }
}

public struct SystemPluginKitRunner: PluginKitRunning {
    public let executablePath: String
    public let timeoutSeconds: TimeInterval

    public init(executablePath: String = "/usr/bin/pluginkit", timeoutSeconds: TimeInterval = 5) {
        self.executablePath = executablePath
        self.timeoutSeconds = timeoutSeconds
    }

    public func run(arguments: [String]) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            try runBlocking(arguments: arguments)
        }.value
    }

    private func runBlocking(arguments: [String]) throws -> String {
        let process = Process()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            throw SystemFinderExtensionError.launchFailed(error.localizedDescription)
        }

        let group = DispatchGroup()
        var stdoutData = Data()
        var stderrData = Data()

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }

        if exited.wait(timeout: .now() + timeoutSeconds) == .timedOut {
            process.terminate()
            throw SystemFinderExtensionError.timedOut
        }

        _ = group.wait(timeout: .now() + 1)
        let stdout = String(data: stdoutData, encoding: .utf8) ?? ""
        let stderr = String(data: stderrData, encoding: .utf8) ?? ""

        guard process.terminationStatus == 0 else {
            throw SystemFinderExtensionError.commandFailed(
                exitCode: process.terminationStatus,
                stderr: stderr
            )
        }
        return stdout
    }
}

public struct SystemFinderExtensionService: Sendable {
    public static let discoveryArguments = ["-m", "-v", "-A", "-D", "-p", "com.apple.FinderSync"]

    private let runner: any PluginKitRunning
    private let rightlyBundleID: String
    private let fileExists: @Sendable (String) -> Bool
    private let metadataLoader: @Sendable (URL, URL?) -> SystemFinderExtensionMetadata

    public init(
        runner: any PluginKitRunning = SystemPluginKitRunner(),
        rightlyBundleID: String = RightlyConstants.finderExtensionBundleID,
        fileExists: @escaping @Sendable (String) -> Bool = { FileManager.default.fileExists(atPath: $0) },
        metadataLoader: @escaping @Sendable (URL, URL?) -> SystemFinderExtensionMetadata = {
            SystemFinderExtensionCatalog.loadBundleMetadata(extensionURL: $0, hostAppURL: $1)
        }
    ) {
        self.runner = runner
        self.rightlyBundleID = rightlyBundleID
        self.fileExists = fileExists
        self.metadataLoader = metadataLoader
    }

    public func listExtensions() async throws -> [SystemFinderExtension] {
        let output = try await runner.run(arguments: Self.discoveryArguments)
        let records = PluginKitOutputParser.parse(output)
        return SystemFinderExtensionCatalog.build(
            from: records,
            rightlyBundleID: rightlyBundleID,
            fileExists: fileExists,
            metadataLoader: metadataLoader
        )
    }

    public func setEnabled(_ enabled: Bool, for bundleID: String) async throws -> [SystemFinderExtension] {
        guard bundleID != rightlyBundleID else {
            throw SystemFinderExtensionError.cannotToggleRightlySelf
        }

        let electionArg = enabled ? "use" : "ignore"
        _ = try await runner.run(arguments: ["-e", electionArg, "-i", bundleID])

        let refreshed = try await listExtensions()
        guard let updated = refreshed.first(where: { $0.bundleID == bundleID }),
              updated.isEnabled == enabled else {
            throw SystemFinderExtensionError.verificationMismatch(
                bundleID: bundleID,
                expectedEnabled: enabled
            )
        }
        return refreshed
    }
}
