public import AlIR

extension MetalAIREmitter {
    /// Directly lowers an `AlIRModule` whose functions perform elementwise / fused tensor ops
    /// (`tensorElem`: `fma`, `add`, `mul`, `sub`, `relu`, `silu`, `sigmoid`, `abs`, `exp`)
    /// into **zero-MSL 128-bit `<4 x float>` (`ld.dev.w4` / `st.dev.w4`) textual Apple AIR**
    /// with `!tbaa`, `!alias.scope`, and `!noalias` annotations.
    ///
    /// - Parameters:
    ///   - ir: Optimized `AlIRModule` (e.g. produced by `AlIRLower` + `AlIROptimizer`).
    ///   - platform: Target Apple Metal platform (`.macOS` or `.iOS`).
    ///   - osVersion: Target OS version for the AIR triple.
    /// - Returns: Complete textual Apple AIR (`air64_v29`) module ready for `llvm-as` → `metallib`.
    public static func emitFromAlIR(
        _ ir: AlIRModule,
        platform: MetalPlatform = .macOS,
        osVersion: (major: Int, minor: Int) = (27, 2)
    ) -> String {
        var defs: [String] = []
        var kernelMDs: [EmittedKernelMD] = []
        var needsExp = false
        var nextMD = 200

        for fn in ir.functions {
            let emitted = emitAlIRVector4Kernel(fn: fn, mdStart: &nextMD, needsExp: &needsExp)
            defs.append(emitted.ir)
            kernelMDs.append(emitted.metadata)
        }

        let expDecl =
            needsExp
            ? "declare <4 x float> @air.fast_exp.v4f32(<4 x float>) local_unnamed_addr #1\nattributes #1 = { nofree nosync nounwind readnone speculatable willreturn }\n"
            : ""

        let targetTriple = "air64_v29-apple-\(platform.airTripleOS)\(osVersion.major).\(osVersion.minor).0"

        let kernelRefs = kernelMDs.indices.map { "!\(100 + $0)" }.joined(separator: ", ")
        var kernelHeaderLines: [String] = []
        for (idx, md) in kernelMDs.enumerated() {
            kernelHeaderLines.append("!\(100 + idx) = \(md.rootRef)")
            kernelHeaderLines.append(md.definitions)
        }

        return """
            ; Direct AlIR -> 128-bit <4 x float> Apple AIR (Zero-MSL)
            source_filename = "\(ir.name).alir"
            target datalayout = "e-p:64:64:64-i1:8:8-i8:8:8-i16:16:16-i32:32:32-i64:64:64-f32:32:32-f64:64:64-v16:16:16-v24:32:32-v32:32:32-v48:64:64-v64:64:64-v96:128:128-v128:128:128-v192:256:256-v256:256:256-v512:512:512-v1024:1024:1024-n8:16:32"
            target triple = "\(targetTriple)"

            \(defs.joined(separator: "\n\n"))

            \(expDecl)attributes #0 = { mustprogress nofree norecurse nosync nounwind willreturn "frame-pointer"="none" "no-infs-fp-math"="true" "no-nans-fp-math"="true" "no-signed-zeros-fp-math"="true" "unsafe-fp-math"="true" }

            !llvm.module.flags = !{!0, !1, !2, !3, !4, !5, !6, !7, !8}
            !air.kernel = !{\(kernelRefs)}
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
            !16 = !{!"air.compile.denorms_disable"}
            !17 = !{!"air.compile.fast_math_enable"}
            !18 = !{i32 2, i32 9, i32 0}
            !19 = !{!"Metal", i32 4, i32 0, i32 0}
            !50 = !{!"alir.tbaa.root"}
            !51 = !{!"alir.tbaa.f32x4", !50, i64 0}
            !52 = !{!51, !51, i64 0}
            !53 = distinct !{!53, !"alir.scope.root"}
            !54 = distinct !{!54, !53, !"alir.scope.in"}
            !55 = distinct !{!55, !53, !"alir.scope.out"}
            !56 = !{!54}
            !57 = !{!55}
            \(kernelHeaderLines.joined(separator: "\n"))
            """
    }

    private struct EmittedKernelMD {
        let rootRef: String
        let definitions: String
    }

    private static func emitAlIRVector4Kernel(
        fn: AlIRFunction,
        mdStart: inout Int,
        needsExp: inout Bool
    ) -> (ir: String, metadata: EmittedKernelMD) {
        let name = fn.name
        // Detect fused elementwise stages directly from AlIR ops.
        var elemOps: [AlIRElemOp] = []
        for inst in fn.instructions {
            if case .tensorElem(let op, _) = inst.op {
                elemOps.append(op)
            } else if case .scalarUnary(let op, _) = inst.op {
                elemOps.append(op)
            }
        }
        if elemOps.contains(.silu) || elemOps.contains(.sigmoid) { needsExp = true }

        var body: [String] = []
        body.append(
            "define void @\(name)(<4 x float> addrspace(1)* noalias nonnull nocapture noundef readonly align 16 \"air-buffer-no-alias\" %a, <4 x float> addrspace(1)* noalias nonnull nocapture noundef readonly align 16 \"air-buffer-no-alias\" %b, <4 x float> addrspace(1)* noalias nonnull nocapture noundef writeonly align 16 \"air-buffer-no-alias\" %out, float addrspace(2)* nocapture noundef readonly align 4 dereferenceable(4) \"air-buffer-no-alias\" %alphaPtr, i32 addrspace(2)* nocapture noundef readonly align 4 dereferenceable(4) \"air-buffer-no-alias\" %nVecPtr, i32 noundef %gid) local_unnamed_addr #0 {"
        )
        body.append("entry:")
        body.append("  %nVec = load i32, i32 addrspace(2)* %nVecPtr, align 4")
        body.append("  %inb = icmp ult i32 %gid, %nVec")
        body.append("  br i1 %inb, label %work, label %done")
        body.append("work:")
        body.append("  %idx = zext i32 %gid to i64")
        body.append("  %pa = getelementptr inbounds <4 x float>, <4 x float> addrspace(1)* %a, i64 %idx")
        body.append("  %pb = getelementptr inbounds <4 x float>, <4 x float> addrspace(1)* %b, i64 %idx")
        body.append("  %po = getelementptr inbounds <4 x float>, <4 x float> addrspace(1)* %out, i64 %idx")
        body.append(
            "  %va = load <4 x float>, <4 x float> addrspace(1)* %pa, align 16, !tbaa !52, !alias.scope !56, !noalias !57"
        )
        body.append(
            "  %vb = load <4 x float>, <4 x float> addrspace(1)* %pb, align 16, !tbaa !52, !alias.scope !56, !noalias !57"
        )

        var cur = appendVector4PrimaryOp(elemOps: elemOps, into: &body)
        cur = appendVector4Activations(elemOps: elemOps, cur: cur, into: &body)

        body.append(
            "  store <4 x float> \(cur), <4 x float> addrspace(1)* %po, align 16, !tbaa !52, !alias.scope !57, !noalias !56"
        )
        body.append("  br label %done")
        body.append("done:")
        body.append("  ret void")
        body.append("}")

        return (body.joined(separator: "\n"), buildVector4KernelMD(name: name, mdStart: &mdStart))
    }

    private static func appendVector4PrimaryOp(elemOps: [AlIRElemOp], into body: inout [String]) -> String {
        if elemOps.contains(.fma) {
            body.append("  %alpha = load float, float addrspace(2)* %alphaPtr, align 4")
            body.append("  %a0 = insertelement <4 x float> undef, float %alpha, i32 0")
            body.append("  %vAlpha = shufflevector <4 x float> %a0, <4 x float> undef, <4 x i32> zeroinitializer")
            body.append("  %scaled = fmul fast <4 x float> %vAlpha, %va")
            body.append("  %vAcc = fadd fast <4 x float> %scaled, %vb")
            return "%vAcc"
        }
        if elemOps.contains(.mul) {
            body.append("  %vMul = fmul fast <4 x float> %va, %vb")
            return "%vMul"
        }
        if elemOps.contains(.sub) {
            body.append("  %vSub = fsub fast <4 x float> %va, %vb")
            return "%vSub"
        }
        if elemOps.contains(.add) || elemOps.isEmpty {
            body.append("  %vAdd = fadd fast <4 x float> %va, %vb")
            return "%vAdd"
        }
        return "%va"
    }

    private static func appendVector4Activations(
        elemOps: [AlIRElemOp],
        cur initial: String,
        into body: inout [String]
    ) -> String {
        var cur = initial
        let ones = "<float 1.000000e+00, float 1.000000e+00, float 1.000000e+00, float 1.000000e+00>"
        if elemOps.contains(.abs) {
            body.append("  %negA = fsub fast <4 x float> zeroinitializer, \(cur)")
            body.append("  %posA = fcmp fast ogt <4 x float> \(cur), zeroinitializer")
            body.append("  %vAbs = select <4 x i1> %posA, <4 x float> \(cur), <4 x float> %negA")
            cur = "%vAbs"
        }
        if elemOps.contains(.relu) {
            body.append("  %posR = fcmp fast ogt <4 x float> \(cur), zeroinitializer")
            body.append("  %vRelu = select <4 x i1> %posR, <4 x float> \(cur), <4 x float> zeroinitializer")
            cur = "%vRelu"
        }
        if elemOps.contains(.sigmoid) {
            body.append("  %negS = fsub fast <4 x float> zeroinitializer, \(cur)")
            body.append("  %expS = tail call fast <4 x float> @air.fast_exp.v4f32(<4 x float> %negS)")
            body.append("  %denS = fadd fast <4 x float> %expS, \(ones)")
            body.append("  %vSig = fdiv fast <4 x float> \(ones), %denS")
            cur = "%vSig"
        }
        if elemOps.contains(.silu) {
            body.append("  %negU = fsub fast <4 x float> zeroinitializer, \(cur)")
            body.append("  %expU = tail call fast <4 x float> @air.fast_exp.v4f32(<4 x float> %negU)")
            body.append("  %denU = fadd fast <4 x float> %expU, \(ones)")
            body.append("  %vSilu = fdiv fast <4 x float> \(cur), %denU")
            cur = "%vSilu"
        }
        return cur
    }

    private static func buildVector4KernelMD(name: String, mdStart: inout Int) -> EmittedKernelMD {
        let emptyID = mdStart
        let argsID = mdStart + 1
        let a0 = mdStart + 2
        let a1 = mdStart + 3
        let a2 = mdStart + 4
        let a3 = mdStart + 5
        let a4 = mdStart + 6
        let a5 = mdStart + 7
        mdStart += 8

        let root =
            "!{void (<4 x float> addrspace(1)*, <4 x float> addrspace(1)*, <4 x float> addrspace(1)*, float addrspace(2)*, i32 addrspace(2)*, i32)* @\(name), !\(emptyID), !\(argsID)}"
        let defs = """
            !\(emptyID) = !{}
            !\(argsID) = !{!\(a0), !\(a1), !\(a2), !\(a3), !\(a4), !\(a5)}
            !\(a0) = !{i32 0, !"air.buffer", !"air.location_index", i32 0, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 16, !"air.arg_type_align_size", i32 16, !"air.arg_type_name", !"float4", !"air.arg_name", !"a"}
            !\(a1) = !{i32 1, !"air.buffer", !"air.location_index", i32 1, i32 1, !"air.read", !"air.address_space", i32 1, !"air.arg_type_size", i32 16, !"air.arg_type_align_size", i32 16, !"air.arg_type_name", !"float4", !"air.arg_name", !"b"}
            !\(a2) = !{i32 2, !"air.buffer", !"air.location_index", i32 2, i32 1, !"air.read_write", !"air.address_space", i32 1, !"air.arg_type_size", i32 16, !"air.arg_type_align_size", i32 16, !"air.arg_type_name", !"float4", !"air.arg_name", !"out"}
            !\(a3) = !{i32 3, !"air.buffer", !"air.buffer_size", i32 4, !"air.location_index", i32 3, i32 1, !"air.read", !"air.address_space", i32 2, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"float", !"air.arg_name", !"alpha"}
            !\(a4) = !{i32 4, !"air.buffer", !"air.buffer_size", i32 4, !"air.location_index", i32 4, i32 1, !"air.read", !"air.address_space", i32 2, !"air.arg_type_size", i32 4, !"air.arg_type_align_size", i32 4, !"air.arg_type_name", !"uint", !"air.arg_name", !"nVec"}
            !\(a5) = !{i32 5, !"air.thread_position_in_grid", !"air.arg_type_name", !"uint", !"air.arg_name", !"gid"}
            """
        return EmittedKernelMD(rootRef: root, definitions: defs)
    }
}
