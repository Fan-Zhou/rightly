import Darwin
import Foundation

struct ActionSubprocess {
    let interpreter: String
    let flags: [String]
    let source: String
    let containerURL: URL
    let selectedPaths: [String]
    let timeoutSeconds: Int?

    struct Output {
        let exitCode: Int32
        let stdout: String
        let stderr: String
        let timedOut: Bool
    }

    func run() async throws -> Output {
        // Waiting and reading pipes are blocking operations. Keep them off the Swift executor.
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try runSynchronously() })
            }
        }
    }

    private func runSynchronously() throws -> Output {
        let directory = try makeActionDirectory(in: FileManager.default.temporaryDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let scriptURL = directory.appendingPathComponent("script")
        try Data(source.utf8).write(to: scriptURL)

        let cwd = containerURL.path
        // The Host App and launchd's Action Helper start with different inherited environments.
        let user = NSUserName()
        let home = NSHomeDirectoryForUser(user) ?? "/var/empty"
        let localBin = URL(fileURLWithPath: home, isDirectory: true).appendingPathComponent(".local/bin").path
        let path = ["/opt/homebrew/bin", "/usr/local/bin", localBin, "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
            .joined(separator: ":")
        var environment = ["HOME": home, "USER": user, "LOGNAME": user, "PATH": path, "LANG": "en_US.UTF-8"]
        let tempDirectoryKey = _CS_DARWIN_USER_TEMP_DIR
        let tempDirectoryLength = confstr(tempDirectoryKey, nil, 0)
        if tempDirectoryLength > 0 {
            var buffer = [CChar](repeating: 0, count: tempDirectoryLength)
            if confstr(tempDirectoryKey, &buffer, buffer.count) == tempDirectoryLength {
                environment["TMPDIR"] = String(cString: buffer)
            }
        }
        environment["RIGHTLY_DIR"] = cwd
        environment["RIGHTLY_FIRST_PATH"] = selectedPaths.first ?? ""
        environment["RIGHTLY_PATHS"] = selectedPaths.joined(separator: "\n")
        environment["RIGHTLY_COUNT"] = String(selectedPaths.count)
        let executable = try resolveInterpreter(searchPath: path)

        let stdout = Pipe()
        let stderr = Pipe()
        let outputReaders = [stdout.fileHandleForReading, stderr.fileHandleForReading]
        for reader in outputReaders {
            guard fcntl(reader.fileDescriptor, F_SETFL, O_NONBLOCK) != -1 else { throw actionPOSIXError() }
        }
        let pid = try spawn(executable: executable, arguments: flags + [scriptURL.path] + selectedPaths,
                            environment: environment, stdout: stdout, stderr: stderr)
        do {
            try stdout.fileHandleForWriting.close()
            try stderr.fileHandleForWriting.close()
            return try capture(pid, descriptors: outputReaders.map(\.fileDescriptor))
        } catch {
            kill(-pid, SIGKILL)
            _ = try? reap(pid)
            throw error
        }
    }

    private func resolveInterpreter(searchPath: String) throws -> String {
        guard !interpreter.isEmpty, !interpreter.utf8.contains(0) else { throw actionPOSIXError(EINVAL) }
        if interpreter.hasPrefix("/") { return interpreter }
        if interpreter.contains("/") { return containerURL.appendingPathComponent(interpreter).path }
        for entry in searchPath.components(separatedBy: ":") {
            let directory = entry.hasPrefix("/") ? URL(fileURLWithPath: entry, isDirectory: true)
                : containerURL.appendingPathComponent(entry, isDirectory: true)
            let candidate = directory.appendingPathComponent(interpreter)
            if access(candidate.path, X_OK) == 0,
               (try? candidate.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == false {
                return candidate.path
            }
        }
        throw actionPOSIXError(ENOENT)
    }

    private func spawn(executable: String, arguments: [String], environment: [String: String],
                       stdout: Pipe, stderr: Pipe) throws -> pid_t {
        var attributes: posix_spawnattr_t?
        try check(posix_spawnattr_init(&attributes))
        defer { posix_spawnattr_destroy(&attributes) }
        // A zero process-group ID gives the child its own group before any script can fork.
        try check(posix_spawnattr_setpgroup(&attributes, 0))
        try check(posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT)))

        var actions: posix_spawn_file_actions_t?
        try check(posix_spawn_file_actions_init(&actions))
        defer { posix_spawn_file_actions_destroy(&actions) }
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            try check(posix_spawn_file_actions_addchdir(&actions, containerURL.path))
        } else {
            try check(posix_spawn_file_actions_addchdir_np(&actions, containerURL.path))
        }
        #else
        try check(posix_spawn_file_actions_addchdir_np(&actions, containerURL.path))
        #endif
        try check(posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0))
        try check(posix_spawn_file_actions_adddup2(&actions, stdout.fileHandleForWriting.fileDescriptor, STDOUT_FILENO))
        try check(posix_spawn_file_actions_adddup2(&actions, stderr.fileHandleForWriting.fileDescriptor, STDERR_FILENO))

        var argv = ([executable] + arguments).map { strdup($0) }
        var envp = environment.map { strdup("\($0.key)=\($0.value)") }
        defer {
            argv.forEach { free($0) }
            envp.forEach { free($0) }
        }
        guard argv.allSatisfy({ $0 != nil }), envp.allSatisfy({ $0 != nil }) else { throw actionPOSIXError(ENOMEM) }
        argv.append(nil)
        envp.append(nil)
        var pid: pid_t = 0
        try check(posix_spawn(&pid, executable, &actions, &attributes, &argv, &envp))
        return pid
    }

    private func capture(_ pid: pid_t, descriptors: [Int32]) throws -> Output {
        let clock = ContinuousClock()
        let deadline = timeoutSeconds.map { clock.now.advanced(by: .seconds(max(0, $0))) }
        var pollDescriptors = descriptors.map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
        var bytes = [Data(), Data()]
        var buffer = [UInt8](repeating: 0, count: 65_536)
        var leaderExited = false
        var timedOut = false

        while true {
            if !leaderExited {
                // Leave the leader unreaped while descendants still own a pipe so its group ID cannot be reused.
                var info = siginfo_t()
                if waitid(P_PID, id_t(pid), &info, WEXITED | WNOHANG | WNOWAIT) == -1, errno != EINTR {
                    throw actionPOSIXError()
                }
                leaderExited = info.si_pid == pid
            }
            if leaderExited, pollDescriptors.allSatisfy({ $0.fd < 0 }) { break }
            if let deadline, clock.now >= deadline {
                timedOut = true
                kill(-pid, SIGKILL)
                break
            }
            let ready = poll(&pollDescriptors, nfds_t(pollDescriptors.count), 20)
            if ready == -1, errno != EINTR { throw actionPOSIXError() }
            for index in pollDescriptors.indices where ready > 0 && pollDescriptors[index].revents != 0 {
                if try !readAvailable(pollDescriptors[index].fd, into: &bytes[index], buffer: &buffer) {
                    pollDescriptors[index].fd = -1
                }
            }
        }
        if timedOut {
            // Preserve buffered output without waiting for another process that may still hold a writer.
            for index in pollDescriptors.indices where pollDescriptors[index].fd >= 0 {
                _ = try readAvailable(pollDescriptors[index].fd, into: &bytes[index], buffer: &buffer)
            }
        }
        return Output(exitCode: try reap(pid), stdout: String(decoding: bytes[0], as: UTF8.self),
                      stderr: String(decoding: bytes[1], as: UTF8.self), timedOut: timedOut)
    }

    private func readAvailable(_ fd: Int32, into bytes: inout Data, buffer: inout [UInt8]) throws -> Bool {
        let count = read(fd, &buffer, buffer.count)
        if count > 0 { bytes.append(contentsOf: buffer.prefix(count)) }
        if count == -1, errno != EAGAIN, errno != EINTR { throw actionPOSIXError() }
        return count != 0
    }

    private func reap(_ pid: pid_t) throws -> Int32 {
        var status: Int32 = 0
        while waitpid(pid, &status, 0) == -1 {
            if errno != EINTR { throw actionPOSIXError() }
        }
        let signal = status & 0x7f
        return signal == 0 ? (status >> 8) & 0xff : 128 + signal
    }

    private func check(_ status: Int32) throws {
        guard status == 0 else { throw actionPOSIXError(status) }
    }
}

func actionPOSIXError(_ code: Int32 = errno) -> POSIXError {
    POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
}

func makeActionDirectory(in directory: URL) throws -> URL {
    var representation = directory.appendingPathComponent(".rightly.XXXXXX").path.utf8CString
    return try representation.withUnsafeMutableBufferPointer { buffer in
        guard let path = mkdtemp(buffer.baseAddress!) else { throw actionPOSIXError() }
        return URL(fileURLWithPath: String(cString: path), isDirectory: true)
    }
}
