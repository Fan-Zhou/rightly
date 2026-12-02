import Foundation
import RightlyCore
import XCTest

final class ActionHelperServiceTests: XCTestCase {
    func testLargeSelectionKeepsHelperActiveUntilReplyThenExitsWhenIdle() async throws {
        let idle = expectation(description: "helper exits when idle")
        let active = expectation(description: "action stays active past its idle window")
        let identity = (version: "0.1.0", build: "17", pid: ProcessInfo.processInfo.processIdentifier)
        let executor = ActionExecutor(environment: LoopbackEnvironment(onNotification: {
            active.fulfill()
        }))
        let service = ActionHelperService(executor: executor, identity: identity, idleTimeout: 0.4) {
            idle.fulfill()
        }
        let listener = NSXPCListener.anonymous()
        listener.delegate = service
        listener.activate()
        defer { listener.invalidate() }

        let connection = NSXPCConnection(listenerEndpoint: listener.endpoint)
        connection.remoteObjectInterface = NSXPCInterface(with: ActionHelperXPCProtocol.self)
        connection.activate()
        defer { connection.invalidate() }

        let proxy = try XCTUnwrap(connection.remoteObjectProxy as? ActionHelperXPCProtocol)
        let directory = FileManager.default.temporaryDirectory
        let paths = (1...500).map { directory.appendingPathComponent("Selected file \($0)") }
        let request = ActionExecutionRequest(
            action: .shellScript(interpreter: "/bin/sh", script: "sleep 0.8; printf '%s\\n' \"$#\" \"${500}\"",
                                 useLoginShell: false, timeoutSeconds: 2, outputMode: .notify),
            containerURL: directory, selectedURLs: paths
        )
        let payload = try JSONEncoder().encode(request)
        let replied = expectation(description: "action reply")
        proxy.execute(payload) { data in
            XCTAssertEqual(try? JSONDecoder().decode(ActionExecutionResult.self, from: data).stdout,
                           "500\n\(paths[499].path)\n")
            replied.fulfill()
        }

        await fulfillment(of: [active, replied, idle], timeout: 3, enforceOrder: true)
    }
}

private struct LoopbackEnvironment: SystemEnvironment {
    let onNotification: () -> Void

    func urlForApplication(bundleIdentifier: String) -> URL? { nil }
    func open(urls: [URL], withApplicationAt applicationURL: URL) async throws {}
    func activateFileViewerSelecting(_ urls: [URL]) {}
    func writeToPasteboard(_ text: String) {}
    func postNotification(title: String, body: String) { onNotification() }
    func postDarwinNotification(_ name: String) {}
}
