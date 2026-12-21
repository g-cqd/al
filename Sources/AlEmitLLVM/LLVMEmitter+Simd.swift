internal import AlCheck
internal import AlParse

/// First-class portable 128-bit hardware SIMD lowering (`Simd2<u64>`, `Simd4<u32>`, `Simd16<u8>`).
///
/// Lowers directly to native LLVM vector instructions (`<2 x i64>`, `<4 x i32>`, `<16 x i8>`),
/// emitting Apple Silicon NEON (`UMULL.2D`, `ADD.2D`, `EOR.16B`, `ZIP1`/`ZIP2`, `EXT`),
/// ARMv8.2 SHA3 (`XAR`, `EOR3`), x86-64 SSE/AVX2, and WebAssembly `v128` with zero C intrinsics!
extension LLVMEmitter {
    static func simdVectorSpec(for baseName: String, genericArgs: [TypeExpr]) -> (lanes: Int, elem: AlType)? {
        switch baseName {
            case "Simd2": return (2, genericArgs.first.map(resolveTypeExpr) ?? .u64)
            case "Simd4": return (4, genericArgs.first.map(resolveTypeExpr) ?? .u32)
            case "Simd16": return (16, genericArgs.first.map(resolveTypeExpr) ?? .u8)
            default: return nil
        }
    }

    static func simdIRType(lanes: Int, elem: AlType) -> String {
        "<\(lanes) x \(llvmType(elem))>"
    }

    /// Lowers type-level SIMD constructors: `Simd2<u64>.load(buf, at:)`, `.splat(v)`, `.make(a, b)`, `.zero()`.
    static func tryEmitSimdStaticCall(
        callee: Expr,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String? {
        guard case .member(.genericType(let baseName, let gArgs), let method) = callee,
            let spec = simdVectorSpec(for: baseName, genericArgs: gArgs)
        else { return nil }

        let vTy = simdIRType(lanes: spec.lanes, elem: spec.elem)
        let eTy = llvmType(spec.elem)

        switch method {
            case "zero":
                return "zeroinitializer"
            case "splat":
                guard let first = args.first?.value else { return "zeroinitializer" }
                return emitSimdSplat(expr: first, lanes: spec.lanes, elem: spec.elem, into: &ir)
            case "make":
                var cur = "undef"
                for idx in 0 ..< min(spec.lanes, args.count) {
                    let expr = args[idx].value
                    let raw = emitExpr(expr, hint: spec.elem, into: &ir)
                    let val = coerceValue(
                        raw,
                        from: inferExprType(expr, ir: ir, hint: spec.elem),
                        to: spec.elem,
                        into: &ir
                    )
                    let next = ir.fresh("vmk")
                    ir.emit("\(next) = insertelement \(vTy) \(cur), \(eTy) \(val), i32 \(idx)")
                    cur = next
                }
                return cur
            case "load":
                guard args.count >= 2, let (bufPtr, bufLen, spanElemTy) = emitSpanPair(args[0].value, into: &ir) else {
                    return "zeroinitializer"
                }
                let idxExpr = args[1].value
                let rawIdx = emitExpr(idxExpr, hint: .usize, into: &ir)
                let idx = coerceValue(rawIdx, from: inferExprType(idxExpr, ir: ir, hint: .usize), to: .usize, into: &ir)
                let elemBytes = max(bitWidth(spanElemTy) / 8, 1)
                let vecBytes = spec.lanes * max(bitWidth(spec.elem) / 8, 1)
                let neededElems = max((vecBytes + elemBytes - 1) / elemBytes, 1)
                let idxTy = LLVMEmitter.usizeIR
                var effIdx = idx
                if ir.emitRuntimeChecks {
                    let hasCap = ir.fresh("vld_cap")
                    let maxOff = ir.fresh("vld_max")
                    let inRange = ir.fresh("vld_in")
                    let ok = ir.fresh("vld_ok")
                    ir.emit("\(hasCap) = icmp uge \(idxTy) \(bufLen), \(neededElems)")
                    ir.emit("\(maxOff) = sub \(idxTy) \(bufLen), \(neededElems)")
                    ir.emit("\(inRange) = icmp ule \(idxTy) \(effIdx), \(maxOff)")
                    ir.emit("\(ok) = and i1 \(hasCap), \(inRange)")
                    emitTrapGuard(cond: ok, into: &ir)
                }
                if ir.isConstantTime && !isSimdConstIndex(idxExpr) {
                    let hasCap = ir.fresh("slh_vcap")
                    let maxOff = ir.fresh("slh_vmax")
                    let inRange = ir.fresh("slh_vin")
                    let ok = ir.fresh("slh_vok")
                    let maskedIdx = ir.fresh("slh_idx")
                    ir.emit("\(hasCap) = icmp uge \(idxTy) \(bufLen), \(neededElems)")
                    ir.emit("\(maxOff) = sub \(idxTy) \(bufLen), \(neededElems)")
                    ir.emit("\(inRange) = icmp ule \(idxTy) \(effIdx), \(maxOff)")
                    ir.emit("\(ok) = and i1 \(hasCap), \(inRange)")
                    ir.emit("\(maskedIdx) = select i1 \(ok), \(idxTy) \(effIdx), \(idxTy) 0")
                    if ir.platform == .linuxX86_64 {
                        ir.emit("call void asm sideeffect \"lfence\", \"\"()")
                    } else if !ir.platform.isWasm32 {
                        ir.emit("call void asm sideeffect \"csdb\", \"\"()")
                    }
                    effIdx = maskedIdx
                }
                let ptrElemTy = llvmType(spanElemTy)
                let gep = ir.fresh("vptr")
                let loaded = ir.fresh("vld")
                let align =
                    exprMayBeUnalignedSpan(args[0].value, ir: ir)
                    ? 1 : elemBytes
                ir.emit("\(gep) = getelementptr inbounds \(ptrElemTy), ptr \(bufPtr), \(idxTy) \(effIdx)")
                ir.emit("\(loaded) = load \(vTy), ptr \(gep), align \(align)")
                return loaded
            default:
                return nil
        }
    }

    private static func isSimdConstIndex(_ expr: Expr) -> Bool {
        switch expr {
            case .intLit: return true
            case .cast(let inner, _): return isSimdConstIndex(inner)
            case .binary(_, let lhs, let rhs): return isSimdConstIndex(lhs) && isSimdConstIndex(rhs)
            default: return false
        }
    }

    struct SimdOperand {
        let lhs: String
        let lanes: Int
        let elem: AlType
        let vTy: String
        let eTy: String
        var simdTy: AlType { .simd(lanes: lanes, elem: elem) }
    }

    /// Lowers instance-level SIMD operations on a `Simd2<u64>`, `Simd4<u32>`, or `Simd16<u8>` value.
    static func tryEmitSimdInstanceCall(
        callee: Expr,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String? {
        guard case .member(let baseExpr, let method) = callee else { return nil }
        let baseTy = inferExprType(baseExpr, ir: ir, hint: .void)
        guard case .simd(let lanes, let elem) = baseTy.unwrappedSecret else { return nil }

        let op = SimdOperand(
            lhs: emitExpr(baseExpr, hint: baseTy, into: &ir),
            lanes: lanes,
            elem: elem,
            vTy: simdIRType(lanes: lanes, elem: elem),
            eTy: llvmType(elem)
        )
        return emitSimdMemoryOrLane(op, method: method, args: args, into: &ir)
            ?? emitSimdArithmetic(op, method: method, args: args, into: &ir)
            ?? emitSimdBitAndShuffle(op, method: method, args: args, into: &ir)
            ?? emitSimdCryptoOp(op, method: method, args: args, into: &ir)
    }

    private static func emitSimdMemoryOrLane(
        _ op: SimdOperand,
        method: String,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String? {
        switch method {
            case "store":
                guard args.count >= 2 else { return "0" }
                let targetExpr: Expr =
                    if case .mutExpr(let inner) = args[0].value { inner } else { args[0].value }
                guard let (bufPtr, bufLen, spanElemTy) = emitSpanPair(targetExpr, into: &ir) else { return "0" }
                let idxExpr = args[1].value
                let rawIdx = emitExpr(idxExpr, hint: .usize, into: &ir)
                let idx = coerceValue(rawIdx, from: inferExprType(idxExpr, ir: ir, hint: .usize), to: .usize, into: &ir)
                let elemBytes = max(bitWidth(spanElemTy) / 8, 1)
                let vecBytes = op.lanes * max(bitWidth(op.elem) / 8, 1)
                let neededElems = max((vecBytes + elemBytes - 1) / elemBytes, 1)
                let idxTy = LLVMEmitter.usizeIR
                if ir.emitRuntimeChecks {
                    let hasCap = ir.fresh("vst_cap")
                    let maxOff = ir.fresh("vst_max")
                    let inRange = ir.fresh("vst_in")
                    let ok = ir.fresh("vst_ok")
                    ir.emit("\(hasCap) = icmp uge \(idxTy) \(bufLen), \(neededElems)")
                    ir.emit("\(maxOff) = sub \(idxTy) \(bufLen), \(neededElems)")
                    ir.emit("\(inRange) = icmp ule \(idxTy) \(idx), \(maxOff)")
                    ir.emit("\(ok) = and i1 \(hasCap), \(inRange)")
                    emitTrapGuard(cond: ok, into: &ir)
                }
                let ptrElemTy = llvmType(spanElemTy)
                let gep = ir.fresh("vst_ptr")
                let align =
                    exprMayBeUnalignedSpan(targetExpr, ir: ir)
                    ? 1 : elemBytes
                ir.emit("\(gep) = getelementptr inbounds \(ptrElemTy), ptr \(bufPtr), \(idxTy) \(idx)")
                ir.emit("store \(op.vTy) \(op.lhs), ptr \(gep), align \(align)")
                return "0"
            case "lane":
                guard let idxExpr = args.first?.value else { return "0" }
                let rawIdx = emitExpr(idxExpr, hint: .i32, into: &ir)
                let idx = coerceValue(rawIdx, from: inferExprType(idxExpr, ir: ir, hint: .i32), to: .i32, into: &ir)
                let res = ir.fresh("vlane")
                ir.emit("\(res) = extractelement \(op.vTy) \(op.lhs), i32 \(idx)")
                return res
            case "reduce_add", "reduce_or", "reduce_xor":
                if method == "reduce_add", op.elem == .f32 || op.elem == .f64 {
                    let fSuffix = op.elem == .f32 ? "f32" : "f64"
                    let intrName = "llvm.vector.reduce.fadd.v\(op.lanes)\(fSuffix)"
                    ir.runtime.simdIntrinsics.insert("declare \(op.eTy) @\(intrName)(\(op.eTy), \(op.vTy))")
                    let res = ir.fresh("vfred")
                    ir.emit("\(res) = call \(op.eTy) @\(intrName)(\(op.eTy) -0.0, \(op.vTy) \(op.lhs))")
                    return res
                }
                let kind = method == "reduce_add" ? "add" : (method == "reduce_or" ? "or" : "xor")
                let intrName = "llvm.vector.reduce.\(kind).v\(op.lanes)\(op.eTy)"
                ir.runtime.simdIntrinsics.insert("declare \(op.eTy) @\(intrName)(\(op.vTy))")
                let res = ir.fresh("vred")
                ir.emit("\(res) = call \(op.eTy) @\(intrName)(\(op.vTy) \(op.lhs))")
                return res
            case "any_nonzero", "all_zero":
                let intrName = "llvm.vector.reduce.or.v\(op.lanes)\(op.eTy)"
                ir.runtime.simdIntrinsics.insert("declare \(op.eTy) @\(intrName)(\(op.vTy))")
                let red = ir.fresh("vor")
                let cmp = ir.fresh("vcmp")
                ir.emit("\(red) = call \(op.eTy) @\(intrName)(\(op.vTy) \(op.lhs))")
                let pred = method == "any_nonzero" ? "ne" : "eq"
                ir.emit("\(cmp) = icmp \(pred) \(op.eTy) \(red), 0")
                return cmp
            case "movemask":
                guard op.lanes == 16, op.elem == .u8 else { return "0" }
                let msb = ir.fresh("vmsb")
                let bits = ir.fresh("vbits")
                let res = ir.fresh("vmask")
                ir.emit("\(msb) = icmp slt <16 x i8> \(op.lhs), zeroinitializer")
                ir.emit("\(bits) = bitcast <16 x i1> \(msb) to i16")
                ir.emit("\(res) = zext i16 \(bits) to i32")
                return res
            default:
                return nil
        }
    }

    private static func emitSimdArithmetic(
        _ op: SimdOperand,
        method: String,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String? {
        switch method {
            case "add", "sub", "mul", "div", "and", "or", "xor":
                return emitSimdBinaryOp(op, method: method, args: args, into: &ir)
            case "fma":
                return emitSimdFma(op, args: args, into: &ir)
            case "not":
                let ones = splatLiteral("-1", lanes: op.lanes, eTy: op.eTy)
                let res = ir.fresh("vnot")
                ir.emit("\(res) = xor \(op.vTy) \(op.lhs), \(ones)")
                return res
            case "eor3":
                guard args.count >= 2 else { return op.lhs }
                let b = emitExpr(args[0].value, hint: op.simdTy, into: &ir)
                let c = emitExpr(args[1].value, hint: op.simdTy, into: &ir)
                if isArm64Platform(ir.platform), op.lanes == 2, op.elem == .u64 {
                    ir.runtime.simdIntrinsics.insert(
                        "declare <2 x i64> @llvm.aarch64.crypto.eor3u.v2i64(<2 x i64>, <2 x i64>, <2 x i64>)"
                    )
                    let res = ir.fresh("veor3")
                    ir.emit(
                        "\(res) = call <2 x i64> @llvm.aarch64.crypto.eor3u.v2i64(<2 x i64> \(op.lhs), <2 x i64> \(b), <2 x i64> \(c))"
                    )
                    return res
                }
                let t1 = ir.fresh("veor1")
                let t2 = ir.fresh("veor2")
                ir.emit("\(t1) = xor \(op.vTy) \(op.lhs), \(b)")
                ir.emit("\(t2) = xor \(op.vTy) \(t1), \(c)")
                return t2
            case "mul_lo32":
                guard op.lanes == 2, op.elem == .u64, let rhsExpr = args.first?.value else { return op.lhs }
                let rhs = emitExpr(rhsExpr, hint: op.simdTy, into: &ir)
                let a32 = ir.fresh("va32")
                let b32 = ir.fresh("vb32")
                let a64 = ir.fresh("va64")
                let b64 = ir.fresh("vb64")
                let prod = ir.fresh("vumull")
                ir.emit("\(a32) = trunc <2 x i64> \(op.lhs) to <2 x i32>")
                ir.emit("\(b32) = trunc <2 x i64> \(rhs) to <2 x i32>")
                ir.emit("\(a64) = zext <2 x i32> \(a32) to <2 x i64>")
                ir.emit("\(b64) = zext <2 x i32> \(b32) to <2 x i64>")
                ir.emit("\(prod) = mul <2 x i64> \(a64), \(b64)")
                return prod
            case "blamka":
                guard op.lanes == 2, op.elem == .u64, let rhsExpr = args.first?.value else { return op.lhs }
                return emitSimdBlamka(lhs: op.lhs, rhsExpr: rhsExpr, simdTy: op.simdTy, into: &ir)
            case "min", "max", "eq_mask":
                guard let rhsExpr = args.first?.value else { return op.lhs }
                let rhs = emitExpr(rhsExpr, hint: op.simdTy, into: &ir)
                let pred =
                    method == "eq_mask"
                    ? "eq"
                    : (method == "min"
                        ? (op.elem.isSignedInt ? "slt" : "ult") : (op.elem.isSignedInt ? "sgt" : "ugt"))
                let cmp = ir.fresh("vcmp")
                ir.emit("\(cmp) = icmp \(pred) \(op.vTy) \(op.lhs), \(rhs)")
                let res = ir.fresh("vsel")
                if method == "eq_mask" {
                    ir.emit("\(res) = sext <\(op.lanes) x i1> \(cmp) to \(op.vTy)")
                } else {
                    ir.emit("\(res) = select <\(op.lanes) x i1> \(cmp), \(op.vTy) \(op.lhs), \(op.vTy) \(rhs)")
                }
                return res
            default:
                return nil
        }
    }

    private static func emitSimdBlamka(lhs: String, rhsExpr: Expr, simdTy: AlType, into ir: inout IRBuilder) -> String {
        let rhs = emitExpr(rhsExpr, hint: simdTy, into: &ir)
        let a32 = ir.fresh("ba32")
        let b32 = ir.fresh("bb32")
        let a64 = ir.fresh("ba64")
        let b64 = ir.fresh("bb64")
        let prod = ir.fresh("bprod")
        let dbl = ir.fresh("bdbl")
        let s1 = ir.fresh("bs1")
        let s2 = ir.fresh("bs2")
        ir.emit("\(a32) = trunc <2 x i64> \(lhs) to <2 x i32>")
        ir.emit("\(b32) = trunc <2 x i64> \(rhs) to <2 x i32>")
        ir.emit("\(a64) = zext <2 x i32> \(a32) to <2 x i64>")
        ir.emit("\(b64) = zext <2 x i32> \(b32) to <2 x i64>")
        ir.emit("\(prod) = mul <2 x i64> \(a64), \(b64)")
        ir.emit("\(dbl) = add <2 x i64> \(prod), \(prod)")
        ir.emit("\(s1) = add <2 x i64> \(lhs), \(rhs)")
        ir.emit("\(s2) = add <2 x i64> \(s1), \(dbl)")
        return s2
    }

    private static func emitSimdBinaryOp(
        _ op: SimdOperand,
        method: String,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String {
        guard let rhsExpr = args.first?.value else { return op.lhs }
        let rhs = emitExpr(rhsExpr, hint: op.simdTy, into: &ir)
        let res = ir.fresh("v\(method)")
        let isFloat = op.elem == .f32 || op.elem == .f64
        let llvmOp: String =
            switch method {
                case "add": isFloat ? "fadd" : "add"
                case "sub": isFloat ? "fsub" : "sub"
                case "mul": isFloat ? "fmul" : "mul"
                case "div": isFloat ? "fdiv" : (op.elem.isSignedInt ? "sdiv" : "udiv")
                default: method
            }
        ir.emit("\(res) = \(llvmOp) \(op.vTy) \(op.lhs), \(rhs)")
        return res
    }

    private static func emitSimdFma(_ op: SimdOperand, args: [CallArg], into ir: inout IRBuilder) -> String {
        guard args.count >= 2 else { return op.lhs }
        let bVal = emitExpr(args[0].value, hint: op.simdTy, into: &ir)
        let cVal = emitExpr(args[1].value, hint: op.simdTy, into: &ir)
        let fSuffix = op.elem == .f32 ? "f32" : (op.elem == .f64 ? "f64" : op.eTy)
        let intrName = "llvm.fma.v\(op.lanes)\(fSuffix)"
        ir.runtime.simdIntrinsics.insert("declare \(op.vTy) @\(intrName)(\(op.vTy), \(op.vTy), \(op.vTy))")
        let res = ir.fresh("vfma")
        ir.emit("\(res) = call \(op.vTy) @\(intrName)(\(op.vTy) \(op.lhs), \(op.vTy) \(bVal), \(op.vTy) \(cVal))")
        return res
    }

    private static func emitSimdBitAndShuffle(
        _ op: SimdOperand,
        method: String,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String? {
        switch method {
            case "shl", "shr":
                guard let amtExpr = args.first?.value else { return op.lhs }
                let amtVec = emitSimdSplat(expr: amtExpr, lanes: op.lanes, elem: op.elem, into: &ir)
                let inst = method == "shl" ? "shl" : (op.elem.isSignedInt ? "ashr" : "lshr")
                let res = ir.fresh("vsh")
                ir.emit("\(res) = \(inst) \(op.vTy) \(op.lhs), \(amtVec)")
                return res
            case "rotl", "rotr":
                guard let amtExpr = args.first?.value else { return op.lhs }
                let amtVec = emitSimdSplat(expr: amtExpr, lanes: op.lanes, elem: op.elem, into: &ir)
                let intr = (method == "rotl" ? "llvm.fshl.v" : "llvm.fshr.v") + "\(op.lanes)\(op.eTy)"
                ir.runtime.simdIntrinsics.insert("declare \(op.vTy) @\(intr)(\(op.vTy), \(op.vTy), \(op.vTy))")
                let res = ir.fresh("v\(method)")
                ir.emit(
                    "\(res) = call \(op.vTy) @\(intr)(\(op.vTy) \(op.lhs), \(op.vTy) \(op.lhs), \(op.vTy) \(amtVec))"
                )
                return res
            case "xar":
                guard args.count >= 2 else { return op.lhs }
                let rhs = emitExpr(args[0].value, hint: op.simdTy, into: &ir)
                if isArm64Platform(ir.platform), op.lanes == 2, op.elem == .u64, case .intLit(let imm) = args[1].value {
                    let imm6 = imm & 63
                    if imm6 == 0 {
                        let res = ir.fresh("vxar0")
                        ir.emit("\(res) = xor <2 x i64> \(op.lhs), \(rhs)")
                        return res
                    }
                    ir.runtime.simdIntrinsics.insert(
                        "declare <2 x i64> @llvm.aarch64.crypto.xar(<2 x i64>, <2 x i64>, i64 immarg)"
                    )
                    let res = ir.fresh("vxar")
                    ir.emit(
                        "\(res) = call <2 x i64> @llvm.aarch64.crypto.xar(<2 x i64> \(op.lhs), <2 x i64> \(rhs), i64 \(imm6))"
                    )
                    return res
                }
                let amtVec = emitSimdSplat(expr: args[1].value, lanes: op.lanes, elem: op.elem, into: &ir)
                let xored = ir.fresh("vxar_x")
                ir.emit("\(xored) = xor \(op.vTy) \(op.lhs), \(rhs)")
                let intr = "llvm.fshr.v\(op.lanes)\(op.eTy)"
                ir.runtime.simdIntrinsics.insert("declare \(op.vTy) @\(intr)(\(op.vTy), \(op.vTy), \(op.vTy))")
                let res = ir.fresh("vxar")
                ir.emit("\(res) = call \(op.vTy) @\(intr)(\(op.vTy) \(xored), \(op.vTy) \(xored), \(op.vTy) \(amtVec))")
                return res
            case "rotate_lanes", "tbl":
                return emitSimdLaneShuffleOrTbl(op, method: method, args: args, into: &ir)
            case "swap":
                guard op.lanes == 2 else { return op.lhs }
                let res = ir.fresh("vswap")
                ir.emit("\(res) = shufflevector \(op.vTy) \(op.lhs), \(op.vTy) poison, <2 x i32> <i32 1, i32 0>")
                return res
            case "zip_lo", "zip_hi":
                guard op.lanes == 2, let rhsExpr = args.first?.value else { return op.lhs }
                let rhs = emitExpr(rhsExpr, hint: op.simdTy, into: &ir)
                let mask = method == "zip_lo" ? "<i32 0, i32 2>" : "<i32 1, i32 3>"
                let res = ir.fresh("vzip")
                ir.emit("\(res) = shufflevector \(op.vTy) \(op.lhs), \(op.vTy) \(rhs), <2 x i32> \(mask)")
                return res
            case "blend_hl":
                guard op.lanes == 2, let rhsExpr = args.first?.value else { return op.lhs }
                let rhs = emitExpr(rhsExpr, hint: op.simdTy, into: &ir)
                let res = ir.fresh("vext")
                ir.emit("\(res) = shufflevector \(op.vTy) \(op.lhs), \(op.vTy) \(rhs), <2 x i32> <i32 1, i32 2>")
                return res
            default:
                return nil
        }
    }

    private static func emitSimdLaneShuffleOrTbl(
        _ op: SimdOperand,
        method: String,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String {
        if method == "rotate_lanes" {
            guard op.lanes == 4, let shiftExpr = args.first?.value else { return op.lhs }
            if case .intLit(let shift) = shiftExpr {
                let s = ((Int(shift) % 4) + 4) % 4
                if s == 0 { return op.lhs }
                let idxs = (0 ..< 4).map { "i32 \(($0 + s) % 4)" }.joined(separator: ", ")
                let res = ir.fresh("vrl")
                ir.emit("\(res) = shufflevector \(op.vTy) \(op.lhs), \(op.vTy) poison, <4 x i32> <\(idxs)>")
                return res
            }
            // Branchless dynamic lane rotation (`shift & 3`): 3 constant shuffles + 2-level select (CT-safe!).
            let rawS = emitExpr(shiftExpr, hint: .u32, into: &ir)
            let s32 = coerceValue(rawS, from: inferExprType(shiftExpr, ir: ir, hint: .u32), to: .u32, into: &ir)
            let bit0 = ir.fresh("vrl_b0")
            let bit1 = ir.fresh("vrl_b1")
            let c0 = ir.fresh("vrl_c0")
            let c1 = ir.fresh("vrl_c1")
            let r1 = ir.fresh("vrl_1")
            let r2 = ir.fresh("vrl_2")
            let r3 = ir.fresh("vrl_3")
            let lo = ir.fresh("vrl_lo")
            let hi = ir.fresh("vrl_hi")
            let out = ir.fresh("vrl_dyn")
            ir.emit("\(bit0) = and i32 \(s32), 1")
            ir.emit("\(c0) = icmp ne i32 \(bit0), 0")
            ir.emit("\(bit1) = and i32 \(s32), 2")
            ir.emit("\(c1) = icmp ne i32 \(bit1), 0")
            ir.emit(
                "\(r1) = shufflevector \(op.vTy) \(op.lhs), \(op.vTy) poison, <4 x i32> <i32 1, i32 2, i32 3, i32 0>"
            )
            ir.emit(
                "\(r2) = shufflevector \(op.vTy) \(op.lhs), \(op.vTy) poison, <4 x i32> <i32 2, i32 3, i32 0, i32 1>"
            )
            ir.emit(
                "\(r3) = shufflevector \(op.vTy) \(op.lhs), \(op.vTy) poison, <4 x i32> <i32 3, i32 0, i32 1, i32 2>"
            )
            ir.emit("\(lo) = select i1 \(c0), \(op.vTy) \(r1), \(op.vTy) \(op.lhs)")
            ir.emit("\(hi) = select i1 \(c0), \(op.vTy) \(r3), \(op.vTy) \(r2)")
            ir.emit("\(out) = select i1 \(c1), \(op.vTy) \(hi), \(op.vTy) \(lo)")
            return out
        }
        guard op.lanes == 16, op.elem == .u8, let idxExpr = args.first?.value else { return op.lhs }
        let idxVec = emitExpr(idxExpr, hint: op.simdTy, into: &ir)
        if ir.platform == .darwinArm64 || ir.platform == .iosArm64 || ir.platform == .iosArm64Simulator {
            ir.runtime.simdIntrinsics.insert(
                "declare <16 x i8> @llvm.aarch64.neon.tbl1.v16i8(<16 x i8>, <16 x i8>) nounwind readnone"
            )
            let res = ir.fresh("vtbl")
            ir.emit(
                "\(res) = call <16 x i8> @llvm.aarch64.neon.tbl1.v16i8(<16 x i8> \(op.lhs), <16 x i8> \(idxVec))"
            )
            return res
        }
        return emitPortableTbl16(table: op.lhs, indices: idxVec, into: &ir)
    }

    private static func emitSimdSplat(expr: Expr, lanes: Int, elem: AlType, into ir: inout IRBuilder) -> String {
        let eTy = llvmType(elem)
        if case .intLit(let lit) = expr {
            return splatLiteral("\(lit)", lanes: lanes, eTy: eTy)
        }
        let raw = emitExpr(expr, hint: elem, into: &ir)
        let val = coerceValue(raw, from: inferExprType(expr, ir: ir, hint: elem), to: elem, into: &ir)
        let vTy = simdIRType(lanes: lanes, elem: elem)
        let ins = ir.fresh("vs_i")
        let splat = ir.fresh("vs_v")
        let mask = "<" + Array(repeating: "i32 0", count: lanes).joined(separator: ", ") + ">"
        ir.emit("\(ins) = insertelement \(vTy) poison, \(eTy) \(val), i32 0")
        ir.emit("\(splat) = shufflevector \(vTy) \(ins), \(vTy) poison, <\(lanes) x i32> \(mask)")
        return splat
    }

    private static func splatLiteral(_ literal: String, lanes: Int, eTy: String) -> String {
        "<" + Array(repeating: "\(eTy) \(literal)", count: lanes).joined(separator: ", ") + ">"
    }
}
