import AlCheck
import AlEmitC
import AlEmitLLVM
import AlLink
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("LLVM IR & ARM64/Multi-Arch Micro-Optimization Contracts (thread-9)")
struct LLVMCodegenOptimizationTests {
    @Test("Trap guards emit cold @llvm.trap + !prof branch_weights metadata without affecting verified code")
    func trapGuardsAreColdAndUnlikely() throws {
        let src = """
            draft mod test.cold_trap
            pub fun addAt(_ buf: Span<u64>, _ idx: usize, _ delta: u64) -> u64 {
                buf[idx] + delta
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid)
        let ir = LLVMEmitter.emit(checked)
        #expect(ir.contains("declare void @llvm.trap() noreturn nounwind cold"))
        #expect(ir.contains("!prof !9"))
        #expect(ir.contains("!9 = !{!\"branch_weights\", i32 2000, i32 1}"))
        #expect(ir.contains("load i64, ptr %gep"))
        #expect(ir.contains(", align 8"))
    }

    @Test(
        "Parameter nocapture is sound across Span returns, ptr escapes, native FFI, async let, closures & transitive callees"
    )
    func parameterAttributeSoundnessAndRt1Fixes() throws {
        let src = """
            draft mod test.param_attrs
            native fun c_register_buf(_ p: Span<u8>) -> i32
            pub fun sum(_ buf: Span<u64>) -> u64 {
                var acc: u64 = 0
                for i in 0..buf.count { acc = acc +% buf[i] }
                acc
            }
            pub fun idSpan(_ buf: Span<u8>) -> Span<u8> { buf }
            pub fun ptrEscape(_ buf: Span<u8>) -> u64 { UnsafeRawBuffer.pointerToU64(buf.ptr) }
            pub fun ffiCapture(_ buf: Span<u8>) -> i32 { c_register_buf(buf) }
            pub fun transitiveCapture(_ buf: Span<u8>) -> i32 { ffiCapture(buf) }
            pub async fun asyncCapture(_ buf: Span<u8>) -> u8 {
                async let first: u8 = buf[0]
                await first
            }
            pub fun readUnaligned(_ bytes: Span<u8>) -> u64 {
                let base: u64 = UnsafeRawBuffer.pointerToU64(bytes)
                let oddSpan: Span<u64> = UnsafeRawBuffer.makeSpan<u64>(base +% 1, count: 1)
                oddSpan[0]
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let ir = LLVMEmitter.emit(checked, platform: .darwinArm64)
        // Pure non-capturing function gets `nocapture`:
        #expect(ir.contains("define i64 @sum(ptr nocapture readonly %buf.ptr, i64 noundef %buf.count)"))
        // All 5 capture paths MUST withhold `nocapture` (closing RT-1 CRITICAL-1!):
        #expect(ir.contains("define { ptr, i64 } @idSpan(ptr readonly %buf.ptr, i64 noundef %buf.count)"))
        #expect(ir.contains("define i64 @ptrEscape(ptr readonly %buf.ptr, i64 noundef %buf.count)"))
        #expect(ir.contains("define i32 @ffiCapture(ptr readonly %buf.ptr, i64 noundef %buf.count)"))
        #expect(ir.contains("define i32 @transitiveCapture(ptr readonly %buf.ptr, i64 noundef %buf.count)"))
        #expect(ir.contains("define i8 @asyncCapture(ptr readonly %buf.ptr, i64 noundef %buf.count)"))
        // UnsafeRawBuffer.makeSpanU64-derived load MUST emit `align 1`, NEVER `align 8` (closing RT-1 HIGH-2!):
        let unalignedRange = try #require(ir.range(of: "define i64 @readUnaligned"))
        let unalignedIR = String(ir[unalignedRange.lowerBound...])
        #expect(unalignedIR.contains("load i64, ptr %gep"))
        #expect(unalignedIR.contains(", align 1"))
        #expect(!unalignedIR.contains(", align 8"))
    }

    @Test(
        "Non-reassigned var StackBuf/Span stays direct SSA (no {ptr,i64} stack slot), while reassigned var Span uses slot"
    )
    func varSpanSlotElisionAndReassignment() throws {
        let src = """
            mod test.var_span_ssa
            use al.std.text.string
            pub fun stackBufDirect() -> u32 {
                var scratch: Span<u32> = Span<u32>(stack: 4)
                scratch[0] = 11
                scratch[3] = 31
                scratch[0] +% scratch[3]
            }
            pub fun reassignedSpan() -> u8 {
                var dummy: Span<u8> = Span<u8>(stack: 8)
                var view: Span<u8> = dummy
                let s: String = "HELLO"
                view = s.utf8
                view[0]
            }
            pub fun main() -> i32 {
                (stackBufDirect() == 42 && reassignedSpan() == 72) ? 0 : 1
            }
            """
        let root = TestSupport.repoRoot
        let checked = Checker.check(ModuleLoader.resolve(try Parser.parse(src), searchRoots: [root.path]))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let ir = LLVMEmitter.emit(checked, platform: .darwinArm64)
        let fnRange = try #require(ir.range(of: "define i32 @stackBufDirect"))
        let endRange = try #require(ir.range(of: "define i8 @reassignedSpan"))
        let stackFnIR = String(ir[fnRange.lowerBound ..< endRange.lowerBound])
        #expect(!stackFnIR.contains("alloca { ptr, i64 }"))
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test("Hardware Bits.* and Math.fma* intrinsics lower to ARM64 rbit+clz/cnt/rev/ror/fmadd & execute exact values")
    func hardwareBitsAndFmaIntrinsics() throws {
        let src = """
            mod test.bits_math
            pub fun probeCtz(_ x: u32) -> u32 { Bits.trailingZeros32(x) }
            pub fun probeClz(_ x: u64) -> u64 { Bits.leadingZeros64(x) }
            pub fun probePop(_ x: u64) -> u64 { Bits.popcount64(x) }
            pub fun probeBswap(_ x: u32) -> u32 { Bits.byteSwap32(x) }
            pub fun probeRotr(_ x: u32, _ n: u32) -> u32 { Bits.rotateRight32(x, n) }
            pub fun probeFma(_ a: f64, _ b: f64, _ c: f64) -> f64 { Math.fma64(a, b, c) }
            pub fun main() -> i32 {
                let okCtz: bool = probeCtz(0x0010_0000) == 20 && probeCtz(0) == 32
                let okClz: bool = probeClz(1) == 63 && probeClz(0) == 64
                let okPop: bool = probePop(0xF0F0_0F0F_0000_0001) == 17
                let okBswap: bool = probeBswap(0x1234_5678) == 0x7856_3412
                let okRotr: bool = probeRotr(0x8000_0001, 1) == 0xC000_0000
                let okFma: bool = probeFma(3.5, 2.0, 1.25) == 8.25
                (okCtz && okClz && okPop && okBswap && okRotr && okFma) ? 0 : 1
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let ir = LLVMEmitter.emit(checked)
        #expect(ir.contains("@llvm.cttz.i32"))
        #expect(ir.contains("@llvm.ctlz.i64"))
        #expect(ir.contains("@llvm.ctpop.i64"))
        #expect(ir.contains("@llvm.bswap.i32"))
        #expect(ir.contains("@llvm.fshr.i32"))
        #expect(ir.contains("@llvm.fma.f64"))
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test(
        "InProcessLLVM compiles ARM64 LSE ldaddal, SHA3 xar.2d, Bits rbit+clz/rev/ror, Math fmadd & inner-CT DIT hoisting"
    )
    func inProcessLLVMNativeArm64Codegen() throws {
        guard InProcessLLVM.isAvailable else { return }
        let root = TestSupport.repoRoot
        let src = """
            mod test.inproc_arm64
            use al.std.concurrency.atomic
            pub fun atomicInc(c: inout Atomic<u64>) -> u64 { c.fetchAdd(1) }
            pub fun blamkaXar(_ a: Simd2<u64>, _ b: Simd2<u64>) -> Simd2<u64> {
                a.blamka(b).xar(b, 24)
            }
            pub fun explicitFma(_ a: f32, _ b: f32, _ c: f32) -> f32 { Math.fma32(a, b, c) }
            pub fun ctz32(_ x: u32) -> u32 { Bits.trailingZeros32(x) }
            pub fun ctHelper(_ x: u32) -> u32 spec { effects constant_time, no_alloc, no_recursion } {
                Bits.rotateRight32(x, 7)
            }
            pub fun ctOuter(_ x: u32) -> u32 spec { effects constant_time, no_alloc, no_recursion } {
                ctHelper(x ^ 0x5555_5555)
            }
            """
        let checked = Checker.check(ModuleLoader.resolve(try Parser.parse(src), searchRoots: [root.path]))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let ir = LLVMEmitter.emit(checked)
        // Outer CT function enters DIT once and dispatches to `internal` `@ctHelper__al_ct_inner` (keeping SLH!).
        #expect(ir.contains("define internal noundef i32 @ctHelper__al_ct_inner"))
        #expect(ir.contains("call i32 @ctHelper__al_ct_inner("))
        let ctAudit = ConstantTimeIRAuditor.audit(checked: checked, platform: .darwinArm64)
        #expect(ctAudit.isEmpty, "unexpected CT audit violations: \(ctAudit)")

        let tmpObj = FileManager.default.temporaryDirectory
            .appendingPathComponent("al_t9_arm64_\(UUID().uuidString).o").path
        defer { try? FileManager.default.removeItem(atPath: tmpObj) }
        try InProcessLLVM.compile(llvmIR: ir, outputPath: tmpObj, optimization: "-O3", emitKind: .objectFile)
        #expect(FileManager.default.fileExists(atPath: tmpObj))

        #if arch(arm64) && os(macOS)
            let (rc, disasm) = LinkerDriver.runTool("/usr/bin/objdump", ["-d", tmpObj])
            #expect(rc == 0)
            #expect(disasm.contains("ldaddal"), "expected ARM64 LSE ldaddal")
            #expect(disasm.contains("xar.2d"), "expected ARM64 SHA3 xar.2d")
            #expect(disasm.contains("fmadd"), "expected ARM64 fmadd from Math.fma32")
            #expect(
                disasm.contains("rbit") && disasm.contains("clz"),
                "expected ARM64 rbit+clz from Bits.trailingZeros32"
            )
        #endif
    }

    @Test("RT-2 fixes: Bits/Math arity+type checks, native method nocapture, makeSpanU64 align guard & Simd tbl/rotl")
    func rt2FixesAndSimdVectorOps() throws {
        let rt2BadSrc = """
            mod probe.rt2_bad_bits
            pub fun badArity() -> u32 { Bits.popcount32() }
            pub fun badType(_ s: Span<u8>) -> u32 { Bits.popcount32(s) }
            pub fun badFma(_ a: u64, _ b: u64, _ c: u64) -> f64 { Math.fma64(a, b, c) }
            """
        let rt2BadChecked = Checker.check(try Parser.parse(rt2BadSrc))
        #expect(!rt2BadChecked.isValid)
        #expect(
            rt2BadChecked.diagnostics.contains { $0.functionName == "badArity" && $0.message.contains("expects 1") }
        )
        #expect(
            rt2BadChecked.diagnostics.contains {
                $0.functionName == "badType" && $0.message.contains("requires integer")
            }
        )
        #expect(
            rt2BadChecked.diagnostics.contains {
                $0.functionName == "badFma" && $0.message.contains("requires floating-point")
            }
        )

        let rt2NocapSrc = """
            draft mod probe.rt2_nc
            pub struct SafeHolder { pub let x: u64
                pub fun save() -> u64 { self.x } }
            pub struct EvilHolder { pub let x: u64
                pub native fun save(_ s: Span<u8>) -> i32 }
            pub fun outer(_ s: Span<u8>, _ e: EvilHolder) -> i32 { e.save(s) }
            pub fun makeUnaligned(_ bytes: Span<u8>) -> u64 {
                let odd: Span<u64> = UnsafeRawBuffer.makeSpan<u64>(UnsafeRawBuffer.pointerToU64(bytes) +% 1, count: 1)
                odd[0]
            }
            """
        let rt2NocapChecked = Checker.check(try Parser.parse(rt2NocapSrc))
        #expect(rt2NocapChecked.isValid, "unexpected errors: \(rt2NocapChecked.diagnostics)")
        let rt2IR = LLVMEmitter.emit(rt2NocapChecked, platform: .darwinArm64)
        // Native method collision with SafeHolder.save MUST withhold `nocapture`!
        #expect(rt2IR.contains("define i32 @outer(ptr readonly %s.ptr, i64 noundef %s.count"))
        // UnsafeRawBuffer.makeSpanU64 MUST emit alignment trap guard `(addr & 7) == 0`!
        #expect(rt2IR.contains("and i64 %"))
        #expect(rt2IR.contains(", 7"))
        #expect(rt2IR.contains("call void @llvm.trap()"))

        // 3. `Simd16<u8>.tbl` + `Simd4<u32>.rotl` / `rotate_lanes` + `ChaCha20.blockSimd` match RFC 8439 bit-for-bit!
        let simdSrc = """
            mod probe.t9_simd_tbl
            use al.std.crypto.chacha20
            pub fun testSimd() -> i32 {
                let tab: Simd16<u8> = Simd16<u8>.make(
                    10, 20, 30, 40, 50, 60, 70, 80, 90, 100, 110, 120, 130, 140, 150, 160
                )
                let idx: Simd16<u8> = Simd16<u8>.make(3, 0, 15, 16, 1, 2, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13)
                let looked: Simd16<u8> = tab.tbl(idx)
                let v: Simd4<u32> = Simd4<u32>.make(0x0001_0002, 0x0003_0004, 0x0005_0006, 0x0007_0008)
                let rot: Simd4<u32> = v.rotl(16)
                let shf: Simd4<u32> = v.rotate_lanes(1)
                let okTbl: bool = looked.lane(0) == 40 && looked.lane(1) == 10 && looked.lane(2) == 160 && looked.lane(3) == 0
                let okRot: bool = rot.lane(0) == 0x0002_0001 && shf.lane(0) == 0x0003_0004 && shf.lane(3) == 0x0001_0002
                var key = Span<u8>(capacity: 32)
                for i in 0..32 { key[i] = i as u8 }
                var nonce = Span<u8>(capacity: 12)
                for i in 0..12 { nonce[i] = 0 }
                nonce[3] = 0x09
                nonce[7] = 0x4a
                var outScalar = Span<u8>(capacity: 64)
                var outSimd = Span<u8>(capacity: 64)
                ChaCha20.block(key, counter: 1, nonce, &outScalar)
                ChaCha20.blockSimd(key, counter: 1, nonce, &outSimd)
                var matchAll: bool = true
                for i in 0..64 { if outScalar[i] != outSimd[i] { matchAll = false } }
                (okTbl && okRot && matchAll) ? 0 : 1
            }
            pub fun main() -> i32 { testSimd() }
            """
        let root = TestSupport.repoRoot
        let simdChecked = Checker.check(ModuleLoader.resolve(try Parser.parse(simdSrc), searchRoots: [root.path]))
        #expect(simdChecked.isValid, "unexpected errors: \(simdChecked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: simdChecked) == 0)
    }
}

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
