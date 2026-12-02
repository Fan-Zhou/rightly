import AppKit
import FinderSync
import RightlyCore
import XCTest

final class FinderMenuTests: XCTestCase {
    private let action = NSSelectorFromString("performMenuAction:")

    func testNativeMenuLocalizesDefaultsAndKeepsRenamedTitlesAndTemplateNames() throws {
        let container = URL(fileURLWithPath: "/Work", isDirectory: true)
        let config = RightlyConfig(menuLayout: [
            .group(.init(id: "group", localizationKey: "menu.openInEditor"), children: [
                .action(.init(id: "renamed", localizationKey: "menu.copyPath", customTitle: "My Copy Action"),
                        definition: .copyPath()),
                .action(.init(id: "default", localizationKey: "menu.copyPath"), definition: .copyPath()),
            ]),
            .action(.init(id: "newFile", localizationKey: "menu.newFile"), definition: .newFile),
        ], fileTemplates: [
            .init(name: "Project Note", extension: "txt", relativePath: "Note.txt"),
            .init(name: "我的模板", extension: "md", relativePath: "Template.md"),
        ])
        let bundle = Bundle(for: FinderMenuTests.self)

        for (language, group, copy, newFile) in [
            ("en", "Open in Editor", "Copy Path", "New File"),
            ("zh-Hans", "在编辑器中打开", "复制路径", "新建文件"),
        ] {
            let localized = try XCTUnwrap(bundle.url(forResource: language, withExtension: "lproj").flatMap(Bundle.init(url:)))
            let snapshot = FinderMenuSnapshot(config: config, bundle: localized)
            let menu = try XCTUnwrap(FinderMenu().build(.contextualMenuForContainer, targetedURL: container,
                                                        selectedURLs: [], snapshot: snapshot, action: action))
            XCTAssertEqual(menu.items.map(\.title), [group, newFile])
            XCTAssertEqual(menu.items.first?.submenu?.items.map(\.title), ["My Copy Action", copy])
            XCTAssertEqual(menu.items.last?.submenu?.items.map(\.title), ["Project Note", "我的模板"])
        }
    }

    func testSupersededItemCannotDispatchAnActionForADifferentSelection() throws {
        let renderer = FinderMenu()
        let first = try XCTUnwrap(URL(string: "file:///Work/First.txt"))
        let second = try XCTUnwrap(URL(string: "file:///Work/Second.txt"))
        let config = RightlyConfig(menuLayout: [
            .action(.init(id: "copy", customTitle: "Copy Path"), definition: .copyPath()),
        ])
        let snapshot = FinderMenuSnapshot(config: config)
        let oldMenu = try XCTUnwrap(renderer.build(.contextualMenuForItems, targetedURL: nil,
                                                   selectedURLs: [first], snapshot: snapshot, action: action))
        let oldTag = try XCTUnwrap(oldMenu.items.first?.tag)
        let newMenu = try XCTUnwrap(renderer.build(.contextualMenuForItems, targetedURL: nil,
                                                   selectedURLs: [second], snapshot: snapshot, action: action))
        let newTag = try XCTUnwrap(newMenu.items.first?.tag)

        var clipboard: [String] = []
        renderer.perform(tag: oldTag, writeToPasteboard: { clipboard.append($0) },
                         dispatch: { _ in XCTFail("A stale tag dispatched an action") })
        XCTAssertTrue(clipboard.isEmpty)
        renderer.perform(tag: newTag, writeToPasteboard: { clipboard.append($0) },
                         dispatch: { _ in XCTFail("Copy Path used the Action Helper") })
        XCTAssertEqual(clipboard, ["/Work/Second.txt"])
    }

    func testBackgroundCopyAndPackageSelectionDispatchThroughSeparatePaths() throws {
        let renderer = FinderMenu()
        let encodedParent = "file:///Users/example/%E6%96%87%E6%A1%A3%20%23/"
        let container = try XCTUnwrap(URL(string: encodedParent))
        let packages = try ["Editor.APP/", "Demo.xcodeproj/", "Book.pages/", "Note.rtfd/"].map {
            try XCTUnwrap(URL(string: encodedParent + $0))
        }
        let folder = try XCTUnwrap(URL(string: encodedParent + "Archive/"))
        let file = try XCTUnwrap(URL(string: encodedParent + "Report%20%E7%A8%BF.txt"))
        let app = AppReference(bundleIdentifier: "com.apple.TextEdit")
        let snapshot = FinderMenuSnapshot(config: .init(menuLayout: [
            .action(.init(id: "copy", customTitle: "Copy Path", selectionContext: .init(targetKinds: [.background])),
                    definition: .copyPath()),
            .action(.init(id: "open", customTitle: "Open Files", selectionContext: .init(targetKinds: [.file])),
                    definition: .openWithApp(app: app)),
        ]))
        let background = try XCTUnwrap(renderer.build(.contextualMenuForContainer, targetedURL: nil,
                                                      selectedURLs: packages, snapshot: snapshot, action: action))
        XCTAssertEqual(background.items.map(\.title), ["Copy Path"])
        var clipboard: [String] = []
        var requests: [ActionExecutionRequest] = []
        renderer.perform(tag: background.items[0].tag, writeToPasteboard: { clipboard.append($0) },
                         dispatch: { requests.append($0) })
        XCTAssertEqual(clipboard, ["/Users/example/文档 #"])
        XCTAssertEqual(requests, [])

        let items = try XCTUnwrap(renderer.build(.contextualMenuForItems, targetedURL: packages[0],
                                                selectedURLs: packages + [file], snapshot: snapshot, action: action))
        XCTAssertEqual(items.items.map(\.title), ["Open Files"])
        renderer.perform(tag: items.items[0].tag, writeToPasteboard: { clipboard.append($0) },
                         dispatch: { requests.append($0) })
        XCTAssertEqual(clipboard.count, 1)
        XCTAssertEqual(requests, [.init(action: .openWithApp(app: app), containerURL: container,
                                        selectedURLs: packages + [file], selectedItemMetadata:
                                            Array(repeating: .init(isDirectory: true, isPackage: true), count: 4)
                                            + [.init(isDirectory: false)])])
        XCTAssertNil(renderer.build(.contextualMenuForItems, targetedURL: container, selectedURLs: [folder],
                                    snapshot: snapshot, action: action))
        for kind in [FIMenuKind.contextualMenuForSidebar, .toolbarItemMenu] {
            XCTAssertNil(renderer.build(kind, targetedURL: container, selectedURLs: [file], snapshot: snapshot,
                                        action: action))
        }
    }

    func testLearnedPackageTypeMatchesFileRulesWithoutAnExtensionRule() throws {
        let directory = URL(fileURLWithPath: "/Work/Backup.SPARSEBUNDLE", isDirectory: true)
        let renderer = FinderMenu()
        var snapshot = FinderMenuSnapshot(config: .init(menuLayout: [
            .action(.init(id: "files", selectionContext: .init(targetKinds: [.file])), definition: .copyPath()),
            .action(.init(id: "folders", selectionContext: .init(targetKinds: [.folder])), definition: .copyPath()),
        ]))

        func renderedTitles(_ snapshot: FinderMenuSnapshot) -> [String]? {
            renderer.build(.contextualMenuForItems, targetedURL: nil, selectedURLs: [directory],
                           snapshot: snapshot, action: action)?.items.map(\.title)
        }

        XCTAssertEqual(renderedTitles(snapshot), ["folders"])
        let candidates = snapshot.unclassifiedPackageExtensions(in: [directory])
        XCTAssertEqual(candidates, ["sparsebundle"])
        snapshot.recordPackageExtensions(FinderMenuSnapshot.classifyPackageExtensions(candidates))
        XCTAssertEqual(renderedTitles(snapshot), ["files"])
        XCTAssertTrue(snapshot.unclassifiedPackageExtensions(in: [directory]).isEmpty)
    }

    func testFiftyNodeAppKitRendererP95IsUnderOneMillisecond() throws {
        let renderer = FinderMenu()
        let testBundle = Bundle(for: FinderMenuTests.self)
        let english = try XCTUnwrap(testBundle.url(forResource: "en", withExtension: "lproj").flatMap(Bundle.init(url:)))
        let snapshot = FinderMenuSnapshot(config: MixedMenuFixture.config, bundle: english)
        let selected = [MixedMenuFixture.selection]

        func buildMenu() -> NSMenu? {
            renderer.build(.contextualMenuForItems, targetedURL: MixedMenuFixture.container,
                           selectedURLs: selected, snapshot: snapshot, action: action)
        }

        func actionableCount(_ menu: NSMenu) -> Int {
            menu.items.reduce(0) { count, item in
                count + (item.submenu.map(actionableCount) ?? (item.action == nil ? 0 : 1))
            }
        }

        let menu = try XCTUnwrap(buildMenu())
        XCTAssertEqual(actionableCount(menu), 19)
        let group = try XCTUnwrap(menu.items.first)
        XCTAssertEqual(group.title, "Open in Editor")
        XCTAssertEqual(group.image?.size, NSSize(width: 16, height: 16))
        XCTAssertEqual(group.image?.isTemplate, true)
        let nestedApp = try XCTUnwrap(group.submenu?.items.first?.submenu?.items.first)
        XCTAssertEqual(nestedApp.image?.size, NSSize(width: 16, height: 16))
        XCTAssertEqual(nestedApp.image?.isTemplate, false)
        for _ in 0..<20 {
            autoreleasepool { _ = buildMenu() }
        }

        let sampleCount = MixedMenuFixture.sampleCount
        var timings: [UInt64] = []
        timings.reserveCapacity(sampleCount)
        for _ in 0..<sampleCount {
            autoreleasepool {
                let start = DispatchTime.now().uptimeNanoseconds
                let result = buildMenu()
                timings.append(DispatchTime.now().uptimeNanoseconds - start)
                XCTAssertNotNil(result)
            }
        }
        let p95 = MixedMenuFixture.p95Milliseconds(timings)
        print("Finder AppKit renderer P95: \(String(format: "%.3f", p95)) ms (50 nodes, \(sampleCount) samples)")
        XCTAssertLessThan(p95, 1)
    }
}
