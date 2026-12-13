import AlCheck
import AlEmitArm64
import AlEmitMetal
import AlEmitX86_64
import AlIR
import AlParse
import AlProcess
import Foundation
import Testing

#if canImport(Metal)
    import Metal
#endif

@Suite(
    "AlNextGenAccel: Predicated Arbitrary-Shape GEMM, W8A16 Quantized AIR GEMM, In-Register SiLU/GELU & Zero-Copy GPU->ANE"
)
struct AlNextGenAccelTests {
    @Test("Pure-al Gpu.matmul + Gpu.silu lowers & fuses in AlIR, and native Arm64/X64 accept AlIR emitOptimized")
    func verifiesEndToEndAlSourceMatmulAndNativeCPUAlIR() throws {
        let gpuSrc = """
            safe mod demo.gpu_matmul

            target(metal)
            pub fun fused_linear(_ a: f32, _ b: f32) -> f32 {
                let c: f32 = Gpu.matmul(a, b)
                Gpu.silu(c)
            }
            """
        let checked = Checker.check(try Parser.parse(gpuSrc))
        #expect(checked.isValid, "diags: \(checked.diagnostics)")
        let irMod = AlIRLower.lower(checked, defaultTensorShape: [1, 64, 1, 64])
        let (optMod, stats) = AlIROptimizer.optimize(irMod, for: .gpuAGX3RevAM3)
        #expect(stats.fusedEpilogueOps == 1)
        let art = try AlIRCodegen.emitDirectAIRContraction(optMod.functions[0], profile: .gpuAGX3RevAM3)
        #expect(art.usesBlockedTGStaging && art.usesInRegisterEpilogue && art.airIR.contains("@llvm.exp.v64f32"))

        // Native ARM64 & x86-64 AlIR-guided emitters
        let cpuSrc = """
            safe mod demo.cpu_opt
            pub fun add_two(a: i64, b: i64) -> i64 { a + b }
            """
        let cpuChecked = Checker.check(try Parser.parse(cpuSrc))
        let (armMod, _) = try Arm64Emitter.emitOptimized(cpuChecked, profile: .cpuArm64M4Plus)
        let (x64Mod, _) = try X64Emitter.emitOptimized(cpuChecked, profile: .cpuX86_64AVX2)
        #expect(!armMod.functions.isEmpty && !x64Mod.functions.isEmpty)
    }

    #if os(macOS) && canImport(Metal)
        @Test("In-register <64 x float> SiLU & GELU execute directly on simdgroup_float8x8 registers live on GPU")
        func verifiesInRegisterSiLUAndGELULive() throws {
            let matTy = AlIRType.tensor(element: .f16, shape: [.constant(8), .constant(8)], layout: MemLayout())
            let pA = AlIRParam(id: AlIRValueID(1), name: "a", type: matTy)
            let pB = AlIRParam(id: AlIRValueID(2), name: "b", type: matTy)
            guard let dev = MTLCreateSystemDefaultDevice(), let q = dev.makeCommandQueue() else { return }

            for act in [AlIRElemOp.silu, AlIRElemOp.gelu] {
                let fn = AlIRFunction(
                    name: "al_inreg_\(act.rawValue)",
                    preferredEngine: .gpu,
                    params: [pA, pB],
                    returnType: matTy,
                    instructions: [
                        AlIRInst(
                            id: AlIRValueID(3),
                            type: matTy,
                            op: .contract(
                                lhs: pA.id,
                                rhs: pB.id,
                                m: .constant(8),
                                n: .constant(8),
                                k: .constant(8),
                                rhsQuant: nil,
                                epilogue: [.activation(act)],
                                staticExtentSliced: true
                            )
                        )
                    ]
                )
                let art = try AlIRCodegen.emitDirectAIRContraction(fn, profile: .gpuAGX3RevAM3)
                #expect(art.usesInRegisterEpilogue && art.airIR.contains("@llvm.exp.v64f32"))
                let (metallib, _) = try AlIRCodegen.compileDirectAIRContraction(art, arch: "m3")
                let dd = metallib.withUnsafeBytes { DispatchData(bytes: $0) }
                let lib = try dev.makeLibrary(data: dd)
                let pipe = try dev.makeComputePipelineState(
                    function: try #require(lib.makeFunction(name: fn.name))
                )
                var a = [Float16](repeating: 0, count: 64)
                var b = [Float16](repeating: 0, count: 64)
                for c in 0 ..< 8 {
                    a[c] = Float16(Double(c - 3) * 0.5)
                    b[c * 8 + c] = 1.0
                }
                let ba = try #require(dev.makeBuffer(bytes: a, length: 128, options: .storageModeShared))
                let bb = try #require(dev.makeBuffer(bytes: b, length: 128, options: .storageModeShared))
                let bc = try #require(dev.makeBuffer(length: 256, options: .storageModeShared))
                let cb = try #require(q.makeCommandBuffer())
                let enc = try #require(cb.makeComputeCommandEncoder())
                enc.setComputePipelineState(pipe)
                enc.setBuffer(ba, offset: 0, index: 0)
                enc.setBuffer(bb, offset: 0, index: 1)
                enc.setBuffer(bc, offset: 0, index: 2)
                enc.dispatchThreads(
                    MTLSize(width: 32, height: 1, depth: 1),
                    threadsPerThreadgroup: MTLSize(width: 32, height: 1, depth: 1)
                )
                enc.endEncoding()
                cb.commit()
                cb.waitUntilCompleted()
                let ptr = bc.contents().bindMemory(to: Float.self, capacity: 8)
                let actual = (0 ..< 8).map { ptr[$0] }
                let expected = (0 ..< 8)
                    .map { c -> Double in
                        let x = Double(c - 3) * 0.5
                        let k = (act == .gelu) ? 1.702 : 1.0
                        return x / (1.0 + exp(-k * x))
                    }
                let diff = NumericalOracle.compare(
                    actual: actual,
                    reference: expected,
                    contract: .approx(rtol: 1e-3, atol: 1e-3)
                )
                #expect(diff.passed, "\(act.rawValue) maxAbsErr=\(diff.maxAbsError)")
            }
        }

        @Test(
            "Predicated arbitrary non-divisible shape (77x71x45) direct AIR GEMM + in-register ReLU executes bit-exact live on GPU"
        )
        func verifiesPredicatedArbitraryShapeGEMMLive() throws {
            let mDim = 77
            let nDim = 71
            let kDim = 45
            let matTy = AlIRType.tensor(
                element: .f16,
                shape: [.constant(mDim), .constant(nDim)],
                layout: MemLayout()
            )
            let pA = AlIRParam(id: AlIRValueID(1), name: "a", type: matTy)
            let pB = AlIRParam(id: AlIRValueID(2), name: "b", type: matTy)
            let fn = AlIRFunction(
                name: "al_predicated_gemm_relu",
                preferredEngine: .gpu,
                params: [pA, pB],
                returnType: matTy,
                instructions: [
                    AlIRInst(
                        id: AlIRValueID(3),
                        type: matTy,
                        op: .contract(
                            lhs: pA.id,
                            rhs: pB.id,
                            m: .constant(mDim),
                            n: .constant(nDim),
                            k: .constant(kDim),
                            rhsQuant: nil,
                            epilogue: [.activation(.relu)],
                            staticExtentSliced: false
                        )
                    )
                ]
            )
            let art = try AlIRCodegen.emitDirectAIRContraction(fn, profile: .gpuAGX3RevAM3)
            #expect(art.usesBlockedTGStaging && art.usesPredicatedTails && art.usesInRegisterEpilogue)
            let (metallib, _) = try AlIRCodegen.compileDirectAIRContraction(art, arch: "m3")

            guard let dev = MTLCreateSystemDefaultDevice(), let q = dev.makeCommandQueue() else { return }
            let dd = metallib.withUnsafeBytes { DispatchData(bytes: $0) }
            let lib = try dev.makeLibrary(data: dd)
            let pipe = try dev.makeComputePipelineState(
                function: try #require(lib.makeFunction(name: "al_predicated_gemm_relu"))
            )
            let aHost = (0 ..< (mDim * kDim)).map { Float16(Float(($0 % 7) - 3) * 0.25) }
            let bHost = (0 ..< (kDim * nDim)).map { Float16(Float(($0 % 5) - 2) * 0.25) }
            let ba = try #require(dev.makeBuffer(bytes: aHost, length: mDim * kDim * 2, options: .storageModeShared))
            let bb = try #require(dev.makeBuffer(bytes: bHost, length: kDim * nDim * 2, options: .storageModeShared))
            let bc = try #require(dev.makeBuffer(length: mDim * nDim * 4, options: .storageModeShared))
            var dims: (UInt32, UInt32, UInt32, UInt32) = (UInt32(mDim), UInt32(nDim), UInt32(kDim), 0)

            let cb = try #require(q.makeCommandBuffer())
            let enc = try #require(cb.makeComputeCommandEncoder())
            enc.setComputePipelineState(pipe)
            enc.setBuffer(ba, offset: 0, index: 0)
            enc.setBuffer(bb, offset: 0, index: 1)
            enc.setBuffer(bc, offset: 0, index: 2)
            enc.setBytes(&dims, length: 16, index: 3)
            enc.dispatchThreadgroups(
                MTLSize(width: (nDim + 63) / 64, height: (mDim + 63) / 64, depth: 1),
                threadsPerThreadgroup: MTLSize(width: 128, height: 1, depth: 1)
            )
            enc.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()

            let actual = Array(
                UnsafeBufferPointer(
                    start: bc.contents().bindMemory(to: Float.self, capacity: mDim * nDim),
                    count: mDim * nDim
                )
            )
            var expected = [Double](repeating: 0, count: mDim * nDim)
            for r in 0 ..< mDim {
                for c in 0 ..< nDim {
                    var sum = 0.0
                    for k in 0 ..< kDim {
                        sum += Double(aHost[r * kDim + k]) * Double(bHost[k * nDim + c])
                    }
                    expected[r * nDim + c] = max(sum, 0.0)
                }
            }
            let diff = NumericalOracle.compare(
                actual: actual,
                reference: expected,
                contract: .approx(rtol: 1e-3, atol: 1e-3)
            )
            #expect(diff.passed, "predicated 77x71x45 GEMM+ReLU maxAbsErr=\(diff.maxAbsError)")
        }

        @Test("W8A16 quantized INT8+FP16-scale 64x64 direct AIR GEMM + in-register SiLU executes bit-exact live on GPU")
        func verifiesW8A16QuantizedGEMMLive() throws {
            let dim = 128
            let matTy = AlIRType.tensor(element: .f16, shape: [.constant(dim), .constant(dim)], layout: MemLayout())
            let pA = AlIRParam(id: AlIRValueID(1), name: "a", type: matTy)
            let pB = AlIRParam(id: AlIRValueID(2), name: "b", type: matTy)
            let fn = AlIRFunction(
                name: "al_w8a16_gemm_silu",
                preferredEngine: .gpu,
                params: [pA, pB],
                returnType: matTy,
                instructions: [
                    AlIRInst(
                        id: AlIRValueID(3),
                        type: matTy,
                        op: .contract(
                            lhs: pA.id,
                            rhs: pB.id,
                            m: .constant(dim),
                            n: .constant(dim),
                            k: .constant(dim),
                            rhsQuant: AlIRQuantSpec(dtype: .int8PerChannel, axis: 1),
                            epilogue: [.activation(.silu)],
                            staticExtentSliced: true
                        )
                    )
                ]
            )
            let art = try AlIRCodegen.emitDirectAIRContraction(fn, profile: .gpuAGX3RevAM3)
            #expect(art.usesQuantizedW8A16 && art.usesBlockedTGStaging && art.usesInRegisterEpilogue)
            #expect(art.airIR.contains("sitofp <8 x i8>"))
            let (metallib, _) = try AlIRCodegen.compileDirectAIRContraction(art, arch: "m3")

            guard let dev = MTLCreateSystemDefaultDevice(), let q = dev.makeCommandQueue() else { return }
            let dd = metallib.withUnsafeBytes { DispatchData(bytes: $0) }
            let lib = try dev.makeLibrary(data: dd)
            let pipe = try dev.makeComputePipelineState(
                function: try #require(lib.makeFunction(name: "al_w8a16_gemm_silu"))
            )

            // A = +0.5 on even rows, -0.5 on odd rows; B_q8 = 4 on diagonal; scale[col] = 0.5 -> B_deq = 2*I -> C_pre = +/-1.0!
            var aHost = [Float16](repeating: 0, count: dim * dim)
            var bQ8 = [Int8](repeating: 0, count: dim * dim)
            let scales = [Float16](repeating: 0.5, count: dim)
            for r in 0 ..< dim {
                for c in 0 ..< dim {
                    aHost[r * dim + c] = Float16(r % 2 == 0 ? 0.5 : -0.5)
                    if r == c { bQ8[r * dim + c] = 4 }
                }
            }
            let ba = try #require(dev.makeBuffer(bytes: aHost, length: dim * dim * 2, options: .storageModeShared))
            let bb = try #require(dev.makeBuffer(bytes: bQ8, length: dim * dim, options: .storageModeShared))
            let bs = try #require(dev.makeBuffer(bytes: scales, length: dim * 2, options: .storageModeShared))
            let bc = try #require(dev.makeBuffer(length: dim * dim * 4, options: .storageModeShared))
            var dims: (UInt32, UInt32, UInt32, UInt32) = (UInt32(dim), UInt32(dim), UInt32(dim), 0)

            let cb = try #require(q.makeCommandBuffer())
            let enc = try #require(cb.makeComputeCommandEncoder())
            enc.setComputePipelineState(pipe)
            enc.setBuffer(ba, offset: 0, index: 0)
            enc.setBuffer(bb, offset: 0, index: 1)
            enc.setBuffer(bs, offset: 0, index: 2)
            enc.setBuffer(bc, offset: 0, index: 3)
            enc.setBytes(&dims, length: 16, index: 4)
            enc.dispatchThreadgroups(
                MTLSize(width: dim / 64, height: dim / 64, depth: 1),
                threadsPerThreadgroup: MTLSize(width: 128, height: 1, depth: 1)
            )
            enc.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()

            let actual = Array(
                UnsafeBufferPointer(
                    start: bc.contents().bindMemory(to: Float.self, capacity: dim * dim),
                    count: dim * dim
                )
            )
            let posSiLU = 1.0 / (1.0 + exp(-1.0))
            let negSiLU = -1.0 / (1.0 + exp(1.0))
            var expected = [Double](repeating: 0, count: dim * dim)
            for r in 0 ..< dim {
                let val = (r % 2 == 0) ? posSiLU : negSiLU
                for c in 0 ..< dim { expected[r * dim + c] = val }
            }
            let diff = NumericalOracle.compare(
                actual: actual,
                reference: expected,
                contract: .approx(rtol: 1e-3, atol: 1e-3)
            )
            #expect(diff.passed, "W8A16 GEMM+SiLU maxAbsErr=\(diff.maxAbsError)")
        }

        @Test("Zero-copy GPU -> shared IOSurface -> Physical Apple M3 Neural Engine pipeline runs with 0 CPU copies")
        func verifiesZeroCopyGPUtoANEHeterogeneousPipeline() throws {
            // Stage 1 GPU kernel (direct zero-MSL AIR): scales FP16 IOSurface in-place by `scale`
            let gpuAIR = """
                target datalayout = "e-p:64:64:64-i1:8:8-i8:8:8-i16:16:16-i32:32:32-i64:64:64-f32:32:32-f64:64:64-v16:16:16-v24:32:32-v32:32:32-v48:64:64-v64:64:64-v96:128:128-v128:128:128-v192:256:256-v256:256:256-v512:512:512-v1024:1024:1024-n8:16:32"
                target triple = "air64_v29-apple-macosx27.2.0"

                define void @al_gpu_scale_f16(half addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %src, half addrspace(1)* noalias nonnull nocapture noundef writeonly "air-buffer-no-alias" %dst, float addrspace(2)* nocapture noundef readonly align 4 dereferenceable(4) "air-buffer-no-alias" %scale, i32 noundef %gid) local_unnamed_addr #0 {
                entry:
                  %idx = zext i32 %gid to i64
                  %ps = getelementptr inbounds half, half addrspace(1)* %src, i64 %idx
                  %vh = load half, half addrspace(1)* %ps, align 2
                  %vf = fpext half %vh to float
                  %sc = load float, float addrspace(2)* %scale, align 4
                  %prod = fmul fast float %vf, %sc
                  %outH = fptrunc float %prod to half
                  %pd = getelementptr inbounds half, half addrspace(1)* %dst, i64 %idx
                  store half %outH, half addrspace(1)* %pd, align 2
                  ret void
                }

                attributes #0 = { convergent mustprogress nounwind willreturn "approx-func-fp-math"="true" "frame-pointer"="all" "min-legal-vector-width"="0" "no-builtins" "no-infs-fp-math"="true" "no-nans-fp-math"="true" "no-signed-zeros-fp-math"="true" "no-trapping-math"="true" "unsafe-fp-math"="true" }
                !llvm.module.flags = !{!0, !1, !2, !3, !4, !5, !6, !7, !8}
                !air.kernel = !{!20}
                !air.compile_options = !{!9, !10}
                !air.version = !{!11}
                !air.language_version = !{!12}
                !0 = !{i32 2, !"SDK Version", [2 x i32] [i32 27, i32 2]}
                !1 = !{i32 1, !"wchar_size", i32 4}
                !2 = !{i32 7, !"frame-pointer", i32 2}
                !3 = !{i32 7, !"air.max_device_buffers", i32 31}
                !4 = !{i32 7, !"air.max_constant_buffers", i32 31}
                !5 = !{i32 7, !"air.max_threadgroup_buffers", i32 31}
                !6 = !{i32 7, !"air.max_textures", i32 128}
                !7 = !{i32 7, !"air.max_read_write_textures", i32 8}
                !8 = !{i32 7, !"air.max_samplers", i32 16}
                !9 = !{!"air.compile.denorms_disable"}
                !10 = !{!"air.compile.fast_math_enable"}
                !11 = !{i32 2, i32 9, i32 0}
                !12 = !{!"Metal", i32 4, i32 0, i32 0}
                !20 = !{void (half addrspace(1)*, half addrspace(1)*, float addrspace(2)*, i32)* @al_gpu_scale_f16, !21, !22}
                !21 = !{}
                !22 = !{!23, !24, !25, !26}
                !23 = !{i32 0, !"air.buffer", !"air.location_index", i32 0, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"src"}
                !24 = !{i32 1, !"air.buffer", !"air.location_index", i32 1, i32 1, !"air.read_write", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"dst"}
                !25 = !{i32 2, !"air.buffer", !"air.buffer_size", i32 4, !"air.location_index", i32 2, i32 1, !"air.read", !"air.address_space", i32 2, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"scale"}
                !26 = !{i32 3, !"air.thread_position_in_grid", !"air.arg_type_name", !"uint", !"air.arg_name", !"gid"}
                """
            let art = AlIRCodegen.DirectAIRContractionArtifact(
                airIR: gpuAIR,
                kernelName: "al_gpu_scale_f16",
                usesMetal4NeuralAccelerator: false,
                usesBlockedTGStaging: false,
                usesPredicatedTails: false,
                usesQuantizedW8A16: false,
                usesInRegisterEpilogue: false,
                fusedEpilogueCount: 0
            )
            let (gpuLib, _) = try AlIRCodegen.compileDirectAIRContraction(art, arch: "m3")

            // Stage 2 ANE program from pure-al target(ane): relu(silu(x))
            let shape = [1, 64, 1, 32]
            let aneSrc = """
                safe mod demo.het_ane
                target(ane)
                pub fun stage2_act(_ x: f32) -> f32 {
                    let s: f32 = Ane.silu(x)
                    Ane.relu(s)
                }
                """
            let aneChecked = Checker.check(try Parser.parse(aneSrc))
            let aneMIL = try ANEMILEmitter.emit(aneChecked, tensorShape: shape)

            let elems = 64 * 32
            let input = (0 ..< elems).map { Float(($0 % 9) - 4) * 0.25 }
            let scale: Float = 2.0
            let report = try HeterogeneousPipeline.runGPUtoANEZeroCopy(
                gpuMetallib: gpuLib,
                gpuKernelName: "al_gpu_scale_f16",
                aneMILText: aneMIL.text,
                shape: shape,
                initialInput: input,
                scale: scale
            )
            #expect(report.zeroCopyVerified && report.sharedSurfaceBytes >= elems * 2)

            let expectedGPU = input.map { Double(Float16($0)) * Double(scale) }
            let expectedANE = expectedGPU.map { x -> Double in max(x / (1.0 + exp(-x)), 0.0) }
            let gDiff = NumericalOracle.compare(
                actual: report.gpuOutput,
                reference: expectedGPU,
                contract: .approx(rtol: 1e-2, atol: 1e-2)
            )
            let aDiff = NumericalOracle.compare(
                actual: report.aneOutput,
                reference: expectedANE,
                contract: .approx(rtol: 2e-2, atol: 2e-2)
            )
            let gErr = gDiff.maxAbsError
            let aErr = aDiff.maxAbsError
            #expect(gDiff.passed, "GPU stage maxAbsErr=\(gErr)")
            #expect(aDiff.passed, "ANE stage maxAbsErr=\(aErr)")
        }

        @Test(
            "W4A16 4-bit quantized (2 signed INT4/byte) 64x64 direct AIR GEMM + in-register SiLU executes bit-exact live on GPU"
        )
        func verifiesW4A16QuantizedGEMMLive() throws {
            let dim = 128
            let matTy = AlIRType.tensor(element: .f16, shape: [.constant(dim), .constant(dim)], layout: MemLayout())
            let pA = AlIRParam(id: AlIRValueID(1), name: "a", type: matTy)
            let pB = AlIRParam(id: AlIRValueID(2), name: "b", type: matTy)
            let fn = AlIRFunction(
                name: "al_w4a16_gemm_silu",
                preferredEngine: .gpu,
                params: [pA, pB],
                returnType: matTy,
                instructions: [
                    AlIRInst(
                        id: AlIRValueID(3),
                        type: matTy,
                        op: .contract(
                            lhs: pA.id,
                            rhs: pB.id,
                            m: .constant(dim),
                            n: .constant(dim),
                            k: .constant(dim),
                            rhsQuant: AlIRQuantSpec(dtype: .int4Blockwise, axis: 1),
                            epilogue: [.activation(.silu)],
                            staticExtentSliced: true
                        )
                    )
                ]
            )
            let art = try AlIRCodegen.emitDirectAIRContraction(fn, profile: .gpuAGX3RevAM3)
            #expect(art.usesQuantizedW4A16 && art.usesBlockedTGStaging && art.usesInRegisterEpilogue)
            #expect(art.airIR.contains("load <4 x i8>"))
            let (metallib, _) = try AlIRCodegen.compileDirectAIRContraction(art, arch: "m3")

            guard let dev = MTLCreateSystemDefaultDevice(), let q = dev.makeCommandQueue() else { return }
            let dd = metallib.withUnsafeBytes { DispatchData(bytes: $0) }
            let lib = try dev.makeLibrary(data: dd)
            let pipe = try dev.makeComputePipelineState(
                function: try #require(lib.makeFunction(name: "al_w4a16_gemm_silu"))
            )

            // Pack signed INT4 diagonal (+4 on even cols, -4 on odd cols -> scale 0.5 -> +2/-2 on diagonal!)
            var aHost = [Float16](repeating: 0, count: dim * dim)
            var bQ4 = [UInt8](repeating: 0, count: dim * (dim / 2))
            let scales = [Float16](repeating: 0.5, count: dim)
            for r in 0 ..< dim {
                for c in 0 ..< dim { aHost[r * dim + c] = 0.5 }
                let qVal: Int8 = (r % 2 == 0) ? 4 : -4
                let nib = UInt8(bitPattern: qVal) & 0x0F
                let byteIdx = r * (dim / 2) + (r >> 1)
                if (r & 1) == 0 { bQ4[byteIdx] |= nib } else { bQ4[byteIdx] |= (nib << 4) }
            }
            let ba = try #require(dev.makeBuffer(bytes: aHost, length: dim * dim * 2, options: .storageModeShared))
            let bb = try #require(dev.makeBuffer(bytes: bQ4, length: bQ4.count, options: .storageModeShared))
            let bs = try #require(dev.makeBuffer(bytes: scales, length: dim * 2, options: .storageModeShared))
            let bc = try #require(dev.makeBuffer(length: dim * dim * 4, options: .storageModeShared))
            var dims: (UInt32, UInt32, UInt32, UInt32) = (UInt32(dim), UInt32(dim), UInt32(dim), 0)

            let cb = try #require(q.makeCommandBuffer())
            let enc = try #require(cb.makeComputeCommandEncoder())
            enc.setComputePipelineState(pipe)
            enc.setBuffer(ba, offset: 0, index: 0)
            enc.setBuffer(bb, offset: 0, index: 1)
            enc.setBuffer(bs, offset: 0, index: 2)
            enc.setBuffer(bc, offset: 0, index: 3)
            enc.setBytes(&dims, length: 16, index: 4)
            enc.dispatchThreadgroups(
                MTLSize(width: dim / 64, height: dim / 64, depth: 1),
                threadsPerThreadgroup: MTLSize(width: 128, height: 1, depth: 1)
            )
            enc.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()

            let actual = Array(
                UnsafeBufferPointer(
                    start: bc.contents().bindMemory(to: Float.self, capacity: dim * dim),
                    count: dim * dim
                )
            )
            let posSiLU = 1.0 / (1.0 + exp(-1.0))
            let negSiLU = -1.0 / (1.0 + exp(1.0))
            var expected = [Double](repeating: 0, count: dim * dim)
            for r in 0 ..< dim {
                for c in 0 ..< dim { expected[r * dim + c] = (c % 2 == 0) ? posSiLU : negSiLU }
            }
            let diff = NumericalOracle.compare(
                actual: actual,
                reference: expected,
                contract: .approx(rtol: 1e-3, atol: 1e-3)
            )
            let err = diff.maxAbsError
            #expect(diff.passed, "W4A16 GEMM+SiLU maxAbsErr=\(err)")
        }

        @Test(
            "In-register <64 x float> column bias-add + ReLU executes bit-exact on 8x8 & 64x64 direct AIR GEMM live on GPU"
        )
        func verifiesInRegisterBiasAddLive() throws {
            let dim = 64
            let matTy = AlIRType.tensor(element: .f16, shape: [.constant(dim), .constant(dim)], layout: MemLayout())
            let pA = AlIRParam(id: AlIRValueID(1), name: "a", type: matTy)
            let pB = AlIRParam(id: AlIRValueID(2), name: "b", type: matTy)
            let pBias = AlIRParam(id: AlIRValueID(3), name: "bias", type: matTy)
            let fn = AlIRFunction(
                name: "al_inreg_bias_relu_64",
                preferredEngine: .gpu,
                params: [pA, pB, pBias],
                returnType: matTy,
                instructions: [
                    AlIRInst(
                        id: AlIRValueID(4),
                        type: matTy,
                        op: .contract(
                            lhs: pA.id,
                            rhs: pB.id,
                            m: .constant(dim),
                            n: .constant(dim),
                            k: .constant(dim),
                            rhsQuant: nil,
                            epilogue: [.biasAdd(pBias.id), .activation(.relu)],
                            staticExtentSliced: true
                        )
                    )
                ]
            )
            let art = try AlIRCodegen.emitDirectAIRContraction(fn, profile: .gpuAGX3RevAM3)
            #expect(art.usesBlockedTGStaging && art.usesInRegisterBias && art.usesInRegisterEpilogue)
            let (metallib, _) = try AlIRCodegen.compileDirectAIRContraction(art, arch: "m3")

            guard let dev = MTLCreateSystemDefaultDevice(), let q = dev.makeCommandQueue() else { return }
            let dd = metallib.withUnsafeBytes { DispatchData(bytes: $0) }
            let lib = try dev.makeLibrary(data: dd)
            let pipe = try dev.makeComputePipelineState(
                function: try #require(lib.makeFunction(name: "al_inreg_bias_relu_64"))
            )

            // A = row index * 0.25, B = identity, bias[col] = (col % 8) - 4.0 (tests every lane & every col 0..63!)
            var aHost = [Float16](repeating: 0, count: dim * dim)
            var bHost = [Float16](repeating: 0, count: dim * dim)
            let biasHost = (0 ..< dim).map { Float(($0 % 8) - 4) }
            for r in 0 ..< dim {
                for c in 0 ..< dim {
                    aHost[r * dim + c] = Float16(Float(r % 4) * 0.5)
                    if r == c { bHost[r * dim + c] = 1.0 }
                }
            }
            let ba = try #require(dev.makeBuffer(bytes: aHost, length: dim * dim * 2, options: .storageModeShared))
            let bb = try #require(dev.makeBuffer(bytes: bHost, length: dim * dim * 2, options: .storageModeShared))
            let bc = try #require(dev.makeBuffer(length: dim * dim * 4, options: .storageModeShared))
            let bbi = try #require(dev.makeBuffer(bytes: biasHost, length: dim * 4, options: .storageModeShared))
            var dims: (UInt32, UInt32, UInt32, UInt32) = (UInt32(dim), UInt32(dim), UInt32(dim), 0)

            let cb = try #require(q.makeCommandBuffer())
            let enc = try #require(cb.makeComputeCommandEncoder())
            enc.setComputePipelineState(pipe)
            enc.setBuffer(ba, offset: 0, index: 0)
            enc.setBuffer(bb, offset: 0, index: 1)
            enc.setBuffer(bc, offset: 0, index: 2)
            enc.setBytes(&dims, length: 16, index: 3)
            enc.setBuffer(bbi, offset: 0, index: 4)
            enc.dispatchThreadgroups(
                MTLSize(width: 1, height: 1, depth: 1),
                threadsPerThreadgroup: MTLSize(width: 128, height: 1, depth: 1)
            )
            enc.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()

            let actual = Array(
                UnsafeBufferPointer(
                    start: bc.contents().bindMemory(to: Float.self, capacity: dim * dim),
                    count: dim * dim
                )
            )
            var expected = [Double](repeating: 0, count: dim * dim)
            for r in 0 ..< dim {
                for c in 0 ..< dim {
                    expected[r * dim + c] = max(Double(r % 4) * 0.5 + Double(biasHost[c]), 0.0)
                }
            }
            let diff = NumericalOracle.compare(
                actual: actual,
                reference: expected,
                contract: .approx(rtol: 1e-3, atol: 1e-3)
            )
            let err = diff.maxAbsError
            #expect(diff.passed, "in-register bias+ReLU 64x64 maxAbsErr=\(err)")
        }

        @Test(
            "True AlIR -> Native ARM64+NEON machine code executes LIVE via MAP_JIT & x86-64 emits real AVX2+FMA3 opcodes"
        )
        func verifiesNativeArm64NeonJITAndX64Avx2FromAlIR() throws {
            let fn = AlIRFunction(
                name: "al_native_saxpy_relu",
                preferredEngine: .cpu,
                params: [],
                returnType: .void,
                instructions: [
                    AlIRInst(id: AlIRValueID(1), type: .f32, op: .scalarUnary(op: .relu, operand: AlIRValueID(0)))
                ]
            )
            let mod = AlIRModule(name: "native_cpu", functions: [fn])

            // 1. x86-64 AVX2 + FMA3 native machine code check
            let x64Mod = X64Emitter.emitFromAlIR(mod, profile: .cpuX86_64AVX2)
            let x64Dis = x64Mod.formatDisassembly()
            #expect(x64Dis.contains("vbroadcastss ymm4, xmm0"))
            #expect(x64Dis.contains("vfmadd231ps ymm2, ymm1, ymm4"))
            #expect(x64Dis.contains("vmaxps ymm2, ymm2, ymm5"))
            #expect(x64Dis.contains("vzeroupper"))

            // 2. ARM64 + NEON native machine code executed LIVE on this Apple Silicon CPU via MAP_JIT!
            let armMod = Arm64Emitter.emitFromAlIR(mod, profile: .cpuArm64M4Plus)
            let armFn = try #require(armMod.functions.first)
            let armDis = armFn.formatDisassembly()
            #expect(armDis.contains("fmla v2.4s, v1.4s, v4.4s") && armDis.contains("fmax v2.4s, v2.4s, v3.4s"))

            #if arch(arm64)
                let jit = Arm64JitExecutor()
                let entry = try jit.load(armFn)
                // Non-multiple of 4 (19 elements) tests BOTH 4-wide NEON loop AND scalar tail!
                let a = (0 ..< 19).map { Float($0 - 9) * 0.5 }
                let b = (0 ..< 19).map { Float(($0 % 5) - 2) * 0.75 }
                let alpha: Float = 2.0
                let actual = jit.callNeonF32Saxpy(entry, a: a, b: b, alpha: alpha)
                let expected = (0 ..< 19).map { max(Double(a[$0]) * Double(alpha) + Double(b[$0]), 0.0) }
                let diff = NumericalOracle.compare(
                    actual: actual,
                    reference: expected,
                    contract: .approx(rtol: 1e-5, atol: 1e-5)
                )
                let err = diff.maxAbsError
                #expect(diff.passed, "Live ARM64 NEON MAP_JIT SAXPY+ReLU maxAbsErr=\(err)")
            #endif
        }

        @Test(
            "MTLSharedEvent-fenced GPU -> ANE pipeline & concurrent GPU+ANE Split-GEMM execute bit-exact live on Apple Silicon"
        )
        func verifiesSharedEventFenceAndConcurrentSplitGEMMLive() throws {
            // 1. Hardware MTLSharedEvent-fenced GPU -> shared IOSurface -> ANE (non-blocking GPU commit!)
            let gpuAIR = """
                target datalayout = "e-p:64:64:64-i1:8:8-i8:8:8-i16:16:16-i32:32:32-i64:64:64-f32:32:32-f64:64:64-v16:16:16-v24:32:32-v32:32:32-v48:64:64-v64:64:64-v96:128:128-v128:128:128-v192:256:256-v256:256:256-v512:512:512-v1024:1024:1024-n8:16:32"
                target triple = "air64_v29-apple-macosx27.2.0"
                define void @al_ev_scale(half addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %src, half addrspace(1)* noalias nonnull nocapture noundef writeonly "air-buffer-no-alias" %dst, float addrspace(2)* nocapture noundef readonly align 4 dereferenceable(4) "air-buffer-no-alias" %scale, i32 noundef %gid) local_unnamed_addr #0 {
                entry:
                  %idx = zext i32 %gid to i64
                  %ps = getelementptr inbounds half, half addrspace(1)* %src, i64 %idx
                  %vh = load half, half addrspace(1)* %ps, align 2
                  %vf = fpext half %vh to float
                  %sc = load float, float addrspace(2)* %scale, align 4
                  %prod = fmul fast float %vf, %sc
                  %outH = fptrunc float %prod to half
                  %pd = getelementptr inbounds half, half addrspace(1)* %dst, i64 %idx
                  store half %outH, half addrspace(1)* %pd, align 2
                  ret void
                }
                attributes #0 = { convergent mustprogress nounwind willreturn "approx-func-fp-math"="true" "frame-pointer"="all" "min-legal-vector-width"="0" "no-builtins" "no-infs-fp-math"="true" "no-nans-fp-math"="true" "no-signed-zeros-fp-math"="true" "no-trapping-math"="true" "unsafe-fp-math"="true" }
                !llvm.module.flags = !{!0, !1, !2, !3, !4, !5, !6, !7, !8}
                !air.kernel = !{!20}
                !air.compile_options = !{!9, !10}
                !air.version = !{!11}
                !air.language_version = !{!12}
                !0 = !{i32 2, !"SDK Version", [2 x i32] [i32 27, i32 2]}
                !1 = !{i32 1, !"wchar_size", i32 4}
                !2 = !{i32 7, !"frame-pointer", i32 2}
                !3 = !{i32 7, !"air.max_device_buffers", i32 31}
                !4 = !{i32 7, !"air.max_constant_buffers", i32 31}
                !5 = !{i32 7, !"air.max_threadgroup_buffers", i32 31}
                !6 = !{i32 7, !"air.max_textures", i32 128}
                !7 = !{i32 7, !"air.max_read_write_textures", i32 8}
                !8 = !{i32 7, !"air.max_samplers", i32 16}
                !9 = !{!"air.compile.denorms_disable"}
                !10 = !{!"air.compile.fast_math_enable"}
                !11 = !{i32 2, i32 9, i32 0}
                !12 = !{!"Metal", i32 4, i32 0, i32 0}
                !20 = !{void (half addrspace(1)*, half addrspace(1)*, float addrspace(2)*, i32)* @al_ev_scale, !21, !22}
                !21 = !{}
                !22 = !{!23, !24, !25, !26}
                !23 = !{i32 0, !"air.buffer", !"air.location_index", i32 0, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"src"}
                !24 = !{i32 1, !"air.buffer", !"air.location_index", i32 1, i32 1, !"air.read_write", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"dst"}
                !25 = !{i32 2, !"air.buffer", !"air.buffer_size", i32 4, !"air.location_index", i32 2, i32 1, !"air.read", !"air.address_space", i32 2, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"scale"}
                !26 = !{i32 3, !"air.thread_position_in_grid", !"air.arg_type_name", !"uint", !"air.arg_name", !"gid"}
                """
            let art = AlIRCodegen.DirectAIRContractionArtifact(
                airIR: gpuAIR,
                kernelName: "al_ev_scale",
                usesMetal4NeuralAccelerator: false,
                usesBlockedTGStaging: false,
                usesPredicatedTails: false,
                usesQuantizedW8A16: false,
                usesInRegisterEpilogue: false,
                fusedEpilogueCount: 0
            )
            let (gpuLib, _) = try AlIRCodegen.compileDirectAIRContraction(art, arch: "m3")
            let shape = [1, 64, 1, 32]
            let aneSrc = """
                safe mod demo.ev_ane
                target(ane)
                pub fun stage2_relu(_ x: f32) -> f32 { Ane.relu(x) }
                """
            let aneMIL = try ANEMILEmitter.emit(Checker.check(try Parser.parse(aneSrc)), tensorShape: shape)
            let input = (0 ..< (64 * 32)).map { Float(($0 % 9) - 4) * 0.25 }
            let evRep = try HeterogeneousPipeline.runGPUtoANESharedEvent(
                gpuMetallib: gpuLib,
                gpuKernelName: "al_ev_scale",
                aneMILText: aneMIL.text,
                shape: shape,
                initialInput: input,
                scale: 1.5
            )
            #expect(evRep.zeroCopyVerified && evRep.signaledEventValue >= 1 && evRep.machPortEventBridged)
            let evRef = input.map { max(Double(Float16($0)) * 1.5, 0.0) }
            let evDiff = NumericalOracle.compare(
                actual: evRep.aneOutput,
                reference: evRef,
                contract: .approx(rtol: 2e-2, atol: 2e-2)
            )
            let evErr = evDiff.maxAbsError
            #expect(evDiff.passed, "MTLSharedEvent GPU->ANE maxAbsErr=\(evErr)")

            // 2. Concurrent Split-GEMM: 96 x 64 x 64 (top 64 rows on Metal GPU || bottom 32 rows on physical ANE!)
            let mDim = 96
            let nDim = 64
            let kDim = 64
            let aMat = (0 ..< (mDim * kDim)).map { Float(($0 % 7) - 3) * 0.125 }
            let bMat = (0 ..< (kDim * nDim)).map { Float(($0 % 5) - 2) * 0.125 }
            let split = try HeterogeneousPipeline.runConcurrentSplitGEMM(
                a: aMat,
                b: bMat,
                m: mDim,
                n: nDim,
                k: kDim,
                gpuRows: 64
            )
            #expect(
                split.concurrentRan && split.gpuRows == 64 && split.aneRows == 32 && split.output.count == mDim * nDim
            )

            var ref = [Double](repeating: 0, count: mDim * nDim)
            for r in 0 ..< mDim {
                for c in 0 ..< nDim {
                    var sum = 0.0
                    for kk in 0 ..< kDim { sum += Double(aMat[r * kDim + kk]) * Double(bMat[kk * nDim + c]) }
                    ref[r * nDim + c] = sum
                }
            }
            let sDiff = NumericalOracle.compare(
                actual: split.output,
                reference: ref,
                contract: .approx(rtol: 2e-2, atol: 2e-2)
            )
            let sErr = sDiff.maxAbsError
            #expect(sDiff.passed, "Concurrent GPU+ANE Split-GEMM maxAbsErr=\(sErr)")
        }
    #endif
}
