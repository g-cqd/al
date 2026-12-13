import AlCheck
import AlEmitMetal
import AlParse
import Foundation
import Testing

#if canImport(Metal)
    import Metal
#endif

@Suite("AlEmitMetal: Direct Apple AIR, Offline AGX2/AGX3 Audit, Live M3 GPU Execution & ANE MIL")
struct MetalAIRAndAGXTests {
    @Test("ANEMILEmitter lowers target(ane) neural ops with ASCII surface order, fixed-point literals & 64-byte stride")
    func verifiesANEMILEmissionAndInvariants() throws {
        let src = """
            safe mod demo.ane_mlp

            target(ane)
            pub fun swiglu_step(_ zulu: f32, _ alpha: f32) -> f32 {
                let gate: f32 = Ane.silu(zulu)
                let prod: f32 = gate * alpha
                Ane.relu(prod + 0.5)
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diags: \(checked.diagnostics)")

        let mil = try ANEMILEmitter.emit(checked, tensorShape: [1, 64, 1, 16])
        #expect(mil.functionName == "swiglu_step")
        // Basalt hardware invariant: surface indices follow ASCII byte sort (`alpha` < `zulu`)!
        #expect(mil.inputs.map(\.milIdentifier) == ["alpha", "zulu"])
        // Basalt hardware invariant: innermost FP16 extent 16 pads to 32 elements (64 bytes/channel)
        #expect(mil.inputs[0].logicalByteCount == 64 * 16 * 2)
        #expect(mil.inputs[0].surfaceByteCount == 64 * 32 * 2)
        #expect(mil.text.contains("program(1.3)"))
        #expect(
            mil.text.contains("func main<ios18>(tensor<fp16, [1, 64, 1, 16]> alpha, tensor<fp16, [1, 64, 1, 16]> zulu)")
        )
        #expect(mil.text.contains("silu(x=zulu)"))
        #expect(mil.text.contains("fp16(0.500000)"))
        #expect(mil.text.contains("relu(x="))
        // Exponent-notation float literals must be refused (Basalt MILEmitter safety rule)
        #expect(ANEMILEmitter.fixedPointLiteral(1e-9) == nil)
        #expect(ANEMILEmitter.fixedPointLiteral(0.25) == "0.250000")
    }

    @Test("AGX3Instruction codec round-trips hardware-verified float literals, ALU, SIMD & barriers")
    func verifiesAGX3CodecRoundTrips() {
        #expect(AGX3Instruction.floatLiteralValue(0xb9) == 1.5)
        #expect(AGX3Instruction.floatLiteralValue(0xc9) == 3.0)
        #expect(AGX3Instruction.encodeFloatLiteral(1.5) == 0xb9)
        #expect(AGX3Instruction.encodeFloatLiteral(3.0) == 0xc9)
        #expect(AGX3Instruction.encodeFloatLiteral(100.0) == nil)

        let samples: [AGX3Instruction] = [
            .binaryFloatReg(op: .add, srcA: 1, srcB: 2, negateSrcB: false),
            .binaryFloatReg(op: .mul, srcA: 1, srcB: 2, negateSrcB: true),
            .binaryFloatImm(op: .add, literal: 0xb9, src: 1),
            .minMaxFloat(op: .min, srcA: 2, srcB: 3),
            .bitwise(op: .xor, srcA: 4, srcB: 5),
            .simdReduce(op: .sum, routing: [0, 0, 0, 0]),
            .simdShuffle(mode: .simdXor, routing: [0, 0, 0, 0], lane: 4),
            .barrier(scope: .threadgroup),
            .barrier(scope: .device),
            .wait(mask: 0x80),
            .stop
        ]
        for inst in samples {
            let bytes = inst.encode()
            let decoded = AGX3Instruction.decode(bytes, at: 0)
            #expect(decoded?.0 == inst && decoded?.1 == bytes.count)
        }
    }

    #if os(macOS) && canImport(Metal)
        @Test("Pure-al target(metal) compiles directly to AIR -> .metallib (0 MSL) & executes bit-exact on Apple GPU")
        func verifiesPureAlMetalAIRExecutesOnGPU() throws {
            let src = """
                safe mod demo.gpu_air

                target(metal)
                pub fun al_vec_add_f32(_ a: Span<f32>, _ b: Span<f32>, mut out: Span<f32>, gid: u32) {
                    out[gid] = a[gid] + b[gid]
                }

                target(metal)
                pub fun al_fma_simd(_ a: Span<f32>, mut out: Span<f32>, scale: f32, gid: u32) {
                    let v: f32 = Gpu.fma(a[gid], scale, 1.5)
                    let s: f32 = Gpu.simd_sum(v)
                    Gpu.barrier()
                    out[gid] = s
                }
                """
            let checked = Checker.check(try Parser.parse(src))
            #expect(checked.isValid, "diags: \(checked.diagnostics)")

            // 1. Compile pure-al -> AIR -> .metallib (zero MSL!)
            let (metallib, names) = try MetalAIRToolchain.compileMetallib(checked)
            #expect(names == ["al_vec_add_f32", "al_fma_simd"])
            #expect(!metallib.isEmpty)

            // 2. Offline metal-tt translation & AGX2 (M2 g14s) + AGX3 (M3 g15g) ISA audits!
            let agx2Rep = try MetalAIRToolchain.auditAGX(checked, arch: "applegpu_g14s")
            #expect(agx2Rep.agx2Audits.count == 2)
            for audit in agx2Rep.agx2Audits {
                #expect(audit.textByteCount > 0 && audit.unknownHalfwordCount == 0 && audit.stopCount >= 1)
            }
            #expect(agx2Rep.agx2Audits.contains { $0.simdCount >= 1 && $0.barrierCount >= 1 })

            let agx3Rep = try MetalAIRToolchain.auditAGX(checked, arch: "applegpu_g15g")
            #expect(agx3Rep.agx3Audits.count == 2)
            #expect(agx3Rep.agx3Audits.contains { $0.simdCount >= 1 && $0.barrierCount >= 1 && $0.stopCount >= 1 })

            // 3. Dispatch BOTH pure-al AIR kernels LIVE on the host Apple Silicon Metal GPU!
            guard let device = MTLCreateSystemDefaultDevice(),
                let queue = device.makeCommandQueue()
            else { return }
            let dispatchData = metallib.withUnsafeBytes { raw in
                DispatchData(bytes: raw)
            }
            let library = try device.makeLibrary(data: dispatchData)

            // 3a. Live dispatch of al_vec_add_f32
            let addFn = try #require(library.makeFunction(name: "al_vec_add_f32"))
            let addPipe = try device.makeComputePipelineState(function: addFn)
            let aVals: [Float] = [3.0, -4.0, 0.5, 2.0]
            let bVals: [Float] = [5.0, 2.0, -3.0, -1.5]
            let nBytes = aVals.count * MemoryLayout<Float>.stride
            let bufA = try #require(device.makeBuffer(bytes: aVals, length: nBytes, options: .storageModeShared))
            let bufB = try #require(device.makeBuffer(bytes: bVals, length: nBytes, options: .storageModeShared))
            let bufOut = try #require(device.makeBuffer(length: nBytes, options: .storageModeShared))

            let cb = try #require(queue.makeCommandBuffer())
            let enc = try #require(cb.makeComputeCommandEncoder())
            enc.setComputePipelineState(addPipe)
            enc.setBuffer(bufA, offset: 0, index: 0)
            enc.setBuffer(bufB, offset: 0, index: 1)
            enc.setBuffer(bufOut, offset: 0, index: 2)
            enc.dispatchThreads(
                MTLSize(width: 4, height: 1, depth: 1),
                threadsPerThreadgroup: MTLSize(width: 4, height: 1, depth: 1)
            )
            enc.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()
            let outPtr = bufOut.contents().bindMemory(to: Float.self, capacity: 4)
            #expect([outPtr[0], outPtr[1], outPtr[2], outPtr[3]] == [8.0, -2.0, -2.5, 0.5])

            // 3b. Live dispatch of al_fma_simd (32-lane simd_sum of fma(1.0, 2.0, 1.5) = 32 * 3.5 = 112.0!)
            let fmaFn = try #require(library.makeFunction(name: "al_fma_simd"))
            let fmaPipe = try device.makeComputePipelineState(function: fmaFn)
            let ones = [Float](repeating: 1.0, count: 32)
            let bufIn = try #require(device.makeBuffer(bytes: ones, length: 32 * 4, options: .storageModeShared))
            let bufSimdOut = try #require(device.makeBuffer(length: 32 * 4, options: .storageModeShared))
            var scale: Float = 2.0

            let cb2 = try #require(queue.makeCommandBuffer())
            let enc2 = try #require(cb2.makeComputeCommandEncoder())
            enc2.setComputePipelineState(fmaPipe)
            enc2.setBuffer(bufIn, offset: 0, index: 0)
            enc2.setBuffer(bufSimdOut, offset: 0, index: 1)
            enc2.setBytes(&scale, length: MemoryLayout<Float>.stride, index: 2)
            enc2.dispatchThreads(
                MTLSize(width: 32, height: 1, depth: 1),
                threadsPerThreadgroup: MTLSize(width: 32, height: 1, depth: 1)
            )
            enc2.endEncoding()
            cb2.commit()
            cb2.waitUntilCompleted()
            let simdPtr = bufSimdOut.contents().bindMemory(to: Float.self, capacity: 32)
            #expect(simdPtr[0] == 112.0 && simdPtr[31] == 112.0)

            // 4. Live AGX3 checked machine-code patching on serialized MTLBinaryArchive (fadd32 -> fmul32)!
            let archDesc = MTLBinaryArchiveDescriptor()
            let archive = try device.makeBinaryArchive(descriptor: archDesc)
            let pipeDesc = MTLComputePipelineDescriptor()
            pipeDesc.computeFunction = addFn
            try archive.addComputePipelineFunctions(descriptor: pipeDesc)
            let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent(
                "al-agx-patch-\(UUID().uuidString)"
            )
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }
            let origURL = tmpDir.appendingPathComponent("orig.metalar")
            try archive.serialize(to: origURL)
            let origData = try Data(contentsOf: origURL)
            let slices = AGXBinaryArchive.slices(in: origData)
            if let agx3Slice = slices.first(where: { $0.isa == .agx3 }) {
                let decoded = AGXBinaryArchive.disassembleAGX3(agx3Slice.textBytes)
                if let addInst = decoded.first(where: {
                    if case .binaryFloatReg(op: .add, _, _, _) = $0.instruction { return true }
                    return false
                })?
                .instruction,
                    case .binaryFloatReg(_, let a, let b, let neg) = addInst
                {
                    let mulInst = AGX3Instruction.binaryFloatReg(op: .mul, srcA: a, srcB: b, negateSrcB: neg)
                    let (patchedData, replaced) = try AGXBinaryArchive.patchAGX3(
                        archiveData: origData,
                        replacing: addInst,
                        with: mulInst
                    )
                    #expect(replaced == 1 && patchedData.count == origData.count)
                    // Verify patched archive decodes as fmul32 and executes in a fresh process with failOnBinaryArchiveMiss!
                    let patchedURL = tmpDir.appendingPathComponent("patched.metalar")
                    let libURL = tmpDir.appendingPathComponent("lib.metallib")
                    try patchedData.write(to: patchedURL)
                    try metallib.write(to: libURL)
                    let runnerSrc = """
                        import Foundation
                        import Metal
                        let dev = MTLCreateSystemDefaultDevice()!
                        let q = dev.makeCommandQueue()!
                        let libData = try Data(contentsOf: URL(fileURLWithPath: "\(libURL.path)"))
                        let dd = libData.withUnsafeBytes { DispatchData(bytes: $0) }
                        let lib = try dev.makeLibrary(data: dd)
                        let fn = lib.makeFunction(name: "al_vec_add_f32")!
                        let ad = MTLBinaryArchiveDescriptor()
                        ad.url = URL(fileURLWithPath: "\(patchedURL.path)")
                        let ar = try dev.makeBinaryArchive(descriptor: ad)
                        let pd = MTLComputePipelineDescriptor()
                        pd.computeFunction = fn
                        pd.binaryArchives = [ar]
                        let pipe = try dev.makeComputePipelineState(descriptor: pd, options: .failOnBinaryArchiveMiss, reflection: nil)
                        let a: [Float] = [3.0, -4.0, 0.5, 2.0]
                        let b: [Float] = [5.0, 2.0, -3.0, -1.5]
                        let ba = dev.makeBuffer(bytes: a, length: 16, options: .storageModeShared)!
                        let bb = dev.makeBuffer(bytes: b, length: 16, options: .storageModeShared)!
                        let bo = dev.makeBuffer(length: 16, options: .storageModeShared)!
                        let cb = q.makeCommandBuffer()!
                        let enc = cb.makeComputeCommandEncoder()!
                        enc.setComputePipelineState(pipe)
                        enc.setBuffer(ba, offset: 0, index: 0)
                        enc.setBuffer(bb, offset: 0, index: 1)
                        enc.setBuffer(bo, offset: 0, index: 2)
                        enc.dispatchThreads(MTLSize(width: 4, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 4, height: 1, depth: 1))
                        enc.endEncoding()
                        cb.commit()
                        cb.waitUntilCompleted()
                        let p = bo.contents().bindMemory(to: Float.self, capacity: 4)
                        print("PATCHED:\\(p[0]),\\(p[1]),\\(p[2]),\\(p[3])")
                        """
                    let runnerFile = tmpDir.appendingPathComponent("run_patch.swift")
                    try runnerSrc.write(to: runnerFile, atomically: true, encoding: .utf8)
                    let runRes = try TestSupport.runProcess("/usr/bin/swift", [runnerFile.path])
                    #expect(
                        runRes.status == 0 && runRes.stdout.contains("PATCHED:15.0,-8.0,-1.5,-3.0"),
                        "AGX3 patched GPU output: \(runRes.stdout)"
                    )
                }
            }
        }
    #endif
}
