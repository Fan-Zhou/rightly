import Foundation
import RightlyCore

final class ActionHelperService: NSObject, NSXPCListenerDelegate, ActionHelperXPCProtocol {
    private let executor: ActionExecutor
    private let identity: (version: String, build: String, pid: Int32)
    private let lifecycle: HelperLifecycle

    init(executor: ActionExecutor, identity: (version: String, build: String, pid: Int32),
         idleTimeout: TimeInterval = 30, onIdle: @escaping () -> Void) {
        self.executor = executor
        self.identity = identity
        lifecycle = HelperLifecycle(timeout: idleTimeout, onIdle: onIdle)
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: ActionHelperXPCProtocol.self)
        connection.exportedObject = self
        connection.activate()
        return true
    }

    func execute(_ payload: Data, reply: @escaping (Data) -> Void) {
        guard lifecycle.beginRequest() else { return }
        Task {
            defer { lifecycle.endRequest() }
            let result: ActionExecutionResult
            if let request = try? JSONDecoder().decode(ActionExecutionRequest.self, from: payload) {
                result = await executor.execute(request)
            } else {
                result = .init(success: false, errorMessage: String(localized: "The Action Helper could not decode the request."))
            }
            // ActionExecutionResult contains only JSON-encodable scalars.
            let encoded = (try? JSONEncoder().encode(result)) ?? Data()
            reply(encoded)
        }
    }

    func ping(reply: @escaping (String, String, Int32) -> Void) {
        guard lifecycle.beginRequest() else { return }
        defer { lifecycle.endRequest() }
        reply(identity.version, identity.build, identity.pid)
    }
}

private final class HelperLifecycle {
    private let lock = NSLock()
    private let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
    private let timeout: TimeInterval
    private let onIdle: () -> Void
    private var activeRequests = 0
    private var deadline: DispatchTime
    private var exiting = false

    init(timeout: TimeInterval, onIdle: @escaping () -> Void) {
        self.timeout = timeout
        self.onIdle = onIdle
        deadline = .now() + timeout
        timer.setEventHandler { [weak self] in self?.exitIfIdle() }
        timer.schedule(deadline: deadline)
        timer.activate()
    }

    deinit { timer.cancel() }

    func beginRequest() -> Bool {
        lock.withLock {
            guard !exiting else { return false }
            activeRequests += 1
            if activeRequests == 1 { timer.schedule(deadline: .distantFuture) }
            return true
        }
    }

    func endRequest() {
        lock.withLock {
            activeRequests -= 1
            if activeRequests == 0 {
                deadline = .now() + timeout
                timer.schedule(deadline: deadline)
            }
        }
    }

    private func exitIfIdle() {
        let shouldExit = lock.withLock {
            // A timer event can already be queued when a request disarms it.
            guard !exiting, activeRequests == 0, DispatchTime.now() >= deadline else { return false }
            exiting = true
            return true
        }
        if shouldExit { onIdle() }
    }
}
