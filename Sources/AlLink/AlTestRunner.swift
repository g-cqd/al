public import AlCheck
internal import AlEmitLLVM
internal import AlParse
internal import Foundation

/// Result of running a single inline `test "name" { ... }` block natively.
public struct AlTestOutcome: Sendable, Equatable {
    public let name: String
    public let passed: Bool
    public let durationMicros: UInt64

    public init(name: String, passed: Bool, durationMicros: UInt64 = 0) {
        self.name = name
        self.passed = passed
        self.durationMicros = durationMicros
    }
}

/// Native parallel POSIX `pthread` test runner for `al`.
///
/// Compiles inline `test "name" { ... }` blocks via LLVM `-O2` and executes them in parallel
/// across POSIX threads with per-test monotonic microsecond timing.
public enum AlTestRunner {
    public static func runTests(_ checked: CheckedModule) throws(LinkError) -> [AlTestOutcome] {
        let tests: [TestDecl] = checked.module.declarations.compactMap { decl in
            if case .testDecl(let td) = decl { return td }
            return nil
        }
        guard !tests.isEmpty else { return [] }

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
            try buildParallelDriverC(testCount: tests.count)
                .write(toFile: driverPath, atomically: true, encoding: .utf8)
        } catch {
            throw LinkError("failed writing test files: \(error)")
        }

        try LinkerDriver.linkExecutable(inputs: [driverPath, llPath], outputPath: binPath, optimization: "-O2")

        let (status, stdout) = runBinary(binPath)
        guard status == 0 else {
            throw LinkError("test runner binary crashed (exit \(status)): \(stdout)")
        }
        return parseOutcomes(stdout: stdout, tests: tests)
    }

    private static func parseOutcomes(stdout: String, tests: [TestDecl]) -> [AlTestOutcome] {
        let lines = stdout.split(separator: "\n")
        return tests.enumerated()
            .map { idx, td in
                guard idx < lines.count else { return AlTestOutcome(name: td.name, passed: false, durationMicros: 0) }
                let parts = lines[idx].split(separator: " ")
                let passed = parts.first == "PASS"
                let micros = parts.count >= 2 ? (UInt64(parts[1]) ?? 0) : 0
                return AlTestOutcome(name: td.name, passed: passed, durationMicros: micros)
            }
    }

    private static func buildParallelDriverC(testCount: Int) -> String {
        var src = """
            #include <pthread.h>
            #include <stdbool.h>
            #include <stdint.h>
            #include <stdio.h>
            #include <time.h>

            typedef bool (*test_fn_t)(void);
            typedef struct {
                test_fn_t fn;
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
        for idx in 0 ..< testCount {
            src += "extern bool __al_test_\(idx)(void);\n"
        }
        src += "int main(void) {\n"
        src += "    test_slot_t slots[\(testCount)] = {\n"
        for idx in 0 ..< testCount {
            src += "        { __al_test_\(idx), false, 0 },\n"
        }
        src += "    };\n"
        src += "    pthread_t threads[\(testCount)];\n"
        src +=
            "    for (int i = 0; i < \(testCount); ++i) pthread_create(&threads[i], NULL, worker_entry, &slots[i]);\n"
        src += "    for (int i = 0; i < \(testCount); ++i) pthread_join(threads[i], NULL);\n"
        src +=
            "    for (int i = 0; i < \(testCount); ++i) printf(\"%s %llu\\n\", slots[i].passed ? \"PASS\" : \"FAIL\", (unsigned long long)slots[i].micros);\n"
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
