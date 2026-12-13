internal import AlIR

extension AlIRCodegen {
    /// Emits a zero-MSL **W8A16** (`half` activations × `int8` weights with per-column `half` scales)
    /// `64×64` TG-staged `4×4` register-blocked direct Apple AIR GEMM.
    ///
    /// During each `K_BLK=32` staging step, each thread loads two `<8 x i8>` weight chunks (half the
    /// DRAM bandwidth of FP16!), converts `sitofp <8 x i8> to <8 x half>`, multiplies by the column
    /// `<8 x half>` scale, stores into `sB` SRAM, and feeds the exact same 64-HMMA inner loop +
    /// in-register `<64 x float>` fused epilogue!
    static func buildDirectAIRQuantizedW8A16GEMM64x64(
        name: String,
        epilogue: [AlIREpilogueStage],
        platform: MetalPlatform,
        osVersion: (major: Int, minor: Int)
    ) -> String {
        var lines: [String] = []
        lines.append("@sA = internal addrspace(3) global [2560 x half] undef, align 16")
        lines.append("@sB = internal addrspace(3) global [2304 x half] undef, align 16")
        lines.append(w8a16Prologue(name: name))
        appendBlockedGEMMZeroInits(into: &lines)
        lines.append(w8a16LoopStage())
        appendBlockedGEMMInnerUnroll(into: &lines)
        appendBlockedGEMMStoreAndEpilogue(epilogue: epilogue, into: &lines)
        lines.append(blockedGEMMDeclsAndAttrs(needsExp: epilogueNeedsExp(epilogue)))

        let kernelMD = """
            !9 = !{void (half addrspace(1)*, i8 addrspace(1)*, half addrspace(1)*, float addrspace(1)*, <4 x i32> addrspace(2)*, <2 x i32>, i32, i32)* @\(name), !10, !11}
            !10 = !{}
            !11 = !{!12, !13, !14, !15, !20, !21, !22, !23}
            !12 = !{i32 0, !"air.buffer", !"air.location_index", i32 0, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"A"}
            !13 = !{i32 1, !"air.buffer", !"air.location_index", i32 1, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 1, !"air.arg_type_align_size", i32 1, !"air.arg_type_name", !"char", !"air.arg_name", !"B_q8"}
            !14 = !{i32 2, !"air.buffer", !"air.location_index", i32 2, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"scales"}
            !15 = !{i32 3, !"air.buffer", !"air.location_index", i32 3, i32 1, !"air.read_write", !"air.address_space", i32 1, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"C"}
            !20 = !{i32 4, !"air.buffer", !"air.buffer_size", i32 16, !"air.location_index", i32 4, i32 1, !"air.read", !"air.address_space", i32 2, !"air.arg_type_size", i32 16, !"air.arg_type_align_size", i32 16, !"air.arg_type_name", !"uint4", !"air.arg_name", !"dims"}
            !21 = !{i32 5, !"air.threadgroup_position_in_grid", !"air.arg_type_name", !"uint2", !"air.arg_name", !"tgid"}
            !22 = !{i32 6, !"air.thread_index_in_threadgroup", !"air.arg_type_name", !"uint", !"air.arg_name", !"tid"}
            !23 = !{i32 7, !"air.simdgroup_index_in_threadgroup", !"air.arg_type_name", !"uint", !"air.arg_name", !"sgid"}
            """
        return wrapAIRModule(
            comment: "Zero-MSL Direct Apple AIR W8A16 Quantized 64x64 TG-Staged GEMM",
            platform: platform,
            osVersion: osVersion,
            body: lines.joined(separator: "\n"),
            kernelMetadata: kernelMD
        )
    }

    /// Emits a zero-MSL **predicated arbitrary-shape** (`M, N, K` need NOT be multiples of `64`/`32`)
    /// `64×64` TG-staged `4×4` register-blocked direct Apple AIR GEMM:
    /// - Staging bounds-checks every element against `M, N, K` and zero-pads out-of-bounds lanes into `sA`/`sB`.
    /// - Inner 64-HMMA loop runs branch-free at full speed!
    /// - Epilogue applies in-register `<64 x float>` activation, stores into `sC[64][64]` TG scratch, and
    ///   writes only in-bounds `(row < M && col < N)` elements back to device memory `C`.
    static func buildDirectAIRPredicatedGEMM64x64(
        name: String,
        epilogue: [AlIREpilogueStage],
        platform: MetalPlatform,
        osVersion: (major: Int, minor: Int)
    ) -> String {
        var lines: [String] = []
        lines.append("@sA = internal addrspace(3) global [2560 x half] undef, align 16")
        lines.append("@sB = internal addrspace(3) global [2304 x half] undef, align 16")
        lines.append("@sC = internal addrspace(3) global [4096 x float] undef, align 16")
        lines.append(predicatedPrologue(name: name))
        appendBlockedGEMMZeroInits(into: &lines, backedgeLabel: "%stage_done")
        lines.append(predicatedLoopStage())
        appendBlockedGEMMInnerUnroll(into: &lines)
        appendPredicatedStoreViaScratch(epilogue: epilogue, into: &lines)
        lines.append(blockedGEMMDeclsAndAttrs(needsExp: epilogueNeedsExp(epilogue)))

        let kernelMD = """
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
            comment: "Zero-MSL Direct Apple AIR Predicated Arbitrary-Shape 64x64 TG-Staged GEMM",
            platform: platform,
            osVersion: osVersion,
            body: lines.joined(separator: "\n"),
            kernelMetadata: kernelMD
        )
    }

    private static func w8a16Prologue(name: String) -> String {
        """
        define void @\(name)(half addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %A, i8 addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %Bq8, half addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %scales, float addrspace(1)* noalias nonnull nocapture noundef writeonly "air-buffer-no-alias" %C, <4 x i32> addrspace(2)* nocapture noundef readonly align 16 dereferenceable(16) "air-buffer-no-alias" %dims, <2 x i32> noundef %tgid, i32 noundef %tid, i32 noundef %sgid) local_unnamed_addr #0 {
        entry:
          %d = load <4 x i32>, <4 x i32> addrspace(2)* %dims, align 16
          %N32 = extractelement <4 x i32> %d, i64 1
          %K32 = extractelement <4 x i32> %d, i64 2
          %N = zext i32 %N32 to i64
          %K = zext i32 %K32 to i64
          %tx = extractelement <2 x i32> %tgid, i64 0
          %ty = extractelement <2 x i32> %tgid, i64 1
          %ty64 = zext i32 %ty to i64
          %tgRow64 = shl nuw nsw i64 %ty64, 6
          %tx64 = zext i32 %tx to i64
          %tgCol64 = shl nuw nsw i64 %tx64, 6
          %tid64 = zext i32 %tid to i64
          %aRow0 = lshr i64 %tid64, 2
          %aColC = and i64 %tid64, 3
          %aCol = shl nuw nsw i64 %aColC, 3
          %aRow1 = add nuw nsw i64 %aRow0, 32
          %gARow0 = add nuw nsw i64 %tgRow64, %aRow0
          %gARow1 = add nuw nsw i64 %tgRow64, %aRow1
          %gABase0_r = mul nuw nsw i64 %gARow0, %K
          %gABase0 = add nuw nsw i64 %gABase0_r, %aCol
          %gABase1_r = mul nuw nsw i64 %gARow1, %K
          %gABase1 = add nuw nsw i64 %gABase1_r, %aCol
          %sAOff0_r = mul nuw nsw i64 %aRow0, 40
          %sAOff0 = add nuw nsw i64 %sAOff0_r, %aCol
          %sAOff1 = add nuw nsw i64 %sAOff0, 1280
          %sAPtr0 = getelementptr inbounds [2560 x half], [2560 x half] addrspace(3)* @sA, i64 0, i64 %sAOff0
          %sAPtr1 = getelementptr inbounds [2560 x half], [2560 x half] addrspace(3)* @sA, i64 0, i64 %sAOff1
          %sAVec0 = bitcast half addrspace(3)* %sAPtr0 to <8 x half> addrspace(3)*
          %sAVec1 = bitcast half addrspace(3)* %sAPtr1 to <8 x half> addrspace(3)*
          %bRow0 = lshr i64 %tid64, 3
          %bColC = and i64 %tid64, 7
          %bCol = shl nuw nsw i64 %bColC, 3
          %bRow1 = add nuw nsw i64 %bRow0, 16
          %gBCol = add nuw nsw i64 %tgCol64, %bCol
          %bRow0N = mul nuw nsw i64 %bRow0, %N
          %bRow1N = mul nuw nsw i64 %bRow1, %N
          %gBBase0 = add nuw nsw i64 %bRow0N, %gBCol
          %gBBase1 = add nuw nsw i64 %bRow1N, %gBCol
          %scPtr = getelementptr inbounds half, half addrspace(1)* %scales, i64 %gBCol
          %scVecPtr = bitcast half addrspace(1)* %scPtr to <8 x half> addrspace(1)*
          %colScale = load <8 x half>, <8 x half> addrspace(1)* %scVecPtr, align 16
          %sBOff0_r = mul nuw nsw i64 %bRow0, 72
          %sBOff0 = add nuw nsw i64 %sBOff0_r, %bCol
          %sBOff1 = add nuw nsw i64 %sBOff0, 1152
          %sBPtr0 = getelementptr inbounds [2304 x half], [2304 x half] addrspace(3)* @sB, i64 0, i64 %sBOff0
          %sBPtr1 = getelementptr inbounds [2304 x half], [2304 x half] addrspace(3)* @sB, i64 0, i64 %sBOff1
          %sBVec0 = bitcast half addrspace(3)* %sBPtr0 to <8 x half> addrspace(3)*
          %sBVec1 = bitcast half addrspace(3)* %sBPtr1 to <8 x half> addrspace(3)*
          %sgRowBit = lshr i32 %sgid, 1
          %sgColBit = and i32 %sgid, 1
          %sgRowB64 = zext i32 %sgRowBit to i64
          %sgRow = shl nuw nsw i64 %sgRowB64, 5
          %sgColB64 = zext i32 %sgColBit to i64
          %sgCol = shl nuw nsw i64 %sgColB64, 5
          %sAReadBase = mul nuw nsw i64 %sgRow, 40
        """
    }

    private static func w8a16LoopStage() -> String {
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
          %gb0_p = getelementptr inbounds i8, i8 addrspace(1)* %Bq8, i64 %gb0_i
          %gb1_p = getelementptr inbounds i8, i8 addrspace(1)* %Bq8, i64 %gb1_i
          %gb0_v = bitcast i8 addrspace(1)* %gb0_p to <8 x i8> addrspace(1)*
          %gb1_v = bitcast i8 addrspace(1)* %gb1_p to <8 x i8> addrspace(1)*
          %qb0 = load <8 x i8>, <8 x i8> addrspace(1)* %gb0_v, align 8
          %qb1 = load <8 x i8>, <8 x i8> addrspace(1)* %gb1_v, align 8
          %hb0 = sitofp <8 x i8> %qb0 to <8 x half>
          %hb1 = sitofp <8 x i8> %qb1 to <8 x half>
          %vb0 = fmul fast <8 x half> %hb0, %colScale
          %vb1 = fmul fast <8 x half> %hb1, %colScale
          store <8 x half> %vb0, <8 x half> addrspace(3)* %sBVec0, align 16
          store <8 x half> %vb1, <8 x half> addrspace(3)* %sBVec1, align 16
          tail call void @air.wg.barrier(i32 2, i32 5, i32 1) #3
        """
    }

    private static func predicatedPrologue(name: String) -> String {
        """
        define void @\(name)(half addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %A, half addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %B, float addrspace(1)* noalias nonnull nocapture noundef writeonly "air-buffer-no-alias" %C, <4 x i32> addrspace(2)* nocapture noundef readonly align 16 dereferenceable(16) "air-buffer-no-alias" %dims, <2 x i32> noundef %tgid, i32 noundef %tid, i32 noundef %sgid) local_unnamed_addr #0 {
        entry:
          %d = load <4 x i32>, <4 x i32> addrspace(2)* %dims, align 16
          %M32 = extractelement <4 x i32> %d, i64 0
          %N32 = extractelement <4 x i32> %d, i64 1
          %K32 = extractelement <4 x i32> %d, i64 2
          %M = zext i32 %M32 to i64
          %N = zext i32 %N32 to i64
          %K = zext i32 %K32 to i64
          %tx = extractelement <2 x i32> %tgid, i64 0
          %ty = extractelement <2 x i32> %tgid, i64 1
          %tgRow = shl nuw nsw i32 %ty, 6
          %tgCol = shl nuw nsw i32 %tx, 6
          %tgRow64 = zext i32 %tgRow to i64
          %tgCol64 = zext i32 %tgCol to i64
          %tid64 = zext i32 %tid to i64
          %sgRowBit = lshr i32 %sgid, 1
          %sgColBit = and i32 %sgid, 1
          %sgRow32 = shl nuw nsw i32 %sgRowBit, 5
          %sgCol32 = shl nuw nsw i32 %sgColBit, 5
          %sgRow = zext i32 %sgRow32 to i64
          %sgCol = zext i32 %sgCol32 to i64
          %sAReadBase = mul nuw nsw i64 %sgRow, 40
        """
    }

    /// Bounds-predicated staging of `64×32` A-tile and `32×64` B-tile (16 elements per thread via tiny loop,
    /// zero-filling any out-of-bounds lanes so the 64-HMMA compute loop stays 100% branch-free!).
    private static func predicatedLoopStage() -> String {
        """
          br label %stage_loop

        stage_loop:
          %si = phi i64 [ 0, %kloop ], [ %si_next, %stage_b_done ]
          %lin = mul nuw nsw i64 %si, 128
          %idx = add nuw nsw i64 %lin, %tid64
          ; Stage A[rA][cA] where rA = idx / 32 (0..63), cA = idx % 32 (0..31)
          %rA = lshr i64 %idx, 5
          %cA = and i64 %idx, 31
          %gRA = add nuw nsw i64 %tgRow64, %rA
          %gCA = add nuw nsw i64 %k, %cA
          %okRA = icmp ult i64 %gRA, %M
          %okCA = icmp ult i64 %gCA, %K
          %okA = and i1 %okRA, %okCA
          br i1 %okA, label %load_a, label %zero_a

        load_a:
          %aOffR = mul nuw nsw i64 %gRA, %K
          %aOff = add nuw nsw i64 %aOffR, %gCA
          %aPtr = getelementptr inbounds half, half addrspace(1)* %A, i64 %aOff
          %aVal = load half, half addrspace(1)* %aPtr, align 2
          br label %store_a

        zero_a:
          br label %store_a

        store_a:
          %aFinal = phi half [ %aVal, %load_a ], [ 0xH0000, %zero_a ]
          %sAR = mul nuw nsw i64 %rA, 40
          %sAIdx = add nuw nsw i64 %sAR, %cA
          %sAP = getelementptr inbounds [2560 x half], [2560 x half] addrspace(3)* @sA, i64 0, i64 %sAIdx
          store half %aFinal, half addrspace(3)* %sAP, align 2

          ; Stage B[rB][cB] where rB = idx / 64 (0..31), cB = idx % 64 (0..63)
          %rB = lshr i64 %idx, 6
          %cB = and i64 %idx, 63
          %gRB = add nuw nsw i64 %k, %rB
          %gCB = add nuw nsw i64 %tgCol64, %cB
          %okRB = icmp ult i64 %gRB, %K
          %okCB = icmp ult i64 %gCB, %N
          %okB = and i1 %okRB, %okCB
          br i1 %okB, label %load_b, label %zero_b

        load_b:
          %bOffR = mul nuw nsw i64 %gRB, %N
          %bOff = add nuw nsw i64 %bOffR, %gCB
          %bPtr = getelementptr inbounds half, half addrspace(1)* %B, i64 %bOff
          %bVal = load half, half addrspace(1)* %bPtr, align 2
          br label %stage_b_done

        zero_b:
          br label %stage_b_done

        stage_b_done:
          %bFinal = phi half [ %bVal, %load_b ], [ 0xH0000, %zero_b ]
          %sBR = mul nuw nsw i64 %rB, 72
          %sBIdx = add nuw nsw i64 %sBR, %cB
          %sBP = getelementptr inbounds [2304 x half], [2304 x half] addrspace(3)* @sB, i64 0, i64 %sBIdx
          store half %bFinal, half addrspace(3)* %sBP, align 2
          %si_next = add nuw nsw i64 %si, 1
          %si_cond = icmp ult i64 %si_next, 16
          br i1 %si_cond, label %stage_loop, label %stage_done

        stage_done:
          tail call void @air.wg.barrier(i32 2, i32 5, i32 1) #3
        """
    }

    private static func appendPredicatedStoreViaScratch(
        epilogue: [AlIREpilogueStage],
        into lines: inout [String]
    ) {
        lines.append("store:")
        for r in 0 ..< 4 {
            lines.append("  %sr\(r) = add nuw nsw i64 %sgRow, \(r * 8)")
            lines.append("  %sr64_\(r) = mul nuw nsw i64 %sr\(r), 64")
            for c in 0 ..< 4 {
                let (epiLines, finalReg) = emitInRegisterTileEpilogue(
                    inputReg: "%c\(r)\(c)_4",
                    prefix: "pe\(r)\(c)",
                    epilogue: epilogue
                )
                lines.append(contentsOf: epiLines)
                lines.append("  %sc\(r)\(c) = add nuw nsw i64 %sgCol, \(c * 8)")
                lines.append("  %soff\(r)\(c) = add nuw nsw i64 %sr64_\(r), %sc\(r)\(c)")
                lines.append(
                    "  %sp\(r)\(c) = getelementptr inbounds [4096 x float], [4096 x float] addrspace(3)* @sC, i64 0, i64 %soff\(r)\(c)"
                )
                lines.append(
                    "  tail call void @air.simdgroup_matrix_8x8_store.v64f32.p3f32(<64 x float> \(finalReg), float addrspace(3)* nocapture writeonly %sp\(r)\(c), <2 x i64> <i64 8, i64 8>, <2 x i64> <i64 1, i64 64>, <2 x i64> zeroinitializer) #5"
                )
            }
        }
        lines.append(
            """
              tail call void @air.wg.barrier(i32 2, i32 5, i32 1) #3
              br label %wb_loop

            wb_loop:
              %wi = phi i64 [ 0, %store ], [ %wi_next, %wb_next ]
              %wlin = mul nuw nsw i64 %wi, 128
              %widx = add nuw nsw i64 %wlin, %tid64
              %wr = lshr i64 %widx, 6
              %wc = and i64 %widx, 63
              %gWR = add nuw nsw i64 %tgRow64, %wr
              %gWC = add nuw nsw i64 %tgCol64, %wc
              %okWR = icmp ult i64 %gWR, %M
              %okWC = icmp ult i64 %gWC, %N
              %okW = and i1 %okWR, %okWC
              br i1 %okW, label %wb_store, label %wb_next

            wb_store:
              %srcP = getelementptr inbounds [4096 x float], [4096 x float] addrspace(3)* @sC, i64 0, i64 %widx
              %srcV = load float, float addrspace(3)* %srcP, align 4
              %dstR = mul nuw nsw i64 %gWR, %N
              %dstOff = add nuw nsw i64 %dstR, %gWC
              %dstP = getelementptr inbounds float, float addrspace(1)* %C, i64 %dstOff
              store float %srcV, float addrspace(1)* %dstP, align 4
              br label %wb_next

            wb_next:
              %wi_next = add nuw nsw i64 %wi, 1
              %wi_cond = icmp ult i64 %wi_next, 32
              br i1 %wi_cond, label %wb_loop, label %wb_done

            wb_done:
              ret void
            }
            """
        )
    }
}
