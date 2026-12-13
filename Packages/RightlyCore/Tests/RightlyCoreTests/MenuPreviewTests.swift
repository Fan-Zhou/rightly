import Foundation
import RightlyCore
import XCTest

final class MenuPreviewTests: XCTestCase {
    func testPreviewScenariosSynthesizeExpectedSelectionContexts() {
        XCTAssertTrue(MenuPreviewScenario.background.selectionContext().selectedItems.isEmpty)
        XCTAssertFalse(MenuPreviewScenario.background.supportsFileExtension)

        let singleFile = MenuPreviewScenario.singleFile.selectionContext(fileExtension: " .SWIFT ")
        XCTAssertTrue(MenuPreviewScenario.singleFile.supportsFileExtension)
        XCTAssertEqual(singleFile.selectedItems.count, 1)
        XCTAssertFalse(singleFile.selectedItems[0].isDirectory)
        XCTAssertEqual(singleFile.selectedItems[0].fileExtension, "swift")

        let multipleFiles = MenuPreviewScenario.multipleFiles.selectionContext(fileExtension: "md")
        XCTAssertTrue(MenuPreviewScenario.multipleFiles.supportsFileExtension)
        XCTAssertEqual(multipleFiles.selectedItems.count, 2)
        XCTAssertTrue(multipleFiles.selectedItems.allSatisfy { !$0.isDirectory && $0.fileExtension == "md" })

        let blankExtFile = MenuPreviewScenario.singleFile.selectionContext(fileExtension: "   ")
        XCTAssertEqual(blankExtFile.selectedItems[0].fileExtension, "")

        let singleFolder = MenuPreviewScenario.singleFolder.selectionContext()
        XCTAssertEqual(singleFolder.selectedItems.count, 1)
        XCTAssertTrue(singleFolder.selectedItems[0].isDirectory)
        XCTAssertFalse(singleFolder.selectedItems[0].isPackage)

        let multipleFolders = MenuPreviewScenario.multipleFolders.selectionContext()
        XCTAssertEqual(multipleFolders.selectedItems.count, 2)
        XCTAssertTrue(multipleFolders.selectedItems.allSatisfy { $0.isDirectory && !$0.isPackage })

        let mixed = MenuPreviewScenario.mixedSelection.selectionContext()
        XCTAssertEqual(mixed.selectedItems.count, 2)
        XCTAssertFalse(mixed.selectedItems[0].isDirectory)
        XCTAssertTrue(mixed.selectedItems[1].isDirectory)

        let sidebar = SelectionContext.sidebarPreview()
        XCTAssertEqual(sidebar.selectedItems.count, 1)
        XCTAssertTrue(sidebar.selectedItems[0].isDirectory)
    }

    func testPreviewSnapshotAlwaysMatchesResolveSnapshot() {
        let system = TestSystemEnvironment(installed: ["com.microsoft.VSCode"])
        var config = AppDiscoveryService(environment: system).makeDefaultConfig()
        config.fileTemplates = [
            FileTemplate(id: "txt", name: "Plain Text", extension: "txt", relativePath: "Plain.txt"),
            FileTemplate(id: "md", name: "Markdown", extension: "md", relativePath: "Note.md"),
        ]

        for scenario in MenuPreviewScenario.allCases {
            let context = scenario.selectionContext(fileExtension: "swift")
            let expected = MenuResolutionEngine.resolve(config: config, context: context, surface: .finderWindow)
            let preview = MenuResolutionEngine.preview(config: config, context: context, surface: .finderWindow)
            XCTAssertEqual(preview.snapshot, expected, "Mismatch for scenario \(scenario.rawValue)")
        }

        let sidebarContext = SelectionContext.sidebarPreview()
        XCTAssertEqual(
            MenuResolutionEngine.preview(config: config, context: sidebarContext, surface: .sidebar).snapshot,
            MenuResolutionEngine.resolve(config: config, context: sidebarContext, surface: .sidebar)
        )
    }

    func testHiddenItemReasonsCoverDisabledAndSelectionContextMismatches() {
        let config = RightlyConfig(menuLayout: [
            .action(.init(id: "off", customTitle: "Disabled", isEnabled: false), definition: .copyPath()),
            .action(
                .init(id: "filesOnly", customTitle: "Files Only", selectionContext: .init(targetKinds: [.file])),
                definition: .copyFilename
            ),
            .action(
                .init(id: "singleOnly", customTitle: "Single Only", selectionContext: .init(selectionCount: .single)),
                definition: .copyPath()
            ),
            .action(
                .init(
                    id: "swiftOnly",
                    customTitle: "Swift Only",
                    selectionContext: .init(targetKinds: [.file], fileExtensions: ["swift"])
                ),
                definition: .copyPath()
            ),
            .separator(.init(id: "sep")),
        ])

        let bgResult = MenuResolutionEngine.preview(
            config: config,
            context: MenuPreviewScenario.background.selectionContext()
        )
        XCTAssertEqual(bgResult.hiddenItems, [
            HiddenMenuItem(menuItemID: "off", title: .literal("Disabled"), reason: .disabled),
            HiddenMenuItem(menuItemID: "filesOnly", title: .literal("Files Only"), reason: .selectionContextMismatch(.targetKind)),
            HiddenMenuItem(menuItemID: "swiftOnly", title: .literal("Swift Only"), reason: .selectionContextMismatch(.targetKind)),
        ])

        let multiMdResult = MenuResolutionEngine.preview(
            config: config,
            context: MenuPreviewScenario.multipleFiles.selectionContext(fileExtension: "md")
        )
        XCTAssertEqual(multiMdResult.hiddenItems, [
            HiddenMenuItem(menuItemID: "off", title: .literal("Disabled"), reason: .disabled),
            HiddenMenuItem(menuItemID: "singleOnly", title: .literal("Single Only"), reason: .selectionContextMismatch(.selectionCount)),
            HiddenMenuItem(menuItemID: "swiftOnly", title: .literal("Swift Only"), reason: .selectionContextMismatch(.fileExtension)),
        ])
    }

    func testHiddenItemReasonsCoverTemplatesEmptyGroupDepthAndSidebarToggle() {
        let maxDepth = MenuLayoutEditor.maximumSubmenuDepth
        var deepNode: MenuNode = .group(.init(id: "tooDeepGroup", customTitle: "Too Deep"), children: [
            .action(.init(id: "leaf", customTitle: "Leaf"), definition: .copyPath()),
        ])
        for level in stride(from: maxDepth - 1, through: 0, by: -1) {
            deepNode = .group(.init(id: "level\(level)", customTitle: "Level \(level)"), children: [deepNode])
        }

        let config = RightlyConfig(
            settings: .init(enableSidebarMenu: false),
            menuLayout: [
                .action(.init(id: "newFile", customTitle: "New File"), definition: .newFile),
                .group(.init(id: "emptyGroup", customTitle: "Empty Group"), children: [
                    .action(.init(id: "disabledChild", customTitle: "Child", isEnabled: false), definition: .copyPath()),
                ]),
                deepNode,
            ],
            sidebarMenuLayout: [
                .action(.init(id: "sbCopy", customTitle: "Copy Path"), definition: .copyPath()),
                .separator(.init(id: "sbSep")),
            ],
            fileTemplates: []
        )

        let finderResult = MenuResolutionEngine.preview(
            config: config,
            context: MenuPreviewScenario.background.selectionContext(),
            surface: .finderWindow
        )
        XCTAssertTrue(finderResult.snapshot.nodes.isEmpty)
        XCTAssertEqual(finderResult.hiddenItems, [
            HiddenMenuItem(menuItemID: "newFile", title: .literal("New File"), reason: .noEnabledFileTemplates),
            HiddenMenuItem(
                menuItemID: "disabledChild",
                title: .literal("Child"),
                groupPath: [.literal("Empty Group")],
                reason: .disabled
            ),
            HiddenMenuItem(menuItemID: "emptyGroup", title: .literal("Empty Group"), reason: .emptyGroup),
            HiddenMenuItem(
                menuItemID: "tooDeepGroup",
                title: .literal("Too Deep"),
                groupPath: (0..<maxDepth).map { .literal("Level \($0)") },
                reason: .submenuDepthExceeded
            ),
            HiddenMenuItem(
                menuItemID: "level\(maxDepth - 1)",
                title: .literal("Level \(maxDepth - 1)"),
                groupPath: (0..<(maxDepth - 1)).map { .literal("Level \($0)") },
                reason: .emptyGroup
            ),
            HiddenMenuItem(
                menuItemID: "level0",
                title: .literal("Level 0"),
                groupPath: [],
                reason: .emptyGroup
            ),
        ].filter { item in
            // Handle any maximumSubmenuDepth cleanly if > 1.
            !(item.menuItemID == "level0" && maxDepth == 1)
        })

        let sidebarResult = MenuResolutionEngine.preview(
            config: config,
            context: .sidebarPreview(),
            surface: .sidebar
        )
        XCTAssertTrue(sidebarResult.snapshot.nodes.isEmpty)
        XCTAssertEqual(sidebarResult.hiddenItems, [
            HiddenMenuItem(menuItemID: "sbCopy", title: .literal("Copy Path"), reason: .sidebarMenuDisabled),
        ])
    }
}
