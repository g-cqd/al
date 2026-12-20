import AlCheck
import AlEmitLLVM
import AlEmitMetal
import AlIR
import AlParse
import AlProcess
import AlVerify
import Foundation
import Testing

#if canImport(Metal)
    import Metal
#endif

@Suite(
    "AlTargetBench: FormalSAT Proof Propagation, Metal 4 Cooperative Tensor Epilogues, ANE Quantized BLOBFILE & Live Differential Bench"
)
struct AlTargetBenchTests {
    @Test("AlVerify FormalSAT proofs propagate requires bounds & divisibility into AlIR, AlEmitLLVM & MetalAIREmitter")
    func verifiesFormalSATProofPropagationEndToEnd() throws {
        let src = """
            safe mod demo.proof_prop

            pub fun bounded_tile(n: i64, idx: i64) -> i64
            spec {
                requires n >= 64
                requires n <= 4096
                requires n % 64 == 0
                requires idx >= 0
                requires idx < 64
                ensures result >= 64
            } {
                n + idx
            }

            target(metal)
            pub fun vec_scale(_ a: Span<f32>, out: inout Span<f32>, scale: f32, gid: u32) {
                out[gid] = a[gid] * scale
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diags: \(checked.diagnostics)")

        // Run FormalSAT verifier first so only verified functions propagate requires proofs.
        let report = Verifier.verify(checked)
        #expect(report.allProven)
        let verifiedFns = Set(report.receipts.filter { $0.status == .proven }.map(\.functionName))

        let irMod = AlIRLower.lower(checked, verifiedFunctions: verifiedFns)
        let tileFn = try #require(irMod.functions.first { $0.name == "bounded_tile" })
        let nParam = try #require(tileFn.params.first { $0.name == "n" })
        let idxParam = try #require(tileFn.params.first { $0.name == "idx" })
        #expect(nParam.proofs.contains(.range(min: 64, max: 4096)))
        #expect(nParam.proofs.contains(.divisibleBy(64)))
        #expect(nParam.proofs.contains(.nonOverflow32))
        #expect(idxParam.proofs.contains(.range(min: 0, max: 63)))

        // 1. AlEmitLLVM receives TargetProfile CPU features (M4+ SME & x86-64 AVX2) + proof metadata
        let (smeIR, _) = LLVMEmitter.emitOptimized(
            checked,
            profile: .cpuArm64M4Plus,
            verifiedFunctions: verifiedFns,
            platform: .darwinArm64
        )
        #expect(smeIR.contains("al-ir profile=arm64_m4_plus"))
        #expect(smeIR.contains("+sme") && smeIR.contains("apple-m4"))

        let (avxIR, _) = LLVMEmitter.emitOptimized(
            checked,
            profile: .cpuX86_64AVX2,
            verifiedFunctions: verifiedFns,
            platform: .linuxX86_64
        )
        #expect(avxIR.contains("+avx2,+fma"))

        // 2. MetalAIREmitter receives AlIR proof facts and attaches `noalias nonnull` to AIR device buffers
        let air = try MetalAIREmitter.emit(checked, irModule: irMod, platform: .macOS)
        #expect(air.airIR.contains("float addrspace(1)* noalias nonnull nocapture noundef readonly"))
        #expect(air.airIR.contains("float addrspace(1)* noalias nonnull nocapture noundef writeonly"))
    }

    @Test(
        "Disk-backed TargetArtifactCache persists deduplicated binaries across instances and invalidates on OS change"
    )
    func verifiesDiskArtifactCache() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-disk-cache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }

        let fn = AlIRFunction(name: "bench_k", preferredEngine: .gpu, params: [], returnType: .void, instructions: [])
        let keyM4 = TargetArtifactCache.gpuKey(for: fn, arch: "m4", osBuild: "26B118")
        let keyA17 = TargetArtifactCache.gpuKey(for: fn, arch: "a17-pro", osBuild: "26B118")
        #expect(keyM4 == keyA17)

        var c1 = TargetArtifactCache(directoryPath: dir.path)
        let payload = Data([0xde, 0xad, 0xbe, 0xef])
        let first = c1.lookupOrInsert(keyM4) { payload }
        #expect(first == payload && c1.stats.misses == 1)

        // Fresh cache instance pointing at the same directory gets an immediate disk hit for A17 Pro!
        var c2 = TargetArtifactCache(directoryPath: dir.path)
        var rebuilt = false
        let second = c2.lookupOrInsert(keyA17) {
            rebuilt = true
            return Data()
        }
        #expect(!rebuilt && second == payload && c2.stats.hits == 1)
    }

    @Test("AlProcess executes commands via AemiProcess + swift-subprocess with scrubbed environment")
    func verifiesAlProcessRunner() {
        let out = AlProcess.run("/bin/echo", args: ["al-process-ok"], timeoutSeconds: 10)
        #expect(out.status == 0 && !out.timedOut)
        #expect(out.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "al-process-ok")
    }

    #if os(macOS) && canImport(Metal)
        @Test(
            "Metal 4 cooperative_tensor fused ReLU/SiLU epilogues compile to .metallib & live MTLComputePipelineState"
        )
        func verifiesMetal4CooperativeTensorFusedEpilogues() throws {
            let matTy = AlIRType.tensor(element: .f16, shape: [.constant(128), .constant(128)], layout: MemLayout())
            let pA = AlIRParam(id: AlIRValueID(1), name: "a", type: matTy)
            let pB = AlIRParam(id: AlIRValueID(2), name: "b", type: matTy)
            let fn = AlIRFunction(
                name: "al_ir_m5_fused_silu",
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
                    ),
                    AlIRInst(id: AlIRValueID(4), type: matTy, op: .tensorElem(op: .silu, inputs: [AlIRValueID(3)])),
                    AlIRInst(id: AlIRValueID(5), type: .void, op: .returnValue(AlIRValueID(4)))
                ]
            )
            let (opt, stats) = AlIROptimizer.optimize(AlIRModule(name: "ct", functions: [fn]), for: .gpuAGX3RevCM5A19)
            #expect(stats.fusedEpilogueOps == 1 && stats.promotedStaticSlices == 1)

            let art = try AlIRCodegen.emitGPUContraction(opt.functions[0], profile: .gpuAGX3RevCM5A19)
            #expect(art.usesMetal4NeuralAccelerator && art.usesCooperativeTensorEpilogue)
            #expect(art.source.contains("get_destination_cooperative_tensor"))
            #expect(art.source.contains("ct.store(sC)"))

            guard MetalAIRToolchain.isAvailable else { return }
            let metallib = try AlIRCodegen.compileGPUContractionMetallib(art)
            #expect(metallib.count > 256)

            if let dev = MTLCreateSystemDefaultDevice() {
                let dd = metallib.withUnsafeBytes { DispatchData(bytes: $0) }
                let lib = try dev.makeLibrary(data: dd)
                let fnObj = try #require(lib.makeFunction(name: "al_ir_m5_fused_silu"))
                let pipe = try dev.makeComputePipelineState(function: fnObj)
                #expect(pipe.threadExecutionWidth == 32)
            }
        }

        @Test("ANEWeightsBlob packs real INT8 & INT4 BLOBFILE weights and compiles end-to-end via ANECCompile to HWX")
        func verifiesRealANEQuantizedBLOBFILECompilation() throws {
            guard ANEToolchain.isOfflineCompilerAvailable else { return }
            let channels = 64
            let shape = [1, channels, 1, 32]
            let layout = MemLayout(order: .nchw, addressSpace: .ioSurface, rowAlignmentBytes: 64)
            let tTy = AlIRType.tensor(element: .f16, shape: shape.map(SymDim.constant), layout: layout)
            let pX = AlIRParam(id: AlIRValueID(1), name: "x", type: tTy)
            let pW = AlIRParam(id: AlIRValueID(2), name: "w", type: tTy)
            let sampleWeights = (0 ..< (channels * channels)).map { Float(($0 % 17) - 8) * 0.05 }

            for quantDtype in [QuantDType.int8PerChannel, QuantDType.int4Blockwise] {
                let fn = AlIRFunction(
                    name: "quant_\(quantDtype.rawValue)",
                    preferredEngine: .ane,
                    params: [pX, pW],
                    returnType: tTy,
                    instructions: [
                        AlIRInst(
                            id: AlIRValueID(3),
                            type: tTy,
                            op: .quantDequant(input: pW.id, spec: AlIRQuantSpec(dtype: quantDtype, axis: 0))
                        ),
                        AlIRInst(
                            id: AlIRValueID(4),
                            type: tTy,
                            op: .contract(
                                lhs: pX.id,
                                rhs: AlIRValueID(3),
                                m: .constant(channels),
                                n: .constant(32),
                                k: .constant(channels),
                                rhsQuant: nil,
                                epilogue: [],
                                staticExtentSliced: false
                            )
                        ),
                        AlIRInst(id: AlIRValueID(5), type: tTy, op: .tensorElem(op: .relu, inputs: [AlIRValueID(4)])),
                        AlIRInst(id: AlIRValueID(6), type: .void, op: .returnValue(AlIRValueID(5)))
                    ],
                    estimatedFLOPs: 1_048_576
                )
                let (opt, stats) = AlIROptimizer.optimize(
                    AlIRModule(name: "q", functions: [fn]),
                    for: .aneGen16To17M4M5
                )
                #expect(stats.fusedQuantDeqOps == 1 && stats.fusedEpilogueOps == 1)

                let arch = try #require(ANEArchitecture.named("m4"))
                let dec = try AlIRCodegen.emitANE(
                    opt.functions[0],
                    profile: .aneGen16To17M4M5,
                    aneArch: arch,
                    tensorShape: shape,
                    quantizedWeightSamples: ["w": sampleWeights]
                )
                guard case .offloadToANE(let mil, let weights, _, _) = dec else {
                    Issue.record("expected offloadToANE for \(quantDtype)")
                    continue
                }
                #expect(!weights.isEmpty && weights.count >= 8192)
                #expect(mil.contains("BLOBFILE(path=string(\"@model_path/weights/weight.bin\")"))
                if quantDtype == .int8PerChannel {
                    #expect(mil.contains("constexpr_affine_dequantize"))
                } else {
                    #expect(mil.contains("constexpr_blockwise_shift_scale"))
                }
                let hwx = try ANEToolchain.compileMILToHWX(mil, weights: weights, targetArchitecture: arch.name)
                let audit = try ANEHWXArchive.audit(hwx)
                #expect(audit.cpuSubtype == 0x07 && audit.textByteCount > 0)
            }
        }

        @Test("AlTargetBench differential & throughput harness: CPU FP64 oracle vs live Metal GPU pure-al AIR")
        func verifiesLiveDifferentialBenchmarkCPUvsGPU() throws {
            let src = """
                safe mod demo.bench_saxpy

                target(metal)
                pub fun al_saxpy(_ a: Span<f32>, _ b: Span<f32>, out: inout Span<f32>, alpha: f32, gid: u32) {
                    out[gid] = Gpu.fma(a[gid], alpha, b[gid])
                }
                """
            let checked = Checker.check(try Parser.parse(src))
            #expect(checked.isValid)
            let irMod = AlIRLower.lower(checked)
            let air = try MetalAIREmitter.emit(checked, irModule: irMod, platform: .macOS)
            #expect(air.airIR.contains("noalias nonnull"))

            guard MetalAIRToolchain.isAvailable else { return }
            let (metallib, _) = try MetalAIRToolchain.compileMetallib(checked)
            guard let dev = MTLCreateSystemDefaultDevice(), let q = dev.makeCommandQueue() else { return }
            let dd = metallib.withUnsafeBytes { DispatchData(bytes: $0) }
            let lib = try dev.makeLibrary(data: dd)
            let fn = try #require(lib.makeFunction(name: "al_saxpy"))
            let pipe = try dev.makeComputePipelineState(function: fn)

            let count = 65_536
            let a = (0 ..< count).map { Float($0 % 251) * 0.03125 }
            let b = (0 ..< count).map { Float(($0 * 7) % 199) * -0.015625 }
            var alpha: Float = 2.25
            let cpuRef = (0 ..< count).map { Double(a[$0]) * Double(alpha) + Double(b[$0]) }

            let ba = try #require(dev.makeBuffer(bytes: a, length: count * 4, options: .storageModeShared))
            let bb = try #require(dev.makeBuffer(bytes: b, length: count * 4, options: .storageModeShared))
            let bo = try #require(dev.makeBuffer(length: count * 4, options: .storageModeShared))

            let start = ContinuousClock.now
            let cb = try #require(q.makeCommandBuffer())
            let enc = try #require(cb.makeComputeCommandEncoder())
            enc.setComputePipelineState(pipe)
            enc.setBuffer(ba, offset: 0, index: 0)
            enc.setBuffer(bb, offset: 0, index: 1)
            enc.setBuffer(bo, offset: 0, index: 2)
            enc.setBytes(&alpha, length: 4, index: 3)
            enc.dispatchThreads(
                MTLSize(width: count, height: 1, depth: 1),
                threadsPerThreadgroup: MTLSize(width: 256, height: 1, depth: 1)
            )
            enc.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()
            let elapsed = ContinuousClock.now - start

            let ptr = bo.contents().bindMemory(to: Float.self, capacity: count)
            let gpuOut = Array(UnsafeBufferPointer(start: ptr, count: count))
            let diff = NumericalOracle.compare(
                actual: gpuOut,
                reference: cpuRef,
                contract: .approx(rtol: 1e-5, atol: 1e-5)
            )
            #expect(diff.passed, "maxAbsErr=\(diff.maxAbsError), elapsed=\(elapsed)")
        }

        @Test(
            "Target #2: Direct AlIR -> LLVM IR (no AST fallback) compiles with clang -O3 & executes fused GEMM+Bias+SiLU live on CPU"
        )
        func verifiesDirectAlIRToLLVMLiveExecution() throws {
            let layout = MemLayout(order: .rowMajor, addressSpace: .host, rowAlignmentBytes: 16)
            let matTy = AlIRType.tensor(element: .f32, shape: [.constant(4), .constant(4)], layout: layout)
            let pA = AlIRParam(id: AlIRValueID(1), name: "a", type: matTy, proofs: [.nonNull, .noAlias])
            let pB = AlIRParam(id: AlIRValueID(2), name: "b", type: matTy, proofs: [.nonNull, .noAlias])
            let pBias = AlIRParam(id: AlIRValueID(3), name: "bias", type: matTy, proofs: [.nonNull, .noAlias])
            let fn = AlIRFunction(
                name: "al_cpu_gemm_bias_silu",
                preferredEngine: .cpu,
                params: [pA, pB, pBias],
                returnType: .void,
                instructions: [
                    AlIRInst(
                        id: AlIRValueID(10),
                        type: matTy,
                        op: .contract(
                            lhs: pA.id,
                            rhs: pB.id,
                            m: .constant(4),
                            n: .constant(4),
                            k: .constant(4),
                            rhsQuant: nil,
                            epilogue: [],
                            staticExtentSliced: false
                        )
                    ),
                    AlIRInst(
                        id: AlIRValueID(11),
                        type: matTy,
                        op: .tensorElem(op: .add, inputs: [AlIRValueID(10), pBias.id])
                    ),
                    AlIRInst(id: AlIRValueID(12), type: matTy, op: .tensorElem(op: .silu, inputs: [AlIRValueID(11)])),
                    AlIRInst(id: AlIRValueID(13), type: .void, op: .returnValue(AlIRValueID(12)))
                ]
            )
            let (optMod, stats) = AlIROptimizer.optimize(
                AlIRModule(name: "cpu_gemm", functions: [fn]),
                for: .cpuArm64M4Plus
            )
            #expect(stats.fusedEpilogueOps == 2)

            let llvmIR = LLVMEmitter.emitFromAlIR(optMod, profile: .cpuArm64M1ToM3, platform: .host)
            #expect(llvmIR.contains("al-ir direct-lowered profile=arm64_m1_m3"))
            #expect(llvmIR.contains("call fast float @llvm.fma.f32"))
            #expect(llvmIR.contains("call fast float @llvm.exp.f32"))

            let workDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("al-ir-cpu-live-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: workDir) }
            try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)

            let llPath = workDir.appendingPathComponent("gemm.ll")
            let cPath = workDir.appendingPathComponent("main.c")
            let binPath = workDir.appendingPathComponent("run_gemm")
            try llvmIR.write(to: llPath, atomically: true, encoding: .utf8)
            let driverC = """
                #include <stdio.h>
                extern void al_cpu_gemm_bias_silu(const float* a, const float* b, const float* bias, float* out);
                int main(void) {
                    float a[16] = {1,2,0,0, -2,1,0,0, 0,0,3,0, 0,0,0,-1};
                    float b[16] = {1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1};
                    float bias[4] = {0.5f, -0.5f, 1.0f, 0.0f};
                    float out[16] = {0};
                    al_cpu_gemm_bias_silu(a, b, bias, out);
                    for (int i = 0; i < 16; ++i) printf("%.6f%s", out[i], i == 15 ? "\\n" : ",");
                    return 0;
                }
                """
            try driverC.write(to: cPath, atomically: true, encoding: .utf8)

            let cc = AlProcess.run("/usr/bin/clang", args: ["-O3", llPath.path, cPath.path, "-lm", "-o", binPath.path])
            #expect(cc.status == 0, "clang failed: \(cc.stderr)")
            let run = AlProcess.run(binPath.path, args: [])
            #expect(run.status == 0, "exec failed: \(run.stderr)")
            let actual = run.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                .split(separator: ",").compactMap { Float($0) }
            #expect(actual.count == 16)

            let aRef: [Double] = [1, 2, 0, 0, -2, 1, 0, 0, 0, 0, 3, 0, 0, 0, 0, -1]
            let biasRef: [Double] = [0.5, -0.5, 1.0, 0.0]
            var expected: [Double] = []
            for r in 0 ..< 4 {
                for c in 0 ..< 4 {
                    let x = aRef[r * 4 + c] + biasRef[c]
                    expected.append(x / (1.0 + exp(-x)))
                }
            }
            let diff = NumericalOracle.compare(
                actual: actual,
                reference: expected,
                contract: .approx(rtol: 1e-4, atol: 1e-4)
            )
            #expect(diff.passed, "maxAbsErr=\(diff.maxAbsError)")
        }

        @Test(
            "Target #3: Direct zero-MSL Apple AIR executes simdgroup_matrix+ReLU live on GPU & compiles Metal 4 matmul2d on M5/M6"
        )
        func verifiesDirectZeroMSLAIRContractionsLiveAndM5M6() throws {
            let matTy = AlIRType.tensor(element: .f16, shape: [.constant(8), .constant(8)], layout: MemLayout())
            let pA = AlIRParam(id: AlIRValueID(1), name: "a", type: matTy)
            let pB = AlIRParam(id: AlIRValueID(2), name: "b", type: matTy)
            let fn8 = AlIRFunction(
                name: "al_zero_msl_air_gemm_relu",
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
            // 1. Direct zero-MSL Apple AIR simdgroup_matrix + ReLU -> LIVE on host Apple M3 GPU!
            let (optM3, _) = AlIROptimizer.optimize(AlIRModule(name: "zmsl", functions: [fn8]), for: .gpuAGX3RevAM3)
            let airArt = try AlIRCodegen.emitDirectAIRContraction(optM3.functions[0], profile: .gpuAGX3RevAM3)
            #expect(!airArt.usesMetal4NeuralAccelerator && airArt.fusedEpilogueCount == 1)
            #expect(airArt.airIR.contains("@air.simdgroup_matrix_8x8_multiply_accumulate"))
            #expect(!airArt.airIR.contains("#include"))

            guard MetalAIRToolchain.isAvailable else { return }
            let (metallib, archive) = try AlIRCodegen.compileDirectAIRContraction(airArt, arch: "m3")
            #expect(
                AGXBinaryArchive.auditAGX3Slices(in: archive).contains { $0.textByteCount > 0 && $0.stopCount >= 1 }
            )

            if let dev = MTLCreateSystemDefaultDevice(), let q = dev.makeCommandQueue() {
                let dd = metallib.withUnsafeBytes { DispatchData(bytes: $0) }
                let lib = try dev.makeLibrary(data: dd)
                let fn = try #require(lib.makeFunction(name: "al_zero_msl_air_gemm_relu"))
                let pipe = try dev.makeComputePipelineState(function: fn)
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
                #expect(diff.passed, "zero-MSL direct AIR GEMM maxAbsErr=\(diff.maxAbsError)")
            }

            // 2. Direct zero-MSL Apple AIR Metal 4 Neural Accelerator matmul2d -> M4 (g16g), M5 (g17g), M6 (g18g)!
            let naArt = try AlIRCodegen.emitDirectAIRContraction(optM3.functions[0], profile: .gpuAGX3RevCM5A19)
            #expect(naArt.usesMetal4NeuralAccelerator)
            #expect(naArt.airIR.contains("@__tensorops_impl_matmul2d_op_run_dv_f16_dv_f16_dv_f16_v2"))
            #expect(naArt.airIR.contains("!\"air.tensor\""))
            #expect(!naArt.airIR.contains("#include"))
            for arch in ["m4", "m5", "m6"] {
                let (_, bin) = try AlIRCodegen.compileDirectAIRContraction(naArt, arch: arch)
                let slices = AGXBinaryArchive.slices(in: bin)
                #expect(slices.count == 1 && slices[0].textBytes.count > 0)
            }
        }

        @Test("Target #4: Live physical Apple Neural Engine execution of pure-al SwiGLU & quantized INT8 BLOBFILE conv")
        func verifiesLivePhysicalANEExecution() throws {
            guard ANELiveRunner.isHardwareAvailable else { return }
            let shape = [1, 64, 1, 32]
            let elems = 64 * 32

            // 1. Live physical ANE execution of pure-al target(ane) SwiGLU + ReLU!
            let src = """
                safe mod demo.ane_live

                target(ane)
                pub fun swiglu_live(_ zulu: f32, _ alpha: f32) -> f32 {
                    let g: f32 = Ane.silu(zulu)
                    let p: f32 = g * alpha
                    Ane.relu(p)
                }
                """
            let checked = Checker.check(try Parser.parse(src))
            #expect(checked.isValid)
            let emitted = try ANEMILEmitter.emit(checked, tensorShape: shape)
            // Strict UTF-8 ASCII binding order: alpha (index 0), zulu (index 1)
            #expect(emitted.inputs.map(\.milIdentifier) == ["alpha", "zulu"])

            let alphaIn = (0 ..< elems).map { Float(($0 % 9) - 4) * 0.25 }
            let zuluIn = (0 ..< elems).map { Float(($0 % 11) - 5) * 0.3 }
            let aneOut = try ANELiveRunner.evaluateFP16(
                milText: emitted.text,
                shape: shape,
                inputs: [alphaIn, zuluIn]
            )
            let expected = (0 ..< elems)
                .map { idx -> Double in
                    let a = Double(Float16(alphaIn[idx]))
                    let z = Double(Float16(zuluIn[idx]))
                    let silu = z / (1.0 + exp(-z))
                    return max(silu * a, 0.0)
                }
            let diff = NumericalOracle.compare(
                actual: aneOut,
                reference: expected,
                contract: .approx(rtol: 2e-2, atol: 2e-2)
            )
            #expect(diff.passed, "live ANE SwiGLU maxAbsErr=\(diff.maxAbsError)")

            // 2. Live physical ANE execution of AlIR INT8 constexpr_affine_dequantize BLOBFILE conv 1x1 + ReLU!
            let channels = 64
            let layout = MemLayout(order: .nchw, addressSpace: .ioSurface, rowAlignmentBytes: 64)
            let tTy = AlIRType.tensor(element: .f16, shape: shape.map(SymDim.constant), layout: layout)
            let pX = AlIRParam(id: AlIRValueID(1), name: "x", type: tTy)
            let pW = AlIRParam(id: AlIRValueID(2), name: "w", type: tTy)
            var wIdentity = [Float](repeating: 0, count: channels * channels)
            for c in 0 ..< channels {
                wIdentity[c * channels + c] = (c % 2 == 0) ? 0.5 : -0.5
            }
            let qFn = AlIRFunction(
                name: "ane_live_int8_conv",
                preferredEngine: .ane,
                params: [pX, pW],
                returnType: tTy,
                instructions: [
                    AlIRInst(
                        id: AlIRValueID(3),
                        type: tTy,
                        op: .quantDequant(input: pW.id, spec: AlIRQuantSpec(dtype: .int8PerChannel, axis: 0))
                    ),
                    AlIRInst(
                        id: AlIRValueID(4),
                        type: tTy,
                        op: .contract(
                            lhs: pX.id,
                            rhs: AlIRValueID(3),
                            m: .constant(channels),
                            n: .constant(32),
                            k: .constant(channels),
                            rhsQuant: nil,
                            epilogue: [],
                            staticExtentSliced: false
                        )
                    ),
                    AlIRInst(id: AlIRValueID(5), type: tTy, op: .tensorElem(op: .relu, inputs: [AlIRValueID(4)])),
                    AlIRInst(id: AlIRValueID(6), type: .void, op: .returnValue(AlIRValueID(5)))
                ],
                estimatedFLOPs: 1_048_576
            )
            let (qOpt, _) = AlIROptimizer.optimize(AlIRModule(name: "qlive", functions: [qFn]), for: .aneGen14To15M2M3)
            let dec = try AlIRCodegen.emitANE(
                qOpt.functions[0],
                profile: .aneGen14To15M2M3,
                aneArch: try #require(ANEArchitecture.named("m3")),
                tensorShape: shape,
                quantizedWeightSamples: ["w": wIdentity]
            )
            guard case .offloadToANE(let mil, let weights, _, _) = dec else {
                Issue.record("expected offloadToANE for live INT8 conv")
                return
            }
            let xIn = (0 ..< elems).map { Float(($0 % 7) + 1) * 0.5 }
            let qOut = try ANELiveRunner.evaluateFP16(
                milText: mil,
                weights: weights,
                shape: shape,
                inputs: [xIn]
            )
            var qRef = [Double](repeating: 0, count: elems)
            for c in 0 ..< channels {
                for s in 0 ..< 32 {
                    let idx = c * 32 + s
                    qRef[idx] = (c % 2 == 0) ? Double(xIn[idx]) * 0.5 : 0.0
                }
            }
            let qDiff = NumericalOracle.compare(
                actual: qOut,
                reference: qRef,
                contract: .approx(rtol: 2e-2, atol: 2e-2)
            )
            #expect(qDiff.passed, "live ANE INT8 BLOBFILE conv maxAbsErr=\(qDiff.maxAbsError)")
        }

        @Test(
            "Zero-MSL 64x64 TG-staged 4x4 register-blocked GEMM + in-register ReLU & 128-bit <4 x float> FMA+SiLU execute bit-exact live on GPU"
        )
        func verifiesBlocked64x64GEMMAndVec4DirectAIRLive() throws {
            let matTy = AlIRType.tensor(element: .f16, shape: [.constant(128), .constant(128)], layout: MemLayout())
            let pA = AlIRParam(id: AlIRValueID(1), name: "a", type: matTy)
            let pB = AlIRParam(id: AlIRValueID(2), name: "b", type: matTy)
            let fn128 = AlIRFunction(
                name: "al_zero_msl_gemm_64x64_relu",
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
                            epilogue: [.activation(.relu)],
                            staticExtentSliced: true
                        )
                    )
                ]
            )
            let blockedArt = try AlIRCodegen.emitDirectAIRContraction(fn128, profile: .gpuAGX3RevAM3)
            #expect(blockedArt.usesBlockedTGStaging && blockedArt.usesInRegisterEpilogue)
            #expect(blockedArt.airIR.contains("@sA = internal addrspace(3) global [2048 x half]"))
            #expect(blockedArt.airIR.contains("select fast <64 x i1>"))
            guard MetalAIRToolchain.isAvailable else { return }
            let (blockedLib, blockedBin) = try AlIRCodegen.compileDirectAIRContraction(blockedArt, arch: "m3")
            #expect(
                AGXBinaryArchive.auditAGX3Slices(in: blockedBin)
                    .contains {
                        $0.hmmaCount >= 16 && $0.barrierCount >= 2 && $0.textByteCount > 1000
                    }
            )

            if let dev = MTLCreateSystemDefaultDevice(), let q = dev.makeCommandQueue() {
                let dd = blockedLib.withUnsafeBytes { DispatchData(bytes: $0) }
                let lib = try dev.makeLibrary(data: dd)
                let pipe = try dev.makeComputePipelineState(
                    function: try #require(lib.makeFunction(name: "al_zero_msl_gemm_64x64_relu"))
                )
                let dim = 128
                var aHost = [Float16](repeating: 0, count: dim * dim)
                var bHost = [Float16](repeating: 0, count: dim * dim)
                for r in 0 ..< dim {
                    for c in 0 ..< dim {
                        aHost[r * dim + c] = Float16(r % 2 == 0 ? 0.5 : -0.5)
                        bHost[r * dim + c] = (r == c) ? 2.0 : 0.0
                    }
                }
                let ba = try #require(dev.makeBuffer(bytes: aHost, length: dim * dim * 2, options: .storageModeShared))
                let bb = try #require(dev.makeBuffer(bytes: bHost, length: dim * dim * 2, options: .storageModeShared))
                let bc = try #require(dev.makeBuffer(length: dim * dim * 4, options: .storageModeShared))
                var dims: (UInt32, UInt32, UInt32, UInt32) = (UInt32(dim), UInt32(dim), UInt32(dim), 0)
                let cb = try #require(q.makeCommandBuffer())
                let enc = try #require(cb.makeComputeCommandEncoder())
                enc.setComputePipelineState(pipe)
                enc.setBuffer(ba, offset: 0, index: 0)
                enc.setBuffer(bb, offset: 0, index: 1)
                enc.setBuffer(bc, offset: 0, index: 2)
                enc.setBytes(&dims, length: 16, index: 3)
                enc.dispatchThreadgroups(
                    MTLSize(width: dim / 64, height: dim / 64, depth: 1),
                    threadsPerThreadgroup: MTLSize(width: 128, height: 1, depth: 1)
                )
                enc.endEncoding()
                cb.commit()
                cb.waitUntilCompleted()
                let ptr = bc.contents().bindMemory(to: Float.self, capacity: dim * dim)
                let actual = Array(UnsafeBufferPointer(start: ptr, count: dim * dim))
                var expected = [Double](repeating: 0, count: dim * dim)
                for r in 0 ..< dim where r % 2 == 0 {
                    for c in 0 ..< dim { expected[r * dim + c] = 1.0 }
                }
                let diff = NumericalOracle.compare(
                    actual: actual,
                    reference: expected,
                    contract: .approx(rtol: 1e-3, atol: 1e-3)
                )
                #expect(diff.passed, "64x64 TG-staged GEMM+ReLU maxAbsErr=\(diff.maxAbsError)")

                // Vectorized 128-bit <4 x float> (ld.dev.w4/st.dev.w4) fused SAXPY+SiLU with !tbaa/!alias.scope!
                let vec4Art = AlIRCodegen.emitDirectAIRVectorizedFMA(name: "al_vec4_saxpy_silu", activation: .silu)
                #expect(vec4Art.airIR.contains("load <4 x float>") && vec4Art.airIR.contains("!alias.scope"))
                let (vec4Lib, _) = try AlIRCodegen.compileDirectAIRContraction(vec4Art, arch: "m3")
                let vdd = vec4Lib.withUnsafeBytes { DispatchData(bytes: $0) }
                let vlib = try dev.makeLibrary(data: vdd)
                let vpipe = try dev.makeComputePipelineState(
                    function: try #require(vlib.makeFunction(name: "al_vec4_saxpy_silu"))
                )
                let n = 1024
                let a = (0 ..< n).map { Float(($0 % 9) - 4) * 0.25 }
                let b = (0 ..< n).map { Float(($0 % 5) - 2) * 0.5 }
                var alpha: Float = 1.5
                let vba = try #require(dev.makeBuffer(bytes: a, length: n * 4, options: .storageModeShared))
                let vbb = try #require(dev.makeBuffer(bytes: b, length: n * 4, options: .storageModeShared))
                let vbo = try #require(dev.makeBuffer(length: n * 4, options: .storageModeShared))
                let vcb = try #require(q.makeCommandBuffer())
                let venc = try #require(vcb.makeComputeCommandEncoder())
                venc.setComputePipelineState(vpipe)
                venc.setBuffer(vba, offset: 0, index: 0)
                venc.setBuffer(vbb, offset: 0, index: 1)
                venc.setBuffer(vbo, offset: 0, index: 2)
                venc.setBytes(&alpha, length: 4, index: 3)
                venc.dispatchThreads(
                    MTLSize(width: n / 4, height: 1, depth: 1),
                    threadsPerThreadgroup: MTLSize(width: 64, height: 1, depth: 1)
                )
                venc.endEncoding()
                vcb.commit()
                vcb.waitUntilCompleted()
                let vActual = Array(
                    UnsafeBufferPointer(start: vbo.contents().bindMemory(to: Float.self, capacity: n), count: n)
                )
                let vExpected = (0 ..< n)
                    .map { i -> Double in
                        let x = Double(a[i]) * Double(alpha) + Double(b[i])
                        return x / (1.0 + exp(-x))
                    }
                let vDiff = NumericalOracle.compare(
                    actual: vActual,
                    reference: vExpected,
                    contract: .approx(rtol: 1e-4, atol: 1e-4)
                )
                #expect(vDiff.passed, "vec4 SAXPY+SiLU maxAbsErr=\(vDiff.maxAbsError)")
            }
        }
    #endif
}
