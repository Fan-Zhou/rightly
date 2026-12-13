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
        mismatch(for: context) == nil
    }

    func mismatch(for context: SelectionContext) -> SelectionContextMismatch? {
        let items = context.selectedItems
        guard !items.isEmpty else { return targetKinds.contains(.background) ? nil : .targetKind }

        switch selectionCount {
        case .single where items.count != 1, .multiple where items.count < 2:
            return .selectionCount
        default: break
        }

        if fileExtensions.isEmpty {
            return items.allSatisfy { targetKinds.contains($0.targetKind) } ? nil : .targetKind
        }

        guard items.allSatisfy({ $0.targetKind == .file && targetKinds.contains(.file) }) else {
            return .targetKind
        }

        let allowedExtensions = Set(fileExtensions.map(Self.normalizeFileExtension))
        let extensionsMatch = items.allSatisfy { item in
            !item.fileExtension.isEmpty
                && allowedExtensions.contains(Self.normalizeFileExtension(item.fileExtension))
        }
        return extensionsMatch ? nil : .fileExtension
    }
}
