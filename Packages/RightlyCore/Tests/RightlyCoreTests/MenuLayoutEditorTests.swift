import RightlyCore
import XCTest

final class MenuLayoutEditorTests: XCTestCase {
    func testNewFilePlacementReservesSpaceForItsFutureTemplateSubmenu() {
        let newFile = MenuNode.action(.init(id: "newFile", isEnabled: false), definition: .newFile)
        let inner = MenuNode.group(.init(id: "inner"), children: [])
        let outer = MenuNode.group(.init(id: "outer"), children: [inner])
        var editor = MenuLayoutEditor([outer])

        XCTAssertFalse(editor.insert(newFile, at: .inside("inner")))
        XCTAssertTrue(editor.insert(newFile, at: .inside("outer")))
        XCTAssertFalse(editor.move("newFile", to: .inside("inner")))
        XCTAssertEqual(editor.depth(of: "newFile"), 1)

        let group = MenuNode.group(.init(id: "group"), children: [newFile])
        editor = MenuLayoutEditor([outer, group])
        XCTAssertFalse(editor.move("group", to: .inside("outer")))
        XCTAssertEqual(editor.nodes, [outer, group])
    }

    func testMovingAGroupCannotNestItsDescendantBeyondTheSubmenuLimit() {
        let child = MenuNode.group(.init(id: "child"), children: [])
        let source = MenuNode.group(.init(id: "source"), children: [child])
        let target = MenuNode.group(.init(id: "target"), children: [])
        var editor = MenuLayoutEditor([source, target])

        XCTAssertFalse(editor.move("source", to: .inside("target")))
        XCTAssertFalse(editor.move("source", to: .inside("child")))
        XCTAssertEqual(editor.nodes, [source, target])
        XCTAssertTrue(editor.move("child", to: .inside("target")))
        XCTAssertEqual(editor.nodes, [
            .group(source.properties, children: []), .group(target.properties, children: [child]),
        ])
        let tooDeep = MenuNode.group(.init(id: "too-deep"), children: [])
        XCTAssertFalse(editor.insert(tooDeep, at: .inside("child")))
        let leaf = MenuNode.action(.init(id: "leaf"), definition: .copyFilename)
        XCTAssertTrue(editor.insert(leaf, at: .inside("child")))
        XCTAssertEqual(editor.depth(of: "leaf"), 2)
    }

    func testSiblingCommandsReorderWithinTheSelectedGroup() {
        let a = MenuNode.action(.init(id: "a"), definition: .copyPath())
        let b = MenuNode.action(.init(id: "b"), definition: .copyFilename)
        let root = MenuNode.separator(.init(id: "root"))
        let group = MenuNode.group(.init(id: "group"), children: [a, b])
        var editor = MenuLayoutEditor([root, group])

        XCTAssertFalse(editor.moveAmongSiblings("a", down: false))
        XCTAssertTrue(editor.moveAmongSiblings("a", down: true))
        XCTAssertEqual(editor.nodes, [root, .group(group.properties, children: [b, a])])
        XCTAssertFalse(editor.moveAmongSiblings("a", down: true))
    }
}
