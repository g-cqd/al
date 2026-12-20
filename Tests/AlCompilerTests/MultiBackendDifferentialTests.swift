internal import AlCheck
internal import AlEmitC
internal import AlEmitLLVM
internal import AlParse
internal import AlProcess
internal import Foundation
internal import Testing

@Suite("Multi-backend differential oracle: LLVM -O0 vs LLVM -O3 vs C11 vs whole-program (t254)")
struct MultiBackendDifferentialTests {
    @Test("Bit-identical runtime outputs across LLVM -O0, LLVM -O3, LLVM whole-program, and C11 -O2")
    func fourWayDifferentialCorpus() throws {
        let src = """
            proven mod probe.t254_diff
            pub struct Pair {
                pub let a: u64
                pub let b: u64
            }

            pub fun blockShadowing(_ x: u64) -> u64
            spec {
                requires x < 1000
                ensures result == x + 15
            } {
                let v: u64 = x + 5
                var acc: u64 = v
                if x >= 0 {
                    let v: u64 = 10
                    acc = acc + v
                }
                acc
            }

            pub fun satAndWrap(_ x: u64, _ y: u64) -> u64
            spec { effects no_alloc, no_recursion } {
                let s: u64 = x +| y
                let w: u64 = (x *% 31) ^ (y -% 7)
                (s ^ w) +% 17
            }

            pub fun loopSum(_ n: u64) -> u64
            spec {
                requires n <= 64
            } {
                var acc: u64 = 0
                for i in 0..=n {
                    if (i & 1) == 0 {
                        acc = acc +% (i *% 3)
                    } else {
                        acc = acc +% (i +% 1)
                    }
                }
                acc
            }

            pub fun structFieldSum(_ x: u64) -> u64
            spec {
                requires x < 500
            } {
                let p = Pair(a: x + 3, b: x * 2 + 1)
                p.a + p.b
            }

            pub fun switchBranch(_ k: u64) -> u64
            spec { effects no_alloc, no_recursion } {
                switch k {
                    case 0 { 101 }
                    case 1, 2 { 202 }
                    case 3 { 303 }
                    default { k +% 900 }
                }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-t254-diff-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let llvmIR = LLVMEmitter.emit(checked, wholeProgram: false)
        let llvmWpIR = LLVMEmitter.emit(checked, wholeProgram: true)
        let cHeader = CEmitter.emit(checked)

        let llPath = tmp.appendingPathComponent("mod.ll").path
        let llWpPath = tmp.appendingPathComponent("mod_wp.ll").path
        let hPath = tmp.appendingPathComponent("mod.h").path
        try llvmIR.write(toFile: llPath, atomically: true, encoding: .utf8)
        try llvmWpIR.write(toFile: llWpPath, atomically: true, encoding: .utf8)
        try cHeader.write(toFile: hPath, atomically: true, encoding: .utf8)

        let llvmDriver = """
            #include <stdint.h>
            #include <stdio.h>
            extern uint64_t blockShadowing(uint64_t);
            extern uint64_t satAndWrap(uint64_t, uint64_t);
            extern uint64_t loopSum(uint64_t);
            extern uint64_t structFieldSum(uint64_t);
            extern uint64_t switchBranch(uint64_t);
            int main(void) {
                uint64_t h = 0;
                for (uint64_t i = 0; i < 64; i++) {
                    h ^= blockShadowing(i) * 1315423911ULL;
                    h ^= satAndWrap(i * 1000000000000000000ULL, 0xFFFF000000000000ULL + i);
                    h ^= loopSum(i) * 2654435761ULL;
                    h ^= structFieldSum(i) * 40503ULL;
                    h ^= switchBranch(i % 6) * 17ULL;
                }
                printf("%llu\\n", (unsigned long long)h);
                return 0;
            }
            """
        let cDriver = """
            #include <stdint.h>
            #include <stdio.h>
            #include "mod.h"
            int main(void) {
                uint64_t h = 0;
                for (uint64_t i = 0; i < 64; i++) {
                    h ^= blockShadowing(i) * 1315423911ULL;
                    h ^= satAndWrap(i * 1000000000000000000ULL, 0xFFFF000000000000ULL + i);
                    h ^= loopSum(i) * 2654435761ULL;
                    h ^= structFieldSum(i) * 40503ULL;
                    h ^= switchBranch(i % 6) * 17ULL;
                }
                printf("%llu\\n", (unsigned long long)h);
                return 0;
            }
            """
        let llvmDrvPath = tmp.appendingPathComponent("drv_llvm.c").path
        let cDrvPath = tmp.appendingPathComponent("drv_c.c").path
        try llvmDriver.write(toFile: llvmDrvPath, atomically: true, encoding: .utf8)
        try cDriver.write(toFile: cDrvPath, atomically: true, encoding: .utf8)

        let outO0 = try compileAndRun(args: ["-O0", llPath, llvmDrvPath], in: tmp, name: "run_o0")
        let outO3 = try compileAndRun(args: ["-O3", llPath, llvmDrvPath], in: tmp, name: "run_o3")
        let outWp = try compileAndRun(args: ["-O3", llWpPath, llvmDrvPath], in: tmp, name: "run_wp")
        let outC11 = try compileAndRun(
            args: ["-std=c11", "-O2", "-Wall", "-Wextra", "-Werror", cDrvPath],
            in: tmp,
            name: "run_c11"
        )

        #expect(!outO0.isEmpty)
        #expect(outO0 == outO3, "LLVM -O0 (\(outO0)) != LLVM -O3 (\(outO3))")
        #expect(outO0 == outWp, "LLVM -O0 (\(outO0)) != LLVM whole-program -O3 (\(outWp))")
        #expect(outO0 == outC11, "LLVM -O0 (\(outO0)) != C11 -O2 (\(outC11))")
    }

    private func compileAndRun(args: [String], in dir: URL, name: String) throws -> String {
        let bin = dir.appendingPathComponent(name).path
        let cc = AlProcess.run(
            "/usr/bin/clang",
            args: args + ["-o", bin],
            captureStdout: true,
            captureStderr: true
        )
        #expect(cc.status == 0, "clang failed for \(name): \(cc.stderr)")
        let run = AlProcess.run(bin, args: [], captureStdout: true, captureStderr: true)
        #expect(run.status == 0, "execution failed for \(name): \(run.stderr)")
        return run.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
