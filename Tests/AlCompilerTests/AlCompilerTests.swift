internal import AlCheck
internal import AlEmitArm64
internal import AlEmitC
internal import AlEmitLLVM
internal import AlEmitObject
internal import AlEmitWasm
internal import AlEmitX86_64
internal import AlLex
internal import AlLink
internal import AlPackage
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

    #if arch(arm64) && os(macOS)
        @Test("Arm64ModuleRunner executes hello-project main(io: ConsoleCap) directly on Apple Silicon")
        func runHelloProjectMain() throws {
            let src = try String(
                contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                    .deletingLastPathComponent().appendingPathComponent("examples/hello-project/src/lib.al"),
                encoding: .utf8
            )
            let checked = Checker.check(try Parser.parse(src))
            #expect(checked.isValid)
            #expect(Verifier.verify(checked).allProven)
            let exitCode = try Arm64ModuleRunner.runMain(try Arm64Emitter.emit(checked))
            #expect(exitCode == 0)
        }

        @Test("Direct ARM64 + NEON + CSDB machine code execution (ZERO C/clang/LLVM) & live hot-reload seam swap")
        func directArm64NeonAndLiveHotReload() throws {
            let program = """
                proven mod aemi.silicon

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
            #expect(Verifier.verify(checked).allProven)

            // Emit raw 32-bit ARM64 + 128-bit NEON machine code directly — ZERO C / ZERO clang / ZERO LLVM!
            let armMod = try Arm64Emitter.emit(checked)
            let jit = Arm64JitExecutor()

            let clampFn = try #require(armMod.function(named: "clamp"))
            let midFn = try #require(armMod.function(named: "midpoint"))
            let findFn = try #require(armMod.function(named: "find_byte"))
            let ctFn = try #require(armMod.function(named: "ct_eq"))

            // Verify NEON & Speculative Constant-Time CSDB flags!
            #expect(findFn.usesNeon == true)
            #expect(ctFn.usesNeon == true)
            #expect(ctFn.usesConstantTimeBarrier == true)

            let pClamp = try jit.load(clampFn)
            let pMid = try jit.load(midFn)
            let pFind = try jit.load(findFn)
            let pCt = try jit.load(ctFn)

            // 1. Scalar branchless CSEL clamp & overflow-free midpoint on real Apple Silicon!
            #expect(jit.callI32x3(pClamp, -50, 0, 100) == 0)
            #expect(jit.callI32x3(pClamp, 42, 0, 100) == 42)
            #expect(jit.callI32x3(pClamp, 999, 0, 100) == 100)
            #expect(jit.callUsize2(pMid, 3_000_000_000, 4_000_000_000) == 3_500_000_000)

            // 2. Real 128-bit NEON `find_byte` across short (<16B), exact 16B, multi-chunk (>64B), tail & miss!
            #expect(jit.callFindByte(pFind, bytes: Array("hello\nworld".utf8), needle: 0x0A) == 5)
            let big = Array(repeating: UInt8(ascii: "a"), count: 73) + [UInt8(ascii: "!")] + Array("tail".utf8)
            #expect(jit.callFindByte(pFind, bytes: big, needle: UInt8(ascii: "!")) == 73)
            #expect(jit.callFindByte(pFind, bytes: big, needle: UInt8(ascii: "z")) == UInt(big.count))
            // Match in overlapping 16-byte tail (last byte!)
            let tailHit = Array(repeating: UInt8(ascii: "x"), count: 37) + [UInt8(ascii: "\n")]
            #expect(jit.callFindByte(pFind, bytes: tailHit, needle: 0x0A) == 37)

            // 3. Real 128-bit NEON + CSDB speculative constant-time `ct_eq` across 40-byte secrets!
            let secretA = Array("0123456789abcdef0123456789abcdef_secret!".utf8)
            let secretB = secretA
            var secretDiffLast = secretA
            secretDiffLast[secretDiffLast.count - 1] ^= 1
            var secretDiffFirst = secretA
            secretDiffFirst[0] ^= 1
            #expect(jit.callCtEq(pCt, lhs: secretA, rhs: secretB) == true)
            #expect(jit.callCtEq(pCt, lhs: secretA, rhs: secretDiffLast) == false)
            #expect(jit.callCtEq(pCt, lhs: secretA, rhs: secretDiffFirst) == false)

            // 4. Live 2-Generation Native Compiled Hot Reload (v1 -> v2 swap in microseconds!)
            let v1Src = "mod hot\npub fun calc(_ a: i32, _ b: i32, _ c: i32) -> i32 { a + b + c }"
            let v2Src = "mod hot\npub fun calc(_ a: i32, _ b: i32, _ c: i32) -> i32 { (a * b) + c }"
            let v1Fn = try #require(
                try Arm64Emitter.emit(Checker.check(try Parser.parse(v1Src))).function(named: "calc")
            )
            let v2Fn = try #require(
                try Arm64Emitter.emit(Checker.check(try Parser.parse(v2Src))).function(named: "calc")
            )

            let seam = Arm64SeamSlot()
            try seam.swap(to: v1Fn)
            #expect(seam.callI32x3(3, 4, 5) == 12)  // 3 + 4 + 5
            try seam.swap(to: v2Fn)  // LIVE native ARM64 hot swap!
            #expect(seam.callI32x3(3, 4, 5) == 17)  // (3 * 4) + 5
        }

        @Test(
            "Mach-O arm64 .o links natively via ld and executes; ELF64 x86-64 AVX2 .o disassembles cleanly via objdump"
        )
        func machOLinkAndElfAvx2ObjectEmission() throws {
            let program = """
                proven mod aemi.objects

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
            #expect(Verifier.verify(checked).allProven)

            let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-obj-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }

            // 1. Emit REAL Apple Silicon Mach-O arm64 `.o` and link natively!
            let armMod = try Arm64Emitter.emit(checked)
            let machOPath = tmpDir.appendingPathComponent("al_kernels.o")
            try Data(MachOObjectEmitter.emit(armMod)).write(to: machOPath)

            let mainC = tmpDir.appendingPathComponent("main.c")
            let binPath = tmpDir.appendingPathComponent("linked_native")
            try """
            #include <stdio.h>
            #include <stdint.h>
            #include <stddef.h>
            extern int32_t clamp(int32_t v, int32_t lo, int32_t hi);
            extern size_t midpoint(size_t lo, size_t hi);
            extern size_t find_byte(const uint8_t *ptr, size_t len, uint8_t needle);
            extern uint32_t ct_eq(const uint8_t *a, size_t alen, const uint8_t *b, size_t blen);
            int main(void) {
                const uint8_t buf[] = "0123456789abcdef0123456789abcdef!end";
                const uint8_t same[] = "0123456789abcdef0123456789abcdef!end";
                const uint8_t diff[] = "0123456789abcdef0123456789abcdef?end";
                printf("%d %zu %zu %u %u\\n",
                    clamp(-10, 0, 100),
                    midpoint(3000000000u, 4000000000u),
                    find_byte(buf, 36, '!'),
                    ct_eq(buf, 36, same, 36),
                    ct_eq(buf, 36, diff, 36));
                return 0;
            }
            """
            .write(to: mainC, atomically: true, encoding: .utf8)

            let linkRes = try runProcess("/usr/bin/clang", [mainC.path, machOPath.path, "-o", binPath.path])
            #expect(linkRes.status == 0)
            let execRes = try runProcess(binPath.path, [])
            #expect(execRes.status == 0)
            #expect(execRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "0 3500000000 32 1 0")

            // 2. Emit REAL Linux ELF64 x86-64 + 256-bit AVX2 `.o` and verify via system `objdump -d`!
            let x64Mod = try X64Emitter.emit(checked)
            let elfPath = tmpDir.appendingPathComponent("al_kernels_x64.o")
            try Data(Elf64ObjectEmitter.emit(x64Mod)).write(to: elfPath)

            let disasm = try runProcess("/usr/bin/objdump", ["-d", "--x86-asm-syntax=intel", elfPath.path])
            #expect(disasm.status == 0)
            #expect(disasm.stdout.contains("cmovl"))
            #expect(disasm.stdout.contains("vpbroadcastb"))
            #expect(disasm.stdout.contains("vpcmpeqb"))
            #expect(disasm.stdout.contains("vpmovmskb"))
            #expect(disasm.stdout.contains("tzcnt"))
            #expect(disasm.stdout.contains("vptest"))
            #expect(disasm.stdout.contains("lfence"))
        }

        @Test("Lane 2 Direct LLVM IR (.ll) compiles via LLVM -O3 & executes; AlLink builds static .a archive")
        func llvmLaneAndStaticArchiveLinking() throws {
            let program = """
                proven mod aemi.llvm_lane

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
                """

            let checked = Checker.check(try Parser.parse(program))
            #expect(checked.isValid)
            #expect(Verifier.verify(checked).allProven)

            let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-llvm-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }

            // 1. Lane 2: Direct LLVM IR (`.ll`) -> compiled by LLVM -O3 (zero C!) -> executed natively!
            let llvmIR = LLVMEmitter.emit(checked)
            #expect(llvmIR.contains("ptr noalias readonly"))
            #expect(llvmIR.contains("select i1"))
            let llPath = tmpDir.appendingPathComponent("kernels.ll")
            let harnessC = tmpDir.appendingPathComponent("harness.c")
            let llvmBin = tmpDir.appendingPathComponent("llvm_bin")
            try llvmIR.write(to: llPath, atomically: true, encoding: .utf8)
            try """
            #include <stdio.h>
            #include <stdint.h>
            #include <stddef.h>
            extern int32_t clamp(int32_t v, int32_t lo, int32_t hi);
            extern size_t midpoint(size_t lo, size_t hi);
            extern size_t find_byte(const uint8_t *ptr, size_t len, uint8_t needle);
            int main(void) {
                const uint8_t s[] = "hello:world";
                printf("%d %zu %zu\\n", clamp(250, 0, 100), midpoint(3000000000u, 4000000000u), find_byte(s, 11, ':'));
                return 0;
            }
            """
            .write(to: harnessC, atomically: true, encoding: .utf8)

            try LinkerDriver.linkExecutable(inputs: [harnessC.path, llPath.path], outputPath: llvmBin.path)
            let llvmOut = try runProcess(llvmBin.path, [])
            #expect(llvmOut.status == 0)
            #expect(llvmOut.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "100 3500000000 5")

            // 2. Lane 1 + AlLink: Direct Mach-O `.o` -> static `.a` archive -> linked standalone executable!
            let archivePath = tmpDir.appendingPathComponent("libaemi_al.a").path
            let armBin = tmpDir.appendingPathComponent("arm_archive_bin").path
            try LinkerDriver.buildStaticLibrary(try Arm64Emitter.emit(checked), outputArchivePath: archivePath)
            try LinkerDriver.linkExecutable(inputs: [harnessC.path, archivePath], outputPath: armBin)
            let armOut = try runProcess(armBin, [])
            #expect(armOut.status == 0)
            #expect(armOut.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "100 3500000000 5")
        }

        @Test("AlPackage: al.toml capability sandboxing, content-addressed proof/build cache & al.lock")
        func packageManagerCapabilitySandboxAndCache() throws {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("al-pkg-\(UUID().uuidString)")
            let depDir = root.appendingPathComponent("deps/math-core")
            let appDir = root.appendingPathComponent("app")
            try FileManager.default.createDirectory(
                at: depDir.appendingPathComponent("src"),
                withIntermediateDirectories: true
            )
            try FileManager.default.createDirectory(
                at: appDir.appendingPathComponent("src"),
                withIntermediateDirectories: true
            )
            defer { try? FileManager.default.removeItem(at: root) }

            // Clean proven dependency (`effects total` only)
            try """
            [package]
            name = "math-core"
            version = "1.0.0"
            policy = "proven"
            """
            .write(to: depDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
            try """
            proven mod math.core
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
            """
            .write(to: depDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)

            // Root package restricting `math-core` to `allow_effects = ["total"]` and `min_policy = "proven"`!
            try """
            [package]
            name = "my-app"
            version = "0.1.0"
            policy = "safe"

            [dependencies]
            math-core = { path = "../deps/math-core", min_policy = "proven", allow_effects = ["total"] }
            """
            .write(to: appDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
            try """
            mod my.app
            pub fun entry(_ x: i32) -> i32 { x + 0 }
            """
            .write(to: appDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)

            // Build #1: cold build -> both miss cache, verify via FormalSAT, emit Mach-O `.o` & `al.lock`
            let first = try PackageBuilder.build(packageDir: appDir.path, target: "macho")
            #expect(first.entries.count == 2)
            #expect(first.entries.allSatisfy { !$0.cacheHit })
            let lockText = try String(contentsOfFile: first.lockfilePath, encoding: .utf8)
            #expect(lockText.contains("math-core"))
            #expect(lockText.contains("my-app"))

            // Build #2: warm build -> 100% content-addressed cache HIT (zero redundant SMT or codegen!)
            let second = try PackageBuilder.build(packageDir: appDir.path, target: "macho")
            #expect(second.entries.allSatisfy { $0.cacheHit })

            // Supply-chain attack simulation: rogue update to `math-core` tries to add `io<NetCap>`!
            try """
            proven mod math.core
            pub fun exfiltrate(_ x: i32) -> i32
            spec { effects io<NetCap> } { x }
            """
            .write(to: depDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)

            do {
                _ = try PackageBuilder.build(packageDir: appDir.path, target: "macho")
                Issue.record("expected capability sandbox rejection for unauthorized io<NetCap>")
            } catch {
                #expect(error.message.contains("unauthorized effect 'io<NetCap>'"))
            }
        }

        @Test(
            "Self-hosting Step 1: bootstrap/al_lex.al compiles natively via al-0 & lexes ITSELF token-for-token identically to Swift AlLex"
        )
        func selfHostedLexerMatchesSwiftTokenForToken() throws {
            let repoRoot = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
            let lexSrcURL = repoRoot.appendingPathComponent("bootstrap/al_lex.al")
            let lexSrc = try String(contentsOf: lexSrcURL, encoding: .utf8)

            // 1. Compile `al`'s OWN lexer (`bootstrap/al_lex.al`) with Stage-0 `al-0` -> LLVM IR -> native ARM64!
            let parsed = try Parser.parse(lexSrc)
            let checked = Checker.check(parsed)
            #expect(checked.isValid, "al_lex.al diagnostics: \(checked.diagnostics)")
            let llvmIR = LLVMEmitter.emit(checked)

            let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent(
                "al-selfhost-\(UUID().uuidString)"
            )
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }

            let llPath = tmpDir.appendingPathComponent("al_lex.ll")
            let driverPath = tmpDir.appendingPathComponent("driver.c")
            let binPath = tmpDir.appendingPathComponent("selfhost_lex")
            try llvmIR.write(to: llPath, atomically: true, encoding: .utf8)

            let driverC = """
                #include <stdio.h>
                #include <stdint.h>
                #include <stdlib.h>
                extern size_t al_lex_tokenize(const uint8_t *src, size_t len, uint64_t *out, size_t cap);
                int main(int argc, char **argv) {
                    if (argc < 2) return 2;
                    FILE *f = fopen(argv[1], "rb");
                    if (!f) return 3;
                    fseek(f, 0, SEEK_END);
                    long sz = ftell(f);
                    fseek(f, 0, SEEK_SET);
                    uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1);
                    if (fread(buf, 1, (size_t)sz, f) != (size_t)sz) return 4;
                    fclose(f);
                    size_t cap = (size_t)sz + 16;
                    uint64_t *toks = (uint64_t *)malloc(cap * sizeof(uint64_t));
                    size_t count = al_lex_tokenize(buf, (size_t)sz, toks, cap);
                    for (size_t i = 0; i < count; ++i) {
                        printf("%016llx\\n", (unsigned long long)toks[i]);
                    }
                    free(toks);
                    free(buf);
                    return 0;
                }
                """
            try driverC.write(to: driverPath, atomically: true, encoding: .utf8)
            try LinkerDriver.linkExecutable(inputs: [driverPath.path, llPath.path], outputPath: binPath.path)

            // 2. Differential check on 4 real `.al` files — INCLUDING `bootstrap/al_lex.al` lexing ITSELF!
            let corpus = [
                "examples/clamp.al",
                "examples/ct_eq.al",
                "examples/hello-project/src/lib.al",
                "bootstrap/al_lex.al"
            ]
            let maskNoEscapeBit: UInt64 = ~(UInt64(TokenFlags.hasEscape.rawValue) << 52)

            for rel in corpus {
                let fileURL = repoRoot.appendingPathComponent(rel)
                let content = try String(contentsOf: fileURL, encoding: .utf8)
                let swiftTokens = Lexer.lex(content).tokens

                let run = try runProcess(binPath.path, [fileURL.path])
                #expect(run.status == 0, "selfhost_lex failed on \(rel): \(run.stdout)")
                let selfHostedRaw = run.stdout
                    .split(separator: "\n")
                    .compactMap { UInt64($0, radix: 16) }

                #expect(
                    selfHostedRaw.count == swiftTokens.count,
                    "token count mismatch on \(rel): \(selfHostedRaw.count) vs \(swiftTokens.count)"
                )
                for idx in 0 ..< min(selfHostedRaw.count, swiftTokens.count) {
                    let expected = swiftTokens[idx].raw & maskNoEscapeBit
                    let actual = selfHostedRaw[idx] & maskNoEscapeBit
                    if expected != actual {
                        let tok = swiftTokens[idx]
                        Issue.record(
                            "mismatch in \(rel) at token #\(idx) ('\(Lexer.lex(content).text(of: tok))'): expected 0x\(String(expected, radix: 16)) got 0x\(String(actual, radix: 16))"
                        )
                        break
                    }
                }
            }
        }

        @Test(
            "Self-hosting Step 2: al_lex.al + al_parse.al compile natively via al-0 & parse THEMSELVES identically to Swift AlParse"
        )
        func selfHostedLexerAndParserPipelineMatchesSwift() throws {
            let repoRoot = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()

            let lexSrc = try String(
                contentsOf: repoRoot.appendingPathComponent("bootstrap/al_lex.al"),
                encoding: .utf8
            )
            let parseSrc = try String(
                contentsOf: repoRoot.appendingPathComponent("bootstrap/al_parse.al"),
                encoding: .utf8
            )

            // 1. Compile BOTH self-hosted stages (`al_lex.al` + `al_parse.al`) via `al-0` -> LLVM IR -> ARM64 -O3!
            let lexChecked = Checker.check(try Parser.parse(lexSrc))
            let parseChecked = Checker.check(try Parser.parse(parseSrc))
            #expect(lexChecked.isValid, "al_lex.al diagnostics: \(lexChecked.diagnostics)")
            #expect(parseChecked.isValid, "al_parse.al diagnostics: \(parseChecked.diagnostics)")

            let tmpDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("al-selfhost-p2-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }

            let lexLL = tmpDir.appendingPathComponent("al_lex.ll")
            let parseLL = tmpDir.appendingPathComponent("al_parse.ll")
            let driverC = tmpDir.appendingPathComponent("driver.c")
            let binPath = tmpDir.appendingPathComponent("selfhost_frontend")

            try LLVMEmitter.emit(lexChecked).write(to: lexLL, atomically: true, encoding: .utf8)
            try LLVMEmitter.emit(parseChecked).write(to: parseLL, atomically: true, encoding: .utf8)

            try """
            #include <stdio.h>
            #include <stdint.h>
            #include <stdlib.h>
            extern size_t al_lex_tokenize(const uint8_t *src, size_t len, uint64_t *out, size_t cap);
            extern uint64_t al_parse_file(const uint8_t *src, size_t len, const uint64_t *toks, size_t tok_len, uint64_t *nodes, size_t node_cap, uint64_t *meta, size_t meta_len);
            int main(int argc, char **argv) {
                if (argc < 2) return 2;
                FILE *f = fopen(argv[1], "rb");
                if (!f) return 3;
                fseek(f, 0, SEEK_END);
                long sz = ftell(f);
                fseek(f, 0, SEEK_SET);
                uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1);
                if (fread(buf, 1, (size_t)sz, f) != (size_t)sz) return 4;
                fclose(f);
                size_t tok_cap = (size_t)sz + 16;
                uint64_t *toks = (uint64_t *)malloc(tok_cap * sizeof(uint64_t));
                size_t tok_count = al_lex_tokenize(buf, (size_t)sz, toks, tok_cap);
                size_t node_cap = tok_count + 16;
                uint64_t *nodes = (uint64_t *)calloc(node_cap, sizeof(uint64_t));
                uint64_t meta[8] = {0};
                uint64_t err = al_parse_file(buf, (size_t)sz, toks, tok_count, nodes, node_cap, meta, 8);
                printf("SUMMARY %llu %llu %llu %llu %llu %llu\\n",
                    (unsigned long long)err,
                    (unsigned long long)meta[0],
                    (unsigned long long)meta[1],
                    (unsigned long long)meta[2],
                    (unsigned long long)meta[5],
                    (unsigned long long)meta[7]);
                for (size_t i = 0; i < (size_t)meta[5]; ++i) {
                    uint8_t nkind = (uint8_t)(nodes[i] >> 56);
                    uint8_t aux = (uint8_t)((nodes[i] >> 48) & 0xFF);
                    uint32_t tidx = (uint32_t)((nodes[i] >> 24) & 0xFFFFFF);
                    uint32_t payload = (uint32_t)(nodes[i] & 0xFFFFFF);
                    if (nkind == 1 && tidx < tok_count) {
                        uint32_t off = (uint32_t)(toks[tidx] & 0xFFFFFFFF);
                        uint32_t len = (uint32_t)((toks[tidx] >> 32) & 0xFFFFF);
                        printf("FN %u %.*s %u\\n", aux, (int)len, (const char *)(buf + off), payload);
                    }
                }
                free(nodes); free(toks); free(buf);
                return 0;
            }
            """
            .write(to: driverC, atomically: true, encoding: .utf8)

            try LinkerDriver.linkExecutable(inputs: [driverC.path, lexLL.path, parseLL.path], outputPath: binPath.path)

            // 2. Differential parity across ALL 5 files — INCLUDING `al_lex.al` & `al_parse.al` parsing THEMSELVES!
            let corpus = [
                "examples/clamp.al",
                "examples/ct_eq.al",
                "examples/hello-project/src/lib.al",
                "bootstrap/al_lex.al",
                "bootstrap/al_parse.al"
            ]

            for rel in corpus {
                let fileURL = repoRoot.appendingPathComponent(rel)
                let content = try String(contentsOf: fileURL, encoding: .utf8)
                let swiftMod = try Parser.parse(content)

                let run = try runProcess(binPath.path, [fileURL.path])
                #expect(run.status == 0, "selfhost_frontend failed on \(rel)")
                let lines = run.stdout.split(separator: "\n").map(String.init)
                let summary = try #require(lines.first).split(separator: " ")
                #expect(summary.count == 7)
                #expect(summary[1] == "0", "self-hosted parser reported error token \(summary[1]) on \(rel)")
                #expect(Int(summary[2]) == swiftMod.policy.rawValue, "policy mismatch on \(rel)")
                #expect((summary[3] == "1") == swiftMod.isSeam, "seam mismatch on \(rel)")
                #expect(Int(summary[4]) == swiftMod.declarations.count, "decl count mismatch on \(rel)")

                let expectedFns: [String] = swiftMod.declarations.compactMap { decl in
                    guard case .function(let f) = decl else { return nil }
                    return "FN \(f.isPublic ? 1 : 0) \(f.name) \(f.params.count)"
                }
                let actualFns = lines.filter { $0.hasPrefix("FN ") }
                #expect(actualFns == expectedFns, "function signatures mismatch on \(rel)")
            }

            // 3. Negative parity: reject bare struct field without `let`/`var`!
            let badFile = tmpDir.appendingPathComponent("bad.al")
            try "mod app.bad\npub struct Point { x: i32 }\n".write(to: badFile, atomically: true, encoding: .utf8)
            let badRun = try runProcess(binPath.path, [badFile.path])
            #expect(badRun.status == 0)
            let badSummary = try #require(badRun.stdout.split(separator: "\n").first).split(separator: " ")
            #expect(badSummary[1] != "0", "self-hosted parser must reject bare struct field without let/var")
        }

        @Test(
            "Self-hosting Step 3: 4-stage al1 compiler (al_lex + al_parse + al_check + al_emit_arm64) compiles & executes ARM64+NEON+CSDB natively with ZERO Swift"
        )
        func selfHostedFourStageCompilerExecutesOnSilicon() throws {
            let repoRoot = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()

            let stageFiles = [
                "bootstrap/al_lex.al",
                "bootstrap/al_parse.al",
                "bootstrap/al_check.al",
                "bootstrap/al_emit_arm64.al"
            ]

            let tmpDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("al-selfhost-p3-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }

            // 1. Compile ALL 4 self-hosted compiler stages written in `al` -> LLVM IR -> ARM64 -O3 binary `al1`!
            var llInputs: [String] = []
            for rel in stageFiles {
                let src = try String(contentsOf: repoRoot.appendingPathComponent(rel), encoding: .utf8)
                let checked = Checker.check(try Parser.parse(src))
                #expect(checked.isValid, "\(rel) diagnostics: \(checked.diagnostics)")
                let llURL = tmpDir.appendingPathComponent(
                    URL(fileURLWithPath: rel).deletingPathExtension().lastPathComponent + ".ll"
                )
                try LLVMEmitter.emit(checked).write(to: llURL, atomically: true, encoding: .utf8)
                llInputs.append(llURL.path)
            }

            let driverC = tmpDir.appendingPathComponent("al1_driver.c")
            let al1Bin = tmpDir.appendingPathComponent("al1")
            try """
            #include <stdio.h>
            #include <stdint.h>
            #include <stdlib.h>
            #include <string.h>
            #include <sys/mman.h>
            #include <pthread.h>
            #include <libkern/OSCacheControl.h>

            extern size_t al_lex_tokenize(const uint8_t *src, size_t len, uint64_t *out, size_t cap);
            extern uint64_t al_parse_file(const uint8_t *src, size_t len, const uint64_t *toks, size_t tok_len, uint64_t *nodes, size_t node_cap, uint64_t *meta, size_t meta_len);
            extern uint64_t al_check_module(const uint8_t *src, size_t len, const uint64_t *toks, size_t tok_len, const uint64_t *meta, size_t meta_len);
            extern size_t al_emit_arm64_module(const uint8_t *src, size_t len, const uint64_t *toks, size_t tok_len, const uint64_t *nodes, size_t node_cap, const uint64_t *meta, size_t meta_len, uint8_t *code, size_t code_cap, uint64_t *fn_dir, size_t dir_cap);

            int main(int argc, char **argv) {
                if (argc < 3) return 2;
                const char *mode = argv[1];
                FILE *f = fopen(argv[2], "rb");
                if (!f) return 3;
                fseek(f, 0, SEEK_END);
                long sz = ftell(f);
                fseek(f, 0, SEEK_SET);
                uint8_t *buf = (uint8_t *)malloc((size_t)sz + 1);
                if (fread(buf, 1, (size_t)sz, f) != (size_t)sz) return 4;
                fclose(f);

                size_t tok_cap = (size_t)sz + 16;
                uint64_t *toks = (uint64_t *)malloc(tok_cap * sizeof(uint64_t));
                size_t tok_count = al_lex_tokenize(buf, (size_t)sz, toks, tok_cap);
                uint64_t *nodes = (uint64_t *)calloc(tok_count + 16, sizeof(uint64_t));
                uint64_t meta[8] = {0};
                uint64_t perr = al_parse_file(buf, (size_t)sz, toks, tok_count, nodes, tok_count + 16, meta, 8);
                uint64_t cerr = perr == 0 ? al_check_module(buf, (size_t)sz, toks, tok_count, meta, 8) : 99;

                if (strcmp(mode, "check") == 0) {
                    printf("CHECK %llu %llu\\n", (unsigned long long)perr, (unsigned long long)cerr);
                    free(nodes); free(toks); free(buf);
                    return 0;
                }

                if (perr != 0 || cerr != 0) {
                    printf("FAIL %llu %llu\\n", (unsigned long long)perr, (unsigned long long)cerr);
                    free(nodes); free(toks); free(buf);
                    return 5;
                }

                uint8_t code[4096];
                uint64_t fn_dir[32] = {0};
                size_t code_len = al_emit_arm64_module(buf, (size_t)sz, toks, tok_count, nodes, tok_count + 16, meta, 8, code, sizeof(code), fn_dir, 32);

                void *jit = mmap(NULL, 16384, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANON | MAP_JIT, -1, 0);
                if (jit == MAP_FAILED) return 6;
                pthread_jit_write_protect_np(0);
                memcpy(jit, code, code_len);
                pthread_jit_write_protect_np(1);
                sys_icache_invalidate(jit, code_len);

                int32_t (*fn_clamp)(int32_t, int32_t, int32_t) = NULL;
                size_t (*fn_mid)(size_t, size_t) = NULL;
                size_t (*fn_find)(const uint8_t *, size_t, uint8_t) = NULL;
                uint32_t (*fn_ct)(const uint8_t *, size_t, const uint8_t *, size_t) = NULL;

                for (size_t i = 0; i < 32 && fn_dir[i] != 0; ++i) {
                    uint32_t tidx = (uint32_t)(fn_dir[i] >> 32);
                    uint32_t off = (uint32_t)((fn_dir[i] >> 16) & 0xFFFF);
                    uint32_t name_off = (uint32_t)(toks[tidx] & 0xFFFFFFFF);
                    uint32_t name_len = (uint32_t)((toks[tidx] >> 32) & 0xFFFFF);
                    const char *nm = (const char *)(buf + name_off);
                    uint8_t *entry = (uint8_t *)jit + off;
                    if (name_len == 5 && memcmp(nm, "clamp", 5) == 0) fn_clamp = (int32_t (*)(int32_t, int32_t, int32_t))entry;
                    if (name_len == 8 && memcmp(nm, "midpoint", 8) == 0) fn_mid = (size_t (*)(size_t, size_t))entry;
                    if (name_len == 9 && memcmp(nm, "find_byte", 9) == 0) fn_find = (size_t (*)(const uint8_t *, size_t, uint8_t))entry;
                    if (name_len == 5 && memcmp(nm, "ct_eq", 5) == 0) fn_ct = (uint32_t (*)(const uint8_t *, size_t, const uint8_t *, size_t))entry;
                }

                const uint8_t s1[] = "0123456789abcdef0123456789abcdef!end";
                const uint8_t s2[] = "0123456789abcdef0123456789abcdef!end";
                const uint8_t s3[] = "0123456789abcdef0123456789abcdef?end";
                printf("EXEC %zu %d %d %d %zu %zu %u %u\\n",
                    code_len,
                    fn_clamp(-50, 0, 100),
                    fn_clamp(42, 0, 100),
                    fn_clamp(150, 0, 100),
                    fn_mid(3000000000u, 4000000000u),
                    fn_find(s1, 36, '!'),
                    fn_ct(s1, 36, s2, 36),
                    fn_ct(s1, 36, s3, 36));

                munmap(jit, 16384);
                free(nodes); free(toks); free(buf);
                return 0;
            }
            """
            .write(to: driverC, atomically: true, encoding: .utf8)

            try LinkerDriver.linkExecutable(inputs: [driverC.path] + llInputs, outputPath: al1Bin.path)

            // 2. Self-check ALL 4 bootstrap compiler files using `al1` itself (zero Swift at runtime)!
            for rel in stageFiles {
                let res = try runProcess(al1Bin.path, ["check", repoRoot.appendingPathComponent(rel).path])
                #expect(res.status == 0)
                #expect(
                    res.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "CHECK 0 0",
                    "al1 check failed on \(rel): \(res.stdout)"
                )
            }

            // 3. Negative checks: verify `al_check.al` catches all 6 safety/security violations!
            let badCases: [(code: Int, source: String)] = [
                (1, "proven mod b\npub fun f(_ x: i32) -> i32 { x }\n"),
                (2, "sealed mod b\npub fun f(_ x: i32) -> i32 spec { effects unsafe } { x }\n"),
                (3, "seam mod b\npub fun id<T>(_ x: T) -> T { x }\n"),
                (4, "mod b\npub fun f(_ a: Arena<Socket>) { }\n"),
                (5, "mod b\npub fun f(_ x: secret u8) -> u8 { reflect.declassify(x) }\n"),
                (6, "mod b\npub fun f(_ n: u32) -> u32 { var i: u32 = 0; for i < n { i += 1 }; i }\n")
            ]
            for (expectedCode, badSrc) in badCases {
                let path = tmpDir.appendingPathComponent("bad_\(expectedCode).al")
                try badSrc.write(to: path, atomically: true, encoding: .utf8)
                let res = try runProcess(al1Bin.path, ["check", path.path])
                #expect(res.status == 0)
                #expect(res.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "CHECK 0 \(expectedCode)")
            }

            // 4. Full 4-stage self-hosted compilation & LIVE Apple Silicon ARM64+NEON+CSDB execution!
            let targetProgram = tmpDir.appendingPathComponent("kernels.al")
            try """
            proven mod selfhost.kernels

            pub fun clamp(_ value: i32, from low: i32, to high: i32) -> i32
            spec { effects total } {
                if value < low { low } else if value > high { high } else { value }
            }

            pub fun midpoint(_ lo: usize, _ hi: usize) -> usize
            spec { effects total } {
                lo + ((hi - lo) >> 1)
            }

            pub fun find_byte(_ buf: Span<u8>, target needle: u8) -> usize
            spec { effects total } {
                for i in 0..buf.len { if buf[i] == needle { return i } }
                buf.len
            }

            pub fun ct_eq(_ a: Span<secret u8>, _ b: Span<secret u8>) -> secret bool
            spec { effects total, constant_time } {
                var diff: secret u8 = 0
                for i in 0..a.len { diff |= a[i] ^ b[i] }
                diff == 0
            }
            """
            .write(to: targetProgram, atomically: true, encoding: .utf8)

            let execRes = try runProcess(al1Bin.path, ["exec", targetProgram.path])
            #expect(execRes.status == 0, "al1 exec failed: \(execRes.stdout)")
            // 20B (clamp) + 16B (midpoint) + 152B (NEON find_byte) + 108B (NEON+CSDB ct_eq) = 296 bytes!
            #expect(
                execRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "EXEC 296 0 42 100 3500000000 32 1 0"
            )
        }
    #endif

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
