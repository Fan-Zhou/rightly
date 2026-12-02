import AppKit
import SwiftUI

@main
struct RightlyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var workbench = HostWorkbenchModel()

    var body: some Scene {
        Window("Rightly", id: "workbench") {
            WorkbenchView(model: workbench)
                .environmentObject(appDelegate.updates)
                .frame(minWidth: 820, minHeight: 570)
        }
        .defaultSize(width: 1000, height: 690)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .appInfo) {
                CheckForUpdatesButton(updates: appDelegate.updates)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor lazy var updates = HostUpdates()

    func applicationDidFinishLaunching(_ notification: Notification) {
        updates.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
