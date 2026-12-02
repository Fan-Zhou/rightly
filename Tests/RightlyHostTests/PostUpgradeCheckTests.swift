import XCTest

final class PostUpgradeCheckTests: XCTestCase {
    func testOnlyChangedBuildNeedsPostUpgradeCheck() {
        let suiteName = UUID().uuidString
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let original = PostUpgradeCheck(build: "1", defaults: defaults)
        XCTAssertFalse(original.isRequired, "A clean install uses regular onboarding")
        original.recordLaunch()
        XCTAssertEqual(defaults.string(forKey: "lastLaunchedBundleVersion"), "1")

        let upgraded = PostUpgradeCheck(build: "2", defaults: defaults)
        XCTAssertTrue(upgraded.isRequired)
        upgraded.recordLaunch()

        XCTAssertFalse(PostUpgradeCheck(build: "2", defaults: defaults).isRequired)
    }

    func testHelperPingWithOldBuildOrVersionRequiresRepair() {
        let installed = ComponentVersion(version: "0.2.0", build: "2")

        XCTAssertTrue(installed.matches(version: "0.2.0", build: "2"))
        XCTAssertFalse(installed.matches(version: "0.2.0", build: "1"))
        XCTAssertFalse(installed.matches(version: "0.1.0", build: "2"))
    }
}
