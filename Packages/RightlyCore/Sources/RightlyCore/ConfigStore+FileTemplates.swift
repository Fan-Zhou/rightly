import Darwin
import Foundation
import OSLog

public enum FileTemplateContents: Sendable {
    case text(String)
    case file(URL)
}

public enum FileTemplateChange: Sendable {
    case add(name: String, filename: String, contents: FileTemplateContents)
    case rebind(id: String, source: URL)
    case edit(id: String, name: String, filename: String)
    case setEnabled(id: String, Bool)
    case reorder([Int])
    case delete(id: String)
}

public enum FileTemplateError: LocalizedError {
    case configurationChanged
    case invalidName
    case invalidFilename
    case invalidSource
    case templateAlreadyAvailable
    case rollbackFailed(String)

    public var errorDescription: String? {
        switch self {
        case .configurationChanged:
            String(localized: "The template list changed. Review the updated list and try again.", bundle: .module)
        case .invalidName:
            String(localized: "Enter a display name for the template.", bundle: .module)
        case .invalidFilename:
            String(localized: "Enter a valid filename without a folder path.", bundle: .module)
        case .invalidSource:
            String(localized: "Choose a regular file to use as a template.", bundle: .module)
        case .templateAlreadyAvailable:
            String(localized: "The template file is available again.", bundle: .module)
        case let .rollbackFailed(path):
            String(localized: "Rightly could not restore the template files after the change failed. Check the Templates folder for \(path).", bundle: .module)
        }
    }
}

extension ConfigStore {
    /// Apply a change to the list the Host App displayed. Preserve other settings from the latest config.
    public func updateFileTemplates(_ change: FileTemplateChange, replacing expected: [FileTemplate]) throws -> RightlyConfig {
        let updated = try withWriteLock {
            guard var config = try readCurrentConfig(), config.fileTemplates == expected else {
                throw FileTemplateError.configurationChanged
            }

            switch change {
            case let .add(name, filename, contents):
                try validateTemplateName(name, filename: filename)
                let fileExtension = (filename as NSString).pathExtension
                try installTemplate(contents, fileExtension: fileExtension) { path in
                    config.fileTemplates.append(.init(name: name, extension: fileExtension, relativePath: path,
                                                      defaultFilename: filename))
                    try write(config)
                }
            case let .rebind(id, source):
                let index = try templateIndex(id, in: config)
                if try availableTemplateFile(config.fileTemplates[index].relativePath) != nil {
                    throw FileTemplateError.templateAlreadyAvailable
                }
                try installTemplate(.file(source), fileExtension: source.pathExtension) { path in
                    config.fileTemplates[index].relativePath = path
                    try write(config)
                }
            case let .edit(id, name, filename):
                try validateTemplateName(name, filename: filename)
                let index = try templateIndex(id, in: config)
                config.fileTemplates[index].name = name
                config.fileTemplates[index].defaultFilename = filename
                config.fileTemplates[index].extension = (filename as NSString).pathExtension
                try write(config)
            case let .setEnabled(id, isEnabled):
                let index = try templateIndex(id, in: config)
                config.fileTemplates[index].isEnabled = isEnabled
                try write(config)
            case let .reorder(order):
                guard order.count == config.fileTemplates.count, Set(order) == Set(config.fileTemplates.indices) else {
                    throw FileTemplateError.configurationChanged
                }
                config.fileTemplates = order.map { config.fileTemplates[$0] }
                try write(config)
            case let .delete(id):
                let template = config.fileTemplates.remove(at: try templateIndex(id, in: config))
                try removeTemplateFile(template.relativePath, retained: config.fileTemplates) { try write(config) }
            }
            return config
        }
        notifyConfigurationChanged()
        return updated
    }

    private func availableTemplateFile(_ path: String) throws -> URL? {
        do {
            return try templateFileURL(for: path)
        } catch ConfigStoreError.invalidTemplatePath {
            return nil
        }
    }

    private func removeTemplateFile(_ path: String, retained: [FileTemplate], commit: () throws -> Void) throws {
        guard !retained.contains(where: { $0.relativePath == path }), try availableTemplateFile(path) != nil else {
            return try commit()
        }
        try TemplatePath.withParentDirectory(for: path, in: templatesDirectoryURL) { directory, filename in
            let info = try templateFileInfo(in: directory, named: filename)
            guard info.st_mode & S_IFMT == S_IFREG else { return try commit() }

            // Case and Unicode variants can refer to the same name on APFS.
            for template in retained where try availableTemplateFile(template.relativePath) != nil {
                let other = try TemplatePath.withParentDirectory(for: template.relativePath, in: templatesDirectoryURL) {
                    try templateFileInfo(in: $0, named: $1)
                }
                if other.st_dev == info.st_dev && other.st_ino == info.st_ino { return try commit() }
            }

            // Keep the bytes nearby until the new config commits so a write failure can restore them.
            let staged = ".rightly-removed-\(UUID().uuidString)"
            guard renameatx_np(directory, filename, directory, staged, UInt32(RENAME_EXCL)) == 0 else {
                throw actionPOSIXError()
            }
            do {
                try commit()
            } catch {
                guard renameatx_np(directory, staged, directory, filename, UInt32(RENAME_EXCL)) == 0 else {
                    let folder = (path as NSString).deletingLastPathComponent
                    throw FileTemplateError.rollbackFailed((folder as NSString).appendingPathComponent(staged))
                }
                throw error
            }
            if unlinkat(directory, staged, 0) != 0 && errno != ENOENT {
                Logger(subsystem: "Rightly", category: "FileTemplates").error("Could not remove staged template \(staged).")
            }
        }
    }

    private func templateFileInfo(in directory: Int32, named filename: String) throws -> stat {
        var info = stat()
        guard fstatat(directory, filename, &info, AT_SYMLINK_NOFOLLOW) == 0 else { throw actionPOSIXError() }
        return info
    }

    private func templateIndex(_ id: String, in config: RightlyConfig) throws -> Int {
        guard let index = config.fileTemplates.firstIndex(where: { $0.id == id }) else {
            throw FileTemplateError.configurationChanged
        }
        return index
    }

    private func validateTemplateName(_ name: String, filename: String) throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw FileTemplateError.invalidName
        }
        guard !filename.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              filename.utf8.count <= NAME_MAX,
              (try? TemplatePath.components(of: filename).count) == 1 else {
            throw FileTemplateError.invalidFilename
        }
    }

    private func installTemplate(_ contents: FileTemplateContents, fileExtension: String, commit: (String) throws -> Void) throws {
        try ensureTemplatesDirectory()
        let id = UUID().uuidString
        let suffixed = "\(id).\(fileExtension)"
        let path = fileExtension.isEmpty || suffixed.utf8.count > NAME_MAX ? id : suffixed
        try TemplatePath.withParentDirectory(for: path, in: templatesDirectoryURL) { directory, filename in
            let destination = openat(directory, filename, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
            guard destination >= 0 else { throw actionPOSIXError() }
            defer { close(destination) }
            do {
                switch contents {
                case let .text(text):
                    try FileHandle(fileDescriptor: destination, closeOnDealloc: false).write(contentsOf: Data(text.utf8))
                case let .file(url):
                    try copyTemplate(from: url, to: destination)
                }
                guard fsync(destination) == 0 else { throw actionPOSIXError() }
                guard try templateFileURL(for: path) != nil else { throw CocoaError(.fileNoSuchFile) }
                try commit(path)
            } catch {
                guard unlinkat(directory, filename, 0) == 0 || errno == ENOENT else {
                    throw FileTemplateError.rollbackFailed(path)
                }
                throw error
            }
        }
    }

    private func copyTemplate(from url: URL, to destination: Int32) throws {
        guard url.isFileURL else { throw FileTemplateError.invalidSource }
        let source = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard source >= 0 else { throw actionPOSIXError() }
        defer { close(source) }
        var info = stat()
        guard fstat(source, &info) == 0 else { throw actionPOSIXError() }
        guard info.st_mode & S_IFMT == S_IFREG else { throw FileTemplateError.invalidSource }
        guard fcopyfile(source, destination, nil, copyfile_flags_t(COPYFILE_DATA)) == 0 else { throw actionPOSIXError() }
    }
}
