internal import AemiProcess
internal import Foundation
internal import Subprocess

#if canImport(System)
    internal import System
#else
    internal import SystemPackage
#endif

#if canImport(Darwin)
    internal import Darwin
#elseif canImport(Glibc)
    internal import Glibc
#endif

/// Shared subprocess execution engine for all `al` compiler targets, built on `AemiProcess`
/// (`ProcessSupervisor.EnvironmentPolicy` scrubbed environment + `ProcessTable` session reaping)
/// and `swift-subprocess`:
/// - `runAsync(...)`: native structured-concurrency execution via `swift-subprocess` + `AemiProcess`.
/// - `run(...)`: deadlock-free synchronous execution via POSIX `posix_spawn` + `poll` + `AemiProcess`
///   (never blocks Swift Concurrency's cooperative thread pool with a semaphore!).
public enum AlProcess {
    public struct Output: Sendable, Equatable {
        public let status: Int32
        public let stdout: String
        public let stderr: String
        public let timedOut: Bool

        public var combinedOutput: String {
            if stdout.isEmpty { return stderr }
            if stderr.isEmpty { return stdout }
            return stdout + "\n" + stderr
        }
    }

    private static let allowedEnvKeys: Set<String> = ProcessSupervisor.EnvironmentPolicy.defaultAllowedKeys.union([
        "DEVELOPER_DIR", "SDKROOT", "TOOLCHAINS", "METAL_DEVICE_WRAPPER_TYPE",
        "CC", "CXX", "LD", "TMPDIR", "HOME", "USER", "LANG", "LC_ALL",
        "LIBRARY_PATH", "CPATH", "PKG_CONFIG_PATH"
    ])

    /// Structured-concurrency execution via `swift-subprocess` + `AemiProcess`.
    public static func runAsync(
        _ executable: String,
        args: [String],
        timeoutSeconds: Int = 120,
        captureStdout: Bool = true,
        captureStderr: Bool = true,
        limitBytes: Int = 1_048_576
    ) async -> Output {
        var envVars: [Environment.Key: String] = [:]
        for (k, v) in buildScrubbedEnvPairs() {
            envVars[Environment.Key(stringLiteral: k)] = v
        }
        var platform = PlatformOptions()
        platform.createSession = true
        platform.teardownSequence = [.gracefulShutDown(allowedDurationToNextStep: .seconds(2))]
        let config = Configuration(
            executable: .path(FilePath(executable)),
            arguments: Arguments(args),
            environment: .custom(envVars),
            platformOptions: platform
        )
        do {
            return try await withThrowingTaskGroup(of: Output.self) { group in
                group.addTask {
                    try await executeSubprocess(
                        config: config,
                        captureStdout: captureStdout,
                        captureStderr: captureStderr,
                        limitBytes: limitBytes
                    )
                }
                group.addTask {
                    try await Task.sleep(for: .seconds(timeoutSeconds))
                    return Output(
                        status: -1,
                        stdout: "",
                        stderr: "timed out after \(timeoutSeconds)s",
                        timedOut: true
                    )
                }
                let first = try await group.next() ?? Output(status: -1, stdout: "", stderr: "", timedOut: false)
                group.cancelAll()
                return first
            }
        } catch {
            return Output(status: -1, stdout: "", stderr: "\(error)", timedOut: false)
        }
    }

    /// Deadlock-free synchronous execution using `posix_spawn` + `AemiProcess` (`ProcessSupervisor`
    /// scrubbed environment, `CLOEXEC`, bounded non-blocking pipe drain, timeout, `ProcessTable` reaping).
    public static func run(
        _ executable: String,
        args: [String],
        timeoutSeconds: Int = 120,
        captureStdout: Bool = true,
        captureStderr: Bool = true,
        limitBytes: Int = 1_048_576
    ) -> Output {
        #if os(macOS) || os(Linux)
            return runPosixSpawn(
                executable: executable,
                args: args,
                timeoutSeconds: timeoutSeconds,
                captureStdout: captureStdout,
                captureStderr: captureStderr,
                limitBytes: limitBytes
            )
        #else
            return Output(status: -1, stdout: "", stderr: "unsupported platform", timedOut: false)
        #endif
    }

    private static func executeSubprocess(
        config: Configuration,
        captureStdout: Bool,
        captureStderr: Bool,
        limitBytes: Int
    ) async throws -> Output {
        let outText: String
        let errText: String
        let status: TerminationStatus
        let pid: Int32
        switch (captureStdout, captureStderr) {
            case (true, true):
                let res = try await Subprocess.run(
                    config,
                    input: .none,
                    output: .string(limit: limitBytes, encoding: UTF8.self),
                    error: .string(limit: limitBytes, encoding: UTF8.self)
                )
                outText = res.standardOutput
                errText = res.standardError
                status = res.terminationStatus
                pid = res.processIdentifier.value
            case (true, false):
                let res = try await Subprocess.run(
                    config,
                    input: .none,
                    output: .string(limit: limitBytes, encoding: UTF8.self),
                    error: .discarded
                )
                outText = res.standardOutput
                errText = ""
                status = res.terminationStatus
                pid = res.processIdentifier.value
            case (false, true):
                let res = try await Subprocess.run(
                    config,
                    input: .none,
                    output: .discarded,
                    error: .string(limit: limitBytes, encoding: UTF8.self)
                )
                outText = ""
                errText = res.standardError
                status = res.terminationStatus
                pid = res.processIdentifier.value
            case (false, false):
                let res = try await Subprocess.run(config, input: .none, output: .discarded, error: .discarded)
                outText = ""
                errText = ""
                status = res.terminationStatus
                pid = res.processIdentifier.value
        }
        reapSession(sid: pid)
        let code: Int32 = if case .exited(let c) = status { Int32(c) } else { -1 }
        return Output(status: code, stdout: outText, stderr: errText, timedOut: false)
    }

    static func buildScrubbedEnvPairs() -> [(String, String)] {
        var pairs: [(String, String)] = []
        var hasPath = false
        if let raw = ProcessTable.environment(of: getpid()) {
            for entry in raw {
                guard let eq = entry.firstIndex(of: "=") else { continue }
                let key = String(entry[..<eq])
                if allowedEnvKeys.contains(key) {
                    if key == "PATH" { hasPath = true }
                    pairs.append((key, String(entry[entry.index(after: eq)...])))
                }
            }
        }
        if !hasPath {
            pairs.append(("PATH", "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"))
        }
        return pairs
    }

    static func reapSession(sid: Int32) {
        guard sid > 0 else { return }
        #if os(macOS) || os(Linux)
            let stragglers = ProcessTable.list().filter { $0.session == sid && $0.pid != getpid() }
            for proc in stragglers { _ = kill(proc.pid, SIGTERM) }
        #endif
    }

    static func reapProcessGroup(pgid: Int32) {
        guard pgid > 0 else { return }
        #if os(macOS) || os(Linux)
            let stragglers = ProcessTable.list()
                .filter {
                    ($0.group == pgid || $0.session == pgid) && $0.pid != getpid()
                }
            for proc in stragglers { _ = kill(proc.pid, SIGTERM) }
        #endif
    }
}
