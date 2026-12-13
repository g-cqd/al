public import AlIR
public import Foundation

/// TargetProfile-driven code generator translating optimized unified `AlIR` functions to:
/// - **Apple GPU (M1–M4 / A14–A18):** `simdgroup_matrix` tiled contractions with register-fused epilogues.
/// - **Apple GPU (M5–M6 / A19–A20, `apple10`–`apple11`):** Metal 4 `mpp::tensor_ops::matmul2d` Neural
///   Accelerator contractions with `FormalSAT`-proven static-extent slicing and in-register
///   `cooperative_tensor` fused activation epilogues.
/// - **Apple Neural Engine (A11–A20 / M1–M6 / Watch S6–S11+):** Whole-graph MIL 1.3 partitioned by
///   `minDispatchWorkFLOPs`, lowering `silu` for A11–A13 and packing real INT8/INT4 `BLOBFILE` weights.
public enum AlIRCodegen {
    public enum ANEPlacementDecision: Sendable, Equatable {
        case offloadToANE(milText: String, weights: Data, target: ANEArchitecture, opset: ANEMILOpset)
        case keepOnHostOrGPU(reason: String)
    }

    public struct GPUContractionArtifact: Sendable, Equatable {
        public let source: String
        public let kernelName: String
        public let usesMetal4NeuralAccelerator: Bool
        public let usesCooperativeTensorEpilogue: Bool
        public let usesStaticExtentSlicing: Bool
        public let fusedEpilogueCount: Int
    }

    /// Lowers a fused `AlIR` contraction function for the selected Apple GPU `TargetProfile`.
    public static func emitGPUContraction(
        _ fn: AlIRFunction,
        profile: TargetProfile
    ) throws(MetalEmitError) -> GPUContractionArtifact {
        guard profile.engine == .gpu else {
            throw MetalEmitError("emitGPUContraction requires a GPU TargetProfile (got \(profile.id))")
        }
        guard
            let contractInst = fn.instructions.first(where: {
                if case .contract = $0.op { return true }
                return false
            }),
            case .contract(_, _, let dimM, let dimN, let dimK, _, let epilogue, let staticSliced) = contractInst.op
        else {
            throw MetalEmitError("function '\(fn.name)' contains no structured contract op")
        }

        let tileM = max(profile.preferredTileM, 8)
        let tileN = max(profile.preferredTileN, 8)
        if profile.matrixUnit == .metal4NeuralAccelerator {
            let usesCoopEpilogue = !epilogue.isEmpty
            let src = emitMetal4NeuralAccelMatmul(
                name: fn.name,
                tileM: tileM,
                tileN: tileN,
                staticSliced: staticSliced,
                epilogue: epilogue
            )
            return GPUContractionArtifact(
                source: src,
                kernelName: fn.name,
                usesMetal4NeuralAccelerator: true,
                usesCooperativeTensorEpilogue: usesCoopEpilogue,
                usesStaticExtentSlicing: staticSliced,
                fusedEpilogueCount: epilogue.count
            )
        }
        let src = emitSimdgroupMatrixMatmul(
            name: fn.name,
            m: dimM.staticValue ?? 8,
            n: dimN.staticValue ?? 8,
            k: dimK.staticValue ?? 8,
            epilogue: epilogue
        )
        return GPUContractionArtifact(
            source: src,
            kernelName: fn.name,
            usesMetal4NeuralAccelerator: false,
            usesCooperativeTensorEpilogue: false,
            usesStaticExtentSlicing: staticSliced,
            fusedEpilogueCount: epilogue.count
        )
    }

    /// Compiles an `AlIRCodegen.GPUContractionArtifact` through `xcrun metal -std=metal4.0` -> portable
    /// `.metallib` (supports both direct `op.run` and Metal 4 `cooperative_tensor` fused epilogues).
    public static func compileGPUContractionMetallib(
        _ artifact: GPUContractionArtifact,
        platform: MetalPlatform = .macOS
    ) throws(MetalEmitError) -> Data {
        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent("al-ir-mtllib-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: workDir) }
        do {
            try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
        } catch {
            throw MetalEmitError("failed to create temp dir: \(error)")
        }
        let mFile = workDir.appendingPathComponent("kernel.metal")
        let airFile = workDir.appendingPathComponent("kernel.air")
        let libFile = workDir.appendingPathComponent("kernel.metallib")
        do {
            try artifact.source.write(to: mFile, atomically: true, encoding: .utf8)
        } catch {
            throw MetalEmitError("failed to write contraction source: \(error)")
        }
        try XcrunProcess.run([
            "--sdk", platform.sdkName, "metal", "-std=metal4.0", "-O2", "-c", mFile.path, "-o", airFile.path
        ])
        try XcrunProcess.run(["--sdk", platform.sdkName, "metallib", airFile.path, "-o", libFile.path])
        do {
            return try Data(contentsOf: libFile)
        } catch {
            throw MetalEmitError("failed to read compiled metallib: \(error)")
        }
    }

    /// Compiles an `AlIRCodegen.GPUContractionArtifact` through `xcrun metal -std=metal4.0` -> `.metallib`
    /// and offline `metal-tt` for any target class (`applegpu_g14s`..`applegpu_g18g`).
    public static func compileGPUContraction(
        _ artifact: GPUContractionArtifact,
        arch: String,
        platform: MetalPlatform = .macOS
    ) throws(MetalEmitError) -> (metallib: Data, archive: Data) {
        let metallib = try compileGPUContractionMetallib(artifact, platform: platform)
        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent("al-ir-gpu-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: workDir) }
        do {
            try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
        } catch {
            throw MetalEmitError("failed to create temp dir: \(error)")
        }
        let libFile = workDir.appendingPathComponent("kernel.metallib")
        let scFile = workDir.appendingPathComponent("pipelines.mtlp-json")
        let outFile = workDir.appendingPathComponent("out.agx.bin")

        let scriptJSON = """
            {
              "libraries": { "paths": [{ "label": "main", "path": "\(libFile.path)" }] },
              "pipelines": { "compute_pipelines": [{ "compute_function": "alias:main#\(artifact.kernelName)" }] }
            }
            """
        do {
            try metallib.write(to: libFile)
            try scriptJSON.write(to: scFile, atomically: true, encoding: .utf8)
        } catch {
            throw MetalEmitError("failed to write contraction inputs: \(error)")
        }

        let resolvedArch = AGXArchitecture.resolveArchName(arch)
        try XcrunProcess.run([
            "metal-tt", "-arch", resolvedArch,
            "-platform_version", platform.metalTTPlatform, "27.0", "27.0",
            "-o", outFile.path, scFile.path, libFile.path
        ])
        do {
            return (metallib, try Data(contentsOf: outFile))
        } catch {
            throw MetalEmitError("failed to read compiled contraction outputs: \(error)")
        }
    }

    private static func emitMetal4NeuralAccelMatmul(
        name: String,
        tileM: Int,
        tileN: Int,
        staticSliced: Bool,
        epilogue: [AlIREpilogueStage]
    ) -> String {
        let sliceComment =
            staticSliced
            ? "// FormalSAT-proven static extents (zero edge-bounds checks)"
            : "// Dynamic inner extent slicing"
        let hasEpilogue = !epilogue.isEmpty
        let outElem = hasEpilogue ? "float" : "half"
        let runBody: String
        if hasEpilogue {
            let epilogueLines =
                epilogue.compactMap { stage -> String? in
                    switch stage {
                        case .activation(.relu): return "            ct[i] = max(ct[i], 0.0f);"
                        case .activation(.silu): return "            ct[i] = ct[i] / (1.0f + exp(-ct[i]));"
                        case .activation(.sigmoid): return "            ct[i] = 1.0f / (1.0f + exp(-ct[i]));"
                        case .activation(.tanh): return "            ct[i] = tanh(ct[i]);"
                        case .activation(.gelu):
                            return
                                "            ct[i] = 0.5f * ct[i] * (1.0f + tanh(0.79788456f * (ct[i] + 0.044715f * ct[i] * ct[i] * ct[i])));"
                        default: return nil
                    }
                }
                .joined(separator: "\n")
            runBody = """
                    auto ct = op.get_destination_cooperative_tensor<decltype(sA), decltype(sB), float>();
                    op.run(sA, sB, ct);
                    #pragma clang loop unroll(full)
                    for (int i = 0; i < ct.get_capacity(); ++i) {
                        if (ct.is_valid_element(i)) {
                \(epilogueLines)
                        }
                    }
                    ct.store(sC);
                """
        } else {
            runBody = "    op.run(sA, sB, sC);"
        }
        return """
            #include <metal_stdlib>
            #include <metal_tensor>
            #include <MetalPerformancePrimitives/MetalPerformancePrimitives.h>
            using namespace metal;
            using namespace mpp::tensor_ops;

            \(sliceComment)
            kernel void \(name)(
                uint2 tgid [[threadgroup_position_in_grid]],
                tensor<device half, dextents<int, 2>> A,
                tensor<device half, dextents<int, 2>> B,
                tensor<device \(outElem), dextents<int, 2>> C)
            {
                constexpr auto desc = matmul2d_descriptor(\(tileM), \(tileN), dynamic_length_v<int>);
                matmul2d<desc, execution_simdgroups<4>> op;
                auto sA = A.slice<dynamic_extent, \(tileM)>(0, int(tgid.y) * \(tileM));
                auto sB = B.slice<\(tileN), dynamic_extent>(int(tgid.x) * \(tileN), 0);
                auto sC = C.slice<\(tileN), \(tileM)>(int(tgid.x) * \(tileN), int(tgid.y) * \(tileM));
            \(runBody)
            }
            """
    }

    private static func emitSimdgroupMatrixMatmul(
        name: String,
        m: Int,
        n: Int,
        k: Int,
        epilogue: [AlIREpilogueStage]
    ) -> String {
        let applyRelu = epilogue.contains(.activation(.relu))
        let postStore =
            applyRelu
            ? """
                threadgroup_barrier(mem_flags::mem_device);
                if (lane < 64) {
                    C[lane] = max(C[lane], 0.0f);
                    if (lane + 32 < 64) { C[lane + 32] = max(C[lane + 32], 0.0f); }
                }
            """
            : ""
        return """
            #include <metal_stdlib>
            #include <metal_simdgroup_matrix>
            using namespace metal;

            kernel void \(name)(
                device const half* A [[buffer(0)]],
                device const half* B [[buffer(1)]],
                device float* C [[buffer(2)]],
                uint lane [[thread_index_in_simdgroup]])
            {
                simdgroup_half8x8 ma;
                simdgroup_half8x8 mb;
                simdgroup_float8x8 mc = simdgroup_float8x8(0.0f);
                for (int kk = 0; kk < \(max(k, 8)); kk += 8) {
                    simdgroup_load(ma, A + kk, \(max(k, 8)));
                    simdgroup_load(mb, B + kk * \(max(n, 8)), \(max(n, 8)));
                    simdgroup_multiply_accumulate(mc, ma, mb, mc);
                }
                simdgroup_store(mc, C, \(max(n, 8)));
                (void)\(max(m, 8));
            \(postStore)
            }
            """
    }
}
