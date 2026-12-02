import Foundation
@testable import RightlyCore
import XCTest

final class ActionHelperClientTests: XCTestCase {
    func testPingReturnsHelperIdentity() async throws {
        let fixture = HelperFixture()
        defer { fixture.listener.invalidate() }

        let ping = try await fixture.client.ping()

        XCTAssertEqual(ping.version, "0.1.0")
        XCTAssertEqual(ping.build, "17")
        XCTAssertEqual(ping.pid, 12345)
    }

    func testPingTimesOutIfHelperDoesNotReply() async throws {
        let fixture = HelperFixture(repliesToPing: false)
        defer { fixture.listener.invalidate() }

        do {
            _ = try await fixture.client.ping()
            XCTFail("Expected a timeout")
        } catch {
            XCTAssertEqual(error as? ActionHelperClientError, .pingTimedOut)
        }
    }

    func testExecuteDecodesAnActionFailureAsAResult() async throws {
        let fixture = HelperFixture()
        defer { fixture.listener.invalidate() }
        let request = ActionExecutionRequest(action: .newFile, containerURL: URL(fileURLWithPath: "/tmp"))

        let result = try await fixture.client.execute(request)

        XCTAssertFalse(result.success)
        XCTAssertEqual(result.errorMessage, "A template is required for /tmp.")
    }
}

private final class HelperFixture: NSObject, NSXPCListenerDelegate, ActionHelperXPCProtocol, @unchecked Sendable {
    let listener = NSXPCListener.anonymous()
    private let repliesToPing: Bool

    init(repliesToPing: Bool = true) {
        self.repliesToPing = repliesToPing
        super.init()
        listener.delegate = self
        listener.activate()
    }

    var client: ActionHelperClient {
        ActionHelperClient(pingTimeout: 0.25) { NSXPCConnection(listenerEndpoint: self.listener.endpoint) }
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: ActionHelperXPCProtocol.self)
        connection.exportedObject = self
        connection.activate()
        return true
    }

    func ping(reply: @escaping (String, String, Int32) -> Void) {
        if repliesToPing { reply("0.1.0", "17", 12345) }
    }

    func execute(_ request: Data, reply: @escaping (Data) -> Void) {
        guard let decoded = try? JSONDecoder().decode(ActionExecutionRequest.self, from: request) else {
            reply(Data())
            return
        }
        let result = ActionExecutionResult(success: false,
                                           errorMessage: "A template is required for \(decoded.containerURL.path).")
        reply((try? JSONEncoder().encode(result)) ?? Data())
    }
}
