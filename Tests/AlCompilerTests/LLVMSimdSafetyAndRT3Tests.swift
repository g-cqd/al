import AlCheck
import AlEmitC
import AlEmitLLVM
import AlLink
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("SIMD Bounds, Dynamic Lane Rotate, tbl Validation & C11 Single-Eval Bits (RT-3)")
struct LLVMSimdSafetyAndRT3Tests {
    @Test("SIMD load/store bounds (exact vector width + fail-closed slice), dynamic rotate_lanes, tbl check & C11 Bits")
    func simdLoadStoreBoundsAndRt3Fixes() throws {
        let badSimdLoad = """
            proven mod probe.simd_oob_load
            pub fun badLoad(_ buf: Span<u8>) -> u32 spec { effects no_alloc, no_recursion
                requires buf.count >= 4 } {
                Simd4<u32>.load(buf, at: 0).lane(0)
            }
            """
        let badSimdChecked = Checker.check(try Parser.parse(badSimdLoad))
        #expect(badSimdChecked.isValid)
        let badSimdReport = Verifier.verify(badSimdChecked)
        #expect(!badSimdReport.allProven)

        let draftSimdLoad = """
            draft mod probe.simd_draft_guard
            pub fun loadAt(_ buf: Span<u8>, _ off: usize) -> u32 {
                Simd4<u32>.load(buf, at: off).lane(0)
            }
            """
        let draftSimdIR = LLVMEmitter.emit(Checker.check(try Parser.parse(draftSimdLoad)))
        #expect(draftSimdIR.contains("icmp uge i64 %buf.count, 16"))
        #expect(draftSimdIR.contains("call void @llvm.trap()"))

        // RT-3 HIGH-2 (dynamic rotate_lanes), HIGH-3 (tbl type check), MEDIUM-4 (C11 single-eval Bits helpers):
        let badTbl = """
            mod probe.rt3_tbl
            pub fun bad() -> Simd16<u8> {
                let tab: Simd16<u8> = Simd16<u8>.splat(7)
                tab.tbl(42)
            }
            """
        let badTblChecked = Checker.check(try Parser.parse(badTbl))
        #expect(!badTblChecked.isValid)
        #expect(badTblChecked.diagnostics.contains { $0.message.contains("requires 1 'Simd16<u8>' argument") })

        let dynRotSrc = """
            proven mod probe.rt3_dynrot
            pub fun rotDyn(_ shift: u32) -> u32 spec { effects no_alloc, no_recursion } {
                var buf = Span<u32>(capacity: 4)
                buf[0] = 10
                buf[1] = 20
                buf[2] = 30
                buf[3] = 40
                Simd4<u32>.load(buf, at: 0).rotate_lanes(shift).lane(0)
            }
            pub fun main() -> i32 spec { effects no_alloc, no_recursion } {
                (rotDyn(0) == 10 && rotDyn(1) == 20 && rotDyn(2) == 30 && rotDyn(3) == 40 && rotDyn(5) == 20) ? 0 : 1
            }
            """
        let dynRotChecked = Checker.check(try Parser.parse(dynRotSrc))
        #expect(dynRotChecked.isValid, "unexpected errors: \(dynRotChecked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: dynRotChecked) == 0)

        let cBitsSrc = """
            mod probe.rt3_cbits
            pub fun f(_ x: u32) -> u32 { Bits.trailingZeros32(x) +% Bits.rotateLeft32(x, 7) }
            """
        let cOut = CEmitter.emit(Checker.check(try Parser.parse(cBitsSrc)))
        #expect(cOut.contains("al_ctz32((uint32_t)(x))"))
        #expect(cOut.contains("al_rotl32((uint32_t)(x), (uint32_t)(7))"))

        // b2d72d2 follow-up: slice/non-ident SIMD load fail-closed + wide Simd4<u64> (32-byte) bounds!
        let sliceOob = """
            proven mod probe.simd_slice_oob
            pub fun badSlice(_ big: Span<u8>) -> u32 spec { effects no_alloc, no_recursion
                requires big.count >= 64 } {
                Simd4<u32>.load(big[0..4], at: 0).lane(0)
            }
            """
        let sliceReport = Verifier.verify(Checker.check(try Parser.parse(sliceOob)))
        #expect(!sliceReport.allProven)

        let wideSimdOob = """
            proven mod probe.simd_wide_oob
            pub fun badWide(_ buf: Span<u8>) -> u64 spec { effects no_alloc, no_recursion
                requires buf.count >= 16 } {
                Simd4<u64>.load(buf, at: 0).lane(0)
            }
            """
        let wideReport = Verifier.verify(Checker.check(try Parser.parse(wideSimdOob)))
        #expect(!wideReport.allProven)
    }

    @Test("RT-4 fixes: checked SIMD slice bounds, ternary Simd4<u64> width, secret SIMD index & KvStore.store")
    func rt4SimdSafetyFixes() throws {
        // CRITICAL-1: unchecked .slice in SIMD load (OOB slice & underflowing lo > hi slice)
        let sliceOob = """
            proven mod probe.rt4_slice
            pub fun oobSlice(_ tiny: Span<u8>) -> u32 spec { effects no_alloc, no_recursion
                requires tiny.count == 4 } {
                Simd4<u32>.load(tiny[0..1000], at: 0).lane(0)
            }
            pub fun underflowSlice(_ tiny: Span<u8>, _ lo: usize, _ hi: usize) -> u32
            spec { effects no_alloc, no_recursion
                requires tiny.count == 4 && lo == 5 && hi == 2 } {
                Simd4<u32>.load(tiny[lo..hi], at: 0).lane(0)
            }
            """
        let sliceRep = Verifier.verify(Checker.check(try Parser.parse(sliceOob)))
        #expect(!sliceRep.allProven)
        #expect(sliceRep.receipts.allSatisfy { $0.status != .proven })

        // CRITICAL-2: 32-byte Simd4<u64> via ternary into 16-byte StackBuf MUST fail verification!
        let smash32 = """
            proven mod probe.rt4_smash32
            pub fun smash32() -> u64 spec { effects no_alloc, no_recursion } {
                var buf16: Span<u8> = Span<u8>(stack: 16)
                let v: Simd4<u64> = Simd4<u64>.splat(0x4141_4141_4141_4141)
                (true ? v : v).store(&buf16, at: 0)
                0
            }
            """
        #expect(!Verifier.verify(Checker.check(try Parser.parse(smash32))).allProven)

        // CRITICAL-3: secret index in Simd*.load or Simd*.store rejected by Checker!
        let secretIdxLoad = """
            proven mod probe.rt4_sec_load
            pub fun leak(_ buf: Span<u8>, _ secIdx: secret usize) -> u32
            spec { effects constant_time, no_alloc, no_recursion
                requires buf.count >= 4096 && secIdx <= 4000 } {
                Simd4<u32>.load(buf, at: secIdx).lane(0)
            }
            """
        #expect(!Checker.check(try Parser.parse(secretIdxLoad)).isValid)

        let secretIdxStore = """
            proven mod probe.rt4_sec_store
            pub fun leakSt(buf: inout Span<u8>, _ secIdx: secret usize)
            spec { effects constant_time, no_alloc, no_recursion
                requires buf.count >= 4096 && secIdx <= 4000 } {
                let v: Simd4<u32> = Simd4<u32>.splat(1)
                v.store(&buf, at: secIdx)
            }
            """
        #expect(!Checker.check(try Parser.parse(secretIdxStore)).isValid)

        // HIGH-4: valid struct static method `KvStore.store(10, 20)` is NOT hijacked as SIMD store!
        let kvSrc = """
            proven mod probe.rt4_kv
            pub struct KvStore {
                pub static fun store(_ key: u64, _ val: u64) -> u64
                spec { effects no_alloc, no_recursion
                    ensures result == key +% val } { key +% val }
            }
            pub fun useKv() -> u64 spec { effects no_alloc, no_recursion
                ensures result == 30 } {
                KvStore.store(10, 20)
            }
            """
        let kvChecked = Checker.check(try Parser.parse(kvSrc))
        #expect(kvChecked.isValid)
        #expect(Verifier.verify(kvChecked).allProven)
    }

    @Test("Hardware ARMv8 SHA-256 SIMD intrinsics & SHA256.hashSimd (ARM64 + portable x86-64, CT-audited & bit-exact)")
    func sha256HardwareSimdAndPortableParity() throws {
        // 1. Checker rejects invalid bswap / sha256* arguments and wrong vector types
        let badCrypto = """
            mod probe.bad_sha_simd
            pub fun f() -> u32 {
                let b: Simd16<u8> = Simd16<u8>.splat(1)
                let _x = b.bswap()
                let v: Simd4<u32> = Simd4<u32>.splat(1)
                let _y = v.sha256su0(42)
                let _z = v.sha256h(v)
                0
            }
            """
        let badChecked = Checker.check(try Parser.parse(badCrypto))
        #expect(!badChecked.isValid)
        #expect(badChecked.diagnostics.count >= 3)

        // 2. std/crypto/sha256.al emits ARM64 crypto intrinsics AND Linux portable helpers, both CT-clean!
        let shaURL = TestSupport.repoRoot.appendingPathComponent("std/crypto/sha256.al")
        let shaSrc = try String(contentsOf: shaURL, encoding: .utf8)
        let shaMod = ModuleLoader.resolve(try Parser.parse(shaSrc), filePath: shaURL.path)
        let shaChecked = Checker.check(shaMod)
        #expect(shaChecked.isValid)

        let armIR = LLVMEmitter.emit(shaChecked, platform: .darwinArm64)
        #expect(armIR.contains("@llvm.bswap.v4i32"))
        #expect(armIR.contains("@llvm.aarch64.crypto.sha256h("))
        #expect(armIR.contains("@llvm.aarch64.crypto.sha256h2("))
        #expect(armIR.contains("@llvm.aarch64.crypto.sha256su0("))
        #expect(armIR.contains("@llvm.aarch64.crypto.sha256su1("))
        #expect(ConstantTimeIRAuditor.audit(checked: shaChecked, platform: .darwinArm64).isEmpty)

        let linuxIR = LLVMEmitter.emit(shaChecked, platform: .linuxX86_64)
        #expect(linuxIR.contains("define internal <4 x i32> @__al_sha256h("))
        #expect(linuxIR.contains("define internal <4 x i32> @__al_sha256h2("))
        #expect(linuxIR.contains("define internal <4 x i32> @__al_sha256su0("))
        #expect(linuxIR.contains("define internal <4 x i32> @__al_sha256su1("))
        #expect(ConstantTimeIRAuditor.audit(checked: shaChecked, platform: .linuxX86_64).isEmpty)

        // 3. Execute SHA256.hashSimd via LLVM ORC JIT and verify bit-exact NIST vectors vs SHA256.hash!
        let runSrc = """
            mod probe.sha_simd_exec
            use al.std.crypto.sha256
            pub fun main() -> i32 {
                var d1 = Span<u8>(capacity: 32)
                var d2 = Span<u8>(capacity: 32)
                let abc: Span<u8> = "abc"
                SHA256.hash(abc, len: 3, &d1)
                SHA256.hashSimd(abc, len: 3, &d2)
                for i in 0..32 { if d1[i] != d2[i] { return 1 } }
                if d2[0] != 0xba || d2[31] != 0xad { return 2 }

                var m = Span<u8>(capacity: 256)
                for i in 0..256 { m[i] = ((i * 53 + 11) & 0xFF) as u8 }
                SHA256.hash(m, len: 256, &d1)
                SHA256.hashSimd(m, len: 256, &d2)
                for i in 0..32 { if d1[i] != d2[i] { return 3 } }
                0
            }
            """
        let runMod = ModuleLoader.resolve(try Parser.parse(runSrc), filePath: shaURL.path)
        let runChecked = Checker.check(runMod)
        #expect(runChecked.isValid)
        #expect(try LLVMOrcSession.runMain(checked: runChecked) == 0)
    }

    @Test("RT-30: Simd2<u64>.xar masks shift >= 64 (no ARM64 imm6 isel crash) and gates crypto intrinsics by target")
    func simdXarShiftRangeAndCrossTarget() throws {
        let src = """
            mod probe.xar_rt30
            pub fun main() -> i32 {
                let a: Simd2<u64> = Simd2<u64>.splat(0x0123_4567_89AB_CDEF)
                let b: Simd2<u64> = Simd2<u64>.splat(0x0000_0000_0000_000F)
                let x0: Simd2<u64> = a.xar(b, 0)
                let x64: Simd2<u64> = a.xar(b, 64)
                let x1: Simd2<u64> = a.xar(b, 1)
                let x65: Simd2<u64> = a.xar(b, 65)
                let x63: Simd2<u64> = a.xar(b, 63)
                let d: u64 = 65
                let xd: Simd2<u64> = a.xar(b, d)
                let e3: Simd2<u64> = a.eor3(b, x0)
                if x0.lane(0) != 0x0123_4567_89AB_CDE0 { return 1 }
                if x64.lane(0) != x0.lane(0) { return 2 }
                if x1.lane(0) != 0x0091_A2B3_C4D5_E6F0 { return 3 }
                if x65.lane(0) != x1.lane(0) || xd.lane(0) != x1.lane(0) { return 4 }
                if x63.lane(0) != 0x0246_8ACF_1357_9BC0 { return 5 }
                e3.lane(0) == 0 ? 0 : 6
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected diagnostics: \(checked.diagnostics)")
        let x64IR = LLVMEmitter.emit(checked, platform: .linuxX86_64)
        #expect(!x64IR.contains("llvm.aarch64.crypto."))
        #expect(x64IR.contains("@llvm.fshr.v2i64"))
        let armIR = LLVMEmitter.emit(checked, platform: .darwinArm64)
        #expect(!armIR.contains("i64 64)") && !armIR.contains("i64 65)"))
        if InProcessLLVM.isAvailable {
            #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
        }
    }

    @Test("Phase 10A: small const-loop inlinehint, non-pub struct internal+alwaysinline, @inline & likely/unlikely")
    func phase10AInliningLinkageAndBranchHints() throws {
        let src = """
            safe mod test.phase10a
            struct InnerState {
                let a: u64
                let b: u64
                init(x: u64) {
                    let lo: u64 = x & 0xFFFF
                    let hi: u64 = x >> 16
                    Self(a: lo, b: hi)
                }
            }
            private fun smallConstLoop(_ x: u64) -> u64 {
                var acc: u64 = x
                for i in 0..4 {
                    acc = acc ^ (acc >> ((i +% 1) as u64))
                }
                acc
            }
            @inline(always)
            pub fun forcedInline(_ x: u64) -> u64 { x +% 1 }
            @inline(never)
            pub fun forcedNoInline(_ x: u64) -> u64 { x +% 2 }
            pub fun guarded(_ n: u64) -> u64 {
                if unlikely(n >= 25_000) {
                    return 0x7FFF_FFFF
                }
                if likely(n > 0) {
                    let st: InnerState = InnerState(x: n)
                    return smallConstLoop(st.a +% st.b)
                }
                forcedInline(forcedNoInline(n))
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        let report = Verifier.verify(checked)
        #expect(report.allProven, "receipts: \(report.receipts)")
        let ir = LLVMEmitter.emit(checked, platform: .darwinArm64)
        #expect(ir.contains("define internal %struct.InnerState @InnerState__init("))
        #expect(ir.contains("@InnerState__init(i64 noundef %x) local_unnamed_addr nounwind alwaysinline"))
        #expect(
            ir.contains("define internal i64 @smallConstLoop(i64 noundef %x) local_unnamed_addr nounwind inlinehint")
        )
        #expect(ir.contains("define i64 @forcedInline(i64 noundef %x) local_unnamed_addr nounwind alwaysinline"))
        #expect(ir.contains("define i64 @forcedNoInline(i64 noundef %x) local_unnamed_addr nounwind noinline"))
        #expect(ir.contains("!prof !10"))
        #expect(ir.contains("!10 = !{!\"branch_weights\", i32 1, i32 2000}"))
        #expect(ir.contains("!prof !9"))
        #expect(ir.contains("!9 = !{!\"branch_weights\", i32 2000, i32 1}"))
    }

    @Test("Phase 10B: --target wasm32 emits native wasm32 datalayout and i32 usize / Span.count")
    func phase10BWasm32NativeUsize32() throws {
        let src = """
            safe mod test.wasm32_native
            pub fun sumBoard(_ grid: Span<u8>) -> u32
            spec { requires grid.count >= 81 } {
                var acc: u32 = 0
                for pos in 0..81 {
                    acc = acc +% (grid[pos] as u32)
                }
                acc
            }
            pub fun sliceLen(_ buf: Span<u8>, lo: usize, hi: usize) -> usize
            spec { requires lo <= hi && hi <= buf.count } {
                let sub: Span<u8> = buf[lo..hi]
                sub.count
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        let report = Verifier.verify(checked)
        #expect(report.allProven, "receipts: \(report.receipts)")
        let ir = LLVMEmitter.emit(checked, platform: .wasm32)
        #expect(ir.contains("target triple = \"wasm32-unknown-unknown\""))
        #expect(
            ir.contains("target datalayout = \"e-m:e-p:32:32-p10:8:8-p20:8:8-i64:64-i128:128-n32:64-S128-ni:1:10:20\"")
        )
        #expect(ir.contains("define noundef i32 @sumBoard(ptr nocapture readonly %grid.ptr, i32 noundef %grid.count)"))
        #expect(
            ir.contains(
                "define noundef i32 @sliceLen(ptr nocapture readonly %buf.ptr, i32 noundef %buf.count, i32 noundef %lo, i32 noundef %hi)"
            )
        )
        #expect(!ir.contains("alloca i64"))
        #expect(!ir.contains("icmp ult i64"))
    }
}
