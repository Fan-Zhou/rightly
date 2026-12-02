import AppKit
import Foundation
import os
import UserNotifications

public protocol SystemEnvironment {
    func urlForApplication(bundleIdentifier: String) -> URL?
    func open(urls: [URL], withApplicationAt applicationURL: URL) async throws
    func runCommand(at executable: URL, arguments: [String]) async throws
    func activateFileViewerSelecting(_ urls: [URL])
    func writeToPasteboard(_ text: String)
    func postNotification(title: String, body: String)
    func postDarwinNotification(_ name: String)
}

public extension SystemEnvironment {
    func runCommand(at executable: URL, arguments: [String]) async throws {
        throw CocoaError(.executableNotLoadable)
    }
}

public struct MacSystemEnvironment: SystemEnvironment {
    private static let pasteboardLock = NSLock()
    private static let notificationLogger = Logger(subsystem: RightlyConstants.hostAppBundleID, category: "Notifications")
    private let requestNotificationAuthorization: Bool

    public init(requestNotificationAuthorization: Bool = false) {
        self.requestNotificationAuthorization = requestNotificationAuthorization
    }

    public func urlForApplication(bundleIdentifier: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
    }

    public func open(urls: [URL], withApplicationAt applicationURL: URL) async throws {
        _ = try await NSWorkspace.shared.open(urls, withApplicationAt: applicationURL, configuration: .init())
    }

    public func runCommand(at executable: URL, arguments: [String]) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { child in
                if child.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: CocoaError(.executableLoad))
                }
            }
            do { try process.run() } catch { continuation.resume(throwing: error) }
        }
    }

    public func activateFileViewerSelecting(_ urls: [URL]) {
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    public func writeToPasteboard(_ text: String) {
        Self.pasteboardLock.withLock {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
        }
    }

    public func postNotification(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let center = UNUserNotificationCenter.current()
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        let deliver = {
            center.add(request) { error in
                if let error {
                    Self.notificationLogger.error("Could not post notification: \(error.localizedDescription, privacy: .private)")
                }
            }
        }
        if requestNotificationAuthorization {
            center.requestAuthorization(options: [.alert]) { granted, error in
                if granted {
                    deliver()
                } else if let error {
                    Self.notificationLogger.error("Could not request notification permission: \(error.localizedDescription, privacy: .private)")
                } else {
                    Self.notificationLogger.notice("Notification permission was denied")
                }
            }
        } else {
            deliver()
        }
    }

    public func postDarwinNotification(_ name: String) {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(name as CFString), nil, nil, true
        )
    }
}
