internal import AlCheck
internal import AlEmitC
internal import AlEmitLLVM
internal import AlParse
internal import AlProcess
internal import AlVerify
internal import Foundation
internal import Testing

@Suite(
    "First-class tuples: labelled public signatures, positional locals, .0/.label, destructuring & verification (t244)"
)
struct TupleTests {
    @Test("Public labelled tuple compiles, verifies with FormalSAT, and executes identically on LLVM & C11")
    func labelledPublicTupleVerifyAndExecute() throws {
        ProofCache.shared.clear()
        let src = """
            proven mod probe.t244_tuples

            pub fun divMod(_ a: u64, _ b: u64) -> (quotient: u64, remainder: u64)
            spec {
                effects no_alloc, no_recursion
                requires b > 0 && a <= 10_000
                ensures result.quotient == a / b
                ensures result.remainder == a % b
            } {
                (quotient: a / b, remainder: a % b)
            }

            fun makeLocalPair(_ x: u64) -> (u64, u64)
            spec {
                effects no_alloc, no_recursion
                requires x < 1_000
                ensures result.0 == x + 1 && result.1 == x * 2
            } {
                (x + 1, x * 2)
            }

            pub fun runAll(_ a: u64, _ b: u64) -> u64
            spec {
                effects no_alloc, no_recursion
                requires b > 0 && a <= 100
            } {
                let dm = divMod(a, b)
                let (q, r) = dm
                var pair: (u64, u64) = makeLocalPair(a)
                pair.0 = pair.0 + q
                let nested: ((u64, u64), u64) = ((pair.0, pair.1), r)
                nested.0.0 + nested.0.1 + nested.1 + dm.quotient + dm.1
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")

        let report = Verifier.verify(checked, certifyRUP: false)
        #expect(report.allProven, "receipts: \(report.receipts)")

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-t244-tuples-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let llPath = tmp.appendingPathComponent("mod.ll").path
        let hPath = tmp.appendingPathComponent("mod.h").path
        try LLVMEmitter.emit(checked).write(toFile: llPath, atomically: true, encoding: .utf8)
        try CEmitter.emit(checked).write(toFile: hPath, atomically: true, encoding: .utf8)

        let llvmDrv = tmp.appendingPathComponent("drv_llvm.c").path
        let cDrv = tmp.appendingPathComponent("drv_c.c").path
        try """
        #include <stdint.h>
        #include <stdio.h>
        extern uint64_t runAll(uint64_t, uint64_t);
        int main(void) { printf("%llu\\n", (unsigned long long)runAll(17, 5)); return 0; }
        """
        .write(toFile: llvmDrv, atomically: true, encoding: .utf8)
        try """
        #include <stdint.h>
        #include <stdio.h>
        #include "mod.h"
        int main(void) { printf("%llu\\n", (unsigned long long)runAll(17, 5)); return 0; }
        """
        .write(toFile: cDrv, atomically: true, encoding: .utf8)

        // Expected for a=17, b=5: q=3, r=2; pair=(18,34) -> pair.0=21; nested.0.0=21, nested.0.1=34, nested.1=2;
        // total = 21 + 34 + 2 + 3 + 2 = 62.
        let llvmOut = try compileAndRun(args: ["-O2", llPath, llvmDrv], in: tmp, name: "run_llvm")
        let cOut = try compileAndRun(args: ["-std=c11", "-O2", "-Werror", cDrv], in: tmp, name: "run_c")
        #expect(llvmOut == "62")
        #expect(cOut == "62")
    }

    @Test("Public signatures reject unlabelled tuples while private/local tuples allow positional elements")
    func enforcesLabelledPublicSignaturesAndRejectsDuplicatesOrMismatches() throws {
        let badPubReturn = """
            safe mod probe.t244_bad_pub
            pub fun split(_ x: u64) -> (u64, u64) { (x, x) }
            """
        let c1 = Checker.check(try Parser.parse(badPubReturn))
        #expect(!c1.isValid)
        #expect(c1.diagnostics.contains { $0.code == "tuple-label-required" })

        let badPubParam = """
            safe mod probe.t244_bad_param
            pub fun sum(_ pair: (a: u64, u64)) -> u64 { pair.0 +% pair.1 }
            """
        let c2 = Checker.check(try Parser.parse(badPubParam))
        #expect(!c2.isValid)
        #expect(c2.diagnostics.contains { $0.code == "tuple-label-required" })

        let badDupLabel = """
            safe mod probe.t244_dup
            pub fun dup(_ x: u64) -> (a: u64, a: u64) { (a: x, a: x) }
            """
        let c3 = Checker.check(try Parser.parse(badDupLabel))
        #expect(!c3.isValid)
        #expect(c3.diagnostics.contains { $0.code == "tuple-duplicate-label" })

        let badLitLabel = """
            safe mod probe.t244_mismatch
            pub fun mk(_ x: u64) -> (left: u64, right: u64) { (wrong: x, right: x) }
            """
        let c4 = Checker.check(try Parser.parse(badLitLabel))
        #expect(!c4.isValid)
        #expect(c4.diagnostics.contains { $0.code == "tuple-label-mismatch" })
    }

    @Test("Tuples work inside generic functions and optional types")
    func genericAndOptionalTuples() throws {
        let src = """
            safe mod probe.t244_gen
            pub fun swap<A, B>(_ p: (first: A, second: B)) -> (first: B, second: A) {
                (first: p.second, second: p.first)
            }
            pub fun maybePair(_ flag: bool) -> (lo: u64, hi: u64)? {
                if flag { return (lo: 1, hi: 9) }
                return nil
            }
            pub fun useBoth() -> u64 {
                let s = swap((first: 10, second: 20))
                let opt = maybePair(true)
                switch opt {
                    case .some(let p) { s.first +% s.second +% p.lo +% p.hi }
                    case .none { 0 }
                }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        let ir = LLVMEmitter.emit(checked, platform: .darwinArm64)
        #expect(ir.contains("define i64 @useBoth()"))
    }

    private func compileAndRun(args: [String], in dir: URL, name: String) throws -> String {
        let bin = dir.appendingPathComponent(name).path
        let cc = AlProcess.run("/usr/bin/clang", args: args + ["-o", bin], captureStdout: true, captureStderr: true)
        #expect(cc.status == 0, "clang failed for \(name): \(cc.stderr)")
        let run = AlProcess.run(bin, args: [], captureStdout: true, captureStderr: true)
        #expect(run.status == 0, "run failed for \(name): \(run.stderr)")
        return run.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
