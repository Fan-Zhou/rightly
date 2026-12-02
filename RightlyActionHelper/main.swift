import Foundation
import os
import RightlyCore

let logger = Logger(subsystem: RightlyConstants.actionHelperBundleID, category: "startup")
guard let requirement = HelperCodeSigning.clientRequirement() else {
    logger.error("The Action Helper needs an Apple code signing team to accept XPC connections.")
    exit(EXIT_FAILURE)
}
guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
      let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String else {
    logger.error("The Action Helper bundle is missing version information.")
    exit(EXIT_FAILURE)
}

let templates = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: RightlyConstants.appGroupID)
    .map { ConfigStore(directoryURL: $0).templatesDirectoryURL }
let service = ActionHelperService(
    executor: ActionExecutor(environment: MacSystemEnvironment(requestNotificationAuthorization: true),
                             templatesDirectoryURL: templates),
    identity: (version, build, ProcessInfo.processInfo.processIdentifier),
    onIdle: { exit(EXIT_SUCCESS) }
)
let listener = NSXPCListener(machServiceName: RightlyConstants.xpcMachServiceName)
listener.setConnectionCodeSigningRequirement(requirement)
listener.delegate = service
listener.activate()

// Keep the main run loop available to AppKit without starting NSApplication.
RunLoop.main.add(Port(), forMode: .default)
withExtendedLifetime((listener, service)) { RunLoop.main.run() }
