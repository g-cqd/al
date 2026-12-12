public import AlCheck
internal import AlEmitLLVM
internal import AlParse
internal import Foundation

/// Result of running a single inline `test "name" { ... }` block.
public struct AlTestOutcome: Sendable, Equatable {
    public let name: String
    public let passed: Bool

    public init(name: String, passed: Bool) {
        self.name = name
        self.passed = passed
    }
}

/// Native test runner for `al` — compiles inline `test "name" { ... }` blocks via LLVM `-O3`
/// and executes them directly on host silicon.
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

        let llvmIR = LLVMEmitter.emit(checked)
        let driverC = buildDriverC(testCount: tests.count)

        do {
            try llvmIR.write(toFile: llPath, atomically: true, encoding: .utf8)
            try driverC.write(toFile: driverPath, atomically: true, encoding: .utf8)
        } catch {
            throw LinkError("failed writing test files: \(error)")
        }

        try LinkerDriver.linkExecutable(inputs: [driverPath, llPath], outputPath: binPath, optimization: "-O2")

        let (status, stdout) = runBinary(binPath)
        guard status == 0 else {
            throw LinkError("test runner binary crashed (exit \(status)): \(stdout)")
        }
        let bits = stdout.split(separator: "\n")
        return tests.enumerated()
            .map { idx, td in
                let passed = idx < bits.count && bits[idx] == "PASS"
                return AlTestOutcome(name: td.name, passed: passed)
            }
    }

    private static func buildDriverC(testCount: Int) -> String {
        var src = "#include <stdio.h>\n#include <stdbool.h>\n"
        for idx in 0 ..< testCount {
            src += "extern bool __al_test_\(idx)(void);\n"
        }
        src += "int main(void) {\n"
        for idx in 0 ..< testCount {
            src += "    puts(__al_test_\(idx)() ? \"PASS\" : \"FAIL\");\n"
        }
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
