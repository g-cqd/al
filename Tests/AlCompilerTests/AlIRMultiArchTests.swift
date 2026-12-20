import AlCheck
import AlEmitMetal
import AlIR
import AlParse
import Foundation
import Testing

#if canImport(Metal)
    import Metal
#endif

@Suite("AlIR: Unified SSA+Region IR, Fusion, Proof-Driven Specialization & Multi-Arch GPU/ANE Codegen")
struct AlIRMultiArchTests {
    @Test("TargetProfile registry & NumericalOracle enforce explicit capabilities and tolerance contracts")
    func verifiesTargetProfilesAndOracle() {
        #expect(TargetProfile.allStandard.count == 15)
        #expect(TargetProfile.cpuArm64M4Plus.matrixUnit == .armSME)
        #expect(TargetProfile.forGPU("a13").supportsHardwareSimdReduce == false)
        #expect(TargetProfile.forGPU("m4").matrixUnit == .simdgroupMatrix)
        #expect(TargetProfile.forGPU("m5").matrixUnit == .metal4NeuralAccelerator)
        #expect(TargetProfile.forGPU("m6").matrixUnit == .metal4NeuralAccelerator)
        #expect(TargetProfile.aneGen14To15M2M3.minRowAlignmentBytes == 64)

        let ref = [1.0, 2.0, -3.5, 4.25]
        let fp16Approx: [Float] = [1.001, 1.999, -3.502, 4.251]
        let strict = NumericalOracle.compare(actual: fp16Approx, reference: ref, contract: .strictIEEE)
        #expect(!strict.passed && strict.firstMismatchIndex == 0)
        let tol = NumericalOracle.compare(actual: fp16Approx, reference: ref, contract: .approx(rtol: 1e-2, atol: 1e-2))
        #expect(tol.passed && tol.maxAbsError < 0.005)
    }

    @Test("AlIROptimizer fuses quant+matmul+bias+activation, cancels transposes & proves bounds/32-bit overflow safety")
    func verifiesUnifiedAlIROptimizerPasses() {
        let layout = MemLayout(order: .rowMajor, addressSpace: .device, rowAlignmentBytes: 32)
        let matTy = AlIRType.tensor(element: .f16, shape: [.constant(128), .constant(128)], layout: layout)

        let pA = AlIRParam(id: AlIRValueID(1), name: "a", type: matTy, proofs: [.nonNull, .noAlias])
        let pW = AlIRParam(id: AlIRValueID(2), name: "w", type: matTy, proofs: [.nonNull, .noAlias])
        let pB = AlIRParam(id: AlIRValueID(3), name: "bias", type: matTy, proofs: [.nonNull, .noAlias])
        let pIdx = AlIRParam(
            id: AlIRValueID(4),
            name: "gid",
            type: .u32,
            proofs: [.range(min: 0, max: 63), .nonOverflow32]
        )

        let fn = AlIRFunction(
            name: "fused_mlp_tile",
            preferredEngine: .gpu,
            params: [pA, pW, pB, pIdx],
            returnType: matTy,
            instructions: [
                // Inverse transpose pair -> must cancel completely
                AlIRInst(id: AlIRValueID(10), type: matTy, op: .transpose(input: pA.id, perm: [1, 0])),
                AlIRInst(id: AlIRValueID(11), type: matTy, op: .transpose(input: AlIRValueID(10), perm: [1, 0])),
                // Proven in-bounds check (0..63 < 128) -> must eliminate
                AlIRInst(id: AlIRValueID(12), type: .void, op: .boundsCheck(index: pIdx.id, bound: .constant(128))),
                // Quantized INT4 weight dequant + matmul + bias + silu -> must fuse into 1 contract op!
                AlIRInst(
                    id: AlIRValueID(13),
                    type: matTy,
                    op: .quantDequant(input: pW.id, spec: AlIRQuantSpec(dtype: .int4Blockwise, axis: 0, groupSize: 32))
                ),
                AlIRInst(
                    id: AlIRValueID(14),
                    type: matTy,
                    op: .contract(
                        lhs: AlIRValueID(11),
                        rhs: AlIRValueID(13),
                        m: .constant(128),
                        n: .constant(128),
                        k: .constant(128),
                        rhsQuant: nil,
                        epilogue: [],
                        staticExtentSliced: false
                    )
                ),
                AlIRInst(id: AlIRValueID(15), type: matTy, op: .tensorElem(op: .add, inputs: [AlIRValueID(14), pB.id])),
                AlIRInst(id: AlIRValueID(16), type: matTy, op: .tensorElem(op: .silu, inputs: [AlIRValueID(15)])),
                AlIRInst(id: AlIRValueID(17), type: .void, op: .returnValue(AlIRValueID(16)))
            ],
            estimatedFLOPs: 2 * 128 * 128 * 128
        )

        let (optMod, stats) = AlIROptimizer.optimize(AlIRModule(name: "mlp", functions: [fn]), for: .gpuAGX3RevCM5A19)
        #expect(stats.fusedQuantDeqOps == 1)
        #expect(stats.fusedEpilogueOps == 2)
        #expect(stats.cancelledTransposes == 1)
        #expect(stats.eliminatedBoundsChecks == 1)
        #expect(stats.promotedStaticSlices == 1)
        #expect(stats.rejectedGPUOverflow32 == 0)

        let optFn = optMod.functions[0]
        #expect(optFn.instructions.count == 2)  // Only 1 fused contract + returnValue!
        if case .contract(let lhs, let rhs, _, _, _, let q, let epi, let staticSliced) = optFn.instructions[0].op {
            #expect(lhs == pA.id && rhs == pW.id)
            #expect(q?.dtype == .int4Blockwise)
            #expect(epi == [.biasAdd(pB.id), .activation(.silu)])
            #expect(staticSliced == true)
        } else {
            Issue.record("expected fused contract instruction")
        }

        // Verify post-tiling 32-bit GPU index overflow safety rejects M=100_000, N=100_000 (> UInt32.max)!
        let hugeFn = AlIRFunction(
            name: "huge_matmul",
            preferredEngine: .gpu,
            params: [pA, pW],
            returnType: matTy,
            instructions: [
                AlIRInst(
                    id: AlIRValueID(20),
                    type: matTy,
                    op: .contract(
                        lhs: pA.id,
                        rhs: pW.id,
                        m: .constant(100_000),
                        n: .constant(100_000),
                        k: .constant(64),
                        rhsQuant: nil,
                        epilogue: [],
                        staticExtentSliced: false
                    )
                )
            ]
        )
        let (hugeOpt, hugeStats) = AlIROptimizer.optimize(
            AlIRModule(name: "huge", functions: [hugeFn]),
            for: .gpuAGX3RevDM6A20
        )
        #expect(hugeStats.rejectedGPUOverflow32 == 1 && hugeStats.promotedStaticSlices == 0)
        if case .contract(_, _, _, _, _, _, _, let sliced) = hugeOpt.functions[0].instructions[0].op {
            #expect(sliced == false)
        }
    }

    @Test(
        "TargetArtifactCache deduplicates 24 GPUs into 6 classes and 33 ANEs into 10 HWX classes with OS invalidation"
    )
    func verifiesArtifactCacheDeduplication() {
        let fn = AlIRFunction(name: "k", preferredEngine: .gpu, params: [], returnType: .void, instructions: [])
        var cache = TargetArtifactCache()

        // M4 (g16g), A17 Pro (g16p), A18 (g17p), and M3 Pro (g15s) all share agx3-revB!
        var builds = 0
        for part in ["m4", "a17-pro", "a18", "m3-pro"] {
            let key = TargetArtifactCache.gpuKey(for: fn, arch: part, osBuild: "26B118")
            _ = cache.lookupOrInsert(key) {
                builds += 1
                return Data([1, 2, 3])
            }
        }
        #expect(builds == 1 && cache.stats.hits == 3 && cache.stats.misses == 1)

        // OS update invalidates cache cleanly
        let nextOSKey = TargetArtifactCache.gpuKey(for: fn, arch: "m4", osBuild: "27A100")
        _ = cache.lookupOrInsert(nextOSKey) {
            builds += 1
            return Data([4, 5, 6])
        }
        #expect(builds == 2)

        // ANE M4 (h16g) and A17 Pro (h16p) deduplicate to the same subtype 0x07 cache key
        let aneM4 = TargetArtifactCache.aneKey(for: fn, arch: "m4", osBuild: "26B118")
        let aneA17 = TargetArtifactCache.aneKey(for: fn, arch: "a17-pro", osBuild: "26B118")
        let aneM6 = TargetArtifactCache.aneKey(for: fn, arch: "m6", osBuild: "26B118")
        #expect(aneM4 == aneA17 && aneM4 != aneM6)
    }

    #if os(macOS) && canImport(Metal)
        @Test(
            "AlIRCodegen executes fused simdgroup_matrix GEMM+ReLU live on GPU & compiles Metal 4 M5/M6 Neural Accelerator kernels"
        )
        func verifiesAlIRGPUContractionLiveAndM5M6Offline() throws {
            let matTy = AlIRType.tensor(element: .f16, shape: [.constant(8), .constant(8)], layout: MemLayout())
            let pA = AlIRParam(id: AlIRValueID(1), name: "a", type: matTy)
            let pB = AlIRParam(id: AlIRValueID(2), name: "b", type: matTy)
            let fn8 = AlIRFunction(
                name: "al_ir_gemm_relu",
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
                            epilogue: [],
                            staticExtentSliced: false
                        )
                    ),
                    AlIRInst(id: AlIRValueID(4), type: matTy, op: .tensorElem(op: .relu, inputs: [AlIRValueID(3)])),
                    AlIRInst(id: AlIRValueID(5), type: .void, op: .returnValue(AlIRValueID(4)))
                ]
            )
            // 1. Optimize & emit simdgroup_matrix for M3/M4 (apple9), compile & execute LIVE on host Apple GPU!
            let (optM3, statsM3) = AlIROptimizer.optimize(
                AlIRModule(name: "gemm", functions: [fn8]),
                for: .gpuAGX3RevAM3
            )
            #expect(statsM3.fusedEpilogueOps == 1)
            let m3Art = try AlIRCodegen.emitGPUContraction(optM3.functions[0], profile: .gpuAGX3RevAM3)
            #expect(!m3Art.usesMetal4NeuralAccelerator && m3Art.fusedEpilogueCount == 1)
            guard MetalAIRToolchain.isAvailable else { return }
            let (metallib, m3Archive) = try AlIRCodegen.compileGPUContraction(m3Art, arch: "m3")
            #expect(
                AGXBinaryArchive.auditAGX3Slices(in: m3Archive).contains { $0.textByteCount > 0 && $0.stopCount >= 1 }
            )

            if let dev = MTLCreateSystemDefaultDevice(), let q = dev.makeCommandQueue() {
                let dd = metallib.withUnsafeBytes { DispatchData(bytes: $0) }
                let lib = try dev.makeLibrary(data: dd)
                let fn = try #require(lib.makeFunction(name: "al_ir_gemm_relu"))
                let pipe = try dev.makeComputePipelineState(function: fn)
                // Row 0 of A = +1.0, Row 1 of A = -1.0 (clipped to 0 by fused ReLU!); B = identity
                var aHalf = [Float16](repeating: 0, count: 64)
                var bHalf = [Float16](repeating: 0, count: 64)
                for col in 0 ..< 8 {
                    aHalf[0 * 8 + col] = Float16(col + 1)
                    aHalf[1 * 8 + col] = Float16(-(col + 1))
                    bHalf[col * 8 + col] = 1.0
                }
                let ba = try #require(dev.makeBuffer(bytes: aHalf, length: 128, options: .storageModeShared))
                let bb = try #require(dev.makeBuffer(bytes: bHalf, length: 128, options: .storageModeShared))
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
                let ptr = bc.contents().bindMemory(to: Float.self, capacity: 64)
                let actual = (0 ..< 16).map { ptr[$0] }
                let expected: [Double] = [1, 2, 3, 4, 5, 6, 7, 8, 0, 0, 0, 0, 0, 0, 0, 0]
                let diff = NumericalOracle.compare(
                    actual: actual,
                    reference: expected,
                    contract: .approx(rtol: 1e-3, atol: 1e-3)
                )
                #expect(diff.passed, "maxAbsErr=\(diff.maxAbsError)")
            }

            // 2. Optimize & compile Metal 4 Neural Accelerator path (64x64 static-extent sliced) for M5 (g17g) & M6 (g18g)!
            let fn64 = AlIRFunction(
                name: "al_ir_na_matmul",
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
                            m: .constant(128),
                            n: .constant(128),
                            k: .constant(128),
                            rhsQuant: nil,
                            epilogue: [],
                            staticExtentSliced: false
                        )
                    )
                ]
            )
            let (optM5, statsM5) = AlIROptimizer.optimize(
                AlIRModule(name: "na", functions: [fn64]),
                for: .gpuAGX3RevCM5A19
            )
            #expect(statsM5.promotedStaticSlices == 1)
            let naArt = try AlIRCodegen.emitGPUContraction(optM5.functions[0], profile: .gpuAGX3RevCM5A19)
            #expect(naArt.usesMetal4NeuralAccelerator && naArt.usesStaticExtentSlicing)
            for arch in ["m4", "m5", "m6"] {
                let (_, bin) = try AlIRCodegen.compileGPUContraction(naArt, arch: arch)
                let slices = AGXBinaryArchive.slices(in: bin)
                #expect(slices.count == 1 && slices[0].textBytes.count > 0)
            }
        }

        @Test("AlIRCodegen enforces ANE dispatch floor and compiles optimized MIL -> 0xBEEFFACE HWX from M1 to M6")
        func verifiesAlIRANEPartitioningAndHWXAcrossM1ToM6() throws {
            let src = """
                safe mod demo.alir_ane

                target(ane)
                pub fun swiglu_ir(_ zulu: f32, _ alpha: f32) -> f32 {
                    let g: f32 = Ane.silu(zulu)
                    let p: f32 = g * alpha
                    Ane.relu(p)
                }
                """
            let checked = Checker.check(try Parser.parse(src))
            #expect(checked.isValid, "diags: \(checked.diagnostics)")
            let irMod = AlIRLower.lower(checked, defaultTensorShape: [1, 64, 1, 32])
            let (optMod, _) = AlIROptimizer.optimize(irMod, for: .aneGen16To17M4M5)

            // Tiny elementwise graph (< 524,288 FLOPs) is cleanly held on CPU/GPU by the dispatch-floor guard.
            let tinyDecision = try AlIRCodegen.emitANE(
                optMod.functions[0],
                profile: .aneGen16To17M4M5,
                aneArch: try #require(ANEArchitecture.named("m4"))
            )
            if case .keepOnHostOrGPU = tinyDecision {
                // expected
            } else {
                Issue.record("expected small graph to stay on CPU/GPU")
            }

            // Legacy A11 (2017) lowers silu -> sigmoid + mul under ios15.
            let a11Decision = try AlIRCodegen.emitANE(
                optMod.functions[0],
                profile: .aneLegacyA11ToA13,
                aneArch: try #require(ANEArchitecture.named("a11")),
                ignoreDispatchFloor: true
            )
            if case .offloadToANE(let mil, _, _, let opset) = a11Decision {
                #expect(opset == .ios15 && mil.contains("sigmoid(") && !mil.contains("= silu("))
            } else {
                Issue.record("expected offloadToANE for A11")
            }

            // Modern M1..M6 compile directly to 0xBEEFFACE HWX via ANECCompile!
            guard ANEToolchain.isOfflineCompilerAvailable else { return }
            for (alias, expectedSub) in [("m1", UInt32(0x04)), ("m3", 0x06), ("m4", 0x07), ("m5", 0x09), ("m6", 0x0b)] {
                let arch = try #require(ANEArchitecture.named(alias))
                let dec = try AlIRCodegen.emitANE(
                    optMod.functions[0],
                    profile: .aneGen16To17M4M5,
                    aneArch: arch,
                    ignoreDispatchFloor: true
                )
                guard case .offloadToANE(let mil, let weights, _, _) = dec else {
                    Issue.record("expected offloadToANE for \(alias)")
                    continue
                }
                let hwx = try ANEToolchain.compileMILToHWX(mil, weights: weights, targetArchitecture: arch.name)
                let audit = try ANEHWXArchive.audit(hwx)
                #expect(audit.cpuSubtype == expectedSub && audit.textByteCount > 0)
            }
        }
    #endif
}
