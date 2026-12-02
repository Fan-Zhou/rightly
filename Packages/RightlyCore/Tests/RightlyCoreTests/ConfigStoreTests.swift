import Foundation
import RightlyCore
import XCTest

final class ConfigStoreTests: XCTestCase {
    func testFirstLoadSeedsRealFilesAndPersistsTheDefaultLayout() throws {
        let directory = try makeDirectory()
        let system = TestSystemEnvironment(installed: ["com.apple.Terminal", "com.microsoft.VSCode"])
        let store = ConfigStore(directoryURL: directory, environment: system)

        let loaded = try store.load()

        XCTAssertEqual(loaded.state, .ready)
        XCTAssertEqual(loaded.config.schemaVersion, 1)
        XCTAssertFalse(loaded.config.settings.monitorNetworkVolumes)
        XCTAssertEqual(loaded.config.menuLayout.map(\.id), ["newFile", "openInTerminal", "vscode", "copyPath", "copyFilename"])
        XCTAssertEqual(loaded.config.fileTemplates.map(\.extension), ["txt", "md"])
        for template in loaded.config.fileTemplates {
            let file = try XCTUnwrap(try store.templateFileURL(for: template.relativePath))
            XCTAssertEqual(file.pathExtension, template.extension)
            XCTAssertEqual(try Data(contentsOf: file), Data())
        }
        XCTAssertEqual(try ConfigSnapshotReader(directoryURL: directory).load(), loaded)
        XCTAssertEqual(try store.load(), loaded)
        XCTAssertEqual(system.darwinNotifications, [RightlyConstants.configDidChangeNotificationName])
    }

    func testNewerVersionRemainsReadOnlyEvenWithAnUnknownSchema() throws {
        let directory = try makeDirectory()
        let file = directory.appendingPathComponent("config.json")
        let newer = Data(#"{"schemaVersion": 2, "newLayout": []}"#.utf8)
        try newer.write(to: file)
        let system = TestSystemEnvironment()
        let store = ConfigStore(directoryURL: directory, environment: system)

        let loaded = try store.load()

        XCTAssertEqual(loaded.state, .newerVersion(version: 2))
        XCTAssertEqual(try ConfigSnapshotReader(directoryURL: directory).load(), loaded)
        XCTAssertEqual(try store.exportJSON(), newer)
        XCTAssertThrowsError(try store.save(loaded.config)) { error in
            XCTAssertEqual(error as? ConfigStoreError, .newerSchemaVersion(2))
        }
        let source = directory.appendingPathComponent("import.json")
        try newer.write(to: source)
        XCTAssertThrowsError(try store.prepareImport(from: source)) { error in
            XCTAssertEqual(error as? ConfigStoreError, .newerSchemaVersion(2))
        }
        try JSONEncoder().encode(loaded.config).write(to: source)
        let review = try store.prepareImport(from: source)
        XCTAssertThrowsError(try store.commitImport(review)) { error in
            XCTAssertEqual(error as? ConfigStoreError, .newerSchemaVersion(2))
        }
        XCTAssertEqual(try Data(contentsOf: file), newer)
        XCTAssertTrue(system.darwinNotifications.isEmpty)
    }

    func testLegacySchemaMigratesAndBacksUpTheOriginalBytes() throws {
        let directory = try makeDirectory()
        let file = directory.appendingPathComponent("config.json")
        let original = Data(#"{"schemaVersion":0,"settings":{"defaultTerminal":{"bundleIdentifier":"com.cmuxterm.app"}},"menuLayout":[],"fileTemplates":[]}"#.utf8)
        try original.write(to: file)
        let system = TestSystemEnvironment()
        let store = ConfigStore(directoryURL: directory, environment: system)
        let reader = ConfigSnapshotReader(directoryURL: directory)

        XCTAssertEqual(try reader.load().state, .requiresMigration(version: 0))
        XCTAssertEqual(try Data(contentsOf: file), original)

        let loaded = try store.load()

        XCTAssertEqual(loaded.state, .ready)
        XCTAssertEqual(loaded.config.schemaVersion, 1)
        XCTAssertEqual(loaded.config.settings.defaultTerminal.bundleIdentifier, "com.cmuxterm.app")
        XCTAssertFalse(loaded.config.settings.monitorNetworkVolumes)
        XCTAssertTrue(loaded.config.menuLayout.isEmpty)
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent("config.v0.backup.json")), original)
        XCTAssertEqual(try reader.load(), loaded)
        XCTAssertEqual(system.darwinNotifications, [RightlyConstants.configDidChangeNotificationName])
    }

    func testOnlyHostRecoversAndPreservesCorruptedJSON() throws {
        let directory = try makeDirectory()
        let file = directory.appendingPathComponent("config.json")
        let broken = Data(#"{"schemaVersion":1,"menuLayout":["#.utf8)
        let system = TestSystemEnvironment()
        let store = ConfigStore(directoryURL: directory, environment: system)
        let reader = ConfigSnapshotReader(directoryURL: directory)

        XCTAssertEqual(try reader.load().state, .missing)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
        try broken.write(to: file)

        XCTAssertEqual(try reader.load().state, .corrupted)
        XCTAssertEqual(try Data(contentsOf: file), broken)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["config.json"])

        let loaded = try store.load()
        guard case let .recovered(backup) = loaded.state else {
            return XCTFail("Expected recovery diagnostic with the preserved file URL")
        }
        XCTAssertTrue(backup.lastPathComponent.hasPrefix("config.corrupted."))
        XCTAssertEqual(backup.pathExtension, "json")
        XCTAssertEqual(try Data(contentsOf: backup), broken)
        XCTAssertEqual(try reader.load().config, loaded.config)
        XCTAssertEqual(try reader.load().state, .ready)
        XCTAssertEqual(system.darwinNotifications, [RightlyConstants.configDidChangeNotificationName])
    }

    func testImportCommitsReviewedBytesWithCustomActionsDisabledByDefault() throws {
        let directory = try makeDirectory()
        let system = TestSystemEnvironment()
        let store = ConfigStore(directoryURL: directory, environment: system)
        _ = try store.load()
        let original = try store.exportJSON()
        let source = directory.appendingPathComponent("import.json")
        let shell = ActionDefinition.shellScript(script: "printf reviewed")
        let appleScript = ActionDefinition.appleScript(script: "return 1")
        let imported = RightlyConfig(menuLayout: [
            .group(.init(customTitle: "Scripts"), children: [
                .action(.init(id: "shell", customTitle: "Shell title"), definition: shell),
                .action(.init(id: "apple", customTitle: "Apple title"), definition: appleScript),
            ]),
        ], fileTemplates: [
            .init(id: "present", name: "Text", extension: "txt", relativePath: "Untitled.txt"),
            .init(id: "missing", name: "Document", extension: "docx", relativePath: "missing.docx"),
        ])
        let importedJSON = try JSONEncoder().encode(imported)
        try importedJSON.write(to: source)

        let review = try store.prepareImport(from: source)

        XCTAssertEqual(review.customActions.map(\.name), ["Shell title", "Apple title"])
        XCTAssertEqual(review.customActions.map(\.definition), [shell, appleScript])
        XCTAssertEqual(review.missingFileTemplates.map(\.id), ["missing"])
        XCTAssertEqual(try review.withCustomActionsDisabled(false).json, importedJSON)
        XCTAssertEqual(try store.exportJSON(), original)
        XCTAssertEqual(system.darwinNotifications.count, 1)

        try Data(#"{"schemaVersion":99}"#.utf8).write(to: source)
        let backup = try XCTUnwrap(try store.commitImport(review))

        XCTAssertEqual(try Data(contentsOf: backup), original)
        XCTAssertEqual(try store.exportJSON(), review.json)
        let saved = try store.load().config
        XCTAssertEqual(saved, review.config)
        XCTAssertEqual(saved.fileTemplates, imported.fileTemplates)
        guard case let .group(_, children) = saved.menuLayout.first else { return XCTFail("Expected imported group") }
        XCTAssertEqual(children.map(\.isEnabled), [false, false])
        XCTAssertEqual(system.darwinNotifications, Array(repeating: RightlyConstants.configDidChangeNotificationName, count: 2))
    }

    func testImportRechecksTemplateConfinementAtCommit() throws {
        let directory = try makeDirectory()
        let store = ConfigStore(directoryURL: directory, environment: TestSystemEnvironment())
        _ = try store.load()
        let original = try store.exportJSON()
        let source = directory.appendingPathComponent("import.json")
        let outside = directory.appendingPathComponent("outside", isDirectory: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: false)
        try Data("outside".utf8).write(to: outside.appendingPathComponent("file.txt"))

        func writeImport(relativePath: String) throws {
            let config = RightlyConfig(fileTemplates: [.init(name: "Text", extension: "txt", relativePath: relativePath)])
            try JSONEncoder().encode(config).write(to: source)
        }

        for path in ["../outside/file.txt", "/etc/passwd", "nested/../file.txt", "file\u{0}.txt"] {
            try writeImport(relativePath: path)
            XCTAssertThrowsError(try store.prepareImport(from: source)) { error in
                XCTAssertEqual(error as? ConfigStoreError, .invalidTemplatePath(path))
            }
        }

        let path = "nested/file.txt"
        try writeImport(relativePath: path)
        let review = try store.prepareImport(from: source)
        let nested = store.templatesDirectoryURL.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: nested, withDestinationURL: outside)
        XCTAssertThrowsError(try store.templateFileURL(for: path))
        XCTAssertThrowsError(try store.prepareImport(from: source))
        XCTAssertThrowsError(try store.commitImport(review)) { error in
            XCTAssertEqual(error as? ConfigStoreError, .invalidTemplatePath(path))
        }
        XCTAssertEqual(try store.exportJSON(), original)
    }

    func testImportedConfigurationMustBeUTF8() throws {
        let directory = try makeDirectory()
        let store = ConfigStore(directoryURL: directory, environment: TestSystemEnvironment())
        let source = directory.appendingPathComponent("import.json")
        let json = try JSONEncoder().encode(RightlyConfig())
        let utf16 = try XCTUnwrap(String(decoding: json, as: UTF8.self).data(using: .utf16LittleEndian))
        try utf16.write(to: source)

        XCTAssertThrowsError(try store.prepareImport(from: source))
    }

    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory
    }
}
