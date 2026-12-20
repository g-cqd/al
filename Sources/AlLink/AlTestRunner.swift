public import AlCheck
internal import AlEmitLLVM
internal import AlParse
internal import Foundation

/// Result of running a single inline or parameterized `al` test case natively.
public struct AlTestOutcome: Sendable, Equatable {
    public let name: String
    public let passed: Bool
    public let isSerialized: Bool
    public let isAsync: Bool
    public let isThrows: Bool
    public let durationMicros: UInt64
    public let failureMessage: String?

    public init(
        name: String,
        passed: Bool,
        isSerialized: Bool = false,
        isAsync: Bool = false,
        isThrows: Bool = false,
        durationMicros: UInt64 = 0,
        failureMessage: String? = nil
    ) {
        self.name = name
        self.passed = passed
        self.isSerialized = isSerialized
        self.isAsync = isAsync
        self.isThrows = isThrows
        self.durationMicros = durationMicros
        self.failureMessage = failureMessage
    }

    public var traitSummary: String {
        var tags: [String] = []
        if isSerialized { tags.append("serialized") }
        if isAsync { tags.append("async") }
        if isThrows { tags.append("throws") }
        return tags.isEmpty ? "" : "[\(tags.joined(separator: ","))] "
    }
}

/// Lightning-fast, crash-isolated native test runner for `al`:
/// 1. **In-Memory LLVM ORC JIT (`lli --jit-kind=orc`)**: For pure-LLVM modules (no Metal ObjC frameworks
///    and no explicit per-test `--timeout`), executes tests directly in JIT memory with per-test `fflush`
///    crash pinpointing and continuation (zero AOT double-run on trap/crash!).
/// 2. **Fork-Isolated Parallel AOT Runner + Authenticated Binary Cache**: Uses a single-threaded parent
///    spawning up to `8` isolated `fork()` child workers concurrently (`WNOHANG` + per-test `--timeout`
///    `SIGKILL` + exact signal reporting `SIGTRAP`/`SIGSEGV`/`SIGABRT`), or a bounded checked `pthread`
///    worker pool under `--sanitize=thread`.
public enum AlTestRunner {
    struct FlattenedCase {
        let displayName: String
        let isSerialized: Bool
        let isAsync: Bool
        let isThrows: Bool
    }

    public static func runTests(
        _ checked: CheckedModule,
        filter: String? = nil,
        sanitizeThread: Bool = false,
        timeoutMs: Int? = nil,
        checkLeaks: Bool = false
    ) throws(LinkError) -> [AlTestOutcome] {
        let allCases = collectCases(from: checked.module)
        let indexedCases: [(origIndex: Int, item: FlattenedCase)]
        if let filter, !filter.isEmpty {
            let needle = filter.lowercased()
            indexedCases = allCases.enumerated()
                .filter { $0.element.displayName.lowercased().contains(needle) }
                .map { ($0.offset, $0.element) }
        } else {
            indexedCases = allCases.enumerated().map { ($0.offset, $0.element) }
        }
        guard !indexedCases.isEmpty else { return [] }

        let llvmIR = LLVMEmitter.emit(
            checked,
            sanitizeThread: sanitizeThread,
            forTestRunner: true,
            checkLeaks: checkLeaks
        )
        let cases = indexedCases.map(\.item)
        let sentinel = "__AL_TEST_\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))__"

        // Fast Path 1: In-memory LLVM ORC JIT for pure-LLVM non-Metal suites without an explicit per-test timeout.
        // Prefers crash-isolated persistent `al --internal-orc-worker` pool (loading 162 MB libLLVM.dylib ONCE
        // per worker instead of once per file), falling back cleanly to `lli --jit-kind=orc`.
        // Bypassed under `--sanitize=thread` (TSan) or `--timeout` (which uses the fork-isolated AOT deadline pool).
        #if os(macOS)
            let disableJIT =
                sanitizeThread || timeoutMs != nil
                || ProcessInfo.processInfo.environment["AL_NO_TEST_JIT"] == "1"
            if !disableJIT,
                !llvmIR.contains("@MTLCreateSystemDefaultDevice"),
                !llvmIR.contains("@llvm.aarch64.")
            {
                let disablePool = ProcessInfo.processInfo.environment["AL_NO_ORC_POOL"] == "1"
                if !disablePool,
                    let workerExe = orcWorkerExecutablePath,
                    let poolOutcomes = tryRunViaOrcWorkerPool(
                        executablePath: workerExe,
                        llvmIR: llvmIR,
                        cases: indexedCases,
                        sentinel: sentinel
                    )
                {
                    return poolOutcomes
                }
                if let lliPath = LinkerDriver.resolveLliPath(),
                    let jitOutcomes = tryRunViaOrcJIT(
                        lliPath: lliPath,
                        llvmIR: llvmIR,
                        cases: indexedCases,
                        sentinel: sentinel
                    )
                {
                    return jitOutcomes
                }
            }
        #endif

        // Fast Path 2: Authenticated SHA-256 content-addressed cached native test binary with fork isolation.
        return try runNativeTestSuite(
            llvmIR: llvmIR,
            indexedCases: indexedCases,
            cases: cases,
            sentinel: sentinel,
            options: (sanitizeThread, timeoutMs ?? 30_000, checkLeaks)
        )
    }

    private static func runNativeTestSuite(
        llvmIR: String,
        indexedCases: [(origIndex: Int, item: FlattenedCase)],
        cases: [FlattenedCase],
        sentinel: String,
        options: (sanitizeThread: Bool, timeoutMs: Int, checkLeaks: Bool)
    ) throws(LinkError) -> [AlTestOutcome] {
        let (sanitizeThread, timeoutMs, checkLeaks) = options
        let driverC =
            sanitizeThread
            ? buildTsanDriverC(cases: indexedCases, forceSerialized: true)
            : buildForkDriverC(cases: indexedCases)
        let modeTag = (sanitizeThread ? "tsan" : "fork") + (checkLeaks ? "+leaks" : "")
        let cacheKey = computeSuiteDigest(
            llvmIR: "\(modeTag)\0" + llvmIR,
            driverC: driverC
        )
        let cacheDir = testBinCacheDir()
        let cachedBin = "\(cacheDir)/al-test-\(cacheKey)"
        let timeoutArg = "\(max(0, timeoutMs))"

        if verifyCachedBinary(cacheDir: cacheDir, binPath: cachedBin, suiteDigest: cacheKey) {
            let (status, stdout) = runBinary(cachedBin, sentinel: sentinel, timeoutArg: timeoutArg)
            if status == 0 {
                return parseOutcomes(stdout: stdout, cases: cases, sentinel: sentinel)
            }
            if sanitizeThread {
                throw LinkError("test runner failed under ThreadSanitizer (exit \(status)): \(stdout)")
            }
            removeCachedBinary(atPath: cachedBin)
        } else if FileManager.default.fileExists(atPath: cachedBin) && !isSymbolicLink(atPath: cachedBin) {
            removeCachedBinary(atPath: cachedBin)
        }

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-test-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        } catch {
            throw LinkError("failed creating temp test dir: \(error)")
        }
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let llPath = tmpDir.appendingPathComponent("suite.ll").path
        let driverPath = tmpDir.appendingPathComponent("driver.c").path
        let binPath = tmpDir.appendingPathComponent("suite_runner").path

        do {
            try llvmIR.write(toFile: llPath, atomically: true, encoding: .utf8)
            try driverC.write(toFile: driverPath, atomically: true, encoding: .utf8)
        } catch {
            throw LinkError("failed writing test files: \(error)")
        }

        // LLVM's x86-64 X86SpeculativeLoadHardening pass at `-O0` (FastISel) has an upstream
        // codegen bug where `%rax` holding the SLH predicate can be clobbered before `shlq $47; orq %rax, %rsp`,
        // corrupting `%rsp` with SIGSEGV. Promoting `-O0` -> `-O1` on x86-64 Linux (or whenever SLH is present)
        // uses SelectionDAG + register allocator cleanly with zero runtime/security trade-off.
        #if os(Linux) && arch(x86_64)
            let testOpt = llvmIR.contains("speculative_load_hardening") ? "-O1" : "-O0"
        #else
            let testOpt = "-O0"
        #endif
        try LinkerDriver.linkExecutable(
            inputs: [driverPath, llPath],
            outputPath: binPath,
            optimization: testOpt,
            sanitizeThread: sanitizeThread
        )

        let execPath: String
        if persistToCache(srcBin: binPath, cacheDir: cacheDir, dstBin: cachedBin, suiteDigest: cacheKey) {
            execPath = cachedBin
        } else {
            execPath = binPath
        }

        let (status, stdout) = runBinary(execPath, sentinel: sentinel, timeoutArg: timeoutArg)
        guard status == 0 else {
            if sanitizeThread {
                throw LinkError("test runner failed under ThreadSanitizer (exit \(status)): \(stdout)")
            }
            throw LinkError("test runner binary crashed (exit \(status)): \(stdout)")
        }
        return parseOutcomes(stdout: stdout, cases: cases, sentinel: sentinel)
    }

    private static func collectCases(from module: ModuleFile) -> [FlattenedCase] {
        var out: [FlattenedCase] = []
        func appendTest(_ td: TestDecl, suitePrefix: String?) {
            let base = suitePrefix.map { "\($0) :: \(td.name)" } ?? td.name
            if let paramName = td.paramName, !td.paramCases.isEmpty {
                for (idx, expr) in td.paramCases.enumerated() {
                    let label = formatCaseExpr(expr, index: idx)
                    out.append(
                        FlattenedCase(
                            displayName: "\(base) [\(paramName)=\(label)]",
                            isSerialized: td.isSerialized,
                            isAsync: td.isAsync,
                            isThrows: td.isThrows
                        )
                    )
                }
            } else {
                out.append(
                    FlattenedCase(
                        displayName: base,
                        isSerialized: td.isSerialized,
                        isAsync: td.isAsync,
                        isThrows: td.isThrows
                    )
                )
            }
        }
        for decl in module.declarations {
            switch decl {
                case .testDecl(let td): appendTest(td, suitePrefix: nil)
                case .suiteDecl(let suite):
                    for td in suite.tests { appendTest(td, suitePrefix: suite.name) }
                default: break
            }
        }
        return out
    }

    static func formatCaseExpr(_ expr: Expr, index: Int) -> String {
        switch expr {
            case .intLit(let v): return "\(v)"
            case .bigIntLit(let v): return v.description
            case .floatLit(let f): return "\(f)"
            case .boolLit(let b): return b ? "true" : "false"
            case .charLit(let c): return "'\(UnicodeScalar(c))'"
            case .stringLit(let s): return s
            case .ident(let n): return n
            case .unary(.neg, let inner): return "-\(formatCaseExpr(inner, index: index))"
            case .member(let base, let name): return "\(formatCaseExpr(base, index: index)).\(name)"
            case .contextualMember(let name, _): return ".\(name)"
            case .call(.ident(let callee), _, _): return "\(callee)(...)"
            default: return "#\(index)"
        }
    }

    static func signalDescription(_ sig: Int32) -> String {
        switch sig {
            case 4: return "SIGILL (signal 4)"
            case 5: return "SIGTRAP (signal 5)"
            case 6: return "SIGABRT (signal 6)"
            case 8: return "SIGFPE (signal 8)"
            case 9: return "SIGKILL (signal 9)"
            case 10: return "SIGBUS (signal 10)"
            case 11: return "SIGSEGV (signal 11)"
            default: return "signal \(sig)"
        }
    }

    static func parseOutcomes(stdout: String, cases: [FlattenedCase], sentinel: String) -> [AlTestOutcome] {
        // Only trust lines tagged with our per-run random sentinel so test stdout (`puts(...)`)
        // can NEVER spoof `PASS` or corrupt/shift subsequent test outcomes!
        let prefix = "\(sentinel) "
        var parsed: [Int: (passed: Bool, micros: UInt64, message: String?)] = [:]
        for line in stdout.split(separator: "\n") where line.hasPrefix(prefix) {
            let body = line.dropFirst(prefix.count)
            let parts = body.split(separator: " ", maxSplits: 3)
            guard parts.count >= 3, let idx = Int(parts[0]) else { continue }
            let statusWord = String(parts[1])
            let micros = UInt64(parts[2]) ?? 0
            let extraRaw = parts.count >= 4 ? String(parts[3]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
            let extra: String? = extraRaw.isEmpty ? nil : extraRaw
            switch statusWord {
                case "PASS":
                    parsed[idx] = (true, micros, nil)
                case "CRASH":
                    let sig = extra.flatMap { Int32($0) } ?? 0
                    parsed[idx] = (false, micros, "crashed with \(signalDescription(sig))")
                case "TIMEOUT":
                    let ms = extra ?? "?"
                    parsed[idx] = (false, micros, "timed out after \(ms) ms")
                default:
                    parsed[idx] = (false, micros, extra)
            }
        }
        return cases.enumerated()
            .map { idx, item in
                let res = parsed[idx]
                return AlTestOutcome(
                    name: item.displayName,
                    passed: res?.passed ?? false,
                    isSerialized: item.isSerialized,
                    isAsync: item.isAsync,
                    isThrows: item.isThrows,
                    durationMicros: res?.micros ?? 0,
                    failureMessage: res?.message
                )
            }
    }

    private static func runBinary(_ path: String, sentinel: String, timeoutArg: String) -> (Int32, String) {
        LinkerDriver.runTool(path, [sentinel, timeoutArg])
    }
}
