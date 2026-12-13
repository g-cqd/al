public import AlIR
public import Foundation

extension AlIRCodegen {
    public struct DirectAIRContractionArtifact: Sendable, Equatable {
        public let airIR: String
        public let kernelName: String
        public let usesMetal4NeuralAccelerator: Bool
        public let usesBlockedTGStaging: Bool
        public let usesPredicatedTails: Bool
        public let usesQuantizedW8A16: Bool
        public let usesQuantizedW4A16: Bool
        public let usesInRegisterBias: Bool
        public let usesInRegisterEpilogue: Bool
        public let fusedEpilogueCount: Int

        public init(
            airIR: String,
            kernelName: String,
            usesMetal4NeuralAccelerator: Bool,
            usesBlockedTGStaging: Bool,
            usesPredicatedTails: Bool,
            usesQuantizedW8A16: Bool,
            usesQuantizedW4A16: Bool = false,
            usesInRegisterBias: Bool = false,
            usesInRegisterEpilogue: Bool,
            fusedEpilogueCount: Int
        ) {
            self.airIR = airIR
            self.kernelName = kernelName
            self.usesMetal4NeuralAccelerator = usesMetal4NeuralAccelerator
            self.usesBlockedTGStaging = usesBlockedTGStaging
            self.usesPredicatedTails = usesPredicatedTails
            self.usesQuantizedW8A16 = usesQuantizedW8A16
            self.usesQuantizedW4A16 = usesQuantizedW4A16
            self.usesInRegisterBias = usesInRegisterBias
            self.usesInRegisterEpilogue = usesInRegisterEpilogue
            self.fusedEpilogueCount = fusedEpilogueCount
        }
    }

    /// Directly lowers an optimized `AlIR` contraction into pure textual **Apple AIR (`air64_v29`)**
    /// with **ZERO MSL**, choosing the optimal hardware microkernel (Metal 4 Neural Accelerator,
    /// W4A16, W8A16, unpredicated `64×64` TG-staged, predicated arbitrary-shape `64×64`, or `8×8`).
    public static func emitDirectAIRContraction(
        _ fn: AlIRFunction,
        profile: TargetProfile,
        platform: MetalPlatform = .macOS,
        osVersion: (major: Int, minor: Int) = (27, 2)
    ) throws(MetalEmitError) -> DirectAIRContractionArtifact {
        guard profile.engine == .gpu else {
            throw MetalEmitError("emitDirectAIRContraction requires a GPU TargetProfile")
        }
        guard
            let cInst = fn.instructions.first(where: {
                if case .contract = $0.op { return true }
                return false
            }),
            case .contract(_, _, let dimM, let dimN, let dimK, let rhsQuant, let epilogue, _) = cInst.op
        else {
            throw MetalEmitError("function '\(fn.name)' contains no structured contract op")
        }

        if profile.matrixUnit == .metal4NeuralAccelerator {
            let ir = buildDirectAIRMetal4Matmul(
                name: fn.name,
                tileM: max(profile.preferredTileM, 32),
                tileN: max(profile.preferredTileN, 32),
                platform: platform,
                osVersion: osVersion
            )
            return DirectAIRContractionArtifact(
                airIR: ir,
                kernelName: fn.name,
                usesMetal4NeuralAccelerator: true,
                usesBlockedTGStaging: false,
                usesPredicatedTails: false,
                usesQuantizedW8A16: false,
                usesInRegisterEpilogue: false,
                fusedEpilogueCount: 0
            )
        }
        return emitDirectAIRSimdgroupVariant(
            name: fn.name,
            dims: (dimM.staticValue ?? 8, dimN.staticValue ?? 8, dimK.staticValue ?? 8),
            rhsQuant: rhsQuant,
            epilogue: epilogue,
            platform: platform,
            osVersion: osVersion
        )
    }

    private static func emitDirectAIRSimdgroupVariant(
        name: String,
        dims: (m: Int, n: Int, k: Int),
        rhsQuant: AlIRQuantSpec?,
        epilogue: [AlIREpilogueStage],
        platform: MetalPlatform,
        osVersion: (major: Int, minor: Int)
    ) -> DirectAIRContractionArtifact {
        let hasBias = epilogueHasBias(epilogue)
        let epi = (hasEpi: !epilogue.isEmpty, count: epilogue.count)
        if rhsQuant?.dtype == .int4Blockwise {
            let ir = buildDirectAIRQuantizedW4A16GEMM64x64(
                name: name,
                epilogue: epilogue,
                platform: platform,
                osVersion: osVersion
            )
            return makeArtifact(ir: ir, name: name, blocked: true, w4: true, epi: epi)
        }
        if rhsQuant?.dtype == .int8PerChannel {
            let ir = buildDirectAIRQuantizedW8A16GEMM64x64(
                name: name,
                epilogue: epilogue,
                platform: platform,
                osVersion: osVersion
            )
            return makeArtifact(ir: ir, name: name, blocked: true, w8: true, epi: epi)
        }
        if dims.m >= 64, dims.n >= 64, dims.k >= 32, dims.m % 64 == 0, dims.n % 64 == 0, dims.k % 32 == 0 {
            let ir = buildDirectAIRBlockedGEMM64x64(
                name: name,
                epilogue: epilogue,
                platform: platform,
                osVersion: osVersion
            )
            return makeArtifact(ir: ir, name: name, blocked: true, bias: hasBias, epi: epi)
        }
        if dims.m > 8 || dims.n > 8 || dims.k > 8 {
            let ir = buildDirectAIRPredicatedGEMM64x64(
                name: name,
                epilogue: epilogue,
                platform: platform,
                osVersion: osVersion
            )
            return makeArtifact(ir: ir, name: name, blocked: true, pred: true, epi: epi)
        }
        let ir = buildDirectAIRSimdgroupMatrix(name: name, epilogue: epilogue, platform: platform, osVersion: osVersion)
        return makeArtifact(ir: ir, name: name, bias: hasBias, epi: epi)
    }

    private static func makeArtifact(
        ir: String,
        name: String,
        blocked: Bool = false,
        pred: Bool = false,
        w8: Bool = false,
        w4: Bool = false,
        bias: Bool = false,
        epi: (hasEpi: Bool, count: Int)
    ) -> DirectAIRContractionArtifact {
        DirectAIRContractionArtifact(
            airIR: ir,
            kernelName: name,
            usesMetal4NeuralAccelerator: false,
            usesBlockedTGStaging: blocked,
            usesPredicatedTails: pred,
            usesQuantizedW8A16: w8,
            usesQuantizedW4A16: w4,
            usesInRegisterBias: bias,
            usesInRegisterEpilogue: epi.hasEpi,
            fusedEpilogueCount: epi.count
        )
    }

    /// Compiles a zero-MSL `DirectAIRContractionArtifact` (`.ll` -> `.air` -> `.metallib` -> `metal-tt` AGX archive).
    public static func compileDirectAIRContraction(
        _ artifact: DirectAIRContractionArtifact,
        arch: String,
        platform: MetalPlatform = .macOS
    ) throws(MetalEmitError) -> (metallib: Data, archive: Data) {
        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent("al-direct-air-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: workDir) }
        do {
            try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
        } catch {
            throw MetalEmitError("failed to create temp direct-AIR dir: \(error)")
        }
        let llFile = workDir.appendingPathComponent("kernel.ll")
        let airFile = workDir.appendingPathComponent("kernel.air")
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
            try artifact.airIR.write(to: llFile, atomically: true, encoding: .utf8)
            try scriptJSON.write(to: scFile, atomically: true, encoding: .utf8)
        } catch {
            throw MetalEmitError("failed to write direct AIR files: \(error)")
        }

        let resolvedArch = AGXArchitecture.resolveArchName(arch)
        try XcrunProcess.run(["--sdk", platform.sdkName, "metal", "-c", llFile.path, "-o", airFile.path])
        try XcrunProcess.run(["--sdk", platform.sdkName, "metallib", airFile.path, "-o", libFile.path])
        try XcrunProcess.run([
            "metal-tt", "-arch", resolvedArch,
            "-platform_version", platform.metalTTPlatform, "27.0", "27.0",
            "-o", outFile.path, scFile.path, libFile.path
        ])
        do {
            return (try Data(contentsOf: libFile), try Data(contentsOf: outFile))
        } catch {
            throw MetalEmitError("failed to read compiled direct-AIR outputs: \(error)")
        }
    }

    private static func buildDirectAIRSimdgroupMatrix(
        name: String,
        epilogue: [AlIREpilogueStage],
        platform: MetalPlatform,
        osVersion: (major: Int, minor: Int)
    ) -> String {
        let hasBias = epilogueHasBias(epilogue)
        let laneSetup = hasBias ? emitLaneColumnOffset() + "\n  %biasZero = add i64 0, 0\n" : ""
        let (epiLines, finalReg) = emitInRegisterTileEpilogue(
            inputReg: "%mc",
            prefix: "tile",
            epilogue: epilogue,
            biasColBaseReg: hasBias ? "%biasZero" : nil
        )
        let epiStr = epiLines.isEmpty ? "" : epiLines.joined(separator: "\n") + "\n"
        let expDecl =
            epilogueNeedsExp(epilogue)
            ? "declare <64 x float> @llvm.exp.v64f32(<64 x float>) local_unnamed_addr #2\n" : ""
        let sigParams =
            hasBias
            ? "half addrspace(1)* noalias nonnull nocapture noundef readonly \"air-buffer-no-alias\" %A, half addrspace(1)* noalias nonnull nocapture noundef readonly \"air-buffer-no-alias\" %B, float addrspace(1)* noalias nonnull nocapture noundef writeonly \"air-buffer-no-alias\" %C, float addrspace(1)* noalias nonnull nocapture noundef readonly \"air-buffer-no-alias\" %bias, i32 noundef %lane"
            : "half addrspace(1)* noalias nonnull nocapture noundef readonly \"air-buffer-no-alias\" %A, half addrspace(1)* noalias nonnull nocapture noundef readonly \"air-buffer-no-alias\" %B, float addrspace(1)* noalias nonnull nocapture noundef writeonly \"air-buffer-no-alias\" %C"
        let body = """
            define void @\(name)(\(sigParams)) local_unnamed_addr #0 {
            entry:
              %acc = tail call fast <64 x float> @air.simdgroup_matrix_8x8_init_diag.v64f32.f32(float 0.000000e+00) #3
              %ma = tail call fast <64 x half> @air.simdgroup_matrix_8x8_load.v64f16.p1f16(half addrspace(1)* nocapture readonly %A, <2 x i64> <i64 8, i64 8>, <2 x i64> <i64 1, i64 8>, <2 x i64> zeroinitializer) #4
              %mb = tail call fast <64 x half> @air.simdgroup_matrix_8x8_load.v64f16.p1f16(half addrspace(1)* nocapture readonly %B, <2 x i64> <i64 8, i64 8>, <2 x i64> <i64 1, i64 8>, <2 x i64> zeroinitializer) #4
              %mc = tail call fast <64 x float> @air.simdgroup_matrix_8x8_multiply_accumulate.v64f32.v64f16.v64f16.v64f32(<64 x half> %ma, <64 x half> %mb, <64 x float> %acc) #3
            \(laneSetup)\(epiStr)  tail call void @air.simdgroup_matrix_8x8_store.v64f32.p1f32(<64 x float> \(finalReg), float addrspace(1)* nocapture writeonly %C, <2 x i64> <i64 8, i64 8>, <2 x i64> <i64 1, i64 8>, <2 x i64> zeroinitializer) #5
              ret void
            }

            \(expDecl)declare <64 x float> @air.simdgroup_matrix_8x8_init_diag.v64f32.f32(float) local_unnamed_addr #1
            declare <64 x half> @air.simdgroup_matrix_8x8_load.v64f16.p1f16(half addrspace(1)* nocapture readonly, <2 x i64>, <2 x i64>, <2 x i64>) local_unnamed_addr #4
            declare <64 x float> @air.simdgroup_matrix_8x8_multiply_accumulate.v64f32.v64f16.v64f16.v64f32(<64 x half>, <64 x half>, <64 x float>) local_unnamed_addr #1
            declare void @air.simdgroup_matrix_8x8_store.v64f32.p1f32(<64 x float>, float addrspace(1)* nocapture writeonly, <2 x i64>, <2 x i64>, <2 x i64>) local_unnamed_addr #5

            attributes #0 = { convergent mustprogress nounwind willreturn "approx-func-fp-math"="true" "frame-pointer"="all" "min-legal-vector-width"="2048" "no-builtins" "no-infs-fp-math"="true" "no-nans-fp-math"="true" "no-signed-zeros-fp-math"="true" "no-trapping-math"="true" "unsafe-fp-math"="true" }
            attributes #1 = { convergent mustprogress nounwind willreturn }
            attributes #2 = { mustprogress nofree nosync nounwind readnone willreturn }
            attributes #3 = { convergent nounwind willreturn }
            attributes #4 = { convergent nounwind readonly willreturn }
            attributes #5 = { convergent nounwind willreturn writeonly }
            """
        let kernelMD =
            hasBias
            ? """
            !9 = !{void (half addrspace(1)*, half addrspace(1)*, float addrspace(1)*, float addrspace(1)*, i32)* @\(name), !10, !11}
            !10 = !{}
            !11 = !{!12, !13, !14, !15, !20}
            !12 = !{i32 0, !"air.buffer", !"air.location_index", i32 0, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"A"}
            !13 = !{i32 1, !"air.buffer", !"air.location_index", i32 1, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"B"}
            !14 = !{i32 2, !"air.buffer", !"air.location_index", i32 2, i32 1, !"air.read_write", !"air.address_space", i32 1, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"C"}
            !15 = !{i32 3, !"air.buffer", !"air.location_index", i32 3, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"bias"}
            !20 = !{i32 4, !"air.thread_index_in_simdgroup", !"air.arg_type_name", !"uint", !"air.arg_name", !"lane"}
            """
            : """
            !9 = !{void (half addrspace(1)*, half addrspace(1)*, float addrspace(1)*)* @\(name), !10, !11}
            !10 = !{}
            !11 = !{!12, !13, !14}
            !12 = !{i32 0, !"air.buffer", !"air.location_index", i32 0, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"A"}
            !13 = !{i32 1, !"air.buffer", !"air.location_index", i32 1, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"B"}
            !14 = !{i32 2, !"air.buffer", !"air.location_index", i32 2, i32 1, !"air.read_write", !"air.address_space", i32 1, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"C"}
            """
        return wrapAIRModule(
            comment: "Direct zero-MSL Apple AIR simdgroup_matrix 8x8 with in-register <64 x float> bias+activation",
            platform: platform,
            osVersion: osVersion,
            body: body,
            kernelMetadata: kernelMD
        )
    }

    private static func buildDirectAIRMetal4Matmul(
        name: String,
        tileM: Int,
        tileN: Int,
        platform: MetalPlatform,
        osVersion: (major: Int, minor: Int)
    ) -> String {
        let body = """
            %"struct.mpp::tensor_ops::matmul2d_descriptor" = type { i32, i32, i32, i8, i8, i8, i32 }
            %struct._tensor_t = type opaque
            %"struct.metal::tensor_slice" = type { [2 x i32], %struct._tensor_t addrspace(1)* }
            @matmul_desc_const = private unnamed_addr constant %"struct.mpp::tensor_ops::matmul2d_descriptor" { i32 \(tileM), i32 \(tileN), i32 2147483647, i8 0, i8 0, i8 0, i32 0 }

            define void @\(name)(<2 x i32> noundef %tgid, %struct._tensor_t addrspace(1)* %A, %struct._tensor_t addrspace(1)* %B, %struct._tensor_t addrspace(1)* %C) local_unnamed_addr #0 {
            entry:
              %desc = alloca %"struct.mpp::tensor_ops::matmul2d_descriptor", align 4
              %sA = alloca %"struct.metal::tensor_slice", align 8
              %sB = alloca %"struct.metal::tensor_slice", align 8
              %sC = alloca %"struct.metal::tensor_slice", align 8
              %gx = extractelement <2 x i32> %tgid, i64 0
              %gy = extractelement <2 x i32> %tgid, i64 1
              %ox = mul nsw i32 %gx, \(tileN)
              %oy = mul nsw i32 %gy, \(tileM)
              %a0 = getelementptr inbounds %"struct.metal::tensor_slice", %"struct.metal::tensor_slice"* %sA, i64 0, i32 0, i64 0
              store i32 0, i32* %a0, align 8
              %a1 = getelementptr inbounds %"struct.metal::tensor_slice", %"struct.metal::tensor_slice"* %sA, i64 0, i32 0, i64 1
              store i32 %oy, i32* %a1, align 4
              %ap = getelementptr inbounds %"struct.metal::tensor_slice", %"struct.metal::tensor_slice"* %sA, i64 0, i32 1
              store %struct._tensor_t addrspace(1)* %A, %struct._tensor_t addrspace(1)** %ap, align 8
              %b0 = getelementptr inbounds %"struct.metal::tensor_slice", %"struct.metal::tensor_slice"* %sB, i64 0, i32 0, i64 0
              store i32 %ox, i32* %b0, align 8
              %b1 = getelementptr inbounds %"struct.metal::tensor_slice", %"struct.metal::tensor_slice"* %sB, i64 0, i32 0, i64 1
              store i32 0, i32* %b1, align 4
              %bp = getelementptr inbounds %"struct.metal::tensor_slice", %"struct.metal::tensor_slice"* %sB, i64 0, i32 1
              store %struct._tensor_t addrspace(1)* %B, %struct._tensor_t addrspace(1)** %bp, align 8
              %c0 = getelementptr inbounds %"struct.metal::tensor_slice", %"struct.metal::tensor_slice"* %sC, i64 0, i32 0, i64 0
              store i32 %ox, i32* %c0, align 8
              %c1 = getelementptr inbounds %"struct.metal::tensor_slice", %"struct.metal::tensor_slice"* %sC, i64 0, i32 0, i64 1
              store i32 %oy, i32* %c1, align 4
              %cp = getelementptr inbounds %"struct.metal::tensor_slice", %"struct.metal::tensor_slice"* %sC, i64 0, i32 1
              store %struct._tensor_t addrspace(1)* %C, %struct._tensor_t addrspace(1)** %cp, align 8
              %sg = tail call i32 @air.get_simdgroup_size.i32() #4
              %threads = shl i32 %sg, 2
              %dPtr = bitcast %"struct.mpp::tensor_ops::matmul2d_descriptor"* %desc to i8*
              call void @llvm.memcpy.p0i8.p0i8.i64(i8* noundef nonnull align 4 dereferenceable(20) %dPtr, i8* noundef nonnull align 4 dereferenceable(20) bitcast (%"struct.mpp::tensor_ops::matmul2d_descriptor"* @matmul_desc_const to i8*), i64 20, i1 false)
              %pA = bitcast %"struct.metal::tensor_slice"* %sA to i8*
              %pB = bitcast %"struct.metal::tensor_slice"* %sB to i8*
              %pC = bitcast %"struct.metal::tensor_slice"* %sC to i8*
              call void @__tensorops_impl_matmul2d_op_run_dv_f16_dv_f16_dv_f16_v2(%"struct.mpp::tensor_ops::matmul2d_descriptor"* noundef nonnull align 4 dereferenceable(20) %desc, i8* noundef nonnull %pA, i32 noundef 1, i32 noundef 0, i32 noundef 0, i32 noundef 0, i32 noundef -1, i32 noundef \(tileM), i8* noundef nonnull %pB, i32 noundef 1, i32 noundef 0, i32 noundef 0, i32 noundef 0, i32 noundef \(tileN), i32 noundef -1, i8* noundef nonnull %pC, i32 noundef 1, i32 noundef \(tileN), i32 noundef \(tileM), i32 noundef %threads) #5
              ret void
            }

            declare void @llvm.memcpy.p0i8.p0i8.i64(i8* noalias nocapture writeonly, i8* noalias nocapture readonly, i64, i1 immarg) #1
            declare void @__tensorops_impl_matmul2d_op_run_dv_f16_dv_f16_dv_f16_v2(%"struct.mpp::tensor_ops::matmul2d_descriptor"* noundef nonnull align 4 dereferenceable(20), i8* noundef, i32 noundef, i32 noundef, i32 noundef, i32 noundef, i32 noundef, i32 noundef, i8* noundef, i32 noundef, i32 noundef, i32 noundef, i32 noundef, i32 noundef, i32 noundef, i8* noundef, i32 noundef, i32 noundef, i32 noundef, i32 noundef) local_unnamed_addr #2 section "air.externally_defined"
            declare i32 @air.get_simdgroup_size.i32() local_unnamed_addr #3

            attributes #0 = { convergent nounwind "approx-func-fp-math"="true" "frame-pointer"="all" "min-legal-vector-width"="64" "no-builtins" "no-infs-fp-math"="true" "no-nans-fp-math"="true" "no-signed-zeros-fp-math"="true" "no-trapping-math"="true" "unsafe-fp-math"="true" }
            attributes #1 = { argmemonly mustprogress nofree nounwind willreturn }
            attributes #2 = { convergent "approx-func-fp-math"="true" "frame-pointer"="all" "no-builtins" "no-infs-fp-math"="true" "no-nans-fp-math"="true" "no-signed-zeros-fp-math"="true" "no-trapping-math"="true" "unsafe-fp-math"="true" }
            attributes #3 = { mustprogress nofree nosync nounwind readnone willreturn }
            attributes #4 = { nounwind readnone willreturn }
            attributes #5 = { convergent nobuiltin nounwind "no-builtins" }
            """
        let kernelMD = """
            !9 = !{void (<2 x i32>, %struct._tensor_t addrspace(1)*, %struct._tensor_t addrspace(1)*, %struct._tensor_t addrspace(1)*)* @\(name), !10, !11}
            !10 = !{}
            !11 = !{!12, !13, !14, !15}
            !12 = !{i32 0, !"air.threadgroup_position_in_grid", !"air.arg_type_name", !"uint2", !"air.arg_name", !"tgid"}
            !13 = !{i32 1, !"air.tensor", !"air.location_index", i32 0, i32 1, !"air.read_write", !"air.address_space", i32 1, !"air.arg_type_name", !"tensor<half, dextents<int, 2>>", !"air.arg_name", !"A"}
            !14 = !{i32 2, !"air.tensor", !"air.location_index", i32 1, i32 1, !"air.read_write", !"air.address_space", i32 1, !"air.arg_type_name", !"tensor<half, dextents<int, 2>>", !"air.arg_name", !"B"}
            !15 = !{i32 3, !"air.tensor", !"air.location_index", i32 2, i32 1, !"air.read_write", !"air.address_space", i32 1, !"air.arg_type_name", !"tensor<half, dextents<int, 2>>", !"air.arg_name", !"C"}
            """
        return wrapAIRModule(
            comment: "Direct zero-MSL Apple AIR Metal 4 Neural Accelerator matmul2d (M5/M6 Apple10/Apple11)",
            platform: platform,
            osVersion: osVersion,
            body: body,
            kernelMetadata: kernelMD
        )
    }

    static func wrapAIRModule(
        comment: String,
        platform: MetalPlatform,
        osVersion: (major: Int, minor: Int),
        body: String,
        kernelMetadata: String,
        extraMetadata: String = ""
    ) -> String {
        """
        ; \(comment)
        target datalayout = "e-p:64:64:64-i1:8:8-i8:8:8-i16:16:16-i32:32:32-i64:64:64-f32:32:32-f64:64:64-v16:16:16-v24:32:32-v32:32:32-v48:64:64-v64:64:64-v96:128:128-v128:128:128-v192:256:256-v256:256:256-v512:512:512-v1024:1024:1024-n8:16:32"
        target triple = "air64_v29-apple-\(platform.airTripleOS)\(osVersion.major).\(osVersion.minor).0"

        \(body)

        !llvm.module.flags = !{!0, !1, !2, !3, !4, !5, !6, !7, !8}
        !air.kernel = !{!9}
        !air.compile_options = !{!16, !17}
        !air.version = !{!18}
        !air.language_version = !{!19}

        !0 = !{i32 2, !"SDK Version", [2 x i32] [i32 \(osVersion.major), i32 \(osVersion.minor)]}
        !1 = !{i32 1, !"wchar_size", i32 4}
        !2 = !{i32 7, !"frame-pointer", i32 2}
        !3 = !{i32 7, !"air.max_device_buffers", i32 31}
        !4 = !{i32 7, !"air.max_constant_buffers", i32 31}
        !5 = !{i32 7, !"air.max_threadgroup_buffers", i32 31}
        !6 = !{i32 7, !"air.max_textures", i32 128}
        !7 = !{i32 7, !"air.max_read_write_textures", i32 8}
        !8 = !{i32 7, !"air.max_samplers", i32 16}
        \(kernelMetadata)
        !16 = !{!"air.compile.denorms_disable"}
        !17 = !{!"air.compile.fast_math_enable"}
        !18 = !{i32 2, i32 9, i32 0}
        !19 = !{!"Metal", i32 4, i32 0, i32 0}
        \(extraMetadata)
        """
    }
}
