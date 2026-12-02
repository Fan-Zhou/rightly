import Foundation

public struct ActionHelperPing: Equatable, Sendable {
    public let version: String
    public let build: String
    public let pid: Int32
}

public enum ActionHelperClientError: LocalizedError, Equatable {
    case disconnected
    case pingTimedOut

    public var errorDescription: String? {
        switch self {
        case .disconnected: return String(localized: "The Action Helper connection was closed.", bundle: .module)
        case .pingTimedOut: return String(localized: "The Action Helper did not respond to the health check.", bundle: .module)
        }
    }
}

public struct ActionHelperClient: Sendable {
    private let makeConnection: @Sendable () -> NSXPCConnection
    private let pingTimeout: TimeInterval

    public init() {
        self.init(makeConnection: { NSXPCConnection(machServiceName: RightlyConstants.xpcMachServiceName) })
    }

    init(pingTimeout: TimeInterval = 3, makeConnection: @escaping @Sendable () -> NSXPCConnection) {
        self.pingTimeout = pingTimeout
        self.makeConnection = makeConnection
    }

    public func execute(_ request: ActionExecutionRequest) async throws -> ActionExecutionResult {
        let payload = try JSONEncoder().encode(request)
        let reply: Data = try await call { proxy, receive in
            proxy.execute(payload) { receive(.success($0)) }
        }
        return try JSONDecoder().decode(ActionExecutionResult.self, from: reply)
    }

    public func ping() async throws -> ActionHelperPing {
        try await call(timeout: pingTimeout) { proxy, receive in
            proxy.ping { receive(.success(.init(version: $0, build: $1, pid: $2))) }
        }
    }

    private func call<Value: Sendable>(
        timeout: TimeInterval? = nil,
        send: (ActionHelperXPCProtocol, @escaping (Result<Value, Error>) -> Void) -> Void
    ) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            let connection = makeConnection()
            let pending = PendingHelperCall(connection: connection, continuation: continuation)
            connection.remoteObjectInterface = NSXPCInterface(with: ActionHelperXPCProtocol.self)
            connection.invalidationHandler = { pending.finish(.failure(ActionHelperClientError.disconnected)) }
            connection.interruptionHandler = { pending.finish(.failure(ActionHelperClientError.disconnected)) }
            connection.activate()

            if let timeout {
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak pending] in
                    pending?.finish(.failure(ActionHelperClientError.pingTimedOut))
                }
            }
            guard let proxy = connection.remoteObjectProxyWithErrorHandler({ pending.finish(.failure($0)) })
                    as? ActionHelperXPCProtocol else {
                pending.finish(.failure(ActionHelperClientError.disconnected))
                return
            }
            send(proxy, pending.finish)
        }
    }
}

/// The reply, timeout, and XPC error callbacks can race on different queues.
private final class PendingHelperCall<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: (NSXPCConnection, CheckedContinuation<Value, Error>)?

    init(connection: NSXPCConnection, continuation: CheckedContinuation<Value, Error>) {
        pending = (connection, continuation)
    }

    func finish(_ result: Result<Value, Error>) {
        lock.lock()
        let call = pending
        pending = nil
        lock.unlock()
        guard let (connection, continuation) = call else { return }
        connection.invalidate()
        continuation.resume(with: result)
    }
}
