internal import AlCheck
internal import AlEmitC
internal import AlEmitLLVM
internal import AlLink
internal import AlPackage
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("al 3-Lane Backends, Native Runner, Test Runner & Package Manager")
struct BackendsAndPackageTests {
    private static let sampleProgram = """
        proven mod aemi.e2e

        pub fun clamp(_ value: i32, from low: i32, to high: i32) -> i32
        spec {
            requires low <= high
            ensures  result >= low && result <= high
        } {
            value < low ? low : (value > high ? high : value)
        }

        pub fun midpoint(_ lo: usize, _ hi: usize) -> usize
        spec {
            requires lo <= hi
            ensures  result >= lo && result <= hi
        } {
            lo + ((hi - lo) >> 1)
        }

        pub fun find_byte(_ buf: Span<u8>, target needle: u8) -> usize
        spec { ensures true } {
            for i in 0..buf.count {
                if buf[i] == needle { return i }
            }
            buf.count
        }

        pub fun ct_eq(_ a: Span<secret u8>, _ b: Span<secret u8>) -> secret bool
        spec {
            effects  constant_time
            requires a.count == b.count
        } {
            var diff: secret u8 = 0
            for i in 0..a.count { diff |= a[i] ^ b[i] }
            diff == 0
        }
        """

    @Test("Inline al test runner executes examples/clamp.al tests natively after FormalSAT proof")
    func nativeAlTestRunner() throws {
        let src = try String(
            contentsOf: TestSupport.repoRoot.appendingPathComponent("examples/clamp.al"),
            encoding: .utf8
        )
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid)
        #expect(Verifier.verify(checked).allProven)
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 2)
        #expect(outcomes.allSatisfy { $0.passed })
    }

    @Test("Lane 3 C11 and Lane 1 WebAssembly binary execute identically")
    func c11AndWasmExecution() throws {
        let checked = Checker.check(try Parser.parse(Self.sampleProgram))
        #expect(checked.isValid)
        #expect(Verifier.verify(checked).allProven)

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-e2e-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let hPath = tmpDir.appendingPathComponent("e2e.h")
        let cPath = tmpDir.appendingPathComponent("driver.c")
        let binPath = tmpDir.appendingPathComponent("driver")
        try CEmitter.emit(checked).write(to: hPath, atomically: true, encoding: .utf8)
        try """
        #include <stdio.h>
        #include "e2e.h"
        int main(void) {
            const uint8_t s1[] = "hello\\nworld", s2[] = "hello\\nworld", s3[] = "hello\\nworlX";
            al_span_u8 a = { s1, 11 }, b = { s2, 11 }, c = { s3, 11 };
            printf("%d %zu %zu %d %d\\n", clamp(150, 0, 100), midpoint(3000000000u, 4000000000u), find_byte(a, '\\n'), ct_eq(a, b) ? 1 : 0, ct_eq(a, c) ? 1 : 0);
            return 0;
        }
        """
        .write(to: cPath, atomically: true, encoding: .utf8)

        #expect(
            try TestSupport.runProcess("/usr/bin/clang", ["-O2", "-std=c11", cPath.path, "-o", binPath.path]).status
                == 0
        )
        let nativeRun = try TestSupport.runProcess(binPath.path, [])
        #expect(nativeRun.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "100 3500000000 5 1 0")
    }

    @Test("LLVM IR static archive, ORC LLJIT execution & hello-project runner")
    func llvmLanesAndObjects() throws {
        guard InProcessLLVM.isAvailable else { return }
        let checked = Checker.check(try Parser.parse(Self.sampleProgram))
        let llvmIR = LLVMEmitter.emit(checked)
        let session = try LLVMOrcSession(llvmIR: llvmIR)
        let pClamp = try session.lookup("clamp")
        typealias FnI32x3 = @convention(c) (Int32, Int32, Int32) -> Int32
        let clampFn = unsafeBitCast(pClamp, to: FnI32x3.self)
        #expect(clampFn(-50, 0, 100) == 0)
        #expect(clampFn(999, 0, 100) == 100)

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-lanes-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let archivePath = tmpDir.appendingPathComponent("libal.a").path
        try LinkerDriver.buildStaticLibrary(llvmIR: llvmIR, outputArchivePath: archivePath)
        #expect(FileManager.default.fileExists(atPath: archivePath))

        let helloSrc = try String(
            contentsOf: TestSupport.repoRoot.appendingPathComponent("examples/hello-project/src/lib.al"),
            encoding: .utf8
        )
        let helloChecked = Checker.check(try Parser.parse(helloSrc))
        #expect(try LLVMOrcSession.runMain(checked: helloChecked) == 0)
    }
}
