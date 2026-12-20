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

        // Legacy A11/A12/A13 (2017-2019) targets emit ios15 & lower SiLU -> mul(x, sigmoid(x)).
        for legacy in ["a11", "a12", "a13"] {
            let arch = try #require(ANEArchitecture.named(legacy))
            #expect(!arch.supportsOfflineANECCompile && !arch.supportsNativeSiLU)
            let legacyMIL = try ANEMILEmitter.emit(checked, tensorShape: [1, 64, 1, 32], target: arch)
            #expect(legacyMIL.opset == .ios15)
            #expect(legacyMIL.text.contains("func main<ios15>"))
            #expect(legacyMIL.text.contains("sigmoid(x=zulu)"))
            #expect(!legacyMIL.text.contains("= silu("))
        }
    }

    #if os(macOS)
        @Test(
            "ANEToolchain compiles pure-al target(ane) to 0xBEEFFACE HWX from Watch S6 (m10) & M1 (h13g) to M6 (h18g) & A20 (h19)"
        )
        func verifiesANEHWXCompilationAcrossAllGenerations() throws {
            let src = """
                safe mod demo.ane_all_gens

                target(ane)
                pub fun swiglu_hwx(_ zulu: f32, _ alpha: f32) -> f32 {
                    let gate: f32 = Ane.silu(zulu)
                    let prod: f32 = gate * alpha
                    Ane.relu(prod)
                }
                """
            let checked = Checker.check(try Parser.parse(src))
            #expect(checked.isValid, "diags: \(checked.diagnostics)")

            guard ANEToolchain.isOfflineCompilerAvailable else { return }
            let matrix: [(alias: String, expectedSubtype: UInt32, expectedGen: ANEISAGeneration)] = [
                ("s6", 0x00, .watchM10),
                ("m1", 0x04, .gen13),
                ("m2", 0x05, .gen14),
                ("m3", 0x06, .gen15),
                ("m4", 0x07, .gen16),
                ("s9", 0x08, .watchM11),
                ("m5", 0x09, .gen17),
                ("a19-pro", 0x0a, .gen18Phone),
                ("m6", 0x0b, .gen18Mac19),
                ("a20", 0x0b, .gen18Mac19),
                ("s11", 0x11, .watchM12)
            ]
            for row in matrix {
                let audit = try ANEToolchain.auditANE(checked, arch: row.alias)
                #expect(audit.cpuType == ANEHWXArchive.cpuTypeANE)
                #expect(audit.cpuSubtype == row.expectedSubtype, "alias \(row.alias)")
                #expect(audit.isaGeneration == row.expectedGen, "alias \(row.alias)")
                #expect(audit.textByteCount > 0, "alias \(row.alias)")
            }

            // Legacy A11 (2017) cleanly reports CoreML/MIL-only rather than failing silently.
            #expect(throws: MetalEmitError.self) {
                _ = try ANEToolchain.compileHWX(checked, arch: "a11")
            }
        }
    #endif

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

        // M5 / A19 Pro (RevC) codec round-trips
        let revCSamples: [AGX3Instruction] = [
            .barrierCompact(scope: .threadgroup),
            .barrierCompact(scope: .device),
            .memoryWaitRevC,
            .simdReduceRevC(op: .sum, raw: [0x2f, 0x00, 0x04, 0x08, 0x27, 0x80, 0xac, 0x02, 0x08, 0x02]),
            .simdReduceRevC(op: .max, raw: [0x2f, 0x00, 0x04, 0x0a, 0x27, 0x80, 0xaf, 0x02, 0x00, 0x02]),
            .simdgroupMmaRevCD(
                raw: [0x2f, 0x00, 0x05, 0xcb, 0x20, 0x20, 0xaf, 0x0a, 0x28, 0x08, 0x14, 0x00, 0x00, 0x09]
            ),
            .stop
        ]
        for inst in revCSamples {
            let bytes = inst.encode()
            let decoded = AGX3Instruction.decode(bytes, at: 0, revision: .agx3RevC)
            #expect(decoded?.0 == inst && decoded?.1 == bytes.count)
        }

        // M6 / G19p (RevD) codec round-trips (fixed 8B FP32 ALU, 6B SIMD reduce, compact barriers, 08 00/08 04)
        let revDSamples: [AGX3Instruction] = [
            .binaryFloatRevD(op: .add, srcA: 5, srcB: 1, negateSrcB: false),
            .binaryFloatRevD(op: .mul, srcA: 5, srcB: 1, negateSrcB: false),
            .binaryFloatRevD(op: .add, srcA: 1, srcB: 5, negateSrcB: true),
            .binaryFloatImmRevD(literal: 0xb9, src: 1),
            .fma32RevD(srcA: 1, srcB: 5, tail: [0x21, 0x08]),
            .minMaxFloatRevD(op: .min),
            .minMaxFloatRevD(op: .max),
            .simdReduceRevD(op: .sum, routing: [0x01, 0x00]),
            .simdReduceRevD(op: .product, routing: [0x01, 0x00]),
            .simdReduceRevD(op: .min, routing: [0x01, 0x00]),
            .simdReduceRevD(op: .max, routing: [0x01, 0x00]),
            .barrierCompact(scope: .threadgroup),
            .barrierCompact(scope: .device),
            .memoryWaitRevD,
            .nopRevD,
            .stopRevD
        ]
        for inst in revDSamples {
            let bytes = inst.encode()
            let decoded = AGX3Instruction.decode(bytes, at: 0, revision: .agx3RevD)
            #expect(decoded?.0 == inst && decoded?.1 == bytes.count)
        }
        // RevD 08 00/08 04 must not falsely decode under RevA/RevB.
        #expect(AGX3Instruction.decode([0x08, 0x00], at: 0, revision: .agx3RevA) == nil)
        #expect(AGX3Instruction.decode([0x08, 0x04], at: 0, revision: .agx3RevA) == nil)
    }

    @Test("AGXArchitecture & AGXRevision classify M1–M6 & A13–A19 Pro hardware specs and aliases")
    func verifiesAGXArchitectureAndRevisionCatalog() {
        #expect(AGXArchitecture.known.count == 24)
        #expect(AGXArchitecture.resolveArchName("m4") == "applegpu_g16g")
        #expect(AGXArchitecture.resolveArchName("m5") == "applegpu_g17g")
        #expect(AGXArchitecture.resolveArchName("m6") == "applegpu_g18g")
        #expect(AGXArchitecture.resolveArchName("a17-pro") == "applegpu_g16p")
        #expect(AGXArchitecture.resolveArchName("a19-pro") == "applegpu_g18p")

        let m2 = AGXArchitecture.named("applegpu_g14s")
        #expect(m2?.gpuFamily == .apple8 && m2?.supportsDynamicCaching == false)
        let m4 = AGXArchitecture.named("applegpu_g16g")
        #expect(m4?.gpuFamily == .apple9 && m4?.revision == .agx3RevB && m4?.supportsNeuralAccelerators == false)
        let m5 = AGXArchitecture.named("applegpu_g17g")
        #expect(m5?.gpuFamily == .apple10 && m5?.revision == .agx3RevC && m5?.supportsNeuralAccelerators == true)
        let m6 = AGXArchitecture.named("applegpu_g18g")
        #expect(m6?.gpuFamily == .apple11 && m6?.revision == .agx3RevD && m6?.supportsNeuralAccelerators == true)
        #expect(AGXArchitecture.named("applegpu_g15p")?.isa == .agx2)
        #expect(AGXArchitecture.named("applegpu_g16p")?.subtype == 0x1b3)
        // Runtime MTLBinaryArchive serialized on AGX2 emits generic subtype 0x002.
        #expect(AGXRevision.classify(subtype: 0x002) == .agx2Unified)
    }

    #if os(macOS) && canImport(Metal)
        @Test("Pure-al AIR compiles & audits cleanly across M4 (g16g), M5 (g17g), M6 (g18g) & iOS targets")
        func verifiesM4M5M6AndIOSCrossRevisionTargets() throws {
            let src = """
                safe mod demo.m456_gpu

                target(metal)
                pub fun al_vec_add_g(_ a: Span<f32>, _ b: Span<f32>, out: inout Span<f32>, gid: u32) {
                    out[gid] = a[gid] + b[gid]
                }

                target(metal)
                pub fun al_fma_simd_g(_ a: Span<f32>, out: inout Span<f32>, scale: f32, gid: u32) {
                    let v: f32 = Gpu.fma(a[gid], scale, 1.5)
                    let s: f32 = Gpu.simd_sum(v)
                    Gpu.barrier()
                    out[gid] = s
                }
                """
            let checked = Checker.check(try Parser.parse(src))
            #expect(checked.isValid, "diags: \(checked.diagnostics)")

            let airIOS = try MetalAIREmitter.emit(checked, platform: .iOS)
            #expect(airIOS.airIR.contains("air64_v29-apple-ios27.2.0"))

            guard MetalAIRToolchain.isAvailable else { return }
            // AGX2-Unified: iOS A16 (g15p) is byte-identical to macOS M2 Pro (g14s).
            let (g15pBin, _) = try MetalAIRToolchain.compileAGXArchive(checked, arch: "a16")
            let (g14sBin, _) = try MetalAIRToolchain.compileAGXArchive(checked, arch: "m2-pro")
            #expect(
                AGXBinaryArchive.slices(in: g15pBin).map(\.textBytes)
                    == AGXBinaryArchive.slices(in: g14sBin).map(\.textBytes)
            )

            // M4 (g16g) vs iOS A17 Pro (g16p) vs Base M3 (g15g): RevB byte-identical & 16B shorter than RevA.
            let (m3Bin, _) = try MetalAIRToolchain.compileAGXArchive(checked, arch: "m3")
            let (m4Bin, _) = try MetalAIRToolchain.compileAGXArchive(checked, arch: "m4")
            let (a17Bin, _) = try MetalAIRToolchain.compileAGXArchive(checked, arch: "a17-pro")
            let m3Slices = AGXBinaryArchive.slices(in: m3Bin)
            let m4Slices = AGXBinaryArchive.slices(in: m4Bin)
            let a17Slices = AGXBinaryArchive.slices(in: a17Bin)
            #expect(m4Slices.map(\.textBytes) == a17Slices.map(\.textBytes))
            #expect(m3Slices[0].textBytes.count == m4Slices[0].textBytes.count + 16)

            // M5 (g17g, Apple10 RevC): audits SIMD reduce, compact barrier, memoryWaitRevC, and stop!
            let m5Rep = try MetalAIRToolchain.auditAGX(checked, arch: "m5")
            #expect(m5Rep.archName == "applegpu_g17g" && m5Rep.agx3Audits.count == 2)
            #expect(
                m5Rep.agx3Audits.allSatisfy { $0.revision == .agx3RevC && $0.memoryWaitCount >= 1 && $0.stopCount >= 1 }
            )
            #expect(m5Rep.agx3Audits.contains { $0.simdCount >= 1 && $0.barrierCount >= 1 })

            // M6 (g18g, Apple11 RevD): audits fixed-8B FP32 ALU, 6B SIMD reduce, barrier, wait, nop, stop
            // AND verifies checked equal-length fadd32 (0xe5) -> fmul32 (0xed) patching on M6!
            let (m6Bin, _) = try MetalAIRToolchain.compileAGXArchive(checked, arch: "m6")
            let m6Audits = AGXBinaryArchive.auditAGX3Slices(in: m6Bin)
            #expect(m6Audits.count == 2)
            #expect(
                m6Audits.allSatisfy {
                    $0.revision == .agx3RevD && $0.memoryWaitCount >= 1 && $0.nopCount > 0 && $0.stopCount >= 1
                }
            )
            #expect(m6Audits.contains { $0.simdCount >= 1 && $0.barrierCount >= 1 })

            let m6Slice0 = try #require(AGXBinaryArchive.slices(in: m6Bin).first)
            let m6Add = try #require(
                AGXBinaryArchive.disassembleAGX3(m6Slice0.textBytes, revision: .agx3RevD)
                    .first {
                        if case .binaryFloatRevD(op: .add, _, _, false) = $0.instruction { return true }
                        return false
                    }?
                    .instruction
            )
            if case .binaryFloatRevD(_, let srcA, let srcB, _) = m6Add {
                let m6Mul = AGX3Instruction.binaryFloatRevD(op: .mul, srcA: srcA, srcB: srcB, negateSrcB: false)
                let (patchedM6, replaced) = try AGXBinaryArchive.patchAGX3(
                    archiveData: m6Bin,
                    replacing: m6Add,
                    with: m6Mul
                )
                #expect(replaced == 1 && patchedM6.count == m6Bin.count)
                let patchedSlice0 = try #require(AGXBinaryArchive.slices(in: patchedM6).first)
                let hasMul = AGXBinaryArchive.disassembleAGX3(patchedSlice0.textBytes, revision: .agx3RevD)
                    .contains {
                        $0.instruction == m6Mul
                    }
                #expect(hasMul)
            }
        }

        @Test("Pure-al target(metal) compiles directly to AIR -> .metallib (0 MSL) & executes bit-exact on Apple GPU")
        func verifiesPureAlMetalAIRExecutesOnGPU() throws {
            let src = """
                safe mod demo.gpu_air

                target(metal)
                pub fun al_vec_add_f32(_ a: Span<f32>, _ b: Span<f32>, out: inout Span<f32>, gid: u32) {
                    out[gid] = a[gid] + b[gid]
                }

                target(metal)
                pub fun al_fma_simd(_ a: Span<f32>, out: inout Span<f32>, scale: f32, gid: u32) {
                    let v: f32 = Gpu.fma(a[gid], scale, 1.5)
                    let s: f32 = Gpu.simd_sum(v)
                    Gpu.barrier()
                    out[gid] = s
                }
                """
            let checked = Checker.check(try Parser.parse(src))
            #expect(checked.isValid, "diags: \(checked.diagnostics)")

            guard MetalAIRToolchain.isAvailable else { return }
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
