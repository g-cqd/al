internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("In-Process LTO & RT-6 Soundness Hardening (Increment #6)")
struct LLVMLtoAndRT6Tests {
    @Test(
        "InProcessLLVM in-process LTO (LLVMLinkModules2 + internalization) inlines cross-module helpers & strips dead symbols"
    )
    func inProcessLtoLinksInternalizesAndInlinesCrossModule() throws {
        guard InProcessLLVM.isAvailable else { return }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("al-lto-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let helperIR = """
            define hidden i32 @al_cross_mod_mul_add(i32 noundef %a, i32 noundef %b) nounwind willreturn memory(none) {
              %p = mul i32 %a, %b
              %r = add i32 %p, 7
              ret i32 %r
            }
            define i32 @al_unused_dead_fn(i32 %x) nounwind {
              %r = add i32 %x, 999
              ret i32 %r
            }
            """
        let mainIR = """
            declare i32 @al_cross_mod_mul_add(i32 noundef, i32 noundef)
            define i32 @main() nounwind {
              %v = call i32 @al_cross_mod_mul_add(i32 6, i32 7)
              ret i32 %v
            }
            """

        // 1. Direct in-process IR LTO link + internalization + -O3
        let ltoObj = tmp.appendingPathComponent("lto_ir.o").path
        try InProcessLLVM.linkAndCompileModules(
            llvmIRModules: [mainIR, helperIR],
            outputPath: ltoObj,
            exportedSymbols: ["main"],
            optimization: "-O3"
        )
        let disasm = try TestSupport.runProcess("/usr/bin/objdump", ["-d", ltoObj])
        #expect(disasm.status == 0)
        // Cross-module helper was internalized, inlined & folded (`6 * 7 + 7 == 49`), and dead fn stripped!
        #expect(!disasm.stdout.contains("al_cross_mod_mul_add"))
        #expect(!disasm.stdout.contains("al_unused_dead_fn"))

        // 2. Bitcode `.bc` LTO link (`LLVMParseBitcodeInContext2` + `LLVMLinkModules2`) + native execution
        let bc1 = tmp.appendingPathComponent("m1.bc").path
        let bc2 = tmp.appendingPathComponent("m2.bc").path
        let bcObj = tmp.appendingPathComponent("lto_bc.o").path
        try InProcessLLVM.compile(llvmIR: mainIR, outputPath: bc1, optimization: "-O0", emitKind: .bitcode)
        try InProcessLLVM.compile(llvmIR: helperIR, outputPath: bc2, optimization: "-O0", emitKind: .bitcode)
        try InProcessLLVM.linkBitcodeFilesAndCompile(
            bitcodePaths: [bc1, bc2],
            outputPath: bcObj,
            exportedSymbols: ["main"],
            optimization: "-O3"
        )
        let bcDisasm = try TestSupport.runProcess("/usr/bin/objdump", ["-d", bcObj])
        #expect(bcDisasm.status == 0)
        #expect(!bcDisasm.stdout.contains("al_cross_mod_mul_add"))
        #expect(!bcDisasm.stdout.contains("al_unused_dead_fn"))
        #if os(macOS)
            let exe = tmp.appendingPathComponent("lto_exe").path
            try LinkerDriver.linkObjectsDirect(objectPaths: [bcObj], outputPath: exe)
            let run = try TestSupport.runProcess(exe, [])
            #expect(run.status == 49)
        #endif
    }

    @Test(
        "RT-6 soundness fixes: signed @llvm.assume (no ult UB), Simd.store mut enforcement & test-block assume suppression"
    )
    func rt6SoundnessFixes() throws {
        // 1. CRITICAL-1: negative i32/i64 satisfying `requires x < 10` / `requires 10 > x` MUST emit signed `slt`/`sgt`
        //    and return 84 under BOTH -O0 and -O3 (never UB / SIGTRAP)!
        let signedAssumeSrc = """
            proven mod probe.rt6_signed_assume
            private fun checkNeg32(_ x: i32) -> i32
            spec { effects no_alloc, no_recursion
                requires x < 10 } { x < 0 ? 42 : 1 }
            private fun checkNeg64(_ x: i64) -> i32
            spec { effects no_alloc, no_recursion
                requires 10 > x } { x < 0 ? 42 : 1 }
            pub fun entry(_ raw: i32) -> i32
            spec { effects no_alloc, no_recursion
                requires raw >= -100 && raw <= 0 } {
                checkNeg32(raw) +% checkNeg64(raw as i64)
            }
            pub fun main() -> i32 spec { effects no_alloc, no_recursion } { entry(-5) }
            """
        let saChecked = Checker.check(try Parser.parse(signedAssumeSrc))
        #expect(saChecked.isValid)
        #expect(Verifier.verify(saChecked).allProven)
        let saIR = LLVMEmitter.emit(saChecked, platform: .darwinArm64)
        #expect(saIR.contains("icmp slt i32 %x, 10"))
        #expect(saIR.contains("icmp sgt i64 10, %x"))
        #expect(!saIR.contains("icmp ult "))
        #expect(!saIR.contains("icmp ugt "))
        #expect(try LLVMOrcSession.runMain(checked: saChecked) == 84)
        #if os(macOS)
            if InProcessLLVM.isAvailable {
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("al-rt6-\(UUID().uuidString)")
                try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: tmp) }
                let obj = tmp.appendingPathComponent("sa.o").path
                let exe = tmp.appendingPathComponent("sa").path
                try InProcessLLVM.compile(llvmIR: saIR, outputPath: obj, optimization: "-O3")
                try LinkerDriver.linkObjectsDirect(objectPaths: [obj], outputPath: exe)
                let run = try TestSupport.runProcess(exe, [])
                #expect(run.status == 84)
            }
        #endif

        // 2. CRITICAL-2: Simd*.store on non-`mut` immutable Span MUST be rejected by Checker, AND
        //    even on raw IR emission `isPureSimdMethodChain` must NOT stamp `.store` as `memory(argmem: read)`!
        let smuggleSrc = """
            proven mod probe.rt6_smuggle_store
            pub fun smuggleWrite(_ out: Span<u8>) -> u64
            spec { effects no_alloc, no_recursion
                requires out.count == 16 } {
                Simd16<u8>.splat(77).store(out, at: 0)
                0
            }
            """
        let smuggleChecked = Checker.check(try Parser.parse(smuggleSrc))
        #expect(!smuggleChecked.isValid)
        #expect(smuggleChecked.diagnostics.contains { $0.message.contains("Simd.store()") })

        // 3. HIGH-3: unverified `test` block calling `private fun` with `requires` MUST NOT emit `@llvm.assume` UB,
        //    and `__al_test_*` wrappers MUST NOT be stamped `willreturn memory(none)`!
        let testAssumeSrc = """
            proven mod probe.rt6_test_assume
            private fun mustBePos(_ x: u64) -> u64
            spec { effects no_alloc, no_recursion
                requires x > 0 } { x == 0 ? 42 : 1 }
            pub fun okCaller() -> u64 spec { effects no_alloc, no_recursion } { mustBePos(5) }
            test "bypass_private_assume" {
                let r: u64 = mustBePos(0)
                r == 42
            }
            """
        let taChecked = Checker.check(try Parser.parse(testAssumeSrc))
        #expect(taChecked.isValid)
        let taIR = LLVMEmitter.emit(taChecked, platform: .darwinArm64)
        #expect(!taIR.contains("@llvm.assume("))
        let testFnLine = try #require(taIR.split(separator: "\n").first { $0.contains("@__al_test_0(") })
        #expect(!testFnLine.contains("willreturn") && !testFnLine.contains("memory("))
        let outcomes = try AlTestRunner.runTests(taChecked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test("RT-7 soundness fixes: immutable Span alias/ternary/struct write rejection & suiteDecl assume suppression")
    func rt7SoundnessFixes() throws {
        // 1. CRITICAL-1a: `var alias: Span<u8> = out` scalar write + SIMD store + mut-borrow laundering rejected!
        let aliasScalar = """
            proven mod probe.rt7_alias_scalar
            pub fun smuggleScalar(_ out: Span<u8>) -> u64
            spec { effects no_alloc, no_recursion
                requires out.count == 16 } {
                var alias: Span<u8> = out
                if alias.count >= 16 { alias[0] = 77 }
                0
            }
            """
        #expect(!Checker.check(try Parser.parse(aliasScalar)).isValid)

        let aliasSimd = """
            proven mod probe.rt7_alias_simd
            pub fun smuggleSimd(_ out: Span<u8>) -> u64
            spec { effects no_alloc, no_recursion
                requires out.count == 16 } {
                var alias: Span<u8> = out
                if alias.count >= 16 { Simd16<u8>.splat(77).store(&alias, at: 0) }
                0
            }
            """
        #expect(!Checker.check(try Parser.parse(aliasSimd)).isValid)

        // 2. CRITICAL-1b: non-lvalue ternary `inout (c ? out : out)` rejected!
        let ternaryMut = """
            proven mod probe.rt7_ternary_mut
            pub fun smuggleTernary(_ out: Span<u8>, _ c: bool) -> u64
            spec { effects no_alloc, no_recursion
                requires out.count == 16 } {
                Simd16<u8>.splat(77).store(inout (c ? out : out), at: 0)
                0
            }
            """
        #expect(!Checker.check(try Parser.parse(ternaryMut)).isValid)

        // 3. CRITICAL-1c: struct-field laundering `var b = Box(s: out); b.s[0] = 77` rejected,
        //    while read-only cursor advancing `var cur: Span<u8> = out; cur = cur[1..]` stays VALID!
        let structLaunder = """
            proven mod probe.rt7_struct_launder
            local struct Box { pub var s: Span<u8> }
            pub fun smuggleStruct(_ out: Span<u8>) -> u64
            spec { effects no_alloc, no_recursion
                requires out.count == 16 } {
                var b = Box(s: out)
                if b.s.count >= 16 { b.s[0] = 77 }
                0
            }
            """
        #expect(!Checker.check(try Parser.parse(structLaunder)).isValid)

        let readOnlyCursor = """
            proven mod probe.rt7_ro_cursor
            pub fun sumBytes(_ inp: Span<u8>) -> u64
            spec { effects no_alloc, no_recursion
                requires inp.count >= 2 } {
                var cur: Span<u8> = inp
                let a: u64 = cur[0] as u64
                cur = cur[1..cur.count]
                a +% (cur[0] as u64)
            }
            """
        #expect(Checker.check(try Parser.parse(readOnlyCursor)).isValid)

        // 4. HIGH-2: `suite "s" { test "t" { ... } }` MUST suppress `@llvm.assume` on `private fun`!
        let suiteSrc = """
            proven mod probe.rt7_suite_assume
            private fun mustBePos(_ x: u64) -> u64
            spec { effects no_alloc, no_recursion
                requires x > 0 } { x == 0 ? 42 : 1 }
            pub fun okCaller() -> u64 spec { effects no_alloc, no_recursion } { mustBePos(5) }
            suite "s" {
                test "t" { let r: u64 = mustBePos(0)
                    r == 42 }
            }
            """
        let suChecked = Checker.check(try Parser.parse(suiteSrc))
        #expect(suChecked.isValid)
        let suIR = LLVMEmitter.emit(suChecked, platform: .darwinArm64)
        #expect(!suIR.contains("@llvm.assume("))
        let suOutcomes = try AlTestRunner.runTests(suChecked)
        #expect(suOutcomes.count == 1 && suOutcomes[0].passed)
    }

    @Test(
        "RT-8 soundness fixes: loop back-edge readOnlySpans fixpoint, field reassignment & mut-param escape rejection"
    )
    func rt8SoundnessFixes() throws {
        // 1. CRITICAL-1a: single-hop loop back-edge `alias[0] = 77; alias = out` rejected!
        let loopBackedge = """
            proven mod probe.rt8_loop
            pub fun smuggleLoopBackedge(_ out: Span<u8>) -> u64
            spec { effects no_alloc, no_recursion
                requires out.count == 16 } {
                var alias: Span<u8> = Span<u8>(stack: 16)
                for i in 0..2 {
                    if alias.count >= 16 { alias[0] = 77 }
                    alias = out
                }
                0
            }
            """
        #expect(!Checker.check(try Parser.parse(loopBackedge)).isValid)

        // 2. CRITICAL-1b: multi-hop chained back-edge `a[0] = 77; a = b; b = out` rejected!
        let chainedBackedge = """
            proven mod probe.rt8_chain_loop
            pub fun smuggleChain(_ out: Span<u8>) -> u64
            spec { effects no_alloc, no_recursion
                requires out.count == 16 } {
                var a: Span<u8> = Span<u8>(stack: 16)
                var b: Span<u8> = Span<u8>(stack: 16)
                for i in 0..3 {
                    if a.count >= 16 { a[0] = 77 }
                    a = b
                    b = out
                }
                0
            }
            """
        #expect(!Checker.check(try Parser.parse(chainedBackedge)).isValid)

        // 3. HIGH-2: struct field reassignment `b.s = out; b.s[0] = 77` rejected!
        let fieldReassign = """
            mod probe.rt8_fld
            pub local struct Box { pub var s: Span<u8> }
            pub fun smuggleField(_ out: Span<u8>) -> u64 {
                var fresh: Span<u8> = Span<u8>(stack: 16)
                var b: Box = Box(s: fresh)
                b.s = out
                if b.s.count >= 16 { b.s[0] = 77 }
                0
            }
            """
        #expect(!Checker.check(try Parser.parse(fieldReassign)).isValid)

        // 4. Cross-function `mut self` field smuggling rejected!
        let crossFnSmuggle = """
            mod probe.rt8_mut_param
            pub struct Holder {
                pub var s: Span<u8>
                pub mutating fun stash(_ out: Span<u8>) { self.s = out }
            }
            """
        #expect(!Checker.check(try Parser.parse(crossFnSmuggle)).isValid)
    }

    @Test("RT-9 soundness fixes: mut self receiver readOnlySpans check & transitive trapping-callee impurity")
    func rt9SoundnessFixes() throws {
        // 1. CRITICAL-1: calling `mut self` method `b.writeZero()` on `var b = Box(s: out)` (direct or chained) rejected!
        let mutSelfSmuggle = """
            mod probe.rt9_ms
            pub local struct Box {
                pub var s: Span<u8>
                pub mutating fun writeZero() {
                    if self.s.count >= 16 { self.s[0] = 77 }
                }
            }
            pub fun smuggleMutSelf(_ out: Span<u8>) -> u64
            spec { effects no_alloc, no_recursion } {
                var b: Box = Box(s: out)
                b.writeZero()
                0
            }
            """
        #expect(!Checker.check(try Parser.parse(mutSelfSmuggle)).isValid)

        // 2. CRITICAL-2: caller of a runtime-checked (trapping) callee MUST NOT receive `willreturn` or `memory(...)`!
        let trappingCalleeSrc = """
            safe mod probe.rt9_trap_callee
            pub local struct Box {
                pub var s: Span<u8>
                pub mutating fun writeZero() {
                    if self.s.count >= 16 { self.s[0] = 77 }
                }
            }
            pub fun callerOfTrappingCallee(out: inout Span<u8>) -> u64
            spec { effects no_alloc, no_recursion } {
                var b: Box = Box(s: out)
                b.writeZero()
                0
            }
            """
        let tcChecked = Checker.check(try Parser.parse(trappingCalleeSrc))
        #expect(tcChecked.isValid)
        let tcIR = LLVMEmitter.emit(tcChecked, platform: .darwinArm64)
        let callerLine = try #require(tcIR.split(separator: "\n").first { $0.contains("@callerOfTrappingCallee(") })
        #expect(!callerLine.contains("willreturn") && !callerLine.contains("memory("))
    }
}
