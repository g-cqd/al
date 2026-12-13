import AlEmitArm64
import AlEmitMetal
import AlEmitX86_64
import AlIR
import Foundation
import Testing

#if os(macOS)
    import Metal
#endif

@Suite(
    "Next-Gen Accelerator Verification (AGX3 RevCD, Groupwise W4A16, FlashAttention, Direct AlIR, NEON/AVX2 GEMM)",
    .serialized
)
struct AlNextGenAccelTests {
    @Test("AGX3 RevC (M5) and RevD (M6) device load/store encodings decode and round-trip byte-identically")
    func testAGX3RevCDDeviceLoadStoreDecode() throws {
        // Hardware-captured metal-tt bytes from applegpu_g17g (RevC M5) ld1/ld2/ld4/st1/st4
        let revCSamples: [(words: UInt8, isStore: Bool, bytes: [UInt8])] = [
            (1, false, [0x0F, 0x00, 0x03, 0x02, 0x18, 0x22, 0x10, 0xC0]),
            (2, false, [0x0F, 0x00, 0x03, 0x04, 0x38, 0x2A, 0x10, 0xE0]),
            (4, false, [0x0F, 0x00, 0x03, 0x08, 0x78, 0x2A, 0x10, 0x80]),
            (1, true, [0x0F, 0x04, 0x03, 0x02, 0x01, 0x06, 0x10, 0xC0]),
            (4, true, [0x0F, 0x04, 0x03, 0x08, 0x61, 0x0E, 0x10, 0x80])
        ]
        for s in revCSamples {
            let decoded = AGX3Instruction.decode(s.bytes, at: 0, revision: .agx3RevC)
            let pair = try #require(decoded)
            #expect(pair.1 == s.bytes.count)
            if s.isStore {
                guard case .deviceStoreRevC(let w, _) = pair.0 else {
                    Issue.record("expected deviceStoreRevC, got \(String(describing: pair.0))")
                    continue
                }
                #expect(w == s.words)
            } else {
                guard case .deviceLoadRevC(let w, _) = pair.0 else {
                    Issue.record("expected deviceLoadRevC, got \(String(describing: pair.0))")
                    continue
                }
                #expect(w == s.words)
            }
            #expect(pair.0.encode() == s.bytes)
        }

        // Hardware-captured metal-tt bytes from applegpu_g18g (RevD M6) ld1/ld2/ld4/st1/st4
        let revDSamples: [(words: UInt8, isStore: Bool, bytes: [UInt8])] = [
            (1, false, [0x29, 0x01, 0x00, 0x03, 0x24, 0x08, 0x80, 0x00, 0x01, 0x00]),
            (2, false, [0x29, 0x01, 0x00, 0x05, 0x2C, 0x08, 0x80, 0x50, 0x01, 0x00]),
            (4, false, [0x29, 0x01, 0x00, 0x09, 0x04, 0x08, 0x80, 0x70, 0x01, 0x00]),
            (1, true, [0xA9, 0x01, 0x04, 0x03, 0x21, 0x28, 0x00, 0x00, 0x01, 0x00]),
            (4, true, [0xA9, 0x01, 0x04, 0x09, 0x01, 0x28, 0x00, 0x70, 0x01, 0x00])
        ]
        for s in revDSamples {
            let decoded = AGX3Instruction.decode(s.bytes, at: 0, revision: .agx3RevD)
            let pair = try #require(decoded)
            #expect(pair.1 == s.bytes.count)
            if s.isStore {
                guard case .deviceStoreRevD(let w, _) = pair.0 else {
                    Issue.record("expected deviceStoreRevD, got \(String(describing: pair.0))")
                    continue
                }
                #expect(w == s.words)
            } else {
                guard case .deviceLoadRevD(let w, _) = pair.0 else {
                    Issue.record("expected deviceLoadRevD, got \(String(describing: pair.0))")
                    continue
                }
                #expect(w == s.words)
            }
            #expect(pair.0.encode() == s.bytes)
        }
    }

    #if os(macOS)
        @Test("LIVE GPU: Group-wise Asymmetric W4A16 (G=32 + zero-points) 64x64 zero-MSL direct AIR GEMM")
        func testLiveGroupwiseW4A16GEMM() throws {
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return }
            let m = 64
            let n = 64
            let k = 64
            let groupSize = 32
            let numGroups = k / groupSize

            let air = AlIRCodegen.buildDirectAIRGroupwiseW4A16GEMM64x64(
                name: "gw4a16_g32_relu",
                groupSize: groupSize,
                epilogue: [.activation(.relu)]
            )
            let libData = try MetalAIRToolchain.assembleAIRToMetallib(ir: air)
            let library = try device.makeLibrary(data: DispatchData(bytes: libData.withUnsafeBytes { $0 }))
            let fn = try #require(library.makeFunction(name: "gw4a16_g32_relu"))
            let pso = try device.makeComputePipelineState(function: fn)

            let aF16: [Float16] = (0 ..< (m * k)).map { Float16(Float(($0 * 7 + 3) % 13 - 6) * 0.125) }
            let scalesF16: [Float16] = (0 ..< (numGroups * n)).map { Float16(0.0625 + Float($0 % 7) * 0.03125) }
            let zerosF16: [Float16] = (0 ..< (numGroups * n)).map { Float16(Float(6 + ($0 % 4))) }
            var bPacked = [UInt8](repeating: 0, count: k * (n / 2))
            var bDequant = [Double](repeating: 0, count: k * n)
            for row in 0 ..< k {
                let g = row / groupSize
                for colPair in 0 ..< (n / 2) {
                    let lo = UInt8((row * 5 + colPair * 3 + 1) % 16)
                    let hi = UInt8((row * 3 + colPair * 7 + 5) % 16)
                    bPacked[row * (n / 2) + colPair] = lo | (hi << 4)
                    let c0 = colPair * 2
                    let c1 = c0 + 1
                    bDequant[row * n + c0] = (Double(lo) - Double(zerosF16[g * n + c0])) * Double(scalesF16[g * n + c0])
                    bDequant[row * n + c1] = (Double(hi) - Double(zerosF16[g * n + c1])) * Double(scalesF16[g * n + c1])
                }
            }

            let aBuf = try #require(device.makeBuffer(bytes: aF16, length: aF16.count * 2, options: .storageModeShared))
            let bBuf = try #require(
                device.makeBuffer(bytes: bPacked, length: bPacked.count, options: .storageModeShared)
            )
            let scBuf = try #require(
                device.makeBuffer(bytes: scalesF16, length: scalesF16.count * 2, options: .storageModeShared)
            )
            let zpBuf = try #require(
                device.makeBuffer(bytes: zerosF16, length: zerosF16.count * 2, options: .storageModeShared)
            )
            let cBuf = try #require(device.makeBuffer(length: m * n * 4, options: .storageModeShared))
            var dims = SIMD4<UInt32>(UInt32(m), UInt32(n), UInt32(k), 0)

            let cb = try #require(queue.makeCommandBuffer())
            let enc = try #require(cb.makeComputeCommandEncoder())
            enc.setComputePipelineState(pso)
            enc.setBuffer(aBuf, offset: 0, index: 0)
            enc.setBuffer(bBuf, offset: 0, index: 1)
            enc.setBuffer(scBuf, offset: 0, index: 2)
            enc.setBuffer(zpBuf, offset: 0, index: 3)
            enc.setBuffer(cBuf, offset: 0, index: 4)
            enc.setBytes(&dims, length: 16, index: 5)
            enc.dispatchThreadgroups(
                MTLSize(width: n / 64, height: m / 64, depth: 1),
                threadsPerThreadgroup: MTLSize(width: 128, height: 1, depth: 1)
            )
            enc.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()

            let gpuOut = cBuf.contents().bindMemory(to: Float.self, capacity: m * n)
            var maxDiff: Double = 0
            for r in 0 ..< m {
                for c in 0 ..< n {
                    var acc = 0.0
                    for kk in 0 ..< k {
                        acc += Double(aF16[r * k + kk]) * bDequant[kk * n + c]
                    }
                    let expected = max(0.0, acc)
                    maxDiff = max(maxDiff, abs(Double(gpuOut[r * n + c]) - expected))
                }
            }
            #expect(maxDiff < 1e-2, "Groupwise W4A16 maxDiff=\(maxDiff)")
        }

        @Test("LIVE GPU: Direct AlIR -> <4 x float> 128-bit vectorized Apple AIR (fused SAXPY + SiLU)")
        func testLiveDirectAlIRVector4GPU() throws {
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return }
            let shape = AlIRType.tensor(element: .f32, shape: [.constant(256)], layout: MemLayout())
            let fn = AlIRFunction(
                name: "alir_saxpy_silu",
                preferredEngine: .gpu,
                params: [
                    AlIRParam(id: AlIRValueID(0), name: "a", type: shape),
                    AlIRParam(id: AlIRValueID(1), name: "b", type: shape)
                ],
                returnType: shape,
                instructions: [
                    AlIRInst(
                        id: AlIRValueID(2),
                        type: shape,
                        op: .tensorElem(op: .fma, inputs: [AlIRValueID(0), AlIRValueID(1)])
                    ),
                    AlIRInst(
                        id: AlIRValueID(3),
                        type: shape,
                        op: .tensorElem(op: .silu, inputs: [AlIRValueID(2)])
                    )
                ]
            )
            let module = AlIRModule(name: "alir_vec4_mod", functions: [fn])
            let air = MetalAIREmitter.emitFromAlIR(module)
            #expect(air.contains("load <4 x float>"))
            #expect(air.contains("!alias.scope"))

            let libData = try MetalAIRToolchain.assembleAIRToMetallib(ir: air)
            let library = try device.makeLibrary(data: DispatchData(bytes: libData.withUnsafeBytes { $0 }))
            let mfn = try #require(library.makeFunction(name: "alir_saxpy_silu"))
            let pso = try device.makeComputePipelineState(function: mfn)

            let count = 256
            let a = (0 ..< count).map { Float($0 % 17 - 8) * 0.25 }
            let b = (0 ..< count).map { Float($0 % 11 - 5) * 0.125 }
            var alpha: Float = 1.5
            var nVec = UInt32(count / 4)

            let aBuf = try #require(device.makeBuffer(bytes: a, length: count * 4, options: .storageModeShared))
            let bBuf = try #require(device.makeBuffer(bytes: b, length: count * 4, options: .storageModeShared))
            let oBuf = try #require(device.makeBuffer(length: count * 4, options: .storageModeShared))

            let cb = try #require(queue.makeCommandBuffer())
            let enc = try #require(cb.makeComputeCommandEncoder())
            enc.setComputePipelineState(pso)
            enc.setBuffer(aBuf, offset: 0, index: 0)
            enc.setBuffer(bBuf, offset: 0, index: 1)
            enc.setBuffer(oBuf, offset: 0, index: 2)
            enc.setBytes(&alpha, length: 4, index: 3)
            enc.setBytes(&nVec, length: 4, index: 4)
            enc.dispatchThreads(
                MTLSize(width: count / 4, height: 1, depth: 1),
                threadsPerThreadgroup: MTLSize(width: 32, height: 1, depth: 1)
            )
            enc.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()

            let outPtr = oBuf.contents().bindMemory(to: Float.self, capacity: count)
            var maxDiff: Double = 0
            for i in 0 ..< count {
                let x = Double(alpha) * Double(a[i]) + Double(b[i])
                let expected = x / (1.0 + exp(-x))
                maxDiff = max(maxDiff, abs(Double(outPtr[i]) - expected))
            }
            #expect(maxDiff < 1e-4, "Direct AlIR <4 x float> SiLU maxDiff=\(maxDiff)")
        }

        @Test("LIVE GPU: Zero-MSL Direct Apple AIR Fused Online-Softmax FlashAttention (causal & full)")
        func testLiveDirectAIRFlashAttention() throws {
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return }
            let seqLen = 64
            let headDim = 32
            let scale = Float(1.0 / sqrt(Double(headDim)))
            let q = (0 ..< (seqLen * headDim)).map { Float(($0 * 11 + 3) % 19 - 9) * 0.1 }
            let k = (0 ..< (seqLen * headDim)).map { Float(($0 * 7 + 5) % 17 - 8) * 0.1 }
            let v = (0 ..< (seqLen * headDim)).map { Float(($0 * 13 + 1) % 23 - 11) * 0.1 }

            let qBuf = try #require(device.makeBuffer(bytes: q, length: q.count * 4, options: .storageModeShared))
            let kBuf = try #require(device.makeBuffer(bytes: k, length: k.count * 4, options: .storageModeShared))
            let vBuf = try #require(device.makeBuffer(bytes: v, length: v.count * 4, options: .storageModeShared))
            let oBuf = try #require(device.makeBuffer(length: q.count * 4, options: .storageModeShared))

            for causal in [true, false] {
                let kName = causal ? "flash_attn_causal" : "flash_attn_full"
                let air = AlIRCodegen.buildDirectAIRFlashAttention(name: kName, causal: causal)
                let libData = try MetalAIRToolchain.assembleAIRToMetallib(ir: air)
                let library = try device.makeLibrary(data: DispatchData(bytes: libData.withUnsafeBytes { $0 }))
                let fn = try #require(library.makeFunction(name: kName))
                let pso = try device.makeComputePipelineState(function: fn)

                var dims = SIMD4<UInt32>(UInt32(seqLen), UInt32(headDim), causal ? 1 : 0, 0)
                var sc = scale
                let cb = try #require(queue.makeCommandBuffer())
                let enc = try #require(cb.makeComputeCommandEncoder())
                enc.setComputePipelineState(pso)
                enc.setBuffer(qBuf, offset: 0, index: 0)
                enc.setBuffer(kBuf, offset: 0, index: 1)
                enc.setBuffer(vBuf, offset: 0, index: 2)
                enc.setBuffer(oBuf, offset: 0, index: 3)
                enc.setBytes(&dims, length: 16, index: 4)
                enc.setBytes(&sc, length: 4, index: 5)
                enc.dispatchThreadgroups(
                    MTLSize(width: seqLen, height: 1, depth: 1),
                    threadsPerThreadgroup: MTLSize(width: 32, height: 1, depth: 1)
                )
                enc.endEncoding()
                cb.commit()
                cb.waitUntilCompleted()

                let gpuO = oBuf.contents().bindMemory(to: Float.self, capacity: seqLen * headDim)
                var maxDiff: Double = 0
                for qi in 0 ..< seqLen {
                    let limit = causal ? (qi + 1) : seqLen
                    var scores = [Double](repeating: 0, count: limit)
                    var maxS = -Double.infinity
                    for ki in 0 ..< limit {
                        var dot = 0.0
                        for d in 0 ..< headDim {
                            dot += Double(q[qi * headDim + d]) * Double(k[ki * headDim + d])
                        }
                        scores[ki] = dot * Double(scale)
                        maxS = max(maxS, scores[ki])
                    }
                    var sumExp = 0.0
                    var weights = [Double](repeating: 0, count: limit)
                    for ki in 0 ..< limit {
                        let w = exp(scores[ki] - maxS)
                        weights[ki] = w
                        sumExp += w
                    }
                    for d in 0 ..< headDim {
                        var expected = 0.0
                        for ki in 0 ..< limit {
                            expected += (weights[ki] / sumExp) * Double(v[ki * headDim + d])
                        }
                        maxDiff = max(maxDiff, abs(Double(gpuO[qi * headDim + d]) - expected))
                    }
                }
                #expect(maxDiff < 1e-4, "FlashAttention (causal=\(causal)) maxDiff=\(maxDiff)")
            }
        }

        @Test("LIVE GPU + ANE: Direct firmware-to-firmware IOSurfaceSharedEvent / _ANESharedEvents handoff")
        func testLiveFirmwareFencedGPUtoANE() throws {
            let channels = 64
            let spatial = 32
            let input = (0 ..< (channels * spatial)).map { Float(($0 % 29) - 14) * 0.1 }
            let report = try HeterogeneousPipeline.runGPUtoANEFirmwareFenced(
                input: input,
                channels: channels,
                spatial: spatial
            )
            #expect(report.maxAbsError < 1e-2)
            #expect(report.firmwareClassesBridged)
            #expect(report.directFirmwareSubmitted)
        }
    #endif
}

@Suite("Native AlIR.contract ARM64+NEON & AVX2+FMA3 GEMM Tests")
struct AlNextGenCPUGemmTests {
    @Test("LIVE ARM64+NEON & AVX2+FMA3: Native AlIR.contract FP32 GEMM (with fused ReLU + non-divisible tail)")
    func testNativeAlIRContractGEMM() throws {
        let aTy = AlIRType.tensor(element: .f32, shape: [.constant(17), .constant(19)], layout: MemLayout())
        let bTy = AlIRType.tensor(element: .f32, shape: [.constant(19), .constant(23)], layout: MemLayout())
        let cTy = AlIRType.tensor(element: .f32, shape: [.constant(17), .constant(23)], layout: MemLayout())
        let fn = AlIRFunction(
            name: "alir_native_gemm_relu",
            preferredEngine: .cpu,
            params: [
                AlIRParam(id: AlIRValueID(0), name: "a", type: aTy),
                AlIRParam(id: AlIRValueID(1), name: "b", type: bTy)
            ],
            returnType: cTy,
            instructions: [
                AlIRInst(
                    id: AlIRValueID(2),
                    type: cTy,
                    op: .contract(
                        lhs: AlIRValueID(0),
                        rhs: AlIRValueID(1),
                        m: .constant(17),
                        n: .constant(23),
                        k: .constant(19),
                        rhsQuant: nil,
                        epilogue: [.activation(.relu)],
                        staticExtentSliced: false
                    )
                )
            ]
        )
        let irMod = AlIRModule(name: "native_gemm_mod", functions: [fn])

        // 1. x86-64 AVX2+FMA3 emission verification
        let x64Mod = X64Emitter.emitFromAlIR(irMod)
        let x64Fn = try #require(x64Mod.functions.first)
        #expect(x64Fn.usesAvx2)
        #expect(x64Fn.disassemblyLines.contains { $0.contains("vbroadcastss") })
        #expect(x64Fn.disassemblyLines.contains { $0.contains("vfmadd231ps") })
        #expect(x64Fn.disassemblyLines.contains { $0.contains("vmaxps") })

        // 2. ARM64+NEON emission + LIVE MAP_JIT execution on Apple Silicon CPU!
        let armMod = Arm64Emitter.emitFromAlIR(irMod)
        let armFn = try #require(armMod.functions.first)
        #expect(armFn.usesNeon)
        #expect(armFn.disassembly.contains { $0.contains("fmla") })
        #expect(armFn.disassembly.contains { $0.contains("fmax") })

        #if arch(arm64) && os(macOS)
            let m = 17
            let n = 23
            let k = 19
            let a = (0 ..< (m * k)).map { Float(($0 * 5 + 1) % 13 - 6) * 0.25 }
            let b = (0 ..< (k * n)).map { Float(($0 * 7 + 3) % 11 - 5) * 0.25 }

            let jit = Arm64JitExecutor()
            let ptr = try jit.load(armFn)
            let c = jit.callNeonF32Gemm(ptr, a: a, b: b, m: m, n: n, k: k)
            #expect(c.count == m * n)

            var maxDiff: Double = 0
            for i in 0 ..< m {
                for j in 0 ..< n {
                    var acc = 0.0
                    for kk in 0 ..< k {
                        acc += Double(a[i * k + kk]) * Double(b[kk * n + j])
                    }
                    let expected = max(0.0, acc)
                    maxDiff = max(maxDiff, abs(Double(c[i * n + j]) - expected))
                }
            }
            #expect(maxDiff < 1e-4, "LIVE ARM64+NEON MAP_JIT GEMM maxDiff=\(maxDiff)")
        #endif
    }
}
