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
