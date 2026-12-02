import AppKit
import SwiftUI

@main
struct RightlyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var workbench = HostWorkbenchModel()

    var body: some Scene {
        Window("Rightly", id: "workbench") {
            WorkbenchView(model: workbench)
                .frame(minWidth: 820, minHeight: 570)
        }
        .defaultSize(width: 1000, height: 690)
        .windowResizability(.contentMinSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
