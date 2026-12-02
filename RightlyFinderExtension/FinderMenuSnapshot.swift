import AppKit
import RightlyCore
import UniformTypeIdentifiers

/// Prepares everything that needs bundle, workspace, or type-database access before rendering.
struct FinderMenuSnapshot {
    let config: RightlyConfig
    let packageExtensions: Set<String>
    private let titles: [String: String]
    private let images: [IconKey: NSImage]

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
        var checkedExtensions = extensions
        var attemptedIcons = Set<IconKey>()
        var titles: [String: String] = [:]
        var images: [IconKey: NSImage] = [:]

        func prepare(_ nodes: [MenuNode], depth: Int) {
            for node in nodes where node.isEnabled {
                if let key = node.localizationKey, node.customTitle == nil, titles[key] == nil {
                    titles[key] = bundle.localizedString(forKey: key, value: nil, table: "FinderMenu")
                }
                if let key = IconKey(node.icon), attemptedIcons.count < 128, attemptedIcons.insert(key).inserted {
                    images[key] = Self.prepareImage(key)
                }
                for fileExtension in node.selectionContext.fileExtensions {
                    let name = (fileExtension.hasPrefix(".") ? String(fileExtension.dropFirst()) : fileExtension).lowercased()
                    if !name.isEmpty, checkedExtensions.insert(name).inserted,
                       UTType.types(tag: name, tagClass: .filenameExtension, conformingTo: .package)
                        .contains(where: \.isDeclared) {
                        extensions.insert(name)
                    }
                }
                if case let .group(_, children) = node, depth < 2 {
                    prepare(children, depth: depth + 1)
                }
            }
        }

        prepare(config.menuLayout, depth: 0)
        packageExtensions = extensions
        self.titles = titles
        self.images = images
    }

    func title(_ title: ResolvedMenuTitle) -> String {
        switch title {
        case .literal(let value): return value
        case .localizationKey(let key): return titles[key] ?? key
        }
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
            extensions.formUnion(type.tags[.filenameExtension, default: []].map { $0.lowercased() })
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
            let workspace = NSWorkspace.shared
            let path = workspace.urlForApplication(withBundleIdentifier: bundleIdentifier)?.path ?? lastKnownPath
            guard let path, path.hasPrefix("/"), URL(fileURLWithPath: path, isDirectory: true).pathExtension == "app",
                  FileManager.default.fileExists(atPath: path) else { return nil }
            return rasterize(workspace.icon(forFile: path), isTemplate: false)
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
