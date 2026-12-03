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
        XCTAssertEqual(loaded.config.schemaVersion, 2)
        XCTAssertFalse(loaded.config.settings.monitorNetworkVolumes)
        XCTAssertTrue(loaded.config.settings.enableSidebarMenu)
        XCTAssertEqual(loaded.config.menuLayout.map(\.id), ["newFile", "openInTerminal", "vscode", "copyPath", "copyFilename"])
        XCTAssertEqual(loaded.config.sidebarMenuLayout.map(\.id), ["sidebar.openInTerminal", "sidebar.vscode", "sidebar.copyPath"])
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

    func testSchemaV2RoundTripAndSurfaceSubscript() throws {
        var config = RightlyConfig(
            settings: .init(monitorNetworkVolumes: true, defaultTerminal: .init(bundleIdentifier: "com.cmuxterm.app"), enableSidebarMenu: false),
            menuLayout: [.action(.init(id: "window-item", customTitle: "Window"), definition: .copyPath())],
            sidebarMenuLayout: [.action(.init(id: "sidebar-item", customTitle: "Sidebar"), definition: .copyFilename)]
        )
        XCTAssertEqual(config[layout: .finderWindow], config.menuLayout)
        XCTAssertEqual(config[layout: .sidebar], config.sidebarMenuLayout)

        let replacementWindow: [MenuNode] = [.separator(.init(id: "sep-w"))]
        let replacementSidebar: [MenuNode] = [.separator(.init(id: "sep-s"))]
        config[layout: .finderWindow] = replacementWindow
        config[layout: .sidebar] = replacementSidebar
        XCTAssertEqual(config.menuLayout, replacementWindow)
        XCTAssertEqual(config.sidebarMenuLayout, replacementSidebar)

        let data = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(RightlyConfig.self, from: data)
        XCTAssertEqual(decoded, config)
        XCTAssertEqual(decoded.schemaVersion, 2)
    }

    func testStaleHostEditsPreserveOtherFieldsAndRejectConflictingLayouts() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let firstHost = ConfigStore(directoryURL: directory, environment: TestSystemEnvironment())
        let secondHost = ConfigStore(directoryURL: directory, environment: TestSystemEnvironment())
        let original = try firstHost.load().config
        var layoutEdit = original
        layoutEdit.menuLayout.removeLast()
        try firstHost.save(layoutEdit, replacing: original)

        var sidebarEdit = original
        sidebarEdit.sidebarMenuLayout.removeLast()
        sidebarEdit.settings.enableSidebarMenu = false
        let sidebarMerged = try secondHost.save(sidebarEdit, replacing: original)
        XCTAssertEqual(sidebarMerged.menuLayout, layoutEdit.menuLayout)
        XCTAssertEqual(sidebarMerged.sidebarMenuLayout, sidebarEdit.sidebarMenuLayout)
        XCTAssertFalse(sidebarMerged.settings.enableSidebarMenu)

        var settingsEdit = original
        settingsEdit.settings.monitorNetworkVolumes = true
        let merged = try secondHost.save(settingsEdit, replacing: original)
        XCTAssertEqual(merged.menuLayout, layoutEdit.menuLayout)
        XCTAssertEqual(merged.sidebarMenuLayout, sidebarEdit.sidebarMenuLayout)
        XCTAssertFalse(merged.settings.enableSidebarMenu)
        XCTAssertTrue(merged.settings.monitorNetworkVolumes)

        var conflictingEdit = original
        conflictingEdit.menuLayout.removeFirst()
        XCTAssertThrowsError(try secondHost.save(conflictingEdit, replacing: original)) { error in
            XCTAssertEqual(error as? ConfigStoreError, .configurationChanged)
        }
        var conflictingSidebarEdit = original
        conflictingSidebarEdit.sidebarMenuLayout.removeFirst()
        XCTAssertThrowsError(try secondHost.save(conflictingSidebarEdit, replacing: original)) { error in
            XCTAssertEqual(error as? ConfigStoreError, .configurationChanged)
        }
        XCTAssertEqual(try firstHost.load().config, merged)
    }

    func testImportingFileTemplatePreservesBytesAndUsesItsDefaultFilename() throws {
        let directory = try makeDirectory()
        let system = TestSystemEnvironment()
        let store = ConfigStore(directoryURL: directory, environment: system)
        let original = try store.load().config
        let source = directory.appendingPathComponent("Report.final.xlsx")
        let bytes = Data([0, 0x50, 0x4b, 0xff, 0])
        try bytes.write(to: source)

        let updated = try store.updateFileTemplates(.add(name: "Report", filename: source.lastPathComponent,
                                                        contents: .file(source)), replacing: original.fileTemplates)

        let template = try XCTUnwrap(updated.fileTemplates.last)
        let file = try XCTUnwrap(try store.templateFileURL(for: template.relativePath))
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        XCTAssertNotEqual(template.relativePath, source.lastPathComponent)
        XCTAssertEqual(template.name, "Report")
        XCTAssertEqual(template.filename, "Report.final.xlsx")
        XCTAssertEqual(Array(updated.fileTemplates.dropLast()), original.fileTemplates)
        XCTAssertEqual(try store.load().config, updated)
        XCTAssertEqual(system.darwinNotifications, Array(repeating: RightlyConstants.configDidChangeNotificationName, count: 2))
    }

    func testRebindingMissingTemplateKeepsItsFinderNameAndEnabledState() throws {
        let directory = try makeDirectory()
        let store = ConfigStore(directoryURL: directory, environment: TestSystemEnvironment())
        var config = try store.load().config
        let template = FileTemplate(name: "Script", extension: "py", relativePath: "missing/code.py", isEnabled: false,
                                    defaultFilename: "main.py")
        config.fileTemplates.insert(template, at: 1)
        try store.save(config)
        XCTAssertNil(try store.templateFileURL(for: template.relativePath))
        let source = directory.appendingPathComponent("my-script.py")
        let bytes = Data("print('Hello')\n".utf8)
        try bytes.write(to: source)

        let updated = try store.updateFileTemplates(.rebind(id: template.id, source: source), replacing: config.fileTemplates)

        var expected = template
        expected.relativePath = updated.fileTemplates[1].relativePath
        XCTAssertNotEqual(expected.relativePath, template.relativePath)
        XCTAssertEqual(updated.fileTemplates[1], expected)
        let file = try XCTUnwrap(try store.templateFileURL(for: expected.relativePath))
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        let request = ActionExecutionRequest(action: .newFile, containerURL: directory, template: expected)
        XCTAssertEqual(request.templateFilename, "main.py")
        XCTAssertEqual(try store.load().config, updated)
    }

    func testDeletingTemplateKeepsTheFileUntilTheLastReferenceIsRemoved() throws {
        let directory = try makeDirectory()
        let store = ConfigStore(directoryURL: directory, environment: TestSystemEnvironment())
        var config = try store.load().config
        let template = try XCTUnwrap(config.fileTemplates.first)
        let shared = FileTemplate(name: "Other text", extension: "txt", relativePath: template.relativePath)
        config.fileTemplates.append(shared)
        try store.save(config)

        let remaining = try store.updateFileTemplates(.delete(id: template.id), replacing: config.fileTemplates)

        XCTAssertEqual(remaining.fileTemplates.map(\.id), ["markdown", shared.id])
        XCTAssertNotNil(try store.templateFileURL(for: shared.relativePath))

        let updated = try store.updateFileTemplates(.delete(id: shared.id), replacing: remaining.fileTemplates)

        XCTAssertEqual(updated.fileTemplates.map(\.id), ["markdown"])
        XCTAssertNil(try store.templateFileURL(for: shared.relativePath))
        XCTAssertEqual(try store.load().config, updated)
    }

    func testTemplateMetadataControlsFinderNameAndOrderWithoutRenamingTheFile() throws {
        let directory = try makeDirectory()
        let system = TestSystemEnvironment()
        let store = ConfigStore(directoryURL: directory, environment: system)
        let config = try store.load().config
        let created = try store.updateFileTemplates(.add(name: "Python", filename: "example.py", contents: .text("# 初始内容\n")),
                                                    replacing: config.fileTemplates)
        let template = try XCTUnwrap(created.fileTemplates.last)
        let edited = try store.updateFileTemplates(.edit(id: template.id, name: "Python script", filename: "script.py"),
                                                   replacing: created.fileTemplates)
        let disabled = try store.updateFileTemplates(.setEnabled(id: template.id, false), replacing: edited.fileTemplates)
        let reordered = try store.updateFileTemplates(.reorder([2, 0, 1]), replacing: disabled.fileTemplates)

        XCTAssertEqual(reordered.fileTemplates.map(\.id), [template.id, "plainText", "markdown"])
        let editedTemplate = try XCTUnwrap(reordered.fileTemplates.first)
        XCTAssertEqual(editedTemplate.name, "Python script")
        XCTAssertEqual(editedTemplate.filename, "script.py")
        XCTAssertFalse(editedTemplate.isEnabled)
        XCTAssertEqual(editedTemplate.relativePath, template.relativePath)
        let file = try XCTUnwrap(try store.templateFileURL(for: template.relativePath))
        XCTAssertEqual(try Data(contentsOf: file), Data("# 初始内容\n".utf8))
        XCTAssertEqual(ActionExecutionRequest(action: .newFile, containerURL: directory, template: editedTemplate)
            .templateFilename, "script.py")
        XCTAssertEqual(try store.load().config, reordered)
        XCTAssertEqual(system.darwinNotifications, Array(repeating: RightlyConstants.configDidChangeNotificationName, count: 5))
    }

    func testFailedConfigWriteRestoresDeletedFileAndDiscardsNewCopy() throws {
        try XCTSkipIf(geteuid() == 0, "Root can write to the read-only config directory.")
        let directory = try makeDirectory()
        let system = TestSystemEnvironment()
        let store = ConfigStore(directoryURL: directory, environment: system)
        let config = try store.load().config
        let template = try XCTUnwrap(config.fileTemplates.first)
        let originalFile = try XCTUnwrap(try store.templateFileURL(for: template.relativePath))
        let bytes = Data("custom seed contents\n".utf8)
        try bytes.write(to: originalFile)
        let originalContents = try FileManager.default.contentsOfDirectory(atPath: store.templatesDirectoryURL.path).sorted()
        let originalConfig = try store.exportJSON()

        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path) }

        XCTAssertThrowsError(try store.updateFileTemplates(.delete(id: template.id), replacing: config.fileTemplates))
        XCTAssertThrowsError(try store.updateFileTemplates(.add(name: "Python", filename: "example.py", contents: .text("")),
                                                            replacing: config.fileTemplates))

        XCTAssertEqual(try store.exportJSON(), originalConfig)
        XCTAssertEqual(try Data(contentsOf: originalFile), bytes)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.templatesDirectoryURL.path).sorted(), originalContents)
        XCTAssertEqual(system.darwinNotifications, [RightlyConstants.configDidChangeNotificationName])
    }

    func testDeletingTemplateNeverFollowsAnOutOfContainerSymlink() throws {
        let directory = try makeDirectory()
        let store = ConfigStore(directoryURL: directory, environment: TestSystemEnvironment())
        var config = try store.load().config
        let outside = directory.appendingPathComponent("outside", isDirectory: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: false)
        let outsideFile = outside.appendingPathComponent("file.txt")
        let contents = Data("outside".utf8)
        try contents.write(to: outsideFile)
        let template = FileTemplate(name: "Text", extension: "txt", relativePath: "nested/file.txt")
        config.fileTemplates.append(template)
        try store.save(config)
        let link = store.templatesDirectoryURL.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)

        let updated = try store.updateFileTemplates(.delete(id: template.id), replacing: config.fileTemplates)

        XCTAssertEqual(updated.fileTemplates.map(\.id), ["plainText", "markdown"])
        XCTAssertEqual(try Data(contentsOf: outsideFile), contents)
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), outside.path)
    }

    func testNewerVersionRemainsReadOnlyEvenWithAnUnknownSchema() throws {
        let directory = try makeDirectory()
        let file = directory.appendingPathComponent("config.json")
        let newer = Data(#"{"schemaVersion": 3, "newLayout": []}"#.utf8)
        try newer.write(to: file)
        let system = TestSystemEnvironment()
        let store = ConfigStore(directoryURL: directory, environment: system)

        let loaded = try store.load()

        XCTAssertEqual(loaded.state, .newerVersion(version: 3))
        XCTAssertEqual(try ConfigSnapshotReader(directoryURL: directory).load(), loaded)
        XCTAssertEqual(try store.exportJSON(), newer)
        XCTAssertThrowsError(try store.save(loaded.config)) { error in
            XCTAssertEqual(error as? ConfigStoreError, .newerSchemaVersion(3))
        }
        let source = directory.appendingPathComponent("import.json")
        try newer.write(to: source)
        XCTAssertThrowsError(try store.prepareImport(from: source)) { error in
            XCTAssertEqual(error as? ConfigStoreError, .newerSchemaVersion(3))
        }
        try JSONEncoder().encode(loaded.config).write(to: source)
        let review = try store.prepareImport(from: source)
        XCTAssertThrowsError(try store.commitImport(review)) { error in
            XCTAssertEqual(error as? ConfigStoreError, .newerSchemaVersion(3))
        }
        XCTAssertEqual(try Data(contentsOf: file), newer)
        XCTAssertTrue(system.darwinNotifications.isEmpty)
    }

    func testLegacySchemaMigratesAndBacksUpTheOriginalBytes() throws {
        let directory = try makeDirectory()
        let file = directory.appendingPathComponent("config.json")
        let original = Data(#"{"schemaVersion":0,"settings":{"defaultTerminal":{"bundleIdentifier":"com.cmuxterm.app"}},"menuLayout":[],"fileTemplates":[]}"#.utf8)
        try original.write(to: file)
        let system = TestSystemEnvironment(installed: ["com.microsoft.VSCode"])
        let store = ConfigStore(directoryURL: directory, environment: system)
        let reader = ConfigSnapshotReader(directoryURL: directory)

        XCTAssertEqual(try reader.load().state, .requiresMigration(version: 0))
        XCTAssertEqual(try Data(contentsOf: file), original)

        let loaded = try store.load()

        XCTAssertEqual(loaded.state, .ready)
        XCTAssertEqual(loaded.config.schemaVersion, 2)
        XCTAssertEqual(loaded.config.settings.defaultTerminal.bundleIdentifier, "com.cmuxterm.app")
        XCTAssertFalse(loaded.config.settings.monitorNetworkVolumes)
        XCTAssertTrue(loaded.config.settings.enableSidebarMenu)
        XCTAssertTrue(loaded.config.menuLayout.isEmpty)
        XCTAssertEqual(loaded.config.sidebarMenuLayout.map(\.id), ["sidebar.openInTerminal", "sidebar.vscode", "sidebar.copyPath"])
        if case let .action(_, .openInTerminal(app)) = loaded.config.sidebarMenuLayout.first {
            XCTAssertEqual(app.bundleIdentifier, "com.cmuxterm.app")
        } else {
            XCTFail("Expected migrated sidebar Open in Terminal action to use the configured defaultTerminal")
        }
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent("config.v0.backup.json")), original)
        XCTAssertEqual(try reader.load(), loaded)
        XCTAssertEqual(system.darwinNotifications, [RightlyConstants.configDidChangeNotificationName])
    }

    func testSchemaV1MigratesToV2PreservingWindowLayoutAndSeedingSidebar() throws {
        let directory = try makeDirectory()
        let file = directory.appendingPathComponent("config.json")
        let windowNodes: [MenuNode] = [
            .action(.init(id: "custom-copy", customTitle: "Copy"), definition: .copyPath()),
        ]
        let windowNodesJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(windowNodes))
        let v1Document: [String: Any] = [
            "schemaVersion": 1,
            "settings": [
                "monitorNetworkVolumes": true,
                "defaultTerminal": ["bundleIdentifier": "com.mitchellh.ghostty"],
            ],
            "menuLayout": windowNodesJSON,
            "fileTemplates": [],
        ]
        let original = try JSONSerialization.data(withJSONObject: v1Document, options: [.sortedKeys])
        try original.write(to: file)
        let system = TestSystemEnvironment(installed: ["com.microsoft.VSCode", "com.apple.dt.Xcode"])
        let store = ConfigStore(directoryURL: directory, environment: system)
        let reader = ConfigSnapshotReader(directoryURL: directory)

        XCTAssertEqual(try reader.load().state, .requiresMigration(version: 1))

        let loaded = try store.load()

        XCTAssertEqual(loaded.state, .ready)
        XCTAssertEqual(loaded.config.schemaVersion, 2)
        XCTAssertTrue(loaded.config.settings.monitorNetworkVolumes)
        XCTAssertTrue(loaded.config.settings.enableSidebarMenu)
        XCTAssertEqual(loaded.config.settings.defaultTerminal.bundleIdentifier, "com.mitchellh.ghostty")
        XCTAssertEqual(loaded.config.menuLayout, windowNodes)
        XCTAssertEqual(loaded.config.sidebarMenuLayout.map(\.id), ["sidebar.openInTerminal", "sidebar.openInEditor", "sidebar.copyPath"])
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent("config.v1.backup.json")), original)
        XCTAssertEqual(try reader.load(), loaded)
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
        let sidebarShell = ActionDefinition.shellScript(script: "printf sidebar")
        let imported = RightlyConfig(menuLayout: [
            .group(.init(customTitle: "Scripts"), children: [
                .action(.init(id: "shell", customTitle: "Shell title"), definition: shell),
                .action(.init(id: "apple", customTitle: "Apple title"), definition: appleScript),
            ]),
        ], sidebarMenuLayout: [
            .group(.init(customTitle: "Sidebar Scripts"), children: [
                .action(.init(id: "sidebar-shell", customTitle: "Sidebar shell"), definition: sidebarShell),
            ]),
        ], fileTemplates: [
            .init(id: "present", name: "Text", extension: "txt", relativePath: "Untitled.txt"),
            .init(id: "missing", name: "Document", extension: "docx", relativePath: "missing.docx"),
        ])
        let importedJSON = try JSONEncoder().encode(imported)
        try importedJSON.write(to: source)

        let review = try store.prepareImport(from: source)

        XCTAssertEqual(review.customActions.map(\.name), ["Shell title", "Apple title", "Sidebar shell"])
        XCTAssertEqual(review.customActions.map(\.definition), [shell, appleScript, sidebarShell])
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
        guard case let .group(_, sidebarChildren) = saved.sidebarMenuLayout.first else { return XCTFail("Expected imported sidebar group") }
        XCTAssertEqual(sidebarChildren.map(\.isEnabled), [false])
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

    func testCorruptedLegacyDefaultTerminalRecoversOnLoadAndThrowsOnImport() throws {
        for invalidTerminal in ["null", "\"com.apple.Terminal\"", "42"] {
            let directory = try makeDirectory()
            let store = ConfigStore(directoryURL: directory, environment: TestSystemEnvironment())
            let json = """
            {
              "schemaVersion": 1,
              "settings": { "monitorNetworkVolumes": false, "defaultTerminal": \(invalidTerminal) },
              "menuLayout": [],
              "fileTemplates": []
            }
            """
            let source = directory.appendingPathComponent("corrupt-v1.json")
            try Data(json.utf8).write(to: source)
            XCTAssertThrowsError(try store.prepareImport(from: source))

            try Data(json.utf8).write(to: directory.appendingPathComponent("config.json"))
            let loaded = try store.load()
            guard case .recovered = loaded.state else {
                return XCTFail("Expected corrupted v1 config with defaultTerminal=\(invalidTerminal) to recover")
            }
            XCTAssertEqual(loaded.config.schemaVersion, RightlyConfig.currentSchemaVersion)
        }
    }

    func testImportReviewPreservesSurfaceForCustomActionsSharingIDAcrossLayouts() throws {
        let directory = try makeDirectory()
        let store = ConfigStore(directoryURL: directory, environment: TestSystemEnvironment())
        let imported = RightlyConfig(
            menuLayout: [
                .action(.init(id: "shared-id", customTitle: "Copy Path"), definition: .copyPath()),
                .action(.init(id: "both-scripts", customTitle: "Window Script"),
                        definition: .shellScript(script: "echo window")),
            ],
            sidebarMenuLayout: [
                .action(.init(id: "shared-id", customTitle: "Sidebar Script"),
                        definition: .shellScript(script: "echo sidebar")),
                .action(.init(id: "both-scripts", customTitle: "Sidebar Script 2"),
                        definition: .appleScript(script: "return 1")),
            ]
        )
        let source = directory.appendingPathComponent("import-shared-ids.json")
        try JSONEncoder().encode(imported).write(to: source)

        let review = try store.prepareImport(from: source)
        XCTAssertEqual(review.customActions.map(\.id), ["both-scripts", "shared-id", "both-scripts"])
        XCTAssertEqual(review.customActions.map(\.surface), [.finderWindow, .sidebar, .sidebar])
        XCTAssertEqual(review.customActions.map(\.name), ["Window Script", "Sidebar Script", "Sidebar Script 2"])
    }

    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory
    }
}
