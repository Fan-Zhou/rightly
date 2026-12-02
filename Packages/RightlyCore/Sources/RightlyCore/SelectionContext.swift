import Foundation

/// A snapshot of the Finder selection with metadata supplied by the caller.
public struct SelectionContext: Equatable, Sendable {
    public struct SelectedItem: Equatable, Sendable {
        public let url: URL
        public let isDirectory: Bool
        public let isPackage: Bool
        public let fileExtension: String

        public init(url: URL, isDirectory: Bool, isPackage: Bool = false, fileExtension: String? = nil) {
            self.url = url
            self.isDirectory = isDirectory
            self.isPackage = isPackage
            self.fileExtension = fileExtension ?? url.pathExtension
        }

        var targetKind: SelectionContextRule.TargetKind {
            isDirectory && !isPackage ? .folder : .file
        }
    }

    public let containerURL: URL
    public let selectedItems: [SelectedItem]

    public init(containerURL: URL, selectedItems: [SelectedItem] = []) {
        self.containerURL = containerURL
        self.selectedItems = selectedItems
    }
}

extension SelectionContextRule {
    public static func normalizeFileExtension(_ value: String) -> String {
        (value.hasPrefix(".") ? String(value.dropFirst()) : value).lowercased()
    }

    func matches(_ context: SelectionContext) -> Bool {
        let items = context.selectedItems
        guard !items.isEmpty else { return targetKinds.contains(.background) }

        switch selectionCount {
        case .single where items.count != 1, .multiple where items.count < 2:
            return false
        default: break
        }

        if fileExtensions.isEmpty {
            return items.allSatisfy { targetKinds.contains($0.targetKind) }
        }

        let allowedExtensions = Set(fileExtensions.map(Self.normalizeFileExtension))
        return items.allSatisfy { item in
            let kind = item.targetKind
            return kind == .file && targetKinds.contains(kind) && !item.fileExtension.isEmpty
                && allowedExtensions.contains(Self.normalizeFileExtension(item.fileExtension))
        }
    }
}
