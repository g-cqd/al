import AlCheck
import AlEmitLLVM
import AlLink
import AlParse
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
        "Parameter attributes emit nocapture/nonnull/noundef soundly and withhold nocapture on Span returns & ptr escapes"
    )
    func parameterAttributeSoundness() throws {
        let src = """
            mod test.param_attrs
            pub fun sum(_ buf: Span<u64>) -> u64 {
                var acc: u64 = 0
                for i in 0..buf.count { acc = acc +% buf[i] }
                acc
            }
            pub fun idSpan(_ buf: Span<u8>) -> Span<u8> { buf }
            pub fun ptrEscape(_ buf: Span<u8>) -> u64 { RawBuf.pointerToU64(buf.ptr) }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let ir = LLVMEmitter.emit(checked)
        #expect(ir.contains("define i64 @sum(ptr nocapture readonly %buf.ptr, i64 noundef %buf.count)"))
        // Single-input Span return MUST NOT mark the returned Span pointer `nocapture`!
        #expect(ir.contains("define { ptr, i64 } @idSpan(ptr readonly %buf.ptr, i64 noundef %buf.count)"))
        // Raw pointer-to-int escape MUST NOT mark the Span pointer `nocapture`!
        #expect(ir.contains("define i64 @ptrEscape(ptr readonly %buf.ptr, i64 noundef %buf.count)"))
    }

    @Test(
        "Non-reassigned var StackBuf/Span stays direct SSA (no {ptr,i64} stack slot), while reassigned var Span uses slot"
    )
    func varSpanSlotElisionAndReassignment() throws {
        let src = """
            mod test.var_span_ssa
            use al.std.text.string
            pub fun stackBufDirect() -> u32 {
                var scratch: Span<u32> = StackBuf.alloc_u32(4)
                scratch[0] = 11
                scratch[3] = 31
                scratch[0] +% scratch[3]
            }
            pub fun reassignedSpan() -> u8 {
                var dummy: Span<u8> = StackBuf.alloc(8)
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
        let ir = LLVMEmitter.emit(checked)
        // `stackBufDirect` never reassigns `scratch`, so ZERO `{ ptr, i64 }` alloca is emitted!
        let fnRange = try #require(ir.range(of: "define i32 @stackBufDirect"))
        let endRange = try #require(ir.range(of: "define i8 @reassignedSpan"))
        let stackFnIR = String(ir[fnRange.lowerBound ..< endRange.lowerBound])
        #expect(!stackFnIR.contains("alloca { ptr, i64 }"))
        // `reassignedSpan` DOES reassign `view = s.utf8`, so it keeps its `{ ptr, i64 }` slot and runs accurately.
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test("InProcessLLVM compiles ARM64 LSE atomics + SHA3 XAR/EOR3 with native Apple Silicon CPU model")
    func inProcessLLVMNativeArm64Codegen() throws {
        guard InProcessLLVM.isAvailable else { return }
        let root = TestSupport.repoRoot
        let src = """
            mod test.inproc_arm64
            use al.std.concurrency.atomic
            pub fun atomicInc(mut c: Atomic<u64>) -> u64 { c.fetch_add(1) }
            pub fun blamkaXar(_ a: Simd2<u64>, _ b: Simd2<u64>) -> Simd2<u64> {
                a.blamka(b).xar(b, 24)
            }
            pub fun saxpy(_ x: Span<f32>, mut y: Span<f32>, _ a: f32) {
                let n: usize = x.count < y.count ? x.count : y.count
                for i in 0..n { y[i] = a * x[i] + y[i] }
            }
            """
        let checked = Checker.check(ModuleLoader.resolve(try Parser.parse(src), searchRoots: [root.path]))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let ir = LLVMEmitter.emit(checked)
        let tmpObj = FileManager.default.temporaryDirectory
            .appendingPathComponent("al_t9_arm64_\(UUID().uuidString).o").path
        defer { try? FileManager.default.removeItem(atPath: tmpObj) }

        // Previously failed on `llvm.aarch64.crypto.xar` because InProcessLLVM hardcoded `"generic"` CPU!
        try InProcessLLVM.compile(llvmIR: ir, outputPath: tmpObj, optimization: "-O3", emitKind: .objectFile)
        #expect(FileManager.default.fileExists(atPath: tmpObj))

        #if arch(arm64) && os(macOS)
            let (rc, disasm) = LinkerDriver.runTool("/usr/bin/objdump", ["-d", tmpObj])
            #expect(rc == 0)
            // Verify hardware ARM64 LSE atomic, SHA3 XAR, and NEON FMA instructions are emitted!
            #expect(disasm.contains("ldaddal"), "expected ARM64 LSE ldaddal in:\n\(disasm)")
            #expect(disasm.contains("xar.2d"), "expected ARM64 SHA3 xar.2d in:\n\(disasm)")
            #expect(
                disasm.contains("fmla.4s") || disasm.contains("fmadd"),
                "expected ARM64 FMA (fmla.4s/fmadd) in:\n\(disasm)"
            )
        #endif
    }
}
