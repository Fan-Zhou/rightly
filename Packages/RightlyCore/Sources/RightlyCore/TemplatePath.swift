import Darwin
import Foundation

enum TemplatePath {
    static func components(of path: String) throws -> [String] {
        let components = path.components(separatedBy: "/")
        guard !path.utf8.contains(0), components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw ConfigStoreError.invalidTemplatePath(path)
        }
        return components
    }

    static func fileURL(for path: String, in directory: URL) throws -> URL? {
        let components = try components(of: path)
        guard try hasType(S_IFDIR, at: directory, relativePath: path) else { return nil }

        var url = directory
        for (index, component) in components.enumerated() {
            let isFile = index == components.count - 1
            url.appendPathComponent(component, isDirectory: !isFile)
            guard try hasType(isFile ? S_IFREG : S_IFDIR, at: url, relativePath: path) else { return nil }
        }
        return url
    }

    /// Open each component relative to an already-open directory. Path checks alone would
    /// allow a concurrent rename to substitute a symlink between validation and copying.
    static func withOpenFile<T>(
        for path: String, in directory: URL, _ body: (Int32, String) throws -> T
    ) throws -> T {
        try withParentDirectory(for: path, in: directory) { parent, filename in
            let source = openat(parent, filename, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard source >= 0 else { throw actionPOSIXError() }
            defer { close(source) }
            var info = stat()
            guard fstat(source, &info) == 0 else { throw actionPOSIXError() }
            guard info.st_mode & S_IFMT == S_IFREG else { throw ConfigStoreError.invalidTemplatePath(path) }
            return try body(source, filename)
        }
    }

    static func withParentDirectory<T>(
        for path: String, in directory: URL, _ body: (Int32, String) throws -> T
    ) throws -> T {
        let components = try components(of: path)
        let directoryFlags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        var parent = open(directory.path, directoryFlags)
        guard parent >= 0 else { throw actionPOSIXError() }
        defer { close(parent) }

        for component in components.dropLast() {
            let next = openat(parent, component, directoryFlags)
            guard next >= 0 else { throw actionPOSIXError() }
            close(parent)
            parent = next
        }
        return try body(parent, components[components.count - 1])
    }

    static func hasType(_ type: mode_t, at url: URL, relativePath: String) throws -> Bool {
        var info = stat()
        let status = url.withUnsafeFileSystemRepresentation { path in
            lstat(path, &info)
        }
        if status == -1 {
            let error = errno
            if error == ENOENT { return false }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(error))
        }
        guard (info.st_mode & S_IFMT) == type else {
            throw ConfigStoreError.invalidTemplatePath(relativePath)
        }
        return true
    }
}
