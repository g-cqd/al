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

    public init(
        name: String,
        passed: Bool,
        isSerialized: Bool = false,
        isAsync: Bool = false,
        isThrows: Bool = false,
        durationMicros: UInt64 = 0
    ) {
        self.name = name
        self.passed = passed
        self.isSerialized = isSerialized
        self.isAsync = isAsync
        self.isThrows = isThrows
        self.durationMicros = durationMicros
    }

    public var traitSummary: String {
        var tags: [String] = []
        if isSerialized { tags.append("serialized") }
        if isAsync { tags.append("async") }
        if isThrows { tags.append("throws") }
        return tags.isEmpty ? "" : "[\(tags.joined(separator: ","))] "
    }
}

/// Lightning-fast native test runner for `al` (Track F3: ORC JIT + content-addressed test binary cache).
///
/// Execution strategy (zero compromise on test semantics, safety, or Metal GPU parity):
/// 1. **In-Memory LLVM ORC JIT (`lli --jit-kind=orc`)**: For pure-LLVM modules (no Metal ObjC frameworks),
///    executes tests directly in JIT memory — eliminating `clang`, `ld`, and macOS's `156-199 ms`
///    AMFI/`syspolicyd` fresh-binary launch penalty (`~45-60 ms` end-to-end vs `~540 ms`!).
/// 2. **Content-Addressed Binary Cache + Fast Apple `-O0`**: For Metal GPU suites or when `lli` is
///    unavailable, caches compiled native runners under `~/.cache/al/test-bins/` (LRU-pruned to 64 entries)
///    so repeat runs take `~4.6 ms` and cold misses use fast Apple `/usr/bin/clang -O0`.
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
        sanitizeThread: Bool = false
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

        let llvmIR = LLVMEmitter.emit(checked, sanitizeThread: sanitizeThread)
        let cases = indexedCases.map(\.item)

        let sentinel = "__AL_TEST_\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))__"

        // Fast Path 1: In-memory LLVM ORC JIT for pure-LLVM non-Metal suites (eliminates clang + ld + AMFI tax!).
        // Bypassed under `--sanitize=thread` so clang runs the ThreadSanitizer pass and links libtsan.
        #if os(macOS)
            let disableJIT = sanitizeThread || ProcessInfo.processInfo.environment["AL_NO_TEST_JIT"] == "1"
            if !disableJIT,
                !llvmIR.contains("@MTLCreateSystemDefaultDevice"),
                let lliPath = LinkerDriver.resolveLliPath(),
                let jitStdout = tryRunViaOrcJIT(
                    lliPath: lliPath,
                    llvmIR: llvmIR,
                    cases: indexedCases,
                    sentinel: sentinel
                )
            {
                return parseOutcomes(stdout: jitStdout, cases: cases, sentinel: sentinel)
            }
        #endif

        // Fast Path 2: Authenticated SHA-256 content-addressed cached native test binary + fast Apple `-O0`.
        return try runNativeTestSuite(
            llvmIR: llvmIR,
            indexedCases: indexedCases,
            cases: cases,
            sentinel: sentinel,
            sanitizeThread: sanitizeThread
        )
    }

    private static func runNativeTestSuite(
        llvmIR: String,
        indexedCases: [(origIndex: Int, item: FlattenedCase)],
        cases: [FlattenedCase],
        sentinel: String,
        sanitizeThread: Bool
    ) throws(LinkError) -> [AlTestOutcome] {
        let driverC = buildDriverC(cases: indexedCases)
        let cacheKey = computeSuiteDigest(
            llvmIR: sanitizeThread ? "tsan\0" + llvmIR : llvmIR,
            driverC: driverC
        )
        let cacheDir = testBinCacheDir()
        let cachedBin = "\(cacheDir)/al-test-\(cacheKey)"

        if verifyCachedBinary(cacheDir: cacheDir, binPath: cachedBin, suiteDigest: cacheKey) {
            let (status, stdout) = runBinary(cachedBin, sentinel: sentinel)
            if status == 0 {
                return parseOutcomes(stdout: stdout, cases: cases, sentinel: sentinel)
            }
            if sanitizeThread {
                throw LinkError("test runner failed under ThreadSanitizer (exit \(status)): \(stdout)")
            }
            removeCachedBinary(atPath: cachedBin)
        } else if FileManager.default.fileExists(atPath: cachedBin) && !isSymbolicLink(atPath: cachedBin) {
            // Tampered or unauthenticated cached binary: evict and rebuild from scratch!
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

        try LinkerDriver.linkExecutable(
            inputs: [driverPath, llPath],
            outputPath: binPath,
            optimization: "-O0",
            sanitizeThread: sanitizeThread
        )

        // Persist into authenticated content-addressed cache atomically (0700 dir + SHA-256 sidecar).
        let execPath: String
        if persistToCache(srcBin: binPath, cacheDir: cacheDir, dstBin: cachedBin, suiteDigest: cacheKey) {
            execPath = cachedBin
        } else {
            execPath = binPath
        }

        let (status, stdout) = runBinary(execPath, sentinel: sentinel)
        guard status == 0 else {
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

    private static func formatCaseExpr(_ expr: Expr, index: Int) -> String {
        switch expr {
            case .intLit(let v): return "\(v)"
            case .bigIntLit(let v): return v.description
            case .boolLit(let b): return b ? "true" : "false"
            case .ident(let n): return n
            default: return "#\(index)"
        }
    }

    private static func parseOutcomes(stdout: String, cases: [FlattenedCase], sentinel: String) -> [AlTestOutcome] {
        // Only trust lines tagged with our per-run random sentinel so test stdout (`puts(...)`)
        // can NEVER spoof `PASS` or corrupt/shift subsequent test outcomes!
        let prefix = "\(sentinel) "
        var parsed: [Int: (passed: Bool, micros: UInt64)] = [:]
        for line in stdout.split(separator: "\n") where line.hasPrefix(prefix) {
            let parts = line.dropFirst(prefix.count).split(separator: " ")
            guard parts.count >= 3, let idx = Int(parts[0]) else { continue }
            let passed = parts[1] == "PASS"
            let micros = UInt64(parts[2]) ?? 0
            parsed[idx] = (passed, micros)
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
                    durationMicros: res?.micros ?? 0
                )
            }
    }

    private static func buildDriverC(cases: [(origIndex: Int, item: FlattenedCase)]) -> String {
        var src = """
            #include <pthread.h>
            #include <stdbool.h>
            #include <stdint.h>
            #include <stdio.h>
            #include <time.h>

            typedef bool (*test_fn_t)(void);
            typedef struct {
                test_fn_t fn;
                bool serialized;
                bool passed;
                uint64_t micros;
            } test_slot_t;

            static uint64_t now_us(void) {
                struct timespec ts;
                clock_gettime(CLOCK_MONOTONIC_RAW, &ts);
                return (uint64_t)ts.tv_sec * 1000000ULL + (uint64_t)(ts.tv_nsec / 1000L);
            }

            static void *worker_entry(void *arg) {
                test_slot_t *slot = (test_slot_t *)arg;
                uint64_t t0 = now_us();
                slot->passed = slot->fn();
                slot->micros = now_us() - t0;
                return NULL;
            }

            """
        for entry in cases {
            src += "extern bool __al_test_\(entry.origIndex)(void);\n"
        }
        src += "int main(int argc, char **argv) {\n"
        src += "    const char *sentinel = (argc >= 2) ? argv[1] : \"__AL_TEST__\";\n"
        src += "    test_slot_t slots[\(cases.count)] = {\n"
        for entry in cases {
            src +=
                "        { __al_test_\(entry.origIndex), \(entry.item.isSerialized ? "true" : "false"), false, 0 },\n"
        }
        src += "    };\n"
        src += "    pthread_t threads[\(cases.count)];\n"
        src += "    bool spawned[\(cases.count)] = {0};\n"
        src += "    for (int i = 0; i < \(cases.count); ++i) {\n"
        src += "        if (!slots[i].serialized) {\n"
        src += "            pthread_create(&threads[i], NULL, worker_entry, &slots[i]);\n"
        src += "            spawned[i] = true;\n"
        src += "        }\n"
        src += "    }\n"
        src += "    for (int i = 0; i < \(cases.count); ++i) if (spawned[i]) pthread_join(threads[i], NULL);\n"
        src += "    for (int i = 0; i < \(cases.count); ++i) if (slots[i].serialized) worker_entry(&slots[i]);\n"
        src += "    fflush(stdout);\n"
        src +=
            "    for (int i = 0; i < \(cases.count); ++i) printf(\"\\n%s %d %s %llu\\n\", sentinel, i, slots[i].passed ? \"PASS\" : \"FAIL\", (unsigned long long)slots[i].micros);\n"
        src += "    return 0;\n}\n"
        return src
    }

    private static func runBinary(_ path: String, sentinel: String) -> (Int32, String) {
        LinkerDriver.runTool(path, [sentinel])
    }
}
