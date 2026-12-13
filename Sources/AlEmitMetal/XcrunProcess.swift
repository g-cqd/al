internal import AemiProcess
internal import Foundation
internal import Subprocess
internal import Synchronization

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

/// Runs Apple Metal toolchain executables (`/usr/bin/xcrun`) through `swift-subprocess` + `AemiProcess`
/// (`ProcessSupervisor.EnvironmentPolicy` scrubbed environment, isolated POSIX session with graceful
/// process-group teardown, bounded stderr capture, and `ProcessTable` session cleanup — never raw `Process()`).
enum XcrunProcess {
    private static let allowedEnvKeys: Set<String> = ProcessSupervisor.EnvironmentPolicy.defaultAllowedKeys.union([
        "DEVELOPER_DIR", "SDKROOT", "TOOLCHAINS", "METAL_DEVICE_WRAPPER_TYPE"
    ])

    static func run(_ args: [String], timeoutSeconds: Int = 60) throws(MetalEmitError) {
        let envVars = buildScrubbedEnvironment()
        var platform = PlatformOptions()
        platform.createSession = true
        platform.teardownSequence = [
            .gracefulShutDown(allowedDurationToNextStep: .seconds(2))
        ]
        let config = Configuration(
            executable: .path(FilePath("/usr/bin/xcrun")),
            arguments: Arguments(args),
            environment: .custom(envVars),
            platformOptions: platform
        )

        let box = ResultBox()
        let sem = DispatchSemaphore(value: 0)
        Task.detached(priority: .userInitiated) {
            do {
                let res = try await runWithTimeout(config: config, timeoutSeconds: timeoutSeconds)
                box.set(.success(res))
            } catch {
                box.set(.failure(MetalEmitError("\(error)")))
            }
            sem.signal()
        }
        sem.wait()

        switch box.get() {
            case .success(let out):
                if !out.exitedZero {
                    throw MetalEmitError("xcrun \(args.first ?? "") failed (\(out.statusDesc)): \(out.stderr)")
                }
            case .failure(let err):
                throw MetalEmitError("xcrun \(args.first ?? "") failed: \(err.message)")
        }
    }

    private struct Outcome: Sendable {
        let exitedZero: Bool
        let statusDesc: String
        let stderr: String
    }

    private final class ResultBox: Sendable {
        private let state = Mutex<Result<Outcome, MetalEmitError>>(.failure(MetalEmitError("incomplete")))

        func set(_ val: Result<Outcome, MetalEmitError>) {
            state.withLock { $0 = val }
        }

        func get() -> Result<Outcome, MetalEmitError> {
            state.withLock { $0 }
        }
    }

    private static func runWithTimeout(config: Configuration, timeoutSeconds: Int) async throws -> Outcome {
        try await withThrowingTaskGroup(of: Outcome.self) { group in
            group.addTask {
                let runResult = try await Subprocess.run(
                    config,
                    input: .none,
                    output: .discarded,
                    error: .string(limit: 262_144, encoding: UTF8.self)
                )
                reapSession(sid: runResult.processIdentifier.value)
                let errText = runResult.standardError
                if case .exited(let code) = runResult.terminationStatus {
                    return Outcome(exitedZero: code == 0, statusDesc: "exit \(code)", stderr: errText)
                }
                return Outcome(
                    exitedZero: false,
                    statusDesc: "\(runResult.terminationStatus)",
                    stderr: errText
                )
            }
            group.addTask {
                try await Task.sleep(for: .seconds(timeoutSeconds))
                throw MetalEmitError("timed out after \(timeoutSeconds)s")
            }
            guard let first = try await group.next() else {
                throw MetalEmitError("subprocess group returned no outcome")
            }
            group.cancelAll()
            return first
        }
    }

    private static func buildScrubbedEnvironment() -> [Environment.Key: String] {
        var vars: [Environment.Key: String] = [:]
        if let pairs = ProcessTable.environment(of: getpid()) {
            for entry in pairs {
                guard let eq = entry.firstIndex(of: "=") else { continue }
                let key = String(entry[..<eq])
                if allowedEnvKeys.contains(key) {
                    vars[Environment.Key(stringLiteral: key)] = String(entry[entry.index(after: eq)...])
                }
            }
        }
        if vars[Environment.Key(stringLiteral: "PATH")] == nil {
            vars[Environment.Key(stringLiteral: "PATH")] = "/usr/bin:/bin:/usr/sbin:/sbin"
        }
        return vars
    }

    private static func reapSession(sid: Int32) {
        guard sid > 0 else { return }
        #if os(macOS) || os(Linux)
            let stragglers = ProcessTable.list().filter { $0.session == sid && $0.pid != getpid() }
            for proc in stragglers { _ = kill(proc.pid, SIGTERM) }
        #endif
    }
}
