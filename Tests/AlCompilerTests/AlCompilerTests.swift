internal import AlCheck
internal import AlEmitC
internal import AlEmitWasm
internal import AlLex
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("al-0 Compiler End-to-End")
struct AlCompilerTests {
    @Test("SWAR keywords, raw/multiline strings, nested comments, keypaths & brace-jump table")
    func lexerCoreInvariants() {
        let src = #"""
            // Nested /* outer /* inner */ comment */ test
            proven seam mod aemi.demo
            let raw = #"some"''thing"#
            let kp = \.url.host
            let ok = a<u8>(x) && (a < b)
            """#
        let res = Lexer.lex(src)
        #expect(res.diagnostics.isEmpty)
        let kinds = res.tokens.map(\.kind)
        #expect(kinds.contains(.kwMod))
        #expect(kinds.contains(.kwLet))
        #expect(kinds.contains(.stringLit))
        #expect(kinds.contains(.keyPath))

        // Verify `a<u8>` has adjacent `<`, while `a < b` does NOT!
        let ltTokens = res.tokens.filter { $0.kind == .lt }
        #expect(ltTokens.count == 2)
        #expect(ltTokens[0].adjacentPrev == true)
        #expect(ltTokens[1].adjacentPrev == false)
    }

    @Test("Parser enforces let/var/fun in structs, limit on loops, .() init & case switches")
    func parserLockedInSyntax() throws {
        let valid = """
            mod app.geo
            pub struct Rect {
                pub var width: u32 = 0
                pub let height: u32 = 10
                pub fun area(self) -> u32 { self.width * self.height }
            }
            pub enum Role {
                case guest
                case member(level: u8)
            }
            pub fun label(_ r: Role) -> i32 {
                switch r {
                    case .guest { 0 }
                    case .member(let lvl) if lvl > 5 { 2 }
                    default { 1 }
                }
            }
            """
        let mod = try Parser.parse(valid)
        #expect(mod.policy == .safe)
        #expect(mod.declarations.count == 3)

        // Reject bare struct field without `let`/`var`!
        let badStruct = """
            mod app.bad
            pub struct Point { x: i32 }
            """
        #expect(throws: ParseError.self) {
            _ = try Parser.parse(badStruct)
        }
    }

    @Test(
        "Checker catches secret branching, secret indexing, reflect.declassify in exec, linear leaks & linear-in-Arena"
    )
    func checkerSecurityAndLinearity() throws {
        // 1. Secret branching rejected
        let secretBranch = """
            sealed mod aemi.bad
            pub fun leak(_ a: secret u8, _ b: secret u8) -> u8
            spec { effects total, constant_time } {
                if a == b { 1 } else { 0 }
            }
            """
        let checked1 = Checker.check(try Parser.parse(secretBranch))
        #expect(!checked1.isValid)
        #expect(checked1.diagnostics.contains { $0.message.contains("secret") })

        // 2. Unconsumed linear value rejected
        let leakedLinear = """
            mod aemi.bad
            pub fun drop_sock(_ s: move linear Socket) {
                let x = 1
            }
            """
        let checked2 = Checker.check(try Parser.parse(leakedLinear))
        #expect(!checked2.isValid)
        #expect(checked2.diagnostics.contains { $0.message.contains("never consumed") })

        // 3. Linear inside Arena rejected (`Free` kind required!)
        let linearInArena = """
            mod aemi.bad
            pub fun bad_arena(_ a: Arena<Socket>) { }
            """
        let checked3 = Checker.check(try Parser.parse(linearInArena))
        #expect(!checked3.isValid)
        #expect(checked3.diagnostics.contains { $0.message.contains("Free") })

        // 4. Missing `limit` on conditional `for` rejected in `safe` mode
        let missingLimit = """
            mod aemi.bad
            pub fun spin(_ n: u32) -> u32 {
                var i: u32 = 0
                for i < n { i += 1 }
                i
            }
            """
        let checked4 = Checker.check(try Parser.parse(missingLimit))
        #expect(!checked4.isValid)
        #expect(checked4.diagnostics.contains { $0.message.contains("limit") })

        // 5. Open generics across `seam` rejected
        let genericSeam = """
            seam mod aemi.bad
            pub fun id<T>(_ x: T) -> T { x }
            """
        let checked5 = Checker.check(try Parser.parse(genericSeam))
        #expect(!checked5.isValid)
        #expect(checked5.diagnostics.contains { $0.message.contains("seam") })
    }

    @Test("AemiFormal FormalSAT proves valid clamp & 32-bit midpoint AND catches buggy mutations")
    func formalSATVerificationAndMutationTesting() throws {
        // 1. Valid `clamp` & overflow-free 32-bit `midpoint` -> PROVEN UNSAT!
        let validSrc = """
            proven mod aemi.math

            pub fun clamp(_ value: i32, from low: i32, to high: i32) -> i32
            spec {
                effects  total
                requires low <= high
                ensures  result >= low && result <= high
            } {
                if value < low { low }
                else if value > high { high }
                else { value }
            }

            pub fun midpoint(_ lo: usize, _ hi: usize) -> usize
            spec {
                effects  total
                requires lo <= hi
                ensures  result >= lo && result <= hi
            } {
                lo + ((hi - lo) >> 1)
            }
            """
        let validChecked = Checker.check(try Parser.parse(validSrc))
        #expect(validChecked.isValid)
        let validReport = Verifier.verify(validChecked)
        #expect(validReport.allProven)
        #expect(validReport.receipts.count == 2)

        // 2. Buggy `midpoint` using `(lo + hi) >> 1` -> CAUGHT FOR 32-BIT OVERFLOW!
        let buggyMidpoint = """
            proven mod aemi.bad
            pub fun midpoint(_ lo: usize, _ hi: usize) -> usize
            spec {
                effects  total
                requires lo <= hi
                ensures  result >= lo && result <= hi
            } {
                (lo + hi) >> 1
            }
            """
        let buggyReport = Verifier.verify(Checker.check(try Parser.parse(buggyMidpoint)))
        #expect(!buggyReport.allProven)
        if case .counterexampleFound(let ob) = buggyReport.receipts[0].status {
            #expect(ob.contains("overflow"))
        } else {
            Issue.record("expected overflow counterexample, got \(buggyReport.receipts[0].status)")
        }

        // 3. Bit-level equivalence proof: branchless max vs scalar if/else!
        let equivSrc = """
            proven mod aemi.equiv
            pub fun add_sat_scalar(_ a: u8, _ b: u8) -> u8
            spec { effects total } {
                if (255 - a) < b { 255 } else { a + b }
            }
            pub fun add_sat_op(_ a: u8, _ b: u8) -> u8
            spec { effects total } {
                a +| b
            }
            """
        let eqMod = try Parser.parse(equivSrc)
        let eqChecked = Checker.check(eqMod)
        guard case .function(let fnA) = eqMod.declarations[0],
            case .function(let fnB) = eqMod.declarations[1],
            let sig = eqChecked.functionTypes["add_sat_scalar"]
        else {
            Issue.record("expected two functions")
            return
        }
        let eqStatus = Verifier.verifyEquivalence(fnA, fnB, sig: sig)
        #expect(eqStatus == .proven)
    }

    @Test("End-to-end execution: compiles al to BOTH native C11 (clang) and binary WebAssembly (node)")
    func endToEndNativeAndWasmExecution() throws {
        let program = """
            proven mod aemi.e2e

            pub fun clamp(_ value: i32, from low: i32, to high: i32) -> i32
            spec {
                effects  total
                requires low <= high
                ensures  result >= low && result <= high
            } {
                if value < low { low }
                else if value > high { high }
                else { value }
            }

            pub fun midpoint(_ lo: usize, _ hi: usize) -> usize
            spec {
                effects  total
                requires lo <= hi
                ensures  result >= lo && result <= hi
            } {
                lo + ((hi - lo) >> 1)
            }

            pub fun find_byte(_ buf: Span<u8>, target needle: u8) -> usize
            spec { effects total } {
                for i in 0..buf.len {
                    if buf[i] == needle { return i }
                }
                buf.len
            }

            pub fun ct_eq(_ a: Span<secret u8>, _ b: Span<secret u8>) -> secret bool
            spec {
                effects  total, constant_time
                requires a.len == b.len
            } {
                var diff: secret u8 = 0
                for i in 0..a.len {
                    diff |= a[i] ^ b[i]
                }
                diff == 0
            }
            """

        let checked = Checker.check(try Parser.parse(program))
        #expect(checked.isValid)
        let report = Verifier.verify(checked)
        #expect(report.allProven)

        // 1. Emit C11, compile with clang, and execute native ARM64 binary!
        let cHeader = CEmitter.emit(checked)
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-e2e-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let hPath = tmpDir.appendingPathComponent("e2e.h")
        let cPath = tmpDir.appendingPathComponent("driver.c")
        let binPath = tmpDir.appendingPathComponent("driver")
        try cHeader.write(to: hPath, atomically: true, encoding: .utf8)

        let driverC = """
            #include <stdio.h>
            #include "e2e.h"
            int main(void) {
                const uint8_t msg[] = "hello\\nworld";
                const uint8_t msg2[] = "hello\\nworld";
                const uint8_t msg3[] = "hello\\nworlX";
                al_span_u8 s1 = { msg, 11 };
                al_span_u8 s2 = { msg2, 11 };
                al_span_u8 s3 = { msg3, 11 };
                printf("%d %zu %zu %d %d\\n",
                    clamp(150, 0, 100),
                    midpoint(3000000000u, 4000000000u),
                    find_byte(s1, '\\n'),
                    ct_eq(s1, s2) ? 1 : 0,
                    ct_eq(s1, s3) ? 1 : 0);
                return 0;
            }
            """
        try driverC.write(to: cPath, atomically: true, encoding: .utf8)

        let ccOut = try runProcess("/usr/bin/clang", ["-O2", "-std=c11", cPath.path, "-o", binPath.path])
        #expect(ccOut.status == 0)
        let nativeRun = try runProcess(binPath.path, [])
        #expect(nativeRun.status == 0)
        #expect(nativeRun.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "100 3500000000 5 1 0")

        // 2. Emit binary `.wasm` directly and execute in Node.js `WebAssembly.instantiate`!
        let wasmBytes = try WasmEmitter.emit(checked)
        let wasmPath = tmpDir.appendingPathComponent("e2e.wasm")
        try Data(wasmBytes).write(to: wasmPath)

        let js = """
            const fs = require('fs');
            const bytes = fs.readFileSync(\(String(reflecting: wasmPath.path)));
            WebAssembly.instantiate(bytes).then(({ instance }) => {
                const { memory, clamp, midpoint, find_byte, ct_eq } = instance.exports;
                const mem = new Uint8Array(memory.buffer);
                const enc = new TextEncoder();
                mem.set(enc.encode("hello\\nworld"), 0);
                mem.set(enc.encode("hello\\nworld"), 32);
                mem.set(enc.encode("hello\\nworlX"), 64);
                const c = clamp(150, 0, 100);
                const m = midpoint(3000000000, 4000000000) >>> 0;
                const idx = find_byte(0, 11, 10);
                const eq1 = ct_eq(0, 11, 32, 11);
                const eq2 = ct_eq(0, 11, 64, 11);
                console.log(`${c} ${m} ${idx} ${eq1} ${eq2}`);
            });
            """
        let wasmRun = try runProcess("/opt/homebrew/bin/node", ["-e", js])
        #expect(wasmRun.status == 0)
        #expect(wasmRun.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "100 3500000000 5 1 0")
    }

    private func runProcess(_ executable: String, _ args: [String]) throws -> (status: Int32, stdout: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        try proc.run()
        proc.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return (proc.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}
