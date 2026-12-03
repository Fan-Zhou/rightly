import Foundation
import RightlyCore
import XCTest

final class MenuResolutionEngineTests: XCTestCase {
    private let containerURL = URL(fileURLWithPath: "/Work", isDirectory: true)

    func testMenuItemTitleFollowsLanguageUntilRenamed() {
        var node = MenuNode.action(.init(id: "copy", localizationKey: "menu.copyPath"), definition: .copyPath())
        let english = ["menu.copyPath": "Copy Path"]
        let chinese = ["menu.copyPath": "复制路径"]

        XCTAssertEqual(node.resolvedTitle.render { english[$0] ?? $0 }, "Copy Path")
        XCTAssertEqual(node.resolvedTitle.render { chinese[$0] ?? $0 }, "复制路径")

        node.properties.customTitle = "My Clipboard Label"
        XCTAssertEqual(node.resolvedTitle.render { _ in
            XCTFail("A custom title requested localization")
            return ""
        }, "My Clipboard Label")

        node.properties.customTitle = nil
        XCTAssertEqual(node.resolvedTitle.render { chinese[$0] ?? $0 }, "复制路径")
    }

    func testDefaultBuiltInActionsMatchFinderSelection() {
        let system = TestSystemEnvironment(installed: ["com.microsoft.VSCode"])
        var config = AppDiscoveryService(environment: system).makeDefaultConfig()
        config.fileTemplates = [FileTemplate(id: "plain", name: "Plain Text", extension: "txt", relativePath: "Plain.txt")]

        let file = item("Notes.txt")
        let folder = item("Archive", isDirectory: true)
        let app = item("Rightly.app", isDirectory: true, isPackage: true)
        let project = item("Rightly.xcodeproj", isDirectory: true, isPackage: true)
        let scenarios: [(String, [SelectionContext.SelectedItem], [String])] = [
            ("background", [], ["newFile", "openInTerminal", "vscode", "copyPath"]),
            ("file", [file], ["newFile", "openInTerminal", "vscode", "copyPath", "copyFilename"]),
            ("folder", [folder], ["openInTerminal", "vscode", "copyPath", "copyFilename"]),
            ("app package", [app], ["newFile", "openInTerminal", "vscode", "copyPath", "copyFilename"]),
            ("project package", [project], ["newFile", "openInTerminal", "vscode", "copyPath", "copyFilename"]),
            ("two files", [file, item("Readme.md")], ["vscode", "copyPath", "copyFilename"]),
            ("file and folder", [file, folder], ["vscode", "copyPath", "copyFilename"]),
        ]

        for (label, items, expected) in scenarios {
            let context = SelectionContext(containerURL: containerURL, selectedItems: items)
            let snapshot = MenuResolutionEngine.resolve(config: config, context: context)
            let invocations = snapshot.nodes.compactMap { node -> ResolvedActionInvocation? in
                guard case let .action(_, _, tag) = node else { return nil }
                return snapshot.invocationsByTag[tag]
            }
            XCTAssertEqual(invocations.map(\.menuItemID), expected, label)
            XCTAssertEqual(invocations.map(\.context), Array(repeating: context, count: expected.count), label)
        }
    }

    func testWhitelistRequiresEverySelectedItemToBeAnAllowedFile() {
        let rule = SelectionContextRule(selectionCount: .multiple, fileExtensions: [".md", "TXT"])
        let config = RightlyConfig(menuLayout: [
            .action(.init(id: "filtered", selectionContext: rule), definition: .copyPath()),
            .action(.init(id: "files-only", selectionContext: .init(targetKinds: [.file])), definition: .copyPath()),
        ])
        let markdown = item("Readme.MD")
        let text = item("Notes.txt")
        let scenarios: [([SelectionContext.SelectedItem], [String])] = [
            ([], ["filtered"]),
            ([markdown], ["files-only"]),
            ([markdown, text], ["filtered", "files-only"]),
            ([markdown, item("Diagram.png")], ["files-only"]),
            ([markdown, item("Archive.md", isDirectory: true)], []),
        ]

        for (items, expected) in scenarios {
            let snapshot = MenuResolutionEngine.resolve(
                config: config, context: SelectionContext(containerURL: containerURL, selectedItems: items)
            )
            let visible = snapshot.nodes.compactMap { node -> String? in
                guard case let .action(_, _, tag) = node else { return nil }
                return snapshot.invocationsByTag[tag]?.menuItemID
            }
            XCTAssertEqual(visible, expected, "Selection: \(items.map(\.url))")
        }
    }

    func testSeededNewFileChoicesShowDistinctFilenames() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let config = try ConfigStore(directoryURL: directory, environment: TestSystemEnvironment()).load().config
        let snapshot = MenuResolutionEngine.resolve(config: config, context: .init(containerURL: directory))
        guard case let .group(_, _, choices) = try XCTUnwrap(snapshot.nodes.first) else {
            return XCTFail("Expected a New File submenu")
        }
        XCTAssertEqual(choices, [
            .action(title: .literal("Untitled.txt"), icon: .none, tag: 1),
            .action(title: .literal("Untitled.md"), icon: .none, tag: 2),
        ])
    }

    func testNewFileVisibilityAndRoutingFollowEnabledTemplatesInOrder() throws {
        let context = SelectionContext(containerURL: containerURL)
        let icon = IconSpec.sfSymbol("doc.badge.plus")
        var config = RightlyConfig(menuLayout: [
            .action(.init(id: "new-file", localizationKey: "menu.newFile", icon: icon), definition: .newFile),
        ])
        let disabled = FileTemplate(id: "skip", name: "Skip", extension: "txt", relativePath: "Skip.txt", isEnabled: false)
        let markdown = FileTemplate(id: "markdown", name: "Markdown", extension: "md", relativePath: "Note.md")
        let text = FileTemplate(id: "plain", name: "Plain Text", extension: "txt", relativePath: "Plain.txt")

        config.fileTemplates = [disabled]
        let hidden = MenuResolutionEngine.resolve(config: config, context: context)
        XCTAssertTrue(hidden.nodes.isEmpty)
        XCTAssertTrue(hidden.invocationsByTag.isEmpty)

        config.fileTemplates = [disabled, markdown]
        let direct = MenuResolutionEngine.resolve(config: config, context: context)
        XCTAssertEqual(direct.nodes.count, 1)
        guard case let .action(title, directIcon, tag) = try XCTUnwrap(direct.nodes.first) else {
            return XCTFail("One enabled template should be directly clickable")
        }
        XCTAssertEqual(title, .localizationKey("menu.newFile"))
        XCTAssertEqual(directIcon, icon)
        XCTAssertEqual(direct.invocationsByTag.count, 1)
        XCTAssertEqual(direct.invocationsByTag[tag]?.fileTemplate, markdown)

        config.fileTemplates = [markdown, disabled, text]
        config.menuLayout[0].properties.customTitle = "Make a file"
        let submenu = MenuResolutionEngine.resolve(config: config, context: context)
        XCTAssertEqual(submenu.nodes.count, 1)
        guard case let .group(groupTitle, groupIcon, children) = try XCTUnwrap(submenu.nodes.first) else {
            return XCTFail("Multiple enabled templates should form a submenu")
        }
        XCTAssertEqual(groupTitle, .literal("Make a file"))
        XCTAssertEqual(groupIcon, icon)
        XCTAssertEqual(children.count, 2)
        XCTAssertEqual(submenu.invocationsByTag.count, 2)
        for (child, template) in zip(children, [markdown, text]) {
            guard case let .action(childTitle, _, childTag) = child else {
                return XCTFail("A template should be directly clickable")
            }
            XCTAssertEqual(childTitle, .literal(template.name))
            let invocation = try XCTUnwrap(submenu.invocationsByTag[childTag])
            XCTAssertEqual(invocation.menuItemID, "new-file")
            XCTAssertEqual(invocation.definition, .newFile)
            XCTAssertEqual(invocation.context, context)
            XCTAssertEqual(invocation.fileTemplate, template)
        }
    }

    func testPruningRemovesEmptyGroupsAndRedundantSeparatorsAtEveryLevel() {
        let separator = MenuNode.separator(.init(id: "separator"))
        let disabledSeparator = MenuNode.separator(.init(id: "disabled-separator", isEnabled: false))
        let disabledAction = MenuNode.action(.init(id: "disabled", isEnabled: false), definition: .copyFilename)
        let emptyGroup = MenuNode.group(.init(id: "empty"), children: [
            .group(.init(id: "also-empty"), children: [separator, disabledAction]),
        ])
        let contextHidden = MenuNode.group(
            .init(id: "folders", selectionContext: .init(targetKinds: [.folder])),
            children: [.action(.init(id: "hidden-child"), definition: .copyPath())]
        )
        let disabledGroup = MenuNode.group(.init(id: "disabled-group", isEnabled: false), children: [
            .action(.init(id: "disabled-group-child"), definition: .copyPath()),
        ])
        let config = RightlyConfig(menuLayout: [
            separator, emptyGroup, contextHidden, disabledGroup,
            .group(.init(id: "wrapper", customTitle: "Wrapper"), children: [
                separator, .group(.init(id: "inner", localizationKey: "menu.inner"), children: [
                    separator, .action(.init(id: "first"), definition: .copyPath()),
                    separator, disabledAction, separator, .action(.init(id: "second"), definition: .copyPath()),
                    disabledSeparator, .action(.init(id: "third"), definition: .copyFilename), separator,
                ]), separator,
            ]),
            separator, disabledAction, separator, .action(.init(id: "last"), definition: .copyPath()), separator,
        ])

        let snapshot = MenuResolutionEngine.resolve(config: config, context: .init(containerURL: containerURL))
        XCTAssertEqual(snapshot.nodes, [
            .group(title: .literal("Wrapper"), icon: .none, children: [
                .group(title: .localizationKey("menu.inner"), icon: .none, children: [
                    .action(title: .literal("first"), icon: .none, tag: 1), .separator,
                    .action(title: .literal("second"), icon: .none, tag: 2),
                    .action(title: .literal("third"), icon: .none, tag: 3),
                ]),
            ]),
            .separator, .action(title: .literal("last"), icon: .none, tag: 4),
        ])
        XCTAssertEqual(snapshot.invocationsByTag.mapValues(\.menuItemID), [1: "first", 2: "second", 3: "third", 4: "last"])
    }

    func testOnlyTwoSubmenuLevelsAreRendered() {
        let first = FileTemplate(id: "text", name: "Text", extension: "txt", relativePath: "Text.txt")
        let second = FileTemplate(id: "markdown", name: "Markdown", extension: "md", relativePath: "Note.md")
        var config = RightlyConfig(menuLayout: [
            .group(.init(id: "first-level"), children: [
                .group(.init(id: "second-level"), children: [
                    .group(.init(id: "third-level"), children: [
                        .action(.init(id: "too-deep"), definition: .copyPath()),
                    ]),
                    .action(.init(id: "new-file"), definition: .newFile),
                    .action(.init(id: "in-range"), definition: .copyPath()),
                ]),
            ]),
        ], fileTemplates: [first, second])
        let context = SelectionContext(containerURL: containerURL)

        let multipleTemplates = MenuResolutionEngine.resolve(config: config, context: context)
        XCTAssertEqual(multipleTemplates.nodes, [
            .group(title: .literal("first-level"), icon: .none, children: [
                .group(title: .literal("second-level"), icon: .none, children: [
                    .action(title: .literal("in-range"), icon: .none, tag: 1),
                ]),
            ]),
        ])
        XCTAssertEqual(multipleTemplates.invocationsByTag.mapValues(\.menuItemID), [1: "in-range"])

        config.fileTemplates = [first]
        let singleTemplate = MenuResolutionEngine.resolve(config: config, context: context)
        XCTAssertEqual(singleTemplate.invocationsByTag.mapValues(\.menuItemID), [1: "new-file", 2: "in-range"])
    }

    func testFiftyNodeMixedLayoutP95IsUnderFiveMilliseconds() throws {
        let config = MixedMenuFixture.config
        let context = SelectionContext(containerURL: MixedMenuFixture.container,
                                       selectedItems: [.init(url: MixedMenuFixture.selection, isDirectory: false)])
        let snapshot = MenuResolutionEngine.resolve(config: config, context: context)
        XCTAssertEqual(snapshot.invocationsByTag.count, 19)
        guard case let .group(_, _, firstLevel) = try XCTUnwrap(snapshot.nodes.first),
              case let .group(_, _, secondLevel) = try XCTUnwrap(firstLevel.first),
              case .action = try XCTUnwrap(secondLevel.first) else {
            return XCTFail("The benchmark must render an actionable item two submenu levels deep")
        }

        for _ in 0..<20 {
            _ = MenuResolutionEngine.resolve(config: config, context: context)
        }

        let sampleCount = MixedMenuFixture.sampleCount
        var timings: [UInt64] = []
        timings.reserveCapacity(sampleCount)
        var invocationCount = 0
        for _ in 0..<sampleCount {
            let start = DispatchTime.now().uptimeNanoseconds
            let result = MenuResolutionEngine.resolve(config: config, context: context)
            timings.append(DispatchTime.now().uptimeNanoseconds - start)
            invocationCount += result.invocationsByTag.count
        }
        XCTAssertEqual(invocationCount, 19 * sampleCount)

        let p95Millis = MixedMenuFixture.p95Milliseconds(timings)
        print("MenuResolutionEngine P95: \(String(format: "%.3f", p95Millis)) ms (50 nodes, \(sampleCount) samples)")
        XCTAssertLessThan(p95Millis, 5)
    }

    func testSidebarSurfaceRespectsMasterToggleIgnoresSelectionContextAndAppliesStructuralRules() {
        let txt = FileTemplate(id: "txt", name: "Note", extension: "txt", relativePath: "Note.txt")
        let md = FileTemplate(id: "md", name: "Doc", extension: "md", relativePath: "Doc.md")
        var config = RightlyConfig(
            settings: .init(enableSidebarMenu: true),
            menuLayout: [
                .action(.init(id: "window-only", customTitle: "Window Only"), definition: .copyFilename),
            ],
            sidebarMenuLayout: [
                .separator(.init(id: "leading-sep")),
                .action(.init(
                    id: "sidebar-restricted",
                    customTitle: "Always Visible In Sidebar",
                    selectionContext: .init(targetKinds: [.file], selectionCount: .multiple, fileExtensions: ["swift"])
                ), definition: .copyPath()),
                .action(.init(id: "sidebar-disabled", customTitle: "Hidden", isEnabled: false), definition: .copyFilename),
                .separator(.init(id: "mid-sep-1")),
                .separator(.init(id: "mid-sep-2")),
                .group(.init(id: "empty-group", customTitle: "Empty"), children: [
                    .action(.init(id: "empty-child", isEnabled: false), definition: .copyFilename),
                ]),
                .action(.init(id: "sidebar-new-file", customTitle: "New File"), definition: .newFile),
                .separator(.init(id: "trailing-sep")),
            ],
            fileTemplates: [txt, md]
        )
        let folder = item("Projects", isDirectory: true)
        let context = SelectionContext(containerURL: folder.url, selectedItems: [folder])

        let enabled = MenuResolutionEngine.resolve(config: config, context: context, surface: .sidebar)
        XCTAssertEqual(enabled.nodes, [
            .action(title: .literal("Always Visible In Sidebar"), icon: .none, tag: 1),
            .separator,
            .group(title: .literal("New File"), icon: .none, children: [
                .action(title: .literal("Note"), icon: .none, tag: 2),
                .action(title: .literal("Doc"), icon: .none, tag: 3),
            ]),
        ])
        XCTAssertEqual(enabled.invocationsByTag[1]?.menuItemID, "sidebar-restricted")
        XCTAssertEqual(enabled.invocationsByTag[2]?.fileTemplate, txt)
        XCTAssertEqual(enabled.invocationsByTag[3]?.fileTemplate, md)

        config.settings.enableSidebarMenu = false
        let disabled = MenuResolutionEngine.resolve(config: config, context: context, surface: .sidebar)
        XCTAssertTrue(disabled.nodes.isEmpty)
        XCTAssertTrue(disabled.invocationsByTag.isEmpty)

        let window = MenuResolutionEngine.resolve(config: config, context: context, surface: .finderWindow)
        XCTAssertEqual(window.invocationsByTag.mapValues(\.menuItemID), [1: "window-only"])
    }

    private func item(
        _ name: String, isDirectory: Bool = false, isPackage: Bool = false
    ) -> SelectionContext.SelectedItem {
        .init(url: containerURL.appendingPathComponent(name, isDirectory: isDirectory),
              isDirectory: isDirectory, isPackage: isPackage)
    }
}
