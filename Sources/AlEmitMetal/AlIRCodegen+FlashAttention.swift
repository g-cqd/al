import Foundation

extension AlIRCodegen {
    /// Emits a **zero-MSL Direct Apple AIR Fused Online-Softmax FlashAttention** kernel:
    /// `O[q, :] = softmax((Q[q, :] · K^T) * scale) · V`, supporting causal masking (`causal: Bool`)
    /// with **one 32-lane Apple GPU simdgroup per query row** (`D = 32` per head, `1 float / lane`
    /// held 100% in registers!).
    ///
    /// Online-softmax algorithm (Dao et al., FlashAttention-2, single pass over `K`/`V` with
    /// zero `N × N` attention matrix ever written to device or threadgroup memory):
    /// 1. Lane `d = lane` (`0..<32`) loads `q_val = Q[qRow, d]` once into a register.
    /// 2. Initialize running state `m = -inf`, `l = 0`, `o = 0`.
    /// 3. For each key/value position `k` (`0 ..< (causal ? qRow + 1 : seqLen)`):
    ///    - `dot = simd_sum(q_val * K[k, d]) * scale` (`@air.simd_sum.f32` — single hardware warp reduction!)
    ///    - `m_new = max(m, dot)`
    ///    - `alpha = exp(m - m_new)`, `p = exp(dot - m_new)` (`@llvm.exp.f32`)
    ///    - `l = l * alpha + p`
    ///    - `o = o * alpha + p * V[k, d]`
    ///    - `m = m_new`
    /// 4. Normalize and store: `O[qRow, d] = o / l`.
    ///
    /// Dispatch geometry: `threadsPerThreadgroup = (32, 1, 1)`, `threadgroupsPerGrid = (seqLen, 1, 1)`.
    /// Constant buffer `dims`: `uint4(seqLen, headDim=32, causalFlag, 0)`, plus `float scale` at buffer(5).
    public static func buildDirectAIRFlashAttention(
        name: String,
        causal: Bool = true,
        platform: MetalPlatform = .macOS,
        osVersion: (major: Int, minor: Int) = (27, 2)
    ) -> String {
        let body = flashAttentionBody(name: name, causal: causal)
        let kernelMD = flashAttentionKernelMD(name: name)

        return wrapAIRModule(
            comment: "Zero-MSL Direct Apple AIR Fused Online-Softmax FlashAttention (causal=\(causal))",
            platform: platform,
            osVersion: osVersion,
            body: body,
            kernelMetadata: kernelMD
        )
    }

    private static func flashAttentionBody(name: String, causal: Bool) -> String {
        let limitExpr =
            causal
            ? """
              %qPlus1 = add nuw nsw i64 %qRow, 1
              %ltSeq = icmp ult i64 %qPlus1, %seqLen
              %kLimit = select i1 %ltSeq, i64 %qPlus1, i64 %seqLen
            """
            : "  %kLimit = add i64 %seqLen, 0"

        return """
            define void @\(name)(float addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %Q, float addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %K, float addrspace(1)* noalias nonnull nocapture noundef readonly "air-buffer-no-alias" %V, float addrspace(1)* noalias nonnull nocapture noundef writeonly "air-buffer-no-alias" %O, <4 x i32> addrspace(2)* nocapture noundef readonly align 16 dereferenceable(16) "air-buffer-no-alias" %dims, float addrspace(2)* nocapture noundef readonly align 4 dereferenceable(4) "air-buffer-no-alias" %scalePtr, i32 noundef %tgx, i32 noundef %lane) local_unnamed_addr #0 {
            entry:
              %d = load <4 x i32>, <4 x i32> addrspace(2)* %dims, align 16
              %seq32 = extractelement <4 x i32> %d, i64 0
              %seqLen = zext i32 %seq32 to i64
              %qRow = zext i32 %tgx to i64
              %inb = icmp ult i64 %qRow, %seqLen
              br i1 %inb, label %work, label %done
            work:
              %scale = load float, float addrspace(2)* %scalePtr, align 4
              %lane64 = zext i32 %lane to i64
              %qBase = shl nuw nsw i64 %qRow, 5
              %qOff = add nuw nsw i64 %qBase, %lane64
              %qPtr = getelementptr inbounds float, float addrspace(1)* %Q, i64 %qOff
              %qVal = load float, float addrspace(1)* %qPtr, align 4
            \(limitExpr)
              %hasWork = icmp ugt i64 %kLimit, 0
              br i1 %hasWork, label %loop, label %store_out
            loop:
              %k = phi i64 [ 0, %work ], [ %kNext, %loop ]
              %mPrev = phi float [ 0xC7EFFFFFE0000000, %loop_dummy ], [ %mNew, %loop ]
              %lPrev = phi float [ 0.000000e+00, %loop_dummy ], [ %lNew, %loop ]
              %oPrev = phi float [ 0.000000e+00, %loop_dummy ], [ %oNew, %loop ]
              %kBase = shl nuw nsw i64 %k, 5
              %kvOff = add nuw nsw i64 %kBase, %lane64
              %kPtr = getelementptr inbounds float, float addrspace(1)* %K, i64 %kvOff
              %kVal = load float, float addrspace(1)* %kPtr, align 4
              %prod = fmul fast float %qVal, %kVal
              %dotRaw = tail call fast float @air.simd_sum.f32(float %prod) #2
              %score = fmul fast float %dotRaw, %scale
              %isGreater = fcmp fast ogt float %score, %mPrev
              %mNew = select i1 %isGreater, float %score, float %mPrev
              %dmPrev = fsub fast float %mPrev, %mNew
              %alpha = tail call fast float @llvm.exp.f32(float %dmPrev) #1
              %dScore = fsub fast float %score, %mNew
              %p = tail call fast float @llvm.exp.f32(float %dScore) #1
              %lScaled = fmul fast float %lPrev, %alpha
              %lNew = fadd fast float %lScaled, %p
              %vPtr = getelementptr inbounds float, float addrspace(1)* %V, i64 %kvOff
              %vVal = load float, float addrspace(1)* %vPtr, align 4
              %oScaled = fmul fast float %oPrev, %alpha
              %pv = fmul fast float %p, %vVal
              %oNew = fadd fast float %oScaled, %pv
              %kNext = add nuw nsw i64 %k, 1
              %cont = icmp ult i64 %kNext, %kLimit
              br i1 %cont, label %loop, label %store_out
            store_out:
              %lFin = phi float [ 1.000000e+00, %work ], [ %lNew, %loop ]
              %oFin = phi float [ 0.000000e+00, %work ], [ %oNew, %loop ]
              %norm = fdiv fast float %oFin, %lFin
              %oPtr = getelementptr inbounds float, float addrspace(1)* %O, i64 %qOff
              store float %norm, float addrspace(1)* %oPtr, align 4
              br label %done
            done:
              ret void
            }

            declare float @llvm.exp.f32(float) #1
            declare float @air.simd_sum.f32(float) #2
            attributes #0 = { mustprogress nofree norecurse nosync nounwind willreturn "frame-pointer"="none" "no-infs-fp-math"="true" "no-nans-fp-math"="true" "no-signed-zeros-fp-math"="true" "unsafe-fp-math"="true" }
            attributes #1 = { nofree nosync nounwind readnone speculatable willreturn }
            attributes #2 = { convergent nounwind readnone }
            """
            .replacingOccurrences(of: "%loop_dummy", with: "%work")
    }

    private static func flashAttentionKernelMD(name: String) -> String {
        """
        !9 = !{void (float addrspace(1)*, float addrspace(1)*, float addrspace(1)*, float addrspace(1)*, <4 x i32> addrspace(2)*, float addrspace(2)*, i32, i32)* @\(name), !10, !11}
        !10 = !{}
        !11 = !{!12, !13, !14, !15, !20, !21, !22, !23}
        !12 = !{i32 0, !"air.buffer", !"air.location_index", i32 0, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"Q"}
        !13 = !{i32 1, !"air.buffer", !"air.location_index", i32 1, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"K"}
        !14 = !{i32 2, !"air.buffer", !"air.location_index", i32 2, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"V"}
        !15 = !{i32 3, !"air.buffer", !"air.location_index", i32 3, i32 1, !"air.read_write", !"air.address_space", i32 1, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"O"}
        !20 = !{i32 4, !"air.buffer", !"air.buffer_size", i32 16, !"air.location_index", i32 4, i32 1, !"air.read", !"air.address_space", i32 2, !"air.arg_type_size", i32 16, !"air.arg_type_align_size", i32 16, !"air.arg_type_name", !"uint4", !"air.arg_name", !"dims"}
        !21 = !{i32 5, !"air.buffer", !"air.buffer_size", i32 4, !"air.location_index", i32 5, i32 1, !"air.read", !"air.address_space", i32 2, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"scale"}
        !22 = !{i32 6, !"air.threadgroup_position_in_grid", !"air.arg_type_name", !"uint", !"air.arg_name", !"tgx"}
        !23 = !{i32 7, !"air.thread_index_in_simdgroup", !"air.arg_type_name", !"uint", !"air.arg_name", !"lane"}
        """
    }
}
