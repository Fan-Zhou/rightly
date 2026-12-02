import Foundation
import RightlyCore

enum FinderExtensionRegistration {
    static func mayNeedRefresh(expectedVersion: ComponentVersion) async -> Bool {
        guard let url = Bundle.main.builtInPlugInsURL?.appendingPathComponent("RightlyFinderExtension.appex"),
              let bundle = Bundle(url: url), let version = ComponentVersion(bundle: bundle),
              expectedVersion.matches(version: version.version, build: version.build) else { return true }

        let expectedPath = url.resolvingSymlinksInPath().standardizedFileURL.path
        return await Task.detached(priority: .utility) {
            // The first query checks which copy discovery selects. The second checks cached version metadata.
            guard let selectedPath = registeredPath(matching: []) else { return true }
            return selectedPath != expectedPath || registeredPath(matching: [
                "CFBundleVersion=\(version.build)", "CFBundleShortVersionString=\(version.version)"
            ]) != expectedPath
        }.value
    }

    private static func registeredPath(matching criteria: [String]) -> String? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
        process.arguments = ["-m", "-v", "-i", RightlyConstants.finderExtensionBundleID] + criteria
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, let text = String(data: data, encoding: .utf8) else { return nil }

        for row in text.split(whereSeparator: \.isNewline) {
            // Verbose output appends the path as the fourth tab-delimited field.
            let fields = row.split(separator: "\t", maxSplits: 3)
            guard fields.count == 4, fields[3].hasPrefix("/") else { continue }
            return URL(fileURLWithPath: String(fields[3])).resolvingSymlinksInPath().standardizedFileURL.path
        }
        return nil
    }
}
