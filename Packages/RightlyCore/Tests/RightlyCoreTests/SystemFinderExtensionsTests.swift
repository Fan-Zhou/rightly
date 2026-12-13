import Foundation
import RightlyCore
import XCTest

final class SystemFinderExtensionsTests: XCTestCase {
    func testParserHandlesAllFlagsSpacesAndSummaryLine() {
        let sample = """
        +    com.example.rightly.finder-extension(0.2.2)\t11F5C259-8364-4E8E-9F07-9B74767BC622\t2026-12-04 01:47:53 +0000\t/Applications/Rightly.app/Contents/PlugIns/RightlyFinderExtension.appex
             com.google.GeminiMacOS.FinderSync(1.156.07.0)\t79F00533-02A1-45CA-A88E-A166DBD15383\t2026-12-11 07:51:42 +0000\t/Applications/Gemini.app/Contents/PlugIns/FinderSyncExtension.appex
        +    com.tencent.inputmethod.wetype.FinderSync(3.0.3)\t651FD46F-B17B-420A-B854-7956DDE1211B\t2026-12-11 13:16:33 +0000\t/Library/Input Methods/WeType.app/Contents/PlugIns/WeTypeFinderSync.appex
        -    com.kingsoft.wpsoffice.mac.WPSFinderMenu\t077DA9C3-597F-4EAE-98C9-150C14B843CB\t2026-12-11 05:58:51 +0000\t/Applications/wpsoffice.app/Contents/PlugIns/WPSFinderMenu.appex
        !    com.broken.ext(1.0)\tAAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE\t2026-12-11 05:58:51 +0000\t/Applications/Broken.app/Contents/PlugIns/Broken.appex
        =    com.superseded.ext(1.0)\tAAAAAAAA-BBBB-CCCC-DDDD-FFFFFFFFFFFF\t2026-12-11 05:58:51 +0000\t/Applications/Old.app/Contents/PlugIns/Old.appex
        malformed line without tabs
         (6 plug-ins)
        """

        let records = PluginKitOutputParser.parse(sample)
        XCTAssertEqual(records.count, 6)

        XCTAssertEqual(records[0].election, .enabled)
        XCTAssertEqual(records[0].bundleID, "com.example.rightly.finder-extension")
        XCTAssertEqual(records[0].version, "0.2.2")

        XCTAssertEqual(records[1].election, .defaultOff)
        XCTAssertFalse(records[1].election.isEnabled)

        XCTAssertEqual(records[2].path, "/Library/Input Methods/WeType.app/Contents/PlugIns/WeTypeFinderSync.appex")

        XCTAssertEqual(records[3].election, .disabled)
        XCTAssertNil(records[3].version)

        XCTAssertEqual(records[4].election, .superseded)
        XCTAssertEqual(records[5].election, .superseded)
    }

    func testCatalogDeduplicatesResolvesHostAppAndSorts() {
        let records = [
            RawFinderSyncRecord(
                election: .defaultOff,
                bundleID: "com.acme.sync",
                version: "1.0",
                uuid: "1",
                timestamp: "t",
                path: "/Users/me/Downloads/Acme.app/Contents/PlugIns/AcmeSync.appex"
            ),
            RawFinderSyncRecord(
                election: .enabled,
                bundleID: "com.acme.sync",
                version: "2.0",
                uuid: "2",
                timestamp: "t",
                path: "/Applications/Acme.app/Contents/PlugIns/AcmeSync.appex"
            ),
            RawFinderSyncRecord(
                election: .enabled,
                bundleID: "com.example.rightly.finder-extension",
                version: "0.2.2",
                uuid: "3",
                timestamp: "t",
                path: "/Applications/Rightly.app/Contents/PlugIns/RightlyFinderExtension.appex"
            ),
            RawFinderSyncRecord(
                election: .disabled,
                bundleID: "com.stale.ext",
                version: "1.0",
                uuid: "4",
                timestamp: "t",
                path: "/Applications/Deleted.app/Contents/PlugIns/Deleted.appex"
            ),
        ]

        let items = SystemFinderExtensionCatalog.build(
            from: records,
            rightlyBundleID: "com.example.rightly.finder-extension",
            fileExists: { !$0.contains("Deleted.app") },
            metadataLoader: { extURL, hostURL in
                SystemFinderExtensionMetadata(
                    extensionDisplayName: extURL.deletingPathExtension().lastPathComponent,
                    hostAppDisplayName: hostURL?.deletingPathExtension().lastPathComponent
                )
            }
        )

        XCTAssertEqual(items.count, 3)
        // Enabled group first, with Rightly pinned at top.
        XCTAssertEqual(items[0].bundleID, "com.example.rightly.finder-extension")
        XCTAssertTrue(items[0].isRightlySelf)
        XCTAssertTrue(items[0].isEnabled)

        XCTAssertEqual(items[1].bundleID, "com.acme.sync")
        XCTAssertEqual(items[1].version, "2.0")
        XCTAssertEqual(items[1].hostAppURL?.path, "/Applications/Acme.app")
        XCTAssertEqual(items[1].revealTargetURL.path, "/Applications/Acme.app")
        XCTAssertTrue(items[1].hasDuplicateConflict)
        XCTAssertEqual(items[1].duplicateURLs.count, 2)

        XCTAssertEqual(items[2].bundleID, "com.stale.ext")
        XCTAssertFalse(items[2].isEnabled)
        XCTAssertTrue(items[2].isStalePath)
    }

    func testServiceRejectsTogglingRightlySelf() async {
        let runner = StubPluginKitRunner(responses: [])
        let service = SystemFinderExtensionService(
            runner: runner,
            rightlyBundleID: "com.example.rightly.finder-extension"
        )

        do {
            _ = try await service.setEnabled(false, for: "com.example.rightly.finder-extension")
            XCTFail("Expected cannotToggleRightlySelf error")
        } catch let error as SystemFinderExtensionError {
            XCTAssertEqual(error, .cannotToggleRightlySelf)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        let invocations = await runner.recordedArguments()
        XCTAssertTrue(invocations.isEmpty)
    }

    func testServiceTogglesAndVerifiesRefreshedState() async throws {
        let afterDisable = """
        -    com.aone.keka.KekaFinderIntegration(1.6.7)\tUUID\t2026-12-11 00:00:00 +0000\t/Applications/Keka.app/Contents/PlugIns/KekaFinderIntegration.appex
        """
        let runner = StubPluginKitRunner(responses: [.success(""), .success(afterDisable)])
        let service = SystemFinderExtensionService(
            runner: runner,
            rightlyBundleID: "com.example.rightly.finder-extension",
            fileExists: { _ in true },
            metadataLoader: { _, _ in .init(extensionDisplayName: "Keka", hostAppDisplayName: "Keka") }
        )

        let updated = try await service.setEnabled(false, for: "com.aone.keka.KekaFinderIntegration")
        XCTAssertEqual(updated.count, 1)
        XCTAssertFalse(updated[0].isEnabled)

        let invocations = await runner.recordedArguments()
        XCTAssertEqual(invocations, [
            ["-e", "ignore", "-i", "com.aone.keka.KekaFinderIntegration"],
            SystemFinderExtensionService.discoveryArguments,
        ])
    }

    func testServiceFailsWhenVerificationStateDoesNotMatch() async {
        let stillEnabled = """
        +    com.aone.keka.KekaFinderIntegration(1.6.7)\tUUID\t2026-12-11 00:00:00 +0000\t/Applications/Keka.app/Contents/PlugIns/KekaFinderIntegration.appex
        """
        let runner = StubPluginKitRunner(responses: [.success(""), .success(stillEnabled)])
        let service = SystemFinderExtensionService(
            runner: runner,
            rightlyBundleID: "com.example.rightly.finder-extension",
            fileExists: { _ in true },
            metadataLoader: { _, _ in .init(extensionDisplayName: "Keka", hostAppDisplayName: "Keka") }
        )

        do {
            _ = try await service.setEnabled(false, for: "com.aone.keka.KekaFinderIntegration")
            XCTFail("Expected verificationMismatch")
        } catch let error as SystemFinderExtensionError {
            XCTAssertEqual(
                error,
                .verificationMismatch(bundleID: "com.aone.keka.KekaFinderIntegration", expectedEnabled: false)
            )
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}

private actor StubPluginKitRunner: PluginKitRunning {
    private var responses: [Result<String, Error>]
    private var calls: [[String]] = []

    init(responses: [Result<String, Error>]) {
        self.responses = responses
    }

    func run(arguments: [String]) async throws -> String {
        calls.append(arguments)
        guard !responses.isEmpty else {
            throw SystemFinderExtensionError.commandFailed(exitCode: 1, stderr: "no stub response")
        }
        return try responses.removeFirst().get()
    }

    func recordedArguments() -> [[String]] {
        calls
    }
}
