import Foundation

struct PostUpgradeCheck {
    private static let lastLaunchedBundleVersion = "lastLaunchedBundleVersion"

    let build: String
    let defaults: UserDefaults

    var isRequired: Bool {
        guard let previousBuild = defaults.string(forKey: Self.lastLaunchedBundleVersion) else { return false }
        return previousBuild != build
    }

    func recordLaunch() {
        if defaults.string(forKey: Self.lastLaunchedBundleVersion) != build {
            defaults.set(build, forKey: Self.lastLaunchedBundleVersion)
        }
    }
}

struct ComponentVersion {
    let version: String
    let build: String

    init(version: String, build: String) {
        self.version = version
        self.build = build
    }

    init?(bundle: Bundle) {
        guard let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String else { return nil }
        self.init(version: version, build: build)
    }

    func matches(version: String, build: String) -> Bool {
        self.version == version && self.build == build
    }
}
