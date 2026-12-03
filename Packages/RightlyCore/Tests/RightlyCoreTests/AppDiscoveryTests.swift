import Foundation
import RightlyCore
import XCTest

final class AppDiscoveryTests: XCTestCase {
    func testTerminalPickerOffersAllOfficialTerminalsEvenWhenSomeAreMissing() {
        let discovery = AppDiscoveryService(environment: TestSystemEnvironment(installed: ["com.cmuxterm.app"]))

        XCTAssertEqual(discovery.officialTerminals(), [
            .init(bundleIdentifier: "com.mitchellh.ghostty"),
            .init(bundleIdentifier: "com.cmuxterm.app", lastKnownPath: "/Applications/com.cmuxterm.app.app"),
            .init(bundleIdentifier: "dev.warp.Warp-Stable"),
            .terminal,
        ])
    }

    func testDefaultLayoutUsesOneRootSlotForUpToThreeEditors() throws {
        let cases: [(installed: [String], terminal: String, editors: [String])] = [
            (["com.todesktop.230313mzl4w4u92", "dev.zed.Zed"], "com.apple.Terminal", []),
            (["com.microsoft.VSCode", "dev.warp.Warp-Stable"], "dev.warp.Warp-Stable", ["com.microsoft.VSCode"]),
            (["com.apple.dt.Xcode", "com.sublimetext.3", "com.cmuxterm.app", "dev.warp.Warp-Stable"],
             "com.cmuxterm.app", ["com.sublimetext.3", "com.apple.dt.Xcode"]),
            (["com.jetbrains.intellij", "com.sublimetext.3", "com.sublimetext.4", "com.microsoft.VSCode",
              "ai.l0ng.openidea", "com.mitchellh.ghostty", "com.cmuxterm.app"],
             "com.mitchellh.ghostty", ["ai.l0ng.openidea", "com.microsoft.VSCode", "com.sublimetext.4"]),
        ]

        for scenario in cases {
            let system = TestSystemEnvironment(installed: scenario.installed)
            let config = AppDiscoveryService(environment: system).makeDefaultConfig()
            XCTAssertEqual(config.settings.defaultTerminal.bundleIdentifier, scenario.terminal)
            if scenario.installed.contains(scenario.terminal) {
                XCTAssertEqual(config.settings.defaultTerminal.lastKnownPath, "/Applications/\(scenario.terminal).app")
            }
            XCTAssertEqual(config.menuLayout.map(\.localizationKey).compactMap { $0 }.prefix(2),
                           ["menu.newFile", "menu.openInTerminal"])
            XCTAssertEqual(config.menuLayout.count, scenario.editors.isEmpty ? 4 : 5)
            XCTAssertEqual(config.menuLayout[0].selectionContext,
                           .init(targetKinds: [.background, .file], selectionCount: .single))
            XCTAssertEqual(config.menuLayout[1].selectionContext,
                           .init(targetKinds: [.background, .file, .folder], selectionCount: .single))
            XCTAssertEqual(config.menuLayout.dropLast().last?.selectionContext,
                           .init(targetKinds: [.background, .file, .folder], selectionCount: .any))
            XCTAssertEqual(config.menuLayout.last?.selectionContext,
                           .init(targetKinds: [.file, .folder], selectionCount: .any))
            guard !scenario.editors.isEmpty else { continue }

            let editorNodes: [MenuNode]
            if scenario.editors.count == 1 {
                editorNodes = [config.menuLayout[2]]
            } else if case let .group(properties, children) = config.menuLayout[2] {
                XCTAssertEqual(properties.localizationKey, "menu.openInEditor")
                editorNodes = children
            } else {
                XCTFail("Multiple editors should be inside the Open in Editor Menu Group")
                continue
            }

            let editors = editorNodes.compactMap { node -> String? in
                guard case let .action(_, .openWithApp(app)) = node else { return nil }
                return app.bundleIdentifier
            }
            XCTAssertEqual(editors, scenario.editors)
            for node in editorNodes {
                XCTAssertEqual(node.selectionContext, .init(targetKinds: [.background, .file, .folder], selectionCount: .any))
            }

            XCTAssertTrue(config.settings.enableSidebarMenu)
            XCTAssertEqual(config.sidebarMenuLayout.first?.localizationKey, "menu.openInTerminal")
            XCTAssertEqual(config.sidebarMenuLayout.last?.localizationKey, "menu.copyPath")
            XCTAssertEqual(config.sidebarMenuLayout.count, scenario.editors.isEmpty ? 2 : 3)
            XCTAssertFalse(config.sidebarMenuLayout.contains {
                $0.localizationKey == "menu.newFile" || $0.localizationKey == "menu.copyFilename"
            })
            let sidebarEditorNodes: [MenuNode]
            if scenario.editors.count == 1 {
                sidebarEditorNodes = [config.sidebarMenuLayout[1]]
            } else if case let .group(properties, children) = config.sidebarMenuLayout[1] {
                XCTAssertEqual(properties.localizationKey, "menu.openInEditor")
                sidebarEditorNodes = children
            } else {
                XCTFail("Multiple editors should be inside the Open in Editor Menu Group in sidebarMenuLayout")
                continue
            }
            let sidebarEditors = sidebarEditorNodes.compactMap { node -> String? in
                guard case let .action(_, .openWithApp(app)) = node else { return nil }
                return app.bundleIdentifier
            }
            XCTAssertEqual(sidebarEditors, scenario.editors)
        }
    }
}

final class TestSystemEnvironment: SystemEnvironment {
    private let installed: Set<String>
    private(set) var darwinNotifications: [String] = []

    init(installed: [String] = []) {
        self.installed = Set(installed)
    }

    func urlForApplication(bundleIdentifier: String) -> URL? {
        guard installed.contains(bundleIdentifier) else { return nil }
        return URL(fileURLWithPath: "/Applications/\(bundleIdentifier).app")
    }

    func open(urls: [URL], withApplicationAt applicationURL: URL) async throws {}
    func activateFileViewerSelecting(_ urls: [URL]) {}
    func writeToPasteboard(_ text: String) {}
    func postNotification(title: String, body: String) {}
    func postDarwinNotification(_ name: String) { darwinNotifications.append(name) }
}
