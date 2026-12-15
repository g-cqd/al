public import AlIR

extension AlIRCodegen {
    /// Emits a zero-MSL vectorized `<4 x float>` (`128-bit` AGX3 `ld.dev.w4` / `st.dev.w4`) fused
    /// `SAXPY + activation` kernel with full `!tbaa` + `!alias.scope` / `!noalias` metadata.
    public static func emitDirectAIRVectorizedFMA(
        name: String,
        activation: AlIRElemOp? = .silu,
        platform: MetalPlatform = .macOS,
        osVersion: (major: Int, minor: Int) = (27, 2)
    ) -> DirectAIRContractionArtifact {
        let (actLines, finalReg, extraDecl) = buildVec4Activation(activation)
        let body = """
            define void @\(name)(<4 x float> addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %a, <4 x float> addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %b, <4 x float> addrspace(1)* noalias nonnull nocapture noundef writeonly "air-buffer-no-alias" %out, float addrspace(2)* nocapture noundef readonly align 4 dereferenceable(4) "air-buffer-no-alias" %alpha, i32 noundef %gid) local_unnamed_addr #0 {
            entry:
              %idx = zext i32 %gid to i64
              %pa = getelementptr inbounds <4 x float>, <4 x float> addrspace(1)* %a, i64 %idx
              %va = load <4 x float>, <4 x float> addrspace(1)* %pa, align 16, !tbaa !30, !alias.scope !34, !noalias !37
              %pb = getelementptr inbounds <4 x float>, <4 x float> addrspace(1)* %b, i64 %idx
              %vb = load <4 x float>, <4 x float> addrspace(1)* %pb, align 16, !tbaa !30, !alias.scope !35, !noalias !38
              %al = load float, float addrspace(2)* %alpha, align 4
              %v0 = insertelement <4 x float> poison, float %al, i64 0
              %val = shufflevector <4 x float> %v0, <4 x float> poison, <4 x i32> zeroinitializer
              %x = tail call fast <4 x float> @air.fma.v4f32(<4 x float> %va, <4 x float> %val, <4 x float> %vb)
            \(actLines)  %po = getelementptr inbounds <4 x float>, <4 x float> addrspace(1)* %out, i64 %idx
              store <4 x float> \(finalReg), <4 x float> addrspace(1)* %po, align 16, !tbaa !30, !alias.scope !36, !noalias !39
              ret void
            }

            declare <4 x float> @air.fma.v4f32(<4 x float>, <4 x float>, <4 x float>) local_unnamed_addr #1
            \(extraDecl)
            attributes #0 = { convergent mustprogress nounwind willreturn "approx-func-fp-math"="true" "frame-pointer"="all" "min-legal-vector-width"="128" "no-builtins" "no-infs-fp-math"="true" "no-nans-fp-math"="true" "no-signed-zeros-fp-math"="true" "no-trapping-math"="true" "unsafe-fp-math"="true" }
            attributes #1 = { mustprogress nofree nosync nounwind readnone willreturn }
            """
        let kernelMD = """
            !9 = !{void (<4 x float> addrspace(1)*, <4 x float> addrspace(1)*, <4 x float> addrspace(1)*, float addrspace(2)*, i32)* @\(name), !10, !11}
            !10 = !{}
            !11 = !{!12, !13, !14, !15, !20}
            !12 = !{i32 0, !"air.buffer", !"air.location_index", i32 0, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 16, !"air.arg_type_align_size", i32 16, !"air.arg_type_name", !"float4", !"air.arg_name", !"a"}
            !13 = !{i32 1, !"air.buffer", !"air.location_index", i32 1, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 16, !"air.arg_type_align_size", i32 16, !"air.arg_type_name", !"float4", !"air.arg_name", !"b"}
            !14 = !{i32 2, !"air.buffer", !"air.location_index", i32 2, i32 1, !"air.read_write", !"air.address_space", i32 1, !"air.arg_type_size", i32 16, !"air.arg_type_align_size", i32 16, !"air.arg_type_name", !"float4", !"air.arg_name", !"out"}
            !15 = !{i32 3, !"air.buffer", !"air.buffer_size", i32 4, !"air.location_index", i32 3, i32 1, !"air.read", !"air.address_space", i32 2, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"alpha"}
            !20 = !{i32 4, !"air.thread_position_in_grid", !"air.arg_type_name", !"uint", !"air.arg_name", !"gid"}
            """
        let extraMD = """
            !30 = !{!31, !31, i64 0}
            !31 = !{!"float4", !32, i64 0}
            !32 = !{!"omnipotent char", !33, i64 0}
            !33 = !{!"Simple C++ TBAA"}
            !34 = !{!40}
            !35 = !{!41}
            !36 = !{!42}
            !37 = !{!41, !42}
            !38 = !{!40, !42}
            !39 = !{!40, !41}
            !40 = distinct !{!40, !43, !"arg0"}
            !41 = distinct !{!41, !43, !"arg1"}
            !42 = distinct !{!42, !43, !"arg2"}
            !43 = distinct !{!43, !"\(name)"}
            """
        let ir = wrapAIRModule(
            comment: "Zero-MSL Direct Apple AIR 128-bit <4 x float> (ld.dev.w4/st.dev.w4) fused FMA",
            platform: platform,
            osVersion: osVersion,
            body: body,
            kernelMetadata: kernelMD,
            extraMetadata: extraMD
        )
        return DirectAIRContractionArtifact(
            airIR: ir,
            kernelName: name,
            usesMetal4NeuralAccelerator: false,
            usesBlockedTGStaging: false,
            usesPredicatedTails: false,
            usesQuantizedW8A16: false,
            usesInRegisterEpilogue: activation != nil,
            fusedEpilogueCount: activation == nil ? 0 : 1
        )
    }

    /// Emits a zero-MSL `64×64` threadgroup-staged, `4×4` register-blocked K-loop FP16->FP32 GEMM
    /// (`4` simdgroups = `128` threads/TG, **zero-padding CuTe XOR-swizzled** `addrspace(3)` SRAM
    /// `sA[64][32]` (`2048` halfs) & `sB[32][64]` (`2048` halfs) — saving 15.8% SRAM vs padded
    /// `[64][40]`/`[32][72]` via `AlEmitMetalContracts.cuteXorSwizzle` involution on 8-half chunks,
    /// `128-bit` `<8 x half>` coalesced loads, `64` HMMAs per barrier, and in-register `<64 x float>`
    /// fused epilogues!).
    static func buildDirectAIRBlockedGEMM64x64(
        name: String,
        epilogue: [AlIREpilogueStage],
        platform: MetalPlatform,
        osVersion: (major: Int, minor: Int)
    ) -> String {
        let hasBias = epilogueHasBias(epilogue)
        var lines: [String] = []
        lines.append("@sA = internal addrspace(3) global [2048 x half] undef, align 16")
        lines.append("@sB = internal addrspace(3) global [2048 x half] undef, align 16")
        lines.append(blockedGEMMPrologue(name: name, hasBias: hasBias))
        appendBlockedGEMMZeroInits(into: &lines)
        lines.append(blockedGEMMLoopHeaderAndStage())
        appendBlockedGEMMInnerUnroll(into: &lines, swizzled: true)
        appendBlockedGEMMStoreAndEpilogue(epilogue: epilogue, hasBias: hasBias, into: &lines)
        lines.append(blockedGEMMDeclsAndAttrs(needsExp: epilogueNeedsExp(epilogue)))

        let kernelMD =
            hasBias
            ? """
            !9 = !{void (half addrspace(1)*, half addrspace(1)*, float addrspace(1)*, <4 x i32> addrspace(2)*, float addrspace(1)*, <2 x i32>, i32, i32, i32)* @\(name), !10, !11}
            !10 = !{}
            !11 = !{!12, !13, !14, !15, !20, !21, !22, !23, !24}
            !12 = !{i32 0, !"air.buffer", !"air.location_index", i32 0, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"A"}
            !13 = !{i32 1, !"air.buffer", !"air.location_index", i32 1, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"B"}
            !14 = !{i32 2, !"air.buffer", !"air.location_index", i32 2, i32 1, !"air.read_write", !"air.address_space", i32 1, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"C"}
            !15 = !{i32 3, !"air.buffer", !"air.buffer_size", i32 16, !"air.location_index", i32 3, i32 1, !"air.read", !"air.address_space", i32 2, !"air.arg_type_size", i32 16, !"air.arg_type_align_size", i32 16, !"air.arg_type_name", !"uint4", !"air.arg_name", !"dims"}
            !20 = !{i32 4, !"air.buffer", !"air.location_index", i32 4, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"bias"}
            !21 = !{i32 5, !"air.threadgroup_position_in_grid", !"air.arg_type_name", !"uint2", !"air.arg_name", !"tgid"}
            !22 = !{i32 6, !"air.thread_index_in_threadgroup", !"air.arg_type_name", !"uint", !"air.arg_name", !"tid"}
            !23 = !{i32 7, !"air.simdgroup_index_in_threadgroup", !"air.arg_type_name", !"uint", !"air.arg_name", !"sgid"}
            !24 = !{i32 8, !"air.thread_index_in_simdgroup", !"air.arg_type_name", !"uint", !"air.arg_name", !"lane"}
            """
            : """
            !9 = !{void (half addrspace(1)*, half addrspace(1)*, float addrspace(1)*, <4 x i32> addrspace(2)*, <2 x i32>, i32, i32)* @\(name), !10, !11}
            !10 = !{}
            !11 = !{!12, !13, !14, !15, !20, !21, !22}
            !12 = !{i32 0, !"air.buffer", !"air.location_index", i32 0, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"A"}
            !13 = !{i32 1, !"air.buffer", !"air.location_index", i32 1, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"B"}
            !14 = !{i32 2, !"air.buffer", !"air.location_index", i32 2, i32 1, !"air.read_write", !"air.address_space", i32 1, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"C"}
            !15 = !{i32 3, !"air.buffer", !"air.buffer_size", i32 16, !"air.location_index", i32 3, i32 1, !"air.read", !"air.address_space", i32 2, !"air.arg_type_size", i32 16, !"air.arg_type_align_size", i32 16, !"air.arg_type_name", !"uint4", !"air.arg_name", !"dims"}
            !20 = !{i32 4, !"air.threadgroup_position_in_grid", !"air.arg_type_name", !"uint2", !"air.arg_name", !"tgid"}
            !21 = !{i32 5, !"air.thread_index_in_threadgroup", !"air.arg_type_name", !"uint", !"air.arg_name", !"tid"}
            !22 = !{i32 6, !"air.simdgroup_index_in_threadgroup", !"air.arg_type_name", !"uint", !"air.arg_name", !"sgid"}
            """
        return wrapAIRModule(
            comment: "Zero-MSL Direct Apple AIR 64x64 TG-Staged 4x4 Register-Blocked FP16->FP32 GEMM",
            platform: platform,
            osVersion: osVersion,
            body: lines.joined(separator: "\n"),
            kernelMetadata: kernelMD
        )
    }

    private static func buildVec4Activation(_ act: AlIRElemOp?) -> (lines: String, reg: String, decl: String) {
        switch act {
            case .silu:
                return (
                    """
                      %nx = fneg fast <4 x float> %x
                      %ex = tail call fast <4 x float> @air.fast_exp.v4f32(<4 x float> %nx)
                      %den = fadd fast <4 x float> %ex, <float 1.0, float 1.0, float 1.0, float 1.0>
                      %res = fdiv fast <4 x float> %x, %den

                    """,
                    "%res",
                    "declare <4 x float> @air.fast_exp.v4f32(<4 x float>) local_unnamed_addr #1\n"
                )
            case .relu:
                return (
                    """
                      %pos = fcmp fast ogt <4 x float> %x, zeroinitializer
                      %res = select fast <4 x i1> %pos, <4 x float> %x, <4 x float> zeroinitializer

                    """,
                    "%res",
                    ""
                )
            default:
                return ("", "%x", "")
        }
    }

    private static func blockedGEMMPrologue(name: String, hasBias: Bool = false) -> String {
        let extraParams =
            hasBias
            ? ", float addrspace(1)* noalias nonnull nocapture noundef readonly \"air-buffer-no-alias\" %bias, <2 x i32> noundef %tgid, i32 noundef %tid, i32 noundef %sgid, i32 noundef %lane"
            : ", <2 x i32> noundef %tgid, i32 noundef %tid, i32 noundef %sgid"
        return """
            define void @\(name)(half addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %A, half addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %B, float addrspace(1)* noalias nonnull nocapture noundef writeonly "air-buffer-no-alias" %C, <4 x i32> addrspace(2)* nocapture noundef readonly align 16 dereferenceable(16) "air-buffer-no-alias" %dims\(extraParams)) local_unnamed_addr #0 {
            entry:
              %d = load <4 x i32>, <4 x i32> addrspace(2)* %dims, align 16
              %N32 = extractelement <4 x i32> %d, i64 1
              %K32 = extractelement <4 x i32> %d, i64 2
              %N = zext i32 %N32 to i64
              %K = zext i32 %K32 to i64
              %tx = extractelement <2 x i32> %tgid, i64 0
              %ty = extractelement <2 x i32> %tgid, i64 1
              %tgRow = shl nuw nsw i32 %ty, 6
              %tgCol = shl nuw nsw i32 %tx, 6
              %tgRow64 = zext i32 %tgRow to i64
              %tgCol64 = zext i32 %tgCol to i64
              %aRow0_32 = lshr i32 %tid, 2
              %aColChunk = and i32 %tid, 3
              %aCol_32 = shl nuw nsw i32 %aColChunk, 3
              %aRow0 = zext i32 %aRow0_32 to i64
              %aRow1 = add nuw nsw i64 %aRow0, 32
              %aCol = zext i32 %aCol_32 to i64
              %gARow0 = add nuw nsw i64 %tgRow64, %aRow0
              %gARow1 = add nuw nsw i64 %tgRow64, %aRow1
              %gABase0_r = mul nuw nsw i64 %gARow0, %K
              %gABase0 = add nuw nsw i64 %gABase0_r, %aCol
              %gABase1_r = mul nuw nsw i64 %gARow1, %K
              %gABase1 = add nuw nsw i64 %gABase1_r, %aCol
              ; CuTe XOR swizzle on 8-row tile index (`swizzleChunk = colChunk ^ ((row >> 3) & 3)`) — zero SRAM padding!
              %aTile0 = lshr i32 %aRow0_32, 3
              %aSwizChunk = xor i32 %aColChunk, %aTile0
              %aSwizCol32 = shl nuw nsw i32 %aSwizChunk, 3
              %aSwizCol = zext i32 %aSwizCol32 to i64
              %sAOff0_r = shl nuw nsw i64 %aRow0, 5
              %sAOff0 = add nuw nsw i64 %sAOff0_r, %aSwizCol
              %sAOff1 = add nuw nsw i64 %sAOff0, 1024
              %sAPtr0 = getelementptr inbounds [2048 x half], [2048 x half] addrspace(3)* @sA, i64 0, i64 %sAOff0
              %sAPtr1 = getelementptr inbounds [2048 x half], [2048 x half] addrspace(3)* @sA, i64 0, i64 %sAOff1
              %sAVec0 = bitcast half addrspace(3)* %sAPtr0 to <8 x half> addrspace(3)*
              %sAVec1 = bitcast half addrspace(3)* %sAPtr1 to <8 x half> addrspace(3)*
              %bRow0_32 = lshr i32 %tid, 3
              %bColChunk = and i32 %tid, 7
              %bCol_32 = shl nuw nsw i32 %bColChunk, 3
              %bRow0 = zext i32 %bRow0_32 to i64
              %bRow1 = add nuw nsw i64 %bRow0, 16
              %bCol = zext i32 %bCol_32 to i64
              %gBCol = add nuw nsw i64 %tgCol64, %bCol
              %bRow0N = mul nuw nsw i64 %bRow0, %N
              %bRow1N = mul nuw nsw i64 %bRow1, %N
              %gBBase0 = add nuw nsw i64 %bRow0N, %gBCol
              %gBBase1 = add nuw nsw i64 %bRow1N, %gBCol
              ; CuTe XOR swizzle for sB[32][64] on 8-row tile index (`bRowTile0 = bRow0 >> 3`, `bRowTile1 = bRowTile0 + 2`)!
              %bTile0 = lshr i32 %bRow0_32, 3
              %bTile1 = add nuw nsw i32 %bTile0, 2
              %bSwizChunk0 = xor i32 %bColChunk, %bTile0
              %bSwizChunk1 = xor i32 %bColChunk, %bTile1
              %bSwizCol0_32 = shl nuw nsw i32 %bSwizChunk0, 3
              %bSwizCol1_32 = shl nuw nsw i32 %bSwizChunk1, 3
              %bSwizCol0 = zext i32 %bSwizCol0_32 to i64
              %bSwizCol1 = zext i32 %bSwizCol1_32 to i64
              %sBOff0_r = shl nuw nsw i64 %bRow0, 6
              %sBOff1_r = shl nuw nsw i64 %bRow1, 6
              %sBOff0 = add nuw nsw i64 %sBOff0_r, %bSwizCol0
              %sBOff1 = add nuw nsw i64 %sBOff1_r, %bSwizCol1
              %sBPtr0 = getelementptr inbounds [2048 x half], [2048 x half] addrspace(3)* @sB, i64 0, i64 %sBOff0
              %sBPtr1 = getelementptr inbounds [2048 x half], [2048 x half] addrspace(3)* @sB, i64 0, i64 %sBOff1
              %sBVec0 = bitcast half addrspace(3)* %sBPtr0 to <8 x half> addrspace(3)*
              %sBVec1 = bitcast half addrspace(3)* %sBPtr1 to <8 x half> addrspace(3)*
              %sgRowBit = lshr i32 %sgid, 1
              %sgColBit = and i32 %sgid, 1
              %sgRow32 = shl nuw nsw i32 %sgRowBit, 5
              %sgCol32 = shl nuw nsw i32 %sgColBit, 5
              %sgRow = zext i32 %sgRow32 to i64
              %sgCol = zext i32 %sgCol32 to i64
              %sgColChunkBase = shl nuw nsw i32 %sgColBit, 2
              %sAReadBase = shl nuw nsw i64 %sgRow, 5
            """
    }

    static func appendBlockedGEMMZeroInits(into lines: inout [String], backedgeLabel: String = "%kloop") {
        for r in 0 ..< 4 {
            for c in 0 ..< 4 {
                lines.append(
                    "  %z\(r)\(c) = tail call fast <64 x float> @air.simdgroup_matrix_8x8_init_diag.v64f32.f32(float 0.000000e+00) #3"
                )
            }
        }
        lines.append("  br label %kloop")
        lines.append("kloop:")
        lines.append("  %k = phi i64 [ 0, %entry ], [ %k_next, \(backedgeLabel) ]")
        for r in 0 ..< 4 {
            for c in 0 ..< 4 {
                lines.append(
                    "  %c\(r)\(c)_0 = phi <64 x float> [ %z\(r)\(c), %entry ], [ %c\(r)\(c)_4, \(backedgeLabel) ]"
                )
            }
        }
    }

    private static func blockedGEMMLoopHeaderAndStage() -> String {
        """
          %ga0_i = add nuw nsw i64 %gABase0, %k
          %ga1_i = add nuw nsw i64 %gABase1, %k
          %ga0_p = getelementptr inbounds half, half addrspace(1)* %A, i64 %ga0_i
          %ga1_p = getelementptr inbounds half, half addrspace(1)* %A, i64 %ga1_i
          %ga0_v = bitcast half addrspace(1)* %ga0_p to <8 x half> addrspace(1)*
          %ga1_v = bitcast half addrspace(1)* %ga1_p to <8 x half> addrspace(1)*
          %va0 = load <8 x half>, <8 x half> addrspace(1)* %ga0_v, align 16
          %va1 = load <8 x half>, <8 x half> addrspace(1)* %ga1_v, align 16
          store <8 x half> %va0, <8 x half> addrspace(3)* %sAVec0, align 16
          store <8 x half> %va1, <8 x half> addrspace(3)* %sAVec1, align 16
          %kN = mul nuw nsw i64 %k, %N
          %gb0_i = add nuw nsw i64 %gBBase0, %kN
          %gb1_i = add nuw nsw i64 %gBBase1, %kN
          %gb0_p = getelementptr inbounds half, half addrspace(1)* %B, i64 %gb0_i
          %gb1_p = getelementptr inbounds half, half addrspace(1)* %B, i64 %gb1_i
          %gb0_v = bitcast half addrspace(1)* %gb0_p to <8 x half> addrspace(1)*
          %gb1_v = bitcast half addrspace(1)* %gb1_p to <8 x half> addrspace(1)*
          %vb0 = load <8 x half>, <8 x half> addrspace(1)* %gb0_v, align 16
          %vb1 = load <8 x half>, <8 x half> addrspace(1)* %gb1_v, align 16
          store <8 x half> %vb0, <8 x half> addrspace(3)* %sBVec0, align 16
          store <8 x half> %vb1, <8 x half> addrspace(3)* %sBVec1, align 16
          tail call void @air.wg.barrier(i32 2, i32 5, i32 1) #3
        """
    }

    static func appendBlockedGEMMInnerUnroll(into lines: inout [String], swizzled: Bool = false) {
        let sALen = swizzled ? 2048 : 2560
        let sBLen = swizzled ? 2048 : 2304
        let sAStride = swizzled ? 32 : 40
        let sBStride = swizzled ? 64 : 72
        for step in 0 ..< 4 {
            let ks = step * 8
            for r in 0 ..< 4 {
                let colA = swizzled ? AlEmitMetalContracts.cuteXorSwizzle(row: r, colChunk: step, mask: 3) * 8 : ks
                let offA = r * 8 * sAStride + colA
                lines.append("  %sa_i_\(step)_\(r) = add nuw nsw i64 %sAReadBase, \(offA)")
                lines.append(
                    "  %sa_p_\(step)_\(r) = getelementptr inbounds [\(sALen) x half], [\(sALen) x half] addrspace(3)* @sA, i64 0, i64 %sa_i_\(step)_\(r)"
                )
                lines.append(
                    "  %ma_\(step)_\(r) = tail call fast <64 x half> @air.simdgroup_matrix_8x8_load.v64f16.p3f16(half addrspace(3)* nocapture readonly %sa_p_\(step)_\(r), <2 x i64> <i64 8, i64 8>, <2 x i64> <i64 1, i64 \(sAStride)>, <2 x i64> zeroinitializer) #4"
                )
            }
            for c in 0 ..< 4 {
                let colB = swizzled ? AlEmitMetalContracts.cuteXorSwizzle(row: step, colChunk: c, mask: 3) * 8 : c * 8
                let offB = ks * sBStride + colB
                lines.append("  %sb_i_\(step)_\(c) = add nuw nsw i64 %sgCol, \(offB)")
                lines.append(
                    "  %sb_p_\(step)_\(c) = getelementptr inbounds [\(sBLen) x half], [\(sBLen) x half] addrspace(3)* @sB, i64 0, i64 %sb_i_\(step)_\(c)"
                )
                lines.append(
                    "  %mb_\(step)_\(c) = tail call fast <64 x half> @air.simdgroup_matrix_8x8_load.v64f16.p3f16(half addrspace(3)* nocapture readonly %sb_p_\(step)_\(c), <2 x i64> <i64 8, i64 8>, <2 x i64> <i64 1, i64 \(sBStride)>, <2 x i64> zeroinitializer) #4"
                )
            }
            for r in 0 ..< 4 {
                for c in 0 ..< 4 {
                    lines.append(
                        "  %c\(r)\(c)_\(step + 1) = tail call fast <64 x float> @air.simdgroup_matrix_8x8_multiply_accumulate.v64f32.v64f16.v64f16.v64f32(<64 x half> %ma_\(step)_\(r), <64 x half> %mb_\(step)_\(c), <64 x float> %c\(r)\(c)_\(step)) #3"
                    )
                }
            }
        }
        lines.append("  tail call void @air.wg.barrier(i32 2, i32 5, i32 1) #3")
        lines.append("  %k_next = add nuw nsw i64 %k, 32")
        lines.append("  %cond = icmp ult i64 %k_next, %K")
        lines.append("  br i1 %cond, label %kloop, label %store")
    }

    static func appendBlockedGEMMStoreAndEpilogue(
        epilogue: [AlIREpilogueStage],
        hasBias: Bool = false,
        into lines: inout [String]
    ) {
        lines.append("store:")
        lines.append("  %strideC = insertelement <2 x i64> <i64 1, i64 poison>, i64 %N, i64 1")
        lines.append("  %outRowBase = add nuw nsw i64 %tgRow64, %sgRow")
        lines.append("  %outColBase = add nuw nsw i64 %tgCol64, %sgCol")
        if hasBias {
            lines.append(emitLaneColumnOffset())
        }
        for r in 0 ..< 4 {
            lines.append("  %or\(r) = add nuw nsw i64 %outRowBase, \(r * 8)")
            lines.append("  %orN\(r) = mul nuw nsw i64 %or\(r), %N")
            for c in 0 ..< 4 {
                lines.append("  %oc\(r)\(c) = add nuw nsw i64 %outColBase, \(c * 8)")
                let (epiLines, finalReg) = emitInRegisterTileEpilogue(
                    inputReg: "%c\(r)\(c)_4",
                    prefix: "e\(r)\(c)",
                    epilogue: epilogue,
                    biasColBaseReg: hasBias ? "%oc\(r)\(c)" : nil
                )
                lines.append(contentsOf: epiLines)
                lines.append("  %coff\(r)\(c) = add nuw nsw i64 %orN\(r), %oc\(r)\(c)")
                lines.append("  %cp\(r)\(c) = getelementptr inbounds float, float addrspace(1)* %C, i64 %coff\(r)\(c)")
                lines.append(
                    "  tail call void @air.simdgroup_matrix_8x8_store.v64f32.p1f32(<64 x float> \(finalReg), float addrspace(1)* nocapture writeonly %cp\(r)\(c), <2 x i64> <i64 8, i64 8>, <2 x i64> %strideC, <2 x i64> zeroinitializer) #5"
                )
            }
        }
        lines.append("  ret void")
        lines.append("}")
    }

    static func blockedGEMMDeclsAndAttrs(needsExp: Bool = false) -> String {
        let expDecl = needsExp ? "declare <64 x float> @llvm.exp.v64f32(<64 x float>) local_unnamed_addr #2\n" : ""
        return """
            \(expDecl)declare void @air.wg.barrier(i32, i32, i32) local_unnamed_addr #1
            declare <64 x float> @air.simdgroup_matrix_8x8_init_diag.v64f32.f32(float) local_unnamed_addr #1
            declare <64 x half> @air.simdgroup_matrix_8x8_load.v64f16.p3f16(half addrspace(3)* nocapture readonly, <2 x i64>, <2 x i64>, <2 x i64>) local_unnamed_addr #4
            declare <64 x float> @air.simdgroup_matrix_8x8_multiply_accumulate.v64f32.v64f16.v64f16.v64f32(<64 x half>, <64 x half>, <64 x float>) local_unnamed_addr #1
            declare void @air.simdgroup_matrix_8x8_store.v64f32.p1f32(<64 x float>, float addrspace(1)* nocapture writeonly, <2 x i64>, <2 x i64>, <2 x i64>) local_unnamed_addr #5
            declare void @air.simdgroup_matrix_8x8_store.v64f32.p3f32(<64 x float>, float addrspace(3)* nocapture writeonly, <2 x i64>, <2 x i64>, <2 x i64>) local_unnamed_addr #5

            attributes #0 = { convergent mustprogress nounwind willreturn "approx-func-fp-math"="true" "frame-pointer"="all" "min-legal-vector-width"="2048" "no-builtins" "no-infs-fp-math"="true" "no-nans-fp-math"="true" "no-signed-zeros-fp-math"="true" "no-trapping-math"="true" "unsafe-fp-math"="true" }
            attributes #1 = { convergent mustprogress nounwind willreturn }
            attributes #2 = { mustprogress nofree nosync nounwind readnone willreturn }
            attributes #3 = { convergent nounwind willreturn }
            attributes #4 = { convergent nounwind readonly willreturn }
            attributes #5 = { convergent nounwind willreturn writeonly }
            """
    }
}
