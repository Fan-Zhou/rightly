import AppKit
import RightlyCore
import UniformTypeIdentifiers

/// Prepares everything that needs bundle, workspace, or type-database access before rendering.
struct FinderMenuSnapshot {
    let config: RightlyConfig
    private let packageExtensions: Set<String>
    private var observedExtensions: [String: Bool] = [:]
    private var observationOrder: [String] = []
    private let titles: [String: String]
    private let images: [IconKey: NSImage]
    private static let maximumCachedExtensions = 128
    private static let maximumPreparedIconsPerLayout = 128

    private enum IconKey: Hashable {
        case symbol(String)
        case app(bundleIdentifier: String, path: String?)

        init?(_ icon: IconSpec) {
            switch icon {
            case .none: return nil
            case .sfSymbol(let name): self = .symbol(name)
            case .appIcon(let app): self = .app(bundleIdentifier: app.bundleIdentifier, path: app.lastKnownPath)
            }
        }
    }

    init(config: RightlyConfig, bundle: Bundle = .main) {
        self.config = config
        var extensions = Self.systemPackageExtensions
        var ruleExtensions = Set<String>()
        var attemptedIcons = Set<IconKey>()
        var titles: [String: String] = [:]
        var images: [IconKey: NSImage] = [:]

        func prepare(_ nodes: [MenuNode], depth: Int, preparedIconsForLayout: inout Int) {
            for node in nodes where node.isEnabled {
                if case let .localizationKey(key) = node.resolvedTitle, titles[key] == nil {
                    titles[key] = bundle.localizedString(forKey: key, value: nil, table: "FinderMenu")
                }
                if let key = IconKey(node.icon),
                   preparedIconsForLayout < Self.maximumPreparedIconsPerLayout,
                   attemptedIcons.insert(key).inserted {
                    preparedIconsForLayout += 1
                    images[key] = Self.prepareImage(key)
                }
                for fileExtension in node.selectionContext.fileExtensions
                where ruleExtensions.count < Self.maximumCachedExtensions {
                    let name = SelectionContextRule.normalizeFileExtension(fileExtension)
                    if !name.isEmpty, !extensions.contains(name) { ruleExtensions.insert(name) }
                }
                if case let .group(_, children) = node, depth < MenuLayoutEditor.maximumSubmenuDepth {
                    prepare(children, depth: depth + 1, preparedIconsForLayout: &preparedIconsForLayout)
                }
            }
        }

        var windowPreparedIcons = 0
        prepare(config.menuLayout, depth: 0, preparedIconsForLayout: &windowPreparedIcons)
        var sidebarPreparedIcons = 0
        prepare(config.sidebarMenuLayout, depth: 0, preparedIconsForLayout: &sidebarPreparedIcons)
        let classified = Self.classifyPackageExtensions(ruleExtensions)
        extensions.formUnion(classified.keys.filter { classified[$0] == true })
        packageExtensions = extensions
        self.titles = titles
        self.images = images
        recordPackageExtensions(classified.filter { !$0.value })
    }

    func isPackage(fileExtension: String) -> Bool {
        let name = SelectionContextRule.normalizeFileExtension(fileExtension)
        return packageExtensions.contains(name) || observedExtensions[name] == true
    }

    func unclassifiedPackageExtensions(in urls: [URL]) -> Set<String> {
        // Only sample the first part of large selections. Everything here is lexical.
        var candidates = Set<String>()
        for url in urls.prefix(32) where url.isFileURL && url.hasDirectoryPath {
            let name = SelectionContextRule.normalizeFileExtension(url.pathExtension)
            if !name.isEmpty, !packageExtensions.contains(name), observedExtensions[name] == nil {
                candidates.insert(name)
            }
        }
        return candidates
    }

    /// The type database may require IPC. Call off the Finder menu callback.
    static func isDeclaredPackageExtension(_ fileExtension: String) -> Bool {
        let name = SelectionContextRule.normalizeFileExtension(fileExtension)
        guard !name.isEmpty else { return false }
        if systemPackageExtensions.contains(name) { return true }
        return UTType.types(tag: name, tagClass: .filenameExtension, conformingTo: .package)
            .contains(where: \.isDeclared)
    }

    /// The type database may require IPC. Call off the Finder menu callback.
    static func classifyPackageExtensions(_ names: Set<String>) -> [String: Bool] {
        Dictionary(uniqueKeysWithValues: names.map { name in
            (name, isDeclaredPackageExtension(name))
        })
    }

    mutating func recordPackageExtensions(_ classified: [String: Bool]) {
        for (name, isPackage) in classified {
            if observedExtensions.updateValue(isPackage, forKey: name) == nil {
                observationOrder.append(name)
            }
        }
        let overflow = max(0, observationOrder.count - Self.maximumCachedExtensions)
        for name in observationOrder.prefix(overflow) { observedExtensions.removeValue(forKey: name) }
        observationOrder.removeFirst(overflow)
    }

    func title(_ title: ResolvedMenuTitle) -> String {
        title.render { titles[$0] ?? $0 }
    }

    func image(_ spec: IconSpec) -> NSImage? {
        IconKey(spec).flatMap { images[$0] }
    }

    private static let systemPackageExtensions: Set<String> = {
        var extensions: Set<String> = ["app", "appex", "bundle", "framework", "plugin", "pkg", "mpkg", "pages",
                                      "numbers", "key", "xcodeproj", "xcworkspace", "photoslibrary", "playground"]
        let systemTypes: [UTType] = [.applicationBundle, .bundle, .framework, .pluginBundle, .rtfd,
                                    .osaScriptBundle, .spotlightImporter, .quickLookGenerator, .xpcService,
                                    .systemPreferencesPane]
        for type in systemTypes {
            extensions.formUnion(type.tags[.filenameExtension, default: []].map(SelectionContextRule.normalizeFileExtension))
        }
        return extensions
    }()

    private static func prepareImage(_ key: IconKey) -> NSImage? {
        switch key {
        case .symbol(let name):
            guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 13, weight: .regular)) else { return nil }
            return rasterize(image, isTemplate: true)
        case let .app(bundleIdentifier, lastKnownPath):
            let app = AppReference(bundleIdentifier: bundleIdentifier, lastKnownPath: lastKnownPath)
            guard let url = AppDiscoveryService().applicationURL(for: app) else { return nil }
            return rasterize(NSWorkspace.shared.icon(forFile: url.path), isTemplate: false)
        }
    }

    private static func rasterize(_ source: NSImage, isTemplate: Bool) -> NSImage? {
        guard source.size.width > 0, source.size.height > 0,
              let bitmap = CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpaceCreateDeviceRGB(),
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let scale = min(2, 32 / max(source.size.width, source.size.height))
        let width = source.size.width * scale
        let height = source.size.height * scale
        let rect = CGRect(x: (32 - width) / 2, y: (32 - height) / 2, width: width, height: height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: bitmap, flipped: false)
        NSGraphicsContext.current?.imageInterpolation = .high
        source.draw(in: rect)
        NSGraphicsContext.restoreGraphicsState()
        guard let rendered = bitmap.makeImage() else { return nil }
        let icon = NSImage(cgImage: rendered, size: NSSize(width: 16, height: 16))
        icon.isTemplate = isTemplate
        return icon
    }
}
