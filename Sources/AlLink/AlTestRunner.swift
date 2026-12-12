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

/// Native parallel + serialized POSIX `pthread` test runner for `al`.
///
/// Compiles `suite` and `[serialized] [async] [throws] test "..." [for x in [...]]` blocks
/// via LLVM `-O2`, executes parallel tests concurrently on POSIX threads and `serialized` tests
/// sequentially in declaration order, with monotonic microsecond timing.
public enum AlTestRunner {
    private struct FlattenedCase {
        let displayName: String
        let isSerialized: Bool
        let isAsync: Bool
        let isThrows: Bool
    }

    public static func runTests(
        _ checked: CheckedModule,
        filter: String? = nil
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
            try LLVMEmitter.emit(checked).write(toFile: llPath, atomically: true, encoding: .utf8)
            try buildDriverC(cases: indexedCases).write(toFile: driverPath, atomically: true, encoding: .utf8)
        } catch {
            throw LinkError("failed writing test files: \(error)")
        }

        try LinkerDriver.linkExecutable(inputs: [driverPath, llPath], outputPath: binPath, optimization: "-O2")

        let (status, stdout) = runBinary(binPath)
        guard status == 0 else {
            throw LinkError("test runner binary crashed (exit \(status)): \(stdout)")
        }

        let cases = indexedCases.map(\.item)
        return parseOutcomes(stdout: stdout, cases: cases)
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
            case .boolLit(let b): return b ? "true" : "false"
            case .ident(let n): return n
            default: return "#\(index)"
        }
    }

    private static func parseOutcomes(stdout: String, cases: [FlattenedCase]) -> [AlTestOutcome] {
        let lines = stdout.split(separator: "\n")
        return cases.enumerated()
            .map { idx, item in
                guard idx < lines.count else {
                    return AlTestOutcome(
                        name: item.displayName,
                        passed: false,
                        isSerialized: item.isSerialized,
                        isAsync: item.isAsync,
                        isThrows: item.isThrows
                    )
                }
                let parts = lines[idx].split(separator: " ")
                let passed = parts.first == "PASS"
                let micros = parts.count >= 2 ? (UInt64(parts[1]) ?? 0) : 0
                return AlTestOutcome(
                    name: item.displayName,
                    passed: passed,
                    isSerialized: item.isSerialized,
                    isAsync: item.isAsync,
                    isThrows: item.isThrows,
                    durationMicros: micros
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
        src += "int main(void) {\n"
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
        src +=
            "    for (int i = 0; i < \(cases.count); ++i) printf(\"%s %llu\\n\", slots[i].passed ? \"PASS\" : \"FAIL\", (unsigned long long)slots[i].micros);\n"
        src += "    return 0;\n}\n"
        return src
    }

    private static func runBinary(_ path: String) -> (Int32, String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        do {
            try proc.run()
            proc.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return (proc.terminationStatus, String(decoding: data, as: UTF8.self))
        } catch {
            return (1, String(describing: error))
        }
    }
}
