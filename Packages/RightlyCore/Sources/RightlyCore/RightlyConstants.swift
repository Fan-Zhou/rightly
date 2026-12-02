import Foundation

public enum RightlyConstants {
    public static let appGroupID = Bundle.main.object(forInfoDictionaryKey: "RightlyAppGroupID") as? String
        ?? "group.example.rightly"

    public static let configDidChangeNotificationName = "\(appGroupID).configDidChange"
    public static let xpcMachServiceName = "\(appGroupID).action-helper"

    public static let hostAppBundleID = Bundle.main.object(forInfoDictionaryKey: "RightlyHostBundleID") as? String
        ?? "com.example.rightly"
    public static let finderExtensionBundleID = "\(hostAppBundleID).finder-extension"
    public static let actionHelperBundleID = "\(hostAppBundleID).action-helper"
    public static let launchAgentPlistName = "\(actionHelperBundleID).plist"
}
