import RightlyCore
import XCTest

final class RightlyConstantsTests: XCTestCase {
    func testAppGroupNamespacesIPC() {
        XCTAssertEqual(RightlyConstants.xpcMachServiceName, "group.example.rightly.action-helper")
        XCTAssertEqual(RightlyConstants.configDidChangeNotificationName, "group.example.rightly.configDidChange")
    }

    func testActionHelperRegistrationUsesItsBundleIdentifier() {
        XCTAssertEqual(RightlyConstants.launchAgentPlistName, "com.example.rightly.action-helper.plist")
    }
}
