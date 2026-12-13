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
        public let usesInRegisterEpilogue: Bool
        public let fusedEpilogueCount: Int

        public init(
            airIR: String,
            kernelName: String,
            usesMetal4NeuralAccelerator: Bool,
            usesBlockedTGStaging: Bool,
            usesPredicatedTails: Bool,
            usesQuantizedW8A16: Bool,
            usesInRegisterEpilogue: Bool,
            fusedEpilogueCount: Int
        ) {
            self.airIR = airIR
            self.kernelName = kernelName
            self.usesMetal4NeuralAccelerator = usesMetal4NeuralAccelerator
            self.usesBlockedTGStaging = usesBlockedTGStaging
            self.usesPredicatedTails = usesPredicatedTails
            self.usesQuantizedW8A16 = usesQuantizedW8A16
            self.usesInRegisterEpilogue = usesInRegisterEpilogue
            self.fusedEpilogueCount = fusedEpilogueCount
        }
    }

    /// Directly lowers an optimized `AlIR` contraction into pure textual **Apple AIR (`air64_v29`)**
    /// with **ZERO MSL**, automatically choosing the optimal hardware microkernel:
    /// - **M5–M6 / A19–A20 (`metal4NeuralAccelerator`):** Direct AIR `!air.tensor` + Metal 4 `matmul2d`.
    /// - **W8A16 quantized (`rhsQuant?.dtype == .int8PerChannel`):** `64×64` TG-staged GEMM unpacking
    ///   INT8 weights + FP16 per-column scales on the fly inside the `K_BLK=32` staging loop.
    /// - **Tile-divisible `M,N >= 64, K >= 32` (`FormalSAT` proven):** Zero-overhead unpredicated `64×64`
    ///   TG-staged `4×4` register-blocked K-loop GEMM (`2.64 TFLOP/s`, `1.13x` Apple MPS on M3).
    /// - **Arbitrary non-divisible shapes (`M, N, K > 8`):** Predicated `64×64` TG-staged GEMM with
    ///   bounds-masked staging & writeback.
    /// - **Small `8×8` tile:** Compact `@air.simdgroup_matrix_8x8_*` with in-register `<64 x float>` epilogue.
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
        if rhsQuant?.dtype == .int8PerChannel {
            let ir = buildDirectAIRQuantizedW8A16GEMM64x64(
                name: name,
                epilogue: epilogue,
                platform: platform,
                osVersion: osVersion
            )
            return DirectAIRContractionArtifact(
                airIR: ir,
                kernelName: name,
                usesMetal4NeuralAccelerator: false,
                usesBlockedTGStaging: true,
                usesPredicatedTails: false,
                usesQuantizedW8A16: true,
                usesInRegisterEpilogue: !epilogue.isEmpty,
                fusedEpilogueCount: epilogue.count
            )
        }
        if dims.m >= 64, dims.n >= 64, dims.k >= 32, dims.m % 64 == 0, dims.n % 64 == 0, dims.k % 32 == 0 {
            let ir = buildDirectAIRBlockedGEMM64x64(
                name: name,
                epilogue: epilogue,
                platform: platform,
                osVersion: osVersion
            )
            return DirectAIRContractionArtifact(
                airIR: ir,
                kernelName: name,
                usesMetal4NeuralAccelerator: false,
                usesBlockedTGStaging: true,
                usesPredicatedTails: false,
                usesQuantizedW8A16: false,
                usesInRegisterEpilogue: !epilogue.isEmpty,
                fusedEpilogueCount: epilogue.count
            )
        }
        if dims.m > 8 || dims.n > 8 || dims.k > 8 {
            let ir = buildDirectAIRPredicatedGEMM64x64(
                name: name,
                epilogue: epilogue,
                platform: platform,
                osVersion: osVersion
            )
            return DirectAIRContractionArtifact(
                airIR: ir,
                kernelName: name,
                usesMetal4NeuralAccelerator: false,
                usesBlockedTGStaging: true,
                usesPredicatedTails: true,
                usesQuantizedW8A16: false,
                usesInRegisterEpilogue: !epilogue.isEmpty,
                fusedEpilogueCount: epilogue.count
            )
        }
        let ir = buildDirectAIRSimdgroupMatrix(name: name, epilogue: epilogue, platform: platform, osVersion: osVersion)
        return DirectAIRContractionArtifact(
            airIR: ir,
            kernelName: name,
            usesMetal4NeuralAccelerator: false,
            usesBlockedTGStaging: false,
            usesPredicatedTails: false,
            usesQuantizedW8A16: false,
            usesInRegisterEpilogue: !epilogue.isEmpty,
            fusedEpilogueCount: epilogue.count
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

    // MARK: - In-Register <64 x float> Epilogues (ReLU, Abs, Sigmoid, SiLU, Tanh, GELU — Zero Barrier!)

    static func epilogueNeedsExp(_ epilogue: [AlIREpilogueStage]) -> Bool {
        epilogue.contains {
            if case .activation(let act) = $0 {
                return act == .sigmoid || act == .silu || act == .tanh || act == .gelu
            }
            return false
        }
    }

    static func splatV64(_ scalarLit: String, name: String, into lines: inout [String]) -> String {
        let ins = "%\(name)_ins"
        let spl = "%\(name)_spl"
        lines.append("  \(ins) = insertelement <64 x float> poison, float \(scalarLit), i64 0")
        lines.append("  \(spl) = shufflevector <64 x float> \(ins), <64 x float> poison, <64 x i32> zeroinitializer")
        return spl
    }

    /// Emits in-register `<64 x float>` activation directly on a `simdgroup_float8x8` vector register
    /// before `simdgroup_matrix_8x8_store` — zero barrier, zero TG bounce, zero global reload!
    static func emitInRegisterTileEpilogue(
        inputReg: String,
        prefix: String,
        epilogue: [AlIREpilogueStage]
    ) -> (lines: [String], resultReg: String) {
        var lines: [String] = []
        var cur = inputReg
        for (idx, stage) in epilogue.enumerated() {
            guard case .activation(let act) = stage else { continue }
            cur = emitSingleV64Activation(act, input: cur, tag: "\(prefix)_\(idx)", into: &lines)
        }
        return (lines, cur)
    }

    private static func emitSingleV64Activation(
        _ act: AlIRElemOp,
        input: String,
        tag: String,
        into lines: inout [String]
    ) -> String {
        switch act {
            case .relu:
                let pos = "%\(tag)_pos"
                let out = "%\(tag)_relu"
                lines.append("  \(pos) = fcmp fast ogt <64 x float> \(input), zeroinitializer")
                lines.append(
                    "  \(out) = select fast <64 x i1> \(pos), <64 x float> \(input), <64 x float> zeroinitializer"
                )
                return out
            case .abs:
                let neg = "%\(tag)_neg"
                let pos = "%\(tag)_apos"
                let out = "%\(tag)_abs"
                lines.append("  \(neg) = fneg fast <64 x float> \(input)")
                lines.append("  \(pos) = fcmp fast oge <64 x float> \(input), zeroinitializer")
                lines.append("  \(out) = select fast <64 x i1> \(pos), <64 x float> \(input), <64 x float> \(neg)")
                return out
            case .sigmoid, .silu:
                let neg = "%\(tag)_neg"
                let ex = "%\(tag)_exp"
                let ones = splatV64("1.000000e+00", name: "\(tag)_one", into: &lines)
                let den = "%\(tag)_den"
                let out = "%\(tag)_out"
                lines.append("  \(neg) = fneg fast <64 x float> \(input)")
                lines.append("  \(ex) = tail call fast <64 x float> @llvm.exp.v64f32(<64 x float> \(neg))")
                lines.append("  \(den) = fadd fast <64 x float> \(ex), \(ones)")
                lines.append("  \(out) = fdiv fast <64 x float> \(act == .silu ? input : ones), \(den)")
                return out
            case .tanh:
                let twos = splatV64("2.000000e+00", name: "\(tag)_two", into: &lines)
                let ones = splatV64("1.000000e+00", name: "\(tag)_one", into: &lines)
                let m2x = "%\(tag)_m2x"
                let ex = "%\(tag)_exp"
                let num = "%\(tag)_num"
                let den = "%\(tag)_den"
                let out = "%\(tag)_tanh"
                lines.append("  \(m2x) = fmul fast <64 x float> \(input), \(twos)")
                let neg = "%\(tag)_nm2x"
                lines.append("  \(neg) = fneg fast <64 x float> \(m2x)")
                lines.append("  \(ex) = tail call fast <64 x float> @llvm.exp.v64f32(<64 x float> \(neg))")
                lines.append("  \(num) = fsub fast <64 x float> \(ones), \(ex)")
                lines.append("  \(den) = fadd fast <64 x float> \(ones), \(ex)")
                lines.append("  \(out) = fdiv fast <64 x float> \(num), \(den)")
                return out
            case .gelu:
                // Fast sigmoid GELU approximation: x * sigmoid(1.702 * x)
                let k = splatV64("0x3FFB3B6460000000", name: "\(tag)_gk", into: &lines)
                let ones = splatV64("1.000000e+00", name: "\(tag)_one", into: &lines)
                let kx = "%\(tag)_kx"
                let nkx = "%\(tag)_nkx"
                let ex = "%\(tag)_exp"
                let den = "%\(tag)_den"
                let out = "%\(tag)_gelu"
                lines.append("  \(kx) = fmul fast <64 x float> \(input), \(k)")
                lines.append("  \(nkx) = fneg fast <64 x float> \(kx)")
                lines.append("  \(ex) = tail call fast <64 x float> @llvm.exp.v64f32(<64 x float> \(nkx))")
                lines.append("  \(den) = fadd fast <64 x float> \(ex), \(ones)")
                lines.append("  \(out) = fdiv fast <64 x float> \(input), \(den)")
                return out
            default:
                return input
        }
    }

    private static func buildDirectAIRSimdgroupMatrix(
        name: String,
        epilogue: [AlIREpilogueStage],
        platform: MetalPlatform,
        osVersion: (major: Int, minor: Int)
    ) -> String {
        let (epiLines, finalReg) = emitInRegisterTileEpilogue(inputReg: "%mc", prefix: "tile", epilogue: epilogue)
        let epiStr = epiLines.isEmpty ? "" : epiLines.joined(separator: "\n") + "\n"
        let expDecl =
            epilogueNeedsExp(epilogue)
            ? "declare <64 x float> @llvm.exp.v64f32(<64 x float>) local_unnamed_addr #2\n" : ""
        let body = """
            define void @\(name)(half addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %A, half addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %B, float addrspace(1)* noalias nonnull nocapture noundef writeonly "air-buffer-no-alias" %C) local_unnamed_addr #0 {
            entry:
              %acc = tail call fast <64 x float> @air.simdgroup_matrix_8x8_init_diag.v64f32.f32(float 0.000000e+00) #3
              %ma = tail call fast <64 x half> @air.simdgroup_matrix_8x8_load.v64f16.p1f16(half addrspace(1)* nocapture readonly %A, <2 x i64> <i64 8, i64 8>, <2 x i64> <i64 1, i64 8>, <2 x i64> zeroinitializer) #4
              %mb = tail call fast <64 x half> @air.simdgroup_matrix_8x8_load.v64f16.p1f16(half addrspace(1)* nocapture readonly %B, <2 x i64> <i64 8, i64 8>, <2 x i64> <i64 1, i64 8>, <2 x i64> zeroinitializer) #4
              %mc = tail call fast <64 x float> @air.simdgroup_matrix_8x8_multiply_accumulate.v64f32.v64f16.v64f16.v64f32(<64 x half> %ma, <64 x half> %mb, <64 x float> %acc) #3
            \(epiStr)  tail call void @air.simdgroup_matrix_8x8_store.v64f32.p1f32(<64 x float> \(finalReg), float addrspace(1)* nocapture writeonly %C, <2 x i64> <i64 8, i64 8>, <2 x i64> <i64 1, i64 8>, <2 x i64> zeroinitializer) #5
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
        let kernelMD = """
            !9 = !{void (half addrspace(1)*, half addrspace(1)*, float addrspace(1)*)* @\(name), !10, !11}
            !10 = !{}
            !11 = !{!12, !13, !14}
            !12 = !{i32 0, !"air.buffer", !"air.location_index", i32 0, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"A"}
            !13 = !{i32 1, !"air.buffer", !"air.location_index", i32 1, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"B"}
            !14 = !{i32 2, !"air.buffer", !"air.location_index", i32 2, i32 1, !"air.read_write", !"air.address_space", i32 1, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"C"}
            """
        return wrapAIRModule(
            comment: "Direct zero-MSL Apple AIR simdgroup_matrix 8x8 with in-register <64 x float> epilogue",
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
