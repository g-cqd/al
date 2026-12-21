import AlCheck
import AlEmitC
import AlEmitLLVM
import AlLex
import AlLink
import AlPackage
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("Performance & Soundness Regressions: Parallel AlLex, C11 Span Literals & Disjunctive Batching (RT-5/RT-6)")
struct PerfLexerEmitCAndVerifyTests {
    @Test("Parallel line-aligned Lexer.lex is bit-for-bit identical to sequential across edge cases")
    func testParallelLexerBitForBitIdentical() throws {
        // 1. Large pure-al corpus (> 64 KiB) with comments, strings, empty lines, trailing spaces, invalid token
        let block = """
            // line comment with symbols: + - * / <= >= == != -> =>
            pub fun compute(_ xs: Span<u64>, _ n: usize) -> u64 {
                var acc: u64 = 0x1234_5678
                for i in 0..n {
                    let s: Span<u8> = "hello world"
                    if i % 2 == 0 { acc = acc +% xs[i] } else { acc ^= (i as u64) }
                }
                return acc
            }

            """
        let repeated = String(repeating: block, count: 400) + "   \n\n   "
        let bytes = Array(repeated.utf8)
        #expect(bytes.count > 65_536)
        #expect(!Lexer.hasCrossLineConstruct(bytes))

        let par = Lexer.lex(bytes, buildBraceMap: true)
        let seq = Lexer.lexSequential(bytes, buildBraceMap: true)
        #expect(par.tokens == seq.tokens)
        #expect(par.diagnostics == seq.diagnostics)
        #expect(par.braceJump == seq.braceJump)

        // 2. Empty chunks & trailing-only whitespace (> 64 KiB of spaces + newlines)
        let blanks = Array((String(repeating: "    \n", count: 16_000) + "   ").utf8)
        let parBlank = Lexer.lex(blanks)
        let seqBlank = Lexer.lexSequential(blanks)
        #expect(parBlank.tokens == seqBlank.tokens)
        #expect(parBlank.diagnostics == seqBlank.diagnostics)

        // 3. Cross-line constructs MUST trigger hasCrossLineConstruct and fall back cleanly
        let triggers = [
            repeated + "/* block\ncomment */",
            repeated + "\"\"\"multi\nline\"\"\"",
            repeated + "\"interp \\(1 +\n2)\"",
            repeated + "#\"raw \\#(1 +\n2)\"#",
            repeated + "\"escaped \\\nnewline\""
        ]
        for sample in triggers {
            let b = Array(sample.utf8)
            #expect(Lexer.hasCrossLineConstruct(b))
            let a = Lexer.lex(b)
            let c = Lexer.lexSequential(b)
            #expect(a.tokens == c.tokens)
            #expect(a.diagnostics == c.diagnostics)
        }
    }

    @Test("RT-5: Verifier.verify handles ternary requires clauses; worksteal.al's pure arithmetic is proven")
    func testRT5TernaryRequiresAndWorkstealProven() throws {
        let ternSrc = """
            proven mod probe.rt5_tern
            pub fun testReqTern(_ c: bool, _ x: u64) -> u64
            spec {
                effects no_alloc, no_recursion
                requires c ? (x == 10) : (x == 20)
                ensures result >= 10
            } { x }
            """
        let checked = Checker.check(try Parser.parse(ternSrc))
        #expect(checked.isValid)
        let rep = Verifier.verify(checked)
        #expect(rep.allProven, "Ternary requires clause MUST prove cleanly: \(rep)")

        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let wsURL = repoRoot.appendingPathComponent("std/concurrency/worksteal.al")
        let wsSrc = try String(contentsOf: wsURL, encoding: .utf8)
        let wsMod = ModuleLoader.resolve(try Parser.parse(wsSrc), filePath: wsURL.path)
        let wsChecked = Checker.check(wsMod)
        #expect(wsChecked.isValid)
        let wsRep = Verifier.verify(wsChecked)
        // The three deque operations touch atomic ring slots (raw primitives), so they are `effects unsafe`: runtime-checked,
        // never a failure. The slot arithmetic they rely on stays formally proven.
        let status = { (name: String) in wsRep.receipts.first { $0.functionName == name }?.status }
        #expect(status("ChaseLevDeque.canPush") == .proven, "\(wsRep)")
        #expect(status("ChaseLevDeque.slotIndex") == .proven, "\(wsRep)")
        for name in ["pushLocal", "popLocal", "stealFifo"] {
            #expect(
                status("ChaseLevDeque.\(name)") == .deferred(reason: "unsafe-runtime-checked"),
                "\(name): \(wsRep)"
            )
        }
        let failed = wsRep.receipts.filter {
            switch $0.status {
                case .counterexampleFound, .solverError: return true
                default: return false
            }
        }
        #expect(failed.isEmpty, "\(failed)")
    }

    @Test("RT-6: CEmitter preserves Span<usize>/Span<i32> element types and isolates duplicate wildcard bindings")
    func testRT6CEmitterSpanElementTypesAndWildcardIsolation() throws {
        let src = """
            mod probe.rt6_c11
            pub fun testSpanUsize() -> usize {
                let xs: Span<usize> = [1000, 2000, 3000]
                xs[0] +% xs[1] +% xs[2]
            }
            pub fun testSpanI32() -> i32 {
                let ys: Span<i32> = [-10, 500, 1000]
                ys[0] +% ys[1] +% ys[2]
            }
            pub fun dupUnderscore() -> u64 {
                let _: Span<u8> = [1, 2]
                let _: Span<u8> = [3, 4]
                0
            }
            pub fun secSpan() -> u16 {
                let s: secret Span<u16> = [1000, 2000]
                let _ = s.count
                0
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid)
        let cCode = CEmitter.emit(checked)
        #expect(cCode.contains("static const size_t __al_arr_xs[3] = { 1000, 2000, 3000 };"))
        #expect(cCode.contains("const al_span_usize xs"))
        #expect(cCode.contains("static const int32_t __al_arr_ys[3]"))
        #expect(cCode.contains("const al_span_i32 ys"))

        // Compile and execute the emitted C11 with strict `-std=c11 -Wall -Wextra -Werror`!
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-rt6-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let hdr = tmpDir.appendingPathComponent("probe.h")
        let drv = tmpDir.appendingPathComponent("main.c")
        let bin = tmpDir.appendingPathComponent("main")
        try cCode.write(to: hdr, atomically: true, encoding: .utf8)
        let driver = """
            #include "probe.h"
            int main(void) {
                if (testSpanUsize() != 6000u) return 1;
                if (testSpanI32() != 1490) return 2;
                if (dupUnderscore() != 0ULL) return 3;
                if (secSpan() != 0u) return 4;
                return 0;
            }
            """
        try driver.write(to: drv, atomically: true, encoding: .utf8)
        let cc = Process()
        cc.executableURL = URL(fileURLWithPath: "/usr/bin/clang")
        cc.arguments = ["-std=c11", "-Wall", "-Wextra", "-Werror", drv.path, "-o", bin.path]
        try cc.run()
        cc.waitUntilExit()
        #expect(cc.terminationStatus == 0, "Emitted C11 must compile cleanly under -std=c11 -Wall -Wextra -Werror")
        let run = Process()
        run.executableURL = bin
        try run.run()
        run.waitUntilExit()
        #expect(run.terminationStatus == 0, "Emitted C11 must return exact un-truncated values 6000 and 1490")
    }

    @Test("Simd2<u64>.pmull and pmull_hi lower to ARM64 pmull64 & CT portable x86_64 helper with exact GF(2) results")
    func testSimd2PmullArm64AndPortableX86() throws {
        let src = """
            proven mod probe.pmull_test
            pub fun clmulLo(_ a: u64, _ b: u64) -> u64
            spec { effects no_alloc, no_recursion } {
                let va: Simd2<u64> = Simd2<u64>.splat(a)
                let vb: Simd2<u64> = Simd2<u64>.splat(b)
                let p: Simd2<u64> = va.pmull(vb)
                p.lane(0) ^ p.lane(1)
            }
            pub fun clmulHi(_ a: u64, _ b: u64) -> u64
            spec { effects no_alloc, no_recursion } {
                let va: Simd2<u64> = Simd2<u64>.splat(a)
                let vb: Simd2<u64> = Simd2<u64>.splat(b)
                let p: Simd2<u64> = va.pmull_hi(vb)
                p.lane(0) ^ p.lane(1)
            }
            pub fun main() -> i32
            spec { effects no_alloc, no_recursion } {
                // GF(2)[x]: (x + 1) * (x + 1) = x^2 + 1 = 5 (0b11 * 0b11 = 0b101)
                let p1: u64 = clmulLo(3, 3)
                if p1 != 5 { return 1 }
                // High-bit overflow into lane(1): (2^63) * (2^63) = 2^126 -> lane(0)=0, lane(1)=1<<62
                let hiBit: u64 = (1 as u64) << 63
                let p2: u64 = clmulHi(hiBit, hiBit)
                if p2 != ((1 as u64) << 62) { return 2 }
                // Cross-lane test: 0x8000_0000_0000_0001 * 0x0000_0000_0000_0003
                // = (x^63 + 1)*(x + 1) = x^64 + x^63 + x + 1 -> lane(0)=(1<<63)|3, lane(1)=1 -> xor = (1<<63)|2
                let p3: u64 = clmulLo(hiBit | 1, 3)
                if p3 != (hiBit | 2) { return 3 }
                0
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "Expected valid pmull module: \(checked.diagnostics)")
        // 1. ARM64 IR emits hardware `@llvm.aarch64.neon.pmull64`
        let armIR = LLVMEmitter.emit(checked, platform: .darwinArm64)
        #expect(armIR.contains("@llvm.aarch64.neon.pmull64"))
        // 2. Linux x86_64 IR emits constant-time branchless `@__al_pmull64` with SLH
        let x86IR = LLVMEmitter.emit(checked, platform: .linuxX86_64)
        #expect(x86IR.contains("define internal <2 x i64> @__al_pmull64"))
        #expect(x86IR.contains("speculative_load_hardening"))
        // 3. Execute live on host via OrcJIT to verify bit-exact 128-bit GF(2) carry-less multiplication!
        let rc = try LLVMOrcSession.runMain(checked: checked)
        #expect(rc == 0, "Hardware pmull64 execution must match exact GF(2)[x] test vectors (rc=\(rc))")
    }

    @Test("PackageBuilder.build(lto: true) links multi-package .bc in-process and internalizes dependency helpers")
    func testPackageBuilderWholeProgramLTO() throws {
        guard InProcessLLVM.isAvailable else { return }
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("al-lto-pkg-\(UUID().uuidString)")
        let depDir = root.appendingPathComponent("mathlib")
        let appDir = root.appendingPathComponent("app")
        try fm.createDirectory(at: depDir.appendingPathComponent("src"), withIntermediateDirectories: true)
        try fm.createDirectory(at: appDir.appendingPathComponent("src"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        try """
        [package]
        name = "mathlib"
        version = "0.1.0"
        policy = "proven"
        """
        .write(to: depDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
        try """
        proven mod mathlib
        pub fun mulAdd(_ a: u64, _ b: u64, _ c: u64) -> u64
        spec { effects no_alloc, no_recursion } {
            (a *% b) +% c
        }
        """
        .write(to: depDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)

        try """
        [package]
        name = "app"
        version = "0.1.0"
        policy = "proven"

        [dependencies]
        mathlib = { path = "../mathlib", min_policy = "proven" }
        """
        .write(to: appDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
        try """
        proven mod app
        use mathlib
        pub fun computeScore(_ x: u64) -> u64
        spec { effects no_alloc, no_recursion } {
            mulAdd(x, 7, 13)
        }
        """
        .write(to: appDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)

        let res = try PackageBuilder.build(packageDir: appDir.path, target: "macho", lto: true)
        #expect(res.entries.count == 2)
        #expect(res.entries.allSatisfy { $0.artifactPath.hasSuffix(".bc") })
        let ltoPath = try #require(res.ltoObjectPath)
        #expect(fm.fileExists(atPath: ltoPath))
        let objData = try Data(contentsOf: URL(fileURLWithPath: ltoPath))
        #expect(objData.count > 64)

        // Verify via `nm` that root public symbol `_computeScore` is exported (`T`) and dependency `mulAdd`
        // was internalized / inlined away (not an external `T` symbol)!
        let nm = Process()
        nm.executableURL = URL(fileURLWithPath: "/usr/bin/nm")
        nm.arguments = [ltoPath]
        let pipe = Pipe()
        nm.standardOutput = pipe
        try nm.run()
        nm.waitUntilExit()
        let syms = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(
            syms.contains(" T _computeScore") || syms.contains(" T computeScore"),
            "Root public function must be exported: \(syms)"
        )
        #expect(
            !syms.contains(" T _mulAdd") && !syms.contains(" T mulAdd"),
            "Dependency helper must be internalized by LTO: \(syms)"
        )
    }
}
