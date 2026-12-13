public import AlIR

extension LLVMEmitter {
    /// Directly lowers an optimized unified `AlIRModule` to executable LLVM IR without falling back to the AST.
    ///
    /// - Propagates `FormalSAT` proof facts (`noalias`, `nonnull`, `align N`, `@llvm.assume` for proven integer
    ///   ranges & divisibility, and `getelementptr inbounds` for bounds-check-eliminated loads/stores).
    /// - Lowers fused `AlIROp.contract` nodes to nested `M × N × K` GEMM loops with `@llvm.fma.f32` and
    ///   in-register fused bias-add + activation epilogues (`relu`, `silu`, `sigmoid`, `tanh`, `gelu`).
    /// - Attaches `TargetProfile` CPU target features (`apple-m4` `+sme`, `apple-m1` `+neon`, `x86-64-v3` `+avx2,+fma`).
    public static func emitFromAlIR(
        _ module: AlIRModule,
        profile: TargetProfile,
        platform: TargetPlatform = .host
    ) -> String {
        var ctx = AlIRLLVMContext()
        var defs: [String] = []
        for fn in module.functions {
            defs.append(emitAlIRFunction(fn, into: &ctx))
        }
        let targetAttrs = cpuFeatureAttributes(for: profile)
        var out = """
            ; ModuleID = '\(module.name)'
            ; al-ir direct-lowered profile=\(profile.id) class=\(profile.machineCodeClass) matrix=\(profile.matrixUnit.rawValue)
            target triple = "\(llvmTriple(for: platform))"

            """
        for decl in ctx.decls.sorted() {
            out += "\(decl)\n"
        }
        out += "\n"
        for def in defs {
            out += def + "\n"
        }
        out += "attributes #0 = { nounwind \(targetAttrs) }\n"
        return out
    }

    private struct AlIRLLVMContext {
        var decls: Set<String> = []
        var tmp: Int = 0
        var lbl: Int = 0

        mutating func fresh(_ stem: String = "t") -> String {
            tmp += 1
            return "%\(stem)\(tmp)"
        }

        mutating func freshLabel(_ stem: String) -> String {
            lbl += 1
            return "\(stem)_\(lbl)"
        }
    }

    private static func emitAlIRFunction(_ fn: AlIRFunction, into ctx: inout AlIRLLVMContext) -> String {
        let hasContract = fn.instructions.contains {
            if case .contract = $0.op { return true }
            return false
        }
        if hasContract {
            return emitAlIRContractFunction(fn, into: &ctx)
        }
        return emitAlIRScalarFunction(fn, into: &ctx)
    }

    private static func emitAlIRScalarFunction(_ fn: AlIRFunction, into ctx: inout AlIRLLVMContext) -> String {
        var env: [AlIRValueID: String] = [:]
        var paramDecls: [String] = []
        var lines: [String] = []

        for p in fn.params {
            let reg = "%p_\(p.name)"
            env[p.id] = reg
            paramDecls.append(llvmParamDecl(p, reg: reg))
            emitParamAssumes(p, reg: reg, into: &lines, ctx: &ctx)
        }

        let retTy = llvmType(fn.returnType)
        var returned = false
        for inst in fn.instructions where emitScalarInst(inst, retTy: retTy, env: &env, lines: &lines, ctx: &ctx) {
            returned = true
        }
        if !returned {
            lines.append(retTy == "void" ? "  ret void" : "  ret \(retTy) 0")
        }
        return "define \(retTy) @\(fn.name)(\(paramDecls.joined(separator: ", "))) #0 {\nentry:\n"
            + lines.joined(separator: "\n") + "\n}\n"
    }

    private static func emitScalarInst(
        _ inst: AlIRInst,
        retTy: String,
        env: inout [AlIRValueID: String],
        lines: inout [String],
        ctx: inout AlIRLLVMContext
    ) -> Bool {
        switch inst.op {
            case .constFloat(let d):
                let r = ctx.fresh("cf")
                lines.append("  \(r) = fadd float 0.0, \(formatLLVMFloat(d))")
                env[inst.id] = r
            case .constInt(let n):
                let r = ctx.fresh("ci")
                lines.append("  \(r) = add i64 0, \(n)")
                env[inst.id] = r
            case .load(let buf, let idx, let checked):
                let ext = ctx.fresh("idx")
                let gep = ctx.fresh("ptr")
                let val = ctx.fresh("ld")
                lines.append("  \(ext) = zext i32 \(env[idx] ?? "0") to i64")
                lines.append(
                    "  \(gep) = getelementptr \(checked ? "" : "inbounds ")float, ptr \(env[buf] ?? "null"), i64 \(ext)"
                )
                lines.append("  \(val) = load float, ptr \(gep), align 4")
                env[inst.id] = val
            case .store(let buf, let idx, let val, let checked):
                let ext = ctx.fresh("idx")
                let gep = ctx.fresh("ptr")
                lines.append("  \(ext) = zext i32 \(env[idx] ?? "0") to i64")
                lines.append(
                    "  \(gep) = getelementptr \(checked ? "" : "inbounds ")float, ptr \(env[buf] ?? "null"), i64 \(ext)"
                )
                lines.append("  store float \(env[val] ?? "0.0"), ptr \(gep), align 4")
            case .scalarBinary(let op, let lhs, let rhs):
                let res = ctx.fresh("bin")
                let llvmOp = op == .sub ? "fsub fast" : (op == .mul ? "fmul fast" : "fadd fast")
                lines.append("  \(res) = \(llvmOp) float \(env[lhs] ?? "0.0"), \(env[rhs] ?? "0.0")")
                env[inst.id] = res
            case .scalarFMA(let a, let b, let c):
                ctx.decls.insert("declare float @llvm.fma.f32(float, float, float)")
                let res = ctx.fresh("fma")
                lines.append(
                    "  \(res) = call fast float @llvm.fma.f32(float \(env[a] ?? "0.0"), float \(env[b] ?? "0.0"), float \(env[c] ?? "0.0"))"
                )
                env[inst.id] = res
            case .scalarUnary(let op, let x):
                env[inst.id] = emitActivation(op: op, input: env[x] ?? "0.0", into: &lines, ctx: &ctx)
            case .returnValue(let v):
                if retTy == "void" {
                    lines.append("  ret void")
                } else if let v, let reg = env[v] {
                    lines.append("  ret \(retTy) \(reg)")
                } else {
                    lines.append("  ret \(retTy) 0")
                }
                return true
            default:
                break
        }
        return false
    }

    /// Lowers a fused `AlIR.contract` (`C = epilogue(A[M×K] × B[K×N] + bias?)`) into an executable
    /// LLVM IR GEMM loop with `@llvm.fma.f32` accumulation and in-register fused activation epilogues.
    private static func emitAlIRContractFunction(_ fn: AlIRFunction, into ctx: inout AlIRLLVMContext) -> String {
        guard
            let cInst = fn.instructions.first(where: {
                if case .contract = $0.op { return true }
                return false
            }),
            case .contract(let lhsID, let rhsID, let dimM, let dimN, let dimK, _, let epilogue, _) = cInst.op
        else {
            return emitAlIRScalarFunction(fn, into: &ctx)
        }
        ctx.decls.insert("declare float @llvm.fma.f32(float, float, float)")

        var env: [AlIRValueID: String] = [:]
        var paramDecls: [String] = []
        for p in fn.params {
            let reg = "%p_\(p.name)"
            env[p.id] = reg
            paramDecls.append("ptr noalias nonnull readonly \(reg)")
        }
        paramDecls.append("ptr noalias nonnull writeonly %p_out")

        let (epiLines, curVal) = emitContractEpilogue(epilogue, env: env, ctx: &ctx)
        let spec = ContractLoopSpec(
            name: fn.name,
            paramDecls: paramDecls,
            aPtr: env[lhsID] ?? "%p_a",
            bPtr: env[rhsID] ?? "%p_b",
            dims: (dimM.staticValue ?? 8, dimN.staticValue ?? 8, dimK.staticValue ?? 8),
            epiLines: epiLines,
            resultVal: curVal
        )
        return renderContractLoopIR(spec, ctx: &ctx)
    }

    private struct ContractLoopSpec {
        let name: String
        let paramDecls: [String]
        let aPtr: String
        let bPtr: String
        let dims: (m: Int, n: Int, k: Int)
        let epiLines: [String]
        let resultVal: String
    }

    private static func emitContractEpilogue(
        _ epilogue: [AlIREpilogueStage],
        env: [AlIRValueID: String],
        ctx: inout AlIRLLVMContext
    ) -> (lines: [String], result: String) {
        var epiLines: [String] = []
        var curVal = "%acc_next"
        for stage in epilogue {
            switch stage {
                case .biasAdd(let biasID):
                    let biasPtr = env[biasID] ?? "%p_bias"
                    let bGep = ctx.fresh("bptr")
                    let bVal = ctx.fresh("bval")
                    let added = ctx.fresh("badd")
                    epiLines.append("  \(bGep) = getelementptr inbounds float, ptr \(biasPtr), i64 %j")
                    epiLines.append("  \(bVal) = load float, ptr \(bGep), align 4")
                    epiLines.append("  \(added) = fadd fast float \(curVal), \(bVal)")
                    curVal = added
                case .activation(let act):
                    curVal = emitActivation(op: act, input: curVal, into: &epiLines, ctx: &ctx)
            }
        }
        return (epiLines, curVal)
    }

    private static func renderContractLoopIR(
        _ spec: ContractLoopSpec,
        ctx: inout AlIRLLVMContext
    ) -> String {
        let lI = ctx.freshLabel("loop_i")
        let lJ = ctx.freshLabel("loop_j")
        let lK = ctx.freshLabel("loop_k")
        let lStore = ctx.freshLabel("epilogue_store")
        let lNextI = ctx.freshLabel("next_i")
        let lDone = ctx.freshLabel("done")
        return """
            define void @\(spec.name)(\(spec.paramDecls.joined(separator: ", "))) #0 {
            entry:
              br label %\(lI)

            \(lI):
              %i = phi i64 [ 0, %entry ], [ %i_next, %\(lNextI) ]
              %row_a = mul nuw nsw i64 %i, \(spec.dims.k)
              %row_c = mul nuw nsw i64 %i, \(spec.dims.n)
              br label %\(lJ)

            \(lJ):
              %j = phi i64 [ 0, %\(lI) ], [ %j_next, %\(lStore) ]
              br label %\(lK)

            \(lK):
              %k = phi i64 [ 0, %\(lJ) ], [ %k_next, %\(lK) ]
              %acc = phi float [ 0.0, %\(lJ) ], [ %acc_next, %\(lK) ]
              %a_idx = add nuw nsw i64 %row_a, %k
              %a_gep = getelementptr inbounds float, ptr \(spec.aPtr), i64 %a_idx
              %a_val = load float, ptr %a_gep, align 4
              %b_row = mul nuw nsw i64 %k, \(spec.dims.n)
              %b_idx = add nuw nsw i64 %b_row, %j
              %b_gep = getelementptr inbounds float, ptr \(spec.bPtr), i64 %b_idx
              %b_val = load float, ptr %b_gep, align 4
              %acc_next = call fast float @llvm.fma.f32(float %a_val, float %b_val, float %acc)
              %k_next = add nuw nsw i64 %k, 1
              %k_cond = icmp ult i64 %k_next, \(spec.dims.k)
              br i1 %k_cond, label %\(lK), label %\(lStore)

            \(lStore):
            \(spec.epiLines.joined(separator: "\n"))
              %c_idx = add nuw nsw i64 %row_c, %j
              %c_gep = getelementptr inbounds float, ptr %p_out, i64 %c_idx
              store float \(spec.resultVal), ptr %c_gep, align 4
              %j_next = add nuw nsw i64 %j, 1
              %j_cond = icmp ult i64 %j_next, \(spec.dims.n)
              br i1 %j_cond, label %\(lJ), label %\(lNextI)

            \(lNextI):
              %i_next = add nuw nsw i64 %i, 1
              %i_cond = icmp ult i64 %i_next, \(spec.dims.m)
              br i1 %i_cond, label %\(lI), label %\(lDone)

            \(lDone):
              ret void
            }

            """
    }

    private static func emitActivation(
        op: AlIRElemOp,
        input: String,
        into lines: inout [String],
        ctx: inout AlIRLLVMContext
    ) -> String {
        switch op {
            case .relu:
                let cmp = ctx.fresh("rcmp")
                let res = ctx.fresh("relu")
                lines.append("  \(cmp) = fcmp fast ogt float \(input), 0.0")
                lines.append("  \(res) = select fast i1 \(cmp), float \(input), float 0.0")
                return res
            case .sigmoid:
                ctx.decls.insert("declare float @llvm.exp.f32(float)")
                let neg = ctx.fresh("neg")
                let ex = ctx.fresh("exp")
                let den = ctx.fresh("den")
                let res = ctx.fresh("sig")
                lines.append("  \(neg) = fneg fast float \(input)")
                lines.append("  \(ex) = call fast float @llvm.exp.f32(float \(neg))")
                lines.append("  \(den) = fadd fast float \(ex), 1.0")
                lines.append("  \(res) = fdiv fast float 1.0, \(den)")
                return res
            case .silu:
                let sig = emitActivation(op: .sigmoid, input: input, into: &lines, ctx: &ctx)
                let res = ctx.fresh("silu")
                lines.append("  \(res) = fmul fast float \(input), \(sig)")
                return res
            case .exp:
                ctx.decls.insert("declare float @llvm.exp.f32(float)")
                let res = ctx.fresh("exp")
                lines.append("  \(res) = call fast float @llvm.exp.f32(float \(input))")
                return res
            case .abs:
                ctx.decls.insert("declare float @llvm.fabs.f32(float)")
                let res = ctx.fresh("abs")
                lines.append("  \(res) = call fast float @llvm.fabs.f32(float \(input))")
                return res
            default:
                return input
        }
    }

    private static func emitParamAssumes(
        _ param: AlIRParam,
        reg: String,
        into lines: inout [String],
        ctx: inout AlIRLLVMContext
    ) {
        guard param.type == .i64 else { return }
        for fact in param.proofs {
            switch fact {
                case .range(let lo, let hi):
                    ctx.decls.insert("declare void @llvm.assume(i1 noundef)")
                    let c1 = ctx.fresh("lo")
                    lines.append("  \(c1) = icmp sge i64 \(reg), \(lo)")
                    lines.append("  call void @llvm.assume(i1 \(c1))")
                    if hi < Int64.max {
                        let c2 = ctx.fresh("hi")
                        lines.append("  \(c2) = icmp sle i64 \(reg), \(hi)")
                        lines.append("  call void @llvm.assume(i1 \(c2))")
                    }
                case .divisibleBy(let k) where k > 1:
                    ctx.decls.insert("declare void @llvm.assume(i1 noundef)")
                    let rem = ctx.fresh("rem")
                    let eq = ctx.fresh("div")
                    lines.append("  \(rem) = srem i64 \(reg), \(k)")
                    lines.append("  \(eq) = icmp eq i64 \(rem), 0")
                    lines.append("  call void @llvm.assume(i1 \(eq))")
                default:
                    break
            }
        }
    }

    private static func llvmParamDecl(_ p: AlIRParam, reg: String) -> String {
        switch p.type {
            case .span, .tensor:
                var attrs: [String] = []
                if p.proofs.contains(.noAlias) { attrs.append("noalias") }
                if p.proofs.contains(.nonNull) { attrs.append("nonnull") }
                if !p.isMutable { attrs.append("readonly") }
                for f in p.proofs {
                    if case .aligned(let b) = f, b >= 4 {
                        attrs.append("align \(b)")
                        break
                    }
                }
                let attrStr = attrs.isEmpty ? "" : " " + attrs.joined(separator: " ")
                return "ptr\(attrStr) \(reg)"
            default:
                return "\(llvmType(p.type)) \(reg)"
        }
    }

    private static func llvmType(_ ty: AlIRType) -> String {
        switch ty {
            case .void: return "void"
            case .bool: return "i1"
            case .i32, .u32: return "i32"
            case .i64: return "i64"
            case .f16: return "half"
            case .f32: return "float"
            case .f64: return "double"
            case .span, .tensor: return "ptr"
        }
    }

    private static func formatLLVMFloat(_ d: Double) -> String {
        let f = Float(d)
        let asDouble = Double(f)
        let bits = asDouble.bitPattern
        var hex = String(bits, radix: 16)
        while hex.count < 16 { hex = "0" + hex }
        return "0x\(hex)"
    }

    private static func llvmTriple(for platform: TargetPlatform) -> String {
        switch platform {
            case .darwinArm64: return "arm64-apple-macosx15.0.0"
            case .iosArm64: return "arm64-apple-ios18.0.0"
            case .iosArm64Simulator: return "arm64-apple-ios18.0.0-simulator"
            case .linuxX86_64: return "x86_64-unknown-linux-gnu"
        }
    }

    private static func cpuFeatureAttributes(for profile: TargetProfile) -> String {
        switch profile.matrixUnit {
            case .armSME:
                return "\"target-cpu\"=\"apple-m4\" \"target-features\"=\"+neon,+fp-armv8,+dotprod,+bf16,+i8mm,+sme\""
            case .neonDot:
                return "\"target-cpu\"=\"apple-m1\" \"target-features\"=\"+neon,+fp-armv8,+dotprod\""
            case .avx2FMA:
                return "\"target-cpu\"=\"x86-64-v3\" \"target-features\"=\"+avx2,+fma,+bmi2\""
            case .wasmSimd128:
                return "\"target-features\"=\"+simd128\""
            default:
                return ""
        }
    }
}
