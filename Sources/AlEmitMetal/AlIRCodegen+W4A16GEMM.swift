public import AlIR

extension AlIRCodegen {
    /// Emits a zero-MSL **W4A16** (`half` activations × packed signed `int4` weights — 2 nibbles/byte,
    /// **4× DRAM compression vs FP16** — with per-column `half` scales) `64×64` TG-staged `4×4`
    /// register-blocked direct Apple AIR GEMM.
    ///
    /// Packing layout: `Bq4` has shape `[K, N / 2]` bytes where byte `b` holds two signed 4-bit
    /// two's-complement weights (`[-8, 7]`): low nibble `b[3:0]` = even col, high nibble `b[7:4]` = odd col.
    /// Each thread loads two `<4 x i8>` chunks (= 16 INT4 weights), unpacks & sign-extends them to
    /// `<8 x half>` in registers, multiplies by `<8 x half> %colScale`, stores into `sB` SRAM, and
    /// feeds the 64-HMMA inner loop + in-register `<64 x float>` fused epilogue!
    static func buildDirectAIRQuantizedW4A16GEMM64x64(
        name: String,
        epilogue: [AlIREpilogueStage],
        platform: MetalPlatform,
        osVersion: (major: Int, minor: Int)
    ) -> String {
        var lines: [String] = []
        lines.append("@sA = internal addrspace(3) global [2560 x half] undef, align 16")
        lines.append("@sB = internal addrspace(3) global [2304 x half] undef, align 16")
        lines.append(w4a16Prologue(name: name))
        appendBlockedGEMMZeroInits(into: &lines)
        lines.append(w4a16LoopStage())
        appendBlockedGEMMInnerUnroll(into: &lines)
        appendBlockedGEMMStoreAndEpilogue(epilogue: epilogue, into: &lines)
        lines.append(blockedGEMMDeclsAndAttrs(needsExp: epilogueNeedsExp(epilogue)))

        let kernelMD = """
            !9 = !{void (half addrspace(1)*, i8 addrspace(1)*, half addrspace(1)*, float addrspace(1)*, <4 x i32> addrspace(2)*, <2 x i32>, i32, i32)* @\(name), !10, !11}
            !10 = !{}
            !11 = !{!12, !13, !14, !15, !20, !21, !22, !23}
            !12 = !{i32 0, !"air.buffer", !"air.location_index", i32 0, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"A"}
            !13 = !{i32 1, !"air.buffer", !"air.location_index", i32 1, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 1, !"air.arg_type_align_size", i32 1, !"air.arg_type_name", !"uchar", !"air.arg_name", !"B_q4"}
            !14 = !{i32 2, !"air.buffer", !"air.location_index", i32 2, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"scales"}
            !15 = !{i32 3, !"air.buffer", !"air.location_index", i32 3, i32 1, !"air.read_write", !"air.address_space", i32 1, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"C"}
            !20 = !{i32 4, !"air.buffer", !"air.buffer_size", i32 16, !"air.location_index", i32 4, i32 1, !"air.read", !"air.address_space", i32 2, !"air.arg_type_size", i32 16, !"air.arg_type_align_size", i32 16, !"air.arg_type_name", !"uint4", !"air.arg_name", !"dims"}
            !21 = !{i32 5, !"air.threadgroup_position_in_grid", !"air.arg_type_name", !"uint2", !"air.arg_name", !"tgid"}
            !22 = !{i32 6, !"air.thread_index_in_threadgroup", !"air.arg_type_name", !"uint", !"air.arg_name", !"tid"}
            !23 = !{i32 7, !"air.simdgroup_index_in_threadgroup", !"air.arg_type_name", !"uint", !"air.arg_name", !"sgid"}
            """
        return wrapAIRModule(
            comment: "Zero-MSL Direct Apple AIR W4A16 4-Bit Quantized 64x64 TG-Staged GEMM",
            platform: platform,
            osVersion: osVersion,
            body: lines.joined(separator: "\n"),
            kernelMetadata: kernelMD
        )
    }

    private static func w4a16Prologue(name: String) -> String {
        """
        define void @\(name)(half addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %A, i8 addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %Bq4, half addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %scales, float addrspace(1)* noalias nonnull nocapture noundef writeonly "air-buffer-no-alias" %C, <4 x i32> addrspace(2)* nocapture noundef readonly align 16 dereferenceable(16) "air-buffer-no-alias" %dims, <2 x i32> noundef %tgid, i32 noundef %tid, i32 noundef %sgid) local_unnamed_addr #0 {
        entry:
          %d = load <4 x i32>, <4 x i32> addrspace(2)* %dims, align 16
          %N32 = extractelement <4 x i32> %d, i64 1
          %K32 = extractelement <4 x i32> %d, i64 2
          %N = zext i32 %N32 to i64
          %K = zext i32 %K32 to i64
          %NHalf = lshr i64 %N, 1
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
          %gBColBytes = lshr i64 %gBCol, 1
          %bRow0NH = mul nuw nsw i64 %bRow0, %NHalf
          %bRow1NH = mul nuw nsw i64 %bRow1, %NHalf
          %gBBase0 = add nuw nsw i64 %bRow0NH, %gBColBytes
          %gBBase1 = add nuw nsw i64 %bRow1NH, %gBColBytes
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

    /// Emits a zero-MSL **Group-wise Asymmetric W4A16** (`groupSize` = `32`, `64`, or `128`, matching
    /// `Q4_0`/`AWQ`/`MLX`) `64×64` TG-staged `4×4` register-blocked direct Apple AIR GEMM.
    ///
    /// Packing layout:
    /// - `Bq4`: `[K, N / 2]` unsigned bytes holding two `uint4` (`0..15`) weights per byte (low nibble = even col, high = odd col).
    /// - `scales`: `[K / groupSize, N]` FP16 groupwise scales.
    /// - `zeros`: `[K / groupSize, N]` FP16 groupwise zero-points (`deq = (half(u4) - zero) * scale`).
    public static func buildDirectAIRGroupwiseW4A16GEMM64x64(
        name: String,
        groupSize: Int = 32,
        epilogue: [AlIREpilogueStage] = [],
        platform: MetalPlatform = .macOS,
        osVersion: (major: Int, minor: Int) = (27, 2)
    ) -> String {
        let gShift: Int =
            switch groupSize {
                case 64: 6
                case 128: 7
                default: 5  // 32
            }
        var lines: [String] = []
        lines.append("@sA = internal addrspace(3) global [2560 x half] undef, align 16")
        lines.append("@sB = internal addrspace(3) global [2304 x half] undef, align 16")
        lines.append(groupwiseW4A16Prologue(name: name))
        appendBlockedGEMMZeroInits(into: &lines)
        lines.append(groupwiseW4A16LoopStage(groupShift: gShift))
        appendBlockedGEMMInnerUnroll(into: &lines)
        appendBlockedGEMMStoreAndEpilogue(epilogue: epilogue, into: &lines)
        lines.append(blockedGEMMDeclsAndAttrs(needsExp: epilogueNeedsExp(epilogue)))

        let kernelMD = """
            !9 = !{void (half addrspace(1)*, i8 addrspace(1)*, half addrspace(1)*, half addrspace(1)*, float addrspace(1)*, <4 x i32> addrspace(2)*, <2 x i32>, i32, i32)* @\(name), !10, !11}
            !10 = !{}
            !11 = !{!12, !13, !14, !15, !20, !21, !22, !23, !24}
            !12 = !{i32 0, !"air.buffer", !"air.location_index", i32 0, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"A"}
            !13 = !{i32 1, !"air.buffer", !"air.location_index", i32 1, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 1, !"air.arg_type_align_size", i32 1, !"air.arg_type_name", !"uchar", !"air.arg_name", !"B_q4"}
            !14 = !{i32 2, !"air.buffer", !"air.location_index", i32 2, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"scales"}
            !15 = !{i32 3, !"air.buffer", !"air.location_index", i32 3, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 2, !"air.arg_type_align_size", i32 2, !"air.arg_type_name", !"half", !"air.arg_name", !"zeros"}
            !20 = !{i32 4, !"air.buffer", !"air.location_index", i32 4, i32 1, !"air.read_write", !"air.address_space", i32 1, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"C"}
            !21 = !{i32 5, !"air.buffer", !"air.buffer_size", i32 16, !"air.location_index", i32 5, i32 1, !"air.read", !"air.address_space", i32 2, !"air.arg_type_size", i32 16, !"air.arg_type_align_size", i32 16, !"air.arg_type_name", !"uint4", !"air.arg_name", !"dims"}
            !22 = !{i32 6, !"air.threadgroup_position_in_grid", !"air.arg_type_name", !"uint2", !"air.arg_name", !"tgid"}
            !23 = !{i32 7, !"air.thread_index_in_threadgroup", !"air.arg_type_name", !"uint", !"air.arg_name", !"tid"}
            !24 = !{i32 8, !"air.simdgroup_index_in_threadgroup", !"air.arg_type_name", !"uint", !"air.arg_name", !"sgid"}
            """
        return wrapAIRModule(
            comment: "Zero-MSL Direct Apple AIR Group-wise Asymmetric W4A16 (G=\(groupSize)) 64x64 GEMM",
            platform: platform,
            osVersion: osVersion,
            body: lines.joined(separator: "\n"),
            kernelMetadata: kernelMD
        )
    }

    private static func groupwiseW4A16Prologue(name: String) -> String {
        """
        define void @\(name)(half addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %A, i8 addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %Bq4, half addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %scales, half addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %zeros, float addrspace(1)* noalias nonnull nocapture noundef writeonly "air-buffer-no-alias" %C, <4 x i32> addrspace(2)* nocapture noundef readonly align 16 dereferenceable(16) "air-buffer-no-alias" %dims, <2 x i32> noundef %tgid, i32 noundef %tid, i32 noundef %sgid) local_unnamed_addr #0 {
        entry:
          %d = load <4 x i32>, <4 x i32> addrspace(2)* %dims, align 16
          %N32 = extractelement <4 x i32> %d, i64 1
          %K32 = extractelement <4 x i32> %d, i64 2
          %N = zext i32 %N32 to i64
          %K = zext i32 %K32 to i64
          %NHalf = lshr i64 %N, 1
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
          %gBColBytes = lshr i64 %gBCol, 1
          %bRow0NH = mul nuw nsw i64 %bRow0, %NHalf
          %bRow1NH = mul nuw nsw i64 %bRow1, %NHalf
          %gBBase0 = add nuw nsw i64 %bRow0NH, %gBColBytes
          %gBBase1 = add nuw nsw i64 %bRow1NH, %gBColBytes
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

    private static func groupwiseW4A16LoopStage(groupShift: Int) -> String {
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
          %gIdx = lshr i64 %k, \(groupShift)
          %gRowOff = mul nuw nsw i64 %gIdx, %N
          %gParamOff = add nuw nsw i64 %gRowOff, %gBCol
          %scP = getelementptr inbounds half, half addrspace(1)* %scales, i64 %gParamOff
          %scV = bitcast half addrspace(1)* %scP to <8 x half> addrspace(1)*
          %gScale = load <8 x half>, <8 x half> addrspace(1)* %scV, align 16
          %zpP = getelementptr inbounds half, half addrspace(1)* %zeros, i64 %gParamOff
          %zpV = bitcast half addrspace(1)* %zpP to <8 x half> addrspace(1)*
          %gZero = load <8 x half>, <8 x half> addrspace(1)* %zpV, align 16
          %kNH = mul nuw nsw i64 %k, %NHalf
          %gb0_i = add nuw nsw i64 %gBBase0, %kNH
          %gb1_i = add nuw nsw i64 %gBBase1, %kNH
          %gb0_p = getelementptr inbounds i8, i8 addrspace(1)* %Bq4, i64 %gb0_i
          %gb1_p = getelementptr inbounds i8, i8 addrspace(1)* %Bq4, i64 %gb1_i
          %gb0_v = bitcast i8 addrspace(1)* %gb0_p to <4 x i8> addrspace(1)*
          %gb1_v = bitcast i8 addrspace(1)* %gb1_p to <4 x i8> addrspace(1)*
          %p4_0 = load <4 x i8>, <4 x i8> addrspace(1)* %gb0_v, align 4
          %p4_1 = load <4 x i8>, <4 x i8> addrspace(1)* %gb1_v, align 4
          %lo0 = and <4 x i8> %p4_0, <i8 15, i8 15, i8 15, i8 15>
          %hi0 = lshr <4 x i8> %p4_0, <i8 4, i8 4, i8 4, i8 4>
          %q8_0 = shufflevector <4 x i8> %lo0, <4 x i8> %hi0, <8 x i32> <i32 0, i32 4, i32 1, i32 5, i32 2, i32 6, i32 3, i32 7>
          %lo1 = and <4 x i8> %p4_1, <i8 15, i8 15, i8 15, i8 15>
          %hi1 = lshr <4 x i8> %p4_1, <i8 4, i8 4, i8 4, i8 4>
          %q8_1 = shufflevector <4 x i8> %lo1, <4 x i8> %hi1, <8 x i32> <i32 0, i32 4, i32 1, i32 5, i32 2, i32 6, i32 3, i32 7>
          %hb0 = uitofp <8 x i8> %q8_0 to <8 x half>
          %hb1 = uitofp <8 x i8> %q8_1 to <8 x half>
          %dz0 = fsub fast <8 x half> %hb0, %gZero
          %dz1 = fsub fast <8 x half> %hb1, %gZero
          %vb0 = fmul fast <8 x half> %dz0, %gScale
          %vb1 = fmul fast <8 x half> %dz1, %gScale
          store <8 x half> %vb0, <8 x half> addrspace(3)* %sBVec0, align 16
          store <8 x half> %vb1, <8 x half> addrspace(3)* %sBVec1, align 16
          tail call void @air.wg.barrier(i32 2, i32 5, i32 1) #3
        """
    }

    private static func w4a16LoopStage() -> String {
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
          %kNH = mul nuw nsw i64 %k, %NHalf
          %gb0_i = add nuw nsw i64 %gBBase0, %kNH
          %gb1_i = add nuw nsw i64 %gBBase1, %kNH
          %gb0_p = getelementptr inbounds i8, i8 addrspace(1)* %Bq4, i64 %gb0_i
          %gb1_p = getelementptr inbounds i8, i8 addrspace(1)* %Bq4, i64 %gb1_i
          %gb0_v = bitcast i8 addrspace(1)* %gb0_p to <4 x i8> addrspace(1)*
          %gb1_v = bitcast i8 addrspace(1)* %gb1_p to <4 x i8> addrspace(1)*
          %p4_0 = load <4 x i8>, <4 x i8> addrspace(1)* %gb0_v, align 4
          %p4_1 = load <4 x i8>, <4 x i8> addrspace(1)* %gb1_v, align 4
          %loSh0 = shl <4 x i8> %p4_0, <i8 4, i8 4, i8 4, i8 4>
          %lo0 = ashr <4 x i8> %loSh0, <i8 4, i8 4, i8 4, i8 4>
          %hi0 = ashr <4 x i8> %p4_0, <i8 4, i8 4, i8 4, i8 4>
          %q8_0 = shufflevector <4 x i8> %lo0, <4 x i8> %hi0, <8 x i32> <i32 0, i32 4, i32 1, i32 5, i32 2, i32 6, i32 3, i32 7>
          %loSh1 = shl <4 x i8> %p4_1, <i8 4, i8 4, i8 4, i8 4>
          %lo1 = ashr <4 x i8> %loSh1, <i8 4, i8 4, i8 4, i8 4>
          %hi1 = ashr <4 x i8> %p4_1, <i8 4, i8 4, i8 4, i8 4>
          %q8_1 = shufflevector <4 x i8> %lo1, <4 x i8> %hi1, <8 x i32> <i32 0, i32 4, i32 1, i32 5, i32 2, i32 6, i32 3, i32 7>
          %hb0 = sitofp <8 x i8> %q8_0 to <8 x half>
          %hb1 = sitofp <8 x i8> %q8_1 to <8 x half>
          %vb0 = fmul fast <8 x half> %hb0, %colScale
          %vb1 = fmul fast <8 x half> %hb1, %colScale
          store <8 x half> %vb0, <8 x half> addrspace(3)* %sBVec0, align 16
          store <8 x half> %vb1, <8 x half> addrspace(3)* %sBVec1, align 16
          tail call void @air.wg.barrier(i32 2, i32 5, i32 1) #3
        """
    }
}
