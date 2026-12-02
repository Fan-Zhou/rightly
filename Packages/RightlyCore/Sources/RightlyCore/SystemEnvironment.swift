import AppKit
import Foundation
import UserNotifications

public protocol SystemEnvironment {
    func urlForApplication(bundleIdentifier: String) -> URL?
    func open(urls: [URL], withApplicationAt applicationURL: URL) async throws
    func activateFileViewerSelecting(_ urls: [URL])
    func writeToPasteboard(_ text: String)
    func postNotification(title: String, body: String)
    func postDarwinNotification(_ name: String)
}

public struct MacSystemEnvironment: SystemEnvironment {
    public init() {}

    public func urlForApplication(bundleIdentifier: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
    }

    public func open(urls: [URL], withApplicationAt applicationURL: URL) async throws {
        _ = try await NSWorkspace.shared.open(urls, withApplicationAt: applicationURL, configuration: .init())
    }

    public func activateFileViewerSelecting(_ urls: [URL]) {
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    public func writeToPasteboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    public func postNotification(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        UNUserNotificationCenter.current().add(.init(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    public func postDarwinNotification(_ name: String) {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(name as CFString), nil, nil, true
        )
    }
}
