internal import AlCheck
internal import AlParse

extension LLVMEmitter {
    static func emitExpr(_ expr: Expr, hint: AlType, into ir: inout IRBuilder) -> String {
        switch expr {
            case .intLit(let val): return "\(val)"
            case .boolLit(let b): return b ? "true" : "false"
            case .charLit(let ch): return "\(ch)"
            case .stringLit(let raw): return ir.stringPool.intern(raw)
            case .ident(let name): return emitIdent(name, into: &ir)
            case .member(let base, let name):
                if name == "len", case .ident(let sName) = base, let len = ir.locals[sName]?.lenName {
                    return len
                }
                if case .ident(let enumName) = base, ir.enumLayouts[enumName]?.case(name) != nil {
                    return emitEnumConstruct(enumName: enumName, caseName: name, payloadExpr: nil, into: &ir)
                }
                if case .ident(let baseName) = base {
                    return emitStructFieldLoad(baseName: baseName, fieldName: name, into: &ir)
                }
                return "0"
            case .index(let base, let idx):
                return emitIndex(base: base, idx: idx, into: &ir)
            case .unary(let op, let inner):
                return emitUnary(op, inner: inner, hint: hint, into: &ir)
            case .binary(let op, let lhs, let rhs):
                return emitBinary(op, lhs: lhs, rhs: rhs, hint: hint, into: &ir)
            case .cast(let inner, let targetTy):
                let dst = resolveTypeExpr(targetTy)
                let src = inferExprType(inner, ir: ir, hint: dst)
                let val = emitExpr(inner, hint: src, into: &ir)
                return coerceValue(val, from: src, to: dst, into: &ir)
            case .call(let callee, let genArgs, let args):
                return emitCall(callee: callee, genericArgs: genArgs, args: args, into: &ir)
            case .ifExpr(let cond, let thenB, let elseB):
                if let elseB,
                    !thenB.statements.isEmpty || !elseB.statements.isEmpty
                        || exprMayHaveEffect(thenB.trailingExpr) || exprMayHaveEffect(elseB.trailingExpr)
                {
                    return emitIfValue(cond: cond, thenB: thenB, elseB: elseB, targetType: hint, into: &ir)
                }
                let cVal = emitExpr(cond, hint: .bool, into: &ir)
                let tVal = thenB.trailingExpr.map { emitExpr($0, hint: hint, into: &ir) } ?? "0"
                let eVal = elseB?.trailingExpr.map { emitExpr($0, hint: hint, into: &ir) } ?? "0"
                let sel = ir.fresh("sel")
                ir.emit("\(sel) = select i1 \(cVal), \(llvmType(hint)) \(tVal), \(llvmType(hint)) \(eVal)")
                return sel
            case .switchExpr(let subject, let arms):
                return emitSwitch(subject: subject, arms: arms, hint: hint, into: &ir)
            case .block(let b):
                return emitBlock(b, targetType: hint, into: &ir)
            case .awaitExpr(let i):
                if case .ident(let name) = i, let handle = ir.asyncLetHandles[name] {
                    return emitAsyncLetJoin(handle: handle, into: &ir)
                }
                return emitExpr(i, hint: hint, into: &ir)
            case .moveExpr(let i), .mutExpr(let i), .tryPropagate(let i):
                return emitExpr(i, hint: hint, into: &ir)
            default:
                return "0"
        }
    }

    private static func emitIdent(_ name: String, into ir: inout IRBuilder) -> String {
        if let handle = ir.asyncLetHandles[name] {
            return emitAsyncLetJoin(handle: handle, into: &ir)
        }
        guard let slot = ir.locals[name] else { return "%\(name)" }
        if !slot.isPointer { return slot.irName }
        let loaded = ir.fresh(name)
        ir.emit(
            "\(loaded) = load \(llvmType(slot.type, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)), ptr \(slot.irName)"
        )
        return loaded
    }

    private static func emitIndex(base: Expr, idx: Expr, into ir: inout IRBuilder) -> String {
        guard case .ident(let sName) = base, let slot = ir.locals[sName],
            case .span(let elemTy) = slot.type.unwrappedSecret
        else { return "0" }
        let idxRaw = emitExpr(idx, hint: .usize, into: &ir)
        let idx64 = coerceValue(idxRaw, from: inferExprType(idx, ir: ir, hint: .usize), to: .usize, into: &ir)
        let elemStr = llvmType(elemTy)
        let gep = ir.fresh("gep")
        let loaded = ir.fresh("elem")
        ir.emit("\(gep) = getelementptr inbounds \(elemStr), ptr \(slot.irName), i64 \(idx64)")
        ir.emit("\(loaded) = load \(elemStr), ptr \(gep)")
        return loaded
    }

    private static func emitUnary(_ op: UnaryOp, inner: Expr, hint: AlType, into ir: inout IRBuilder) -> String {
        let ty = inferExprType(inner, ir: ir, hint: hint)
        let tyStr = llvmType(ty)
        let val = emitExpr(inner, hint: ty, into: &ir)
        let dst = ir.fresh("un")
        switch op {
            case .neg: ir.emit("\(dst) = sub \(tyStr) 0, \(val)")
            case .not: ir.emit("\(dst) = xor i1 \(val), true")
            case .bitNot: ir.emit("\(dst) = xor \(tyStr) \(val), -1")
        }
        return dst
    }

    private static func resolveCallTarget(callee: Expr, ir: IRBuilder) -> (key: String, selfArgIR: String?)? {
        if case .ident(let name) = callee {
            if let enc = ir.enclosingType, ir.fnSigs["\(enc).\(name)"] != nil {
                return ("\(enc).\(name)", nil)
            }
            return (name, nil)
        }
        if case .member(.genericType(let typeName, let gArgs), let methodName) = callee {
            if let spec = specializeTypeName(typeName, args: gArgs), ir.fnSigs["\(spec).\(methodName)"] != nil {
                return ("\(spec).\(methodName)", nil)
            }
            return ("\(typeName).\(methodName)", nil)
        }
        if case .member(.ident(let baseName), let methodName) = callee {
            if let slot = ir.locals[baseName], let owner = structTypeName(slot.type),
                ir.fnSigs["\(owner).\(methodName)"] != nil
            {
                return ("\(owner).\(methodName)", "ptr \(slot.irName)")
            }
            return ("\(baseName).\(methodName)", nil)
        }
        return nil
    }

    private static func emitCall(
        callee: Expr,
        genericArgs: [TypeExpr],
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String {
        if case .ident(let typeName) = callee {
            if let spec = specializeTypeName(typeName, args: genericArgs),
                isConcreteStruct(spec, layouts: ir.structLayouts)
            {
                return emitStructConstruct(typeName: spec, args: args, into: &ir)
            }
            if isConcreteStruct(typeName, layouts: ir.structLayouts) {
                return emitStructConstruct(typeName: typeName, args: args, into: &ir)
            }
        }
        if let simdStatic = tryEmitSimdStaticCall(callee: callee, args: args, into: &ir) {
            return simdStatic
        }
        if let simdInst = tryEmitSimdInstanceCall(callee: callee, args: args, into: &ir) {
            return simdInst
        }
        if let runtimeIntrinsic = tryEmitTypeRuntimeCall(callee: callee, args: args, into: &ir) {
            return runtimeIntrinsic
        }
        if case .member(.ident(let enumName), let caseName) = callee,
            ir.enumLayouts[enumName]?.case(caseName) != nil
        {
            return emitEnumConstruct(enumName: enumName, caseName: caseName, payloadExpr: args.first?.value, into: &ir)
        }
        if case .member(.ident(let baseName), let methodName) = callee,
            let intrinsic = tryEmitConcurrencyCall(baseName: baseName, methodName: methodName, args: args, into: &ir)
        {
            return intrinsic
        }
        guard let target = resolveCallTarget(callee: callee, ir: ir),
            let sig = ir.fnSigs[target.key]
        else { return "0" }
        let key = target.key
        let selfArgIR = target.selfArgIR
        let llvmSym = mangleSymbol(key)
        var argPieces: [String] = []
        var paramOffset = 0
        if let selfArgIR {
            argPieces.append(selfArgIR)
            paramOffset = 1
        }
        let isNative = ir.nativeFns.contains(key)
        for (idx, arg) in args.enumerated() {
            let pIdx = idx + paramOffset
            let pTy = pIdx < sig.params.count ? sig.params[pIdx] : .i64
            if case .span = pTy.unwrappedSecret, case .ident(let sName) = arg.value, let slot = ir.locals[sName] {
                argPieces.append("ptr \(slot.irName)")
                if !isNative { argPieces.append("i64 \(slot.lenName ?? "0")") }
            } else {
                let rawVal = emitExpr(arg.value, hint: pTy, into: &ir)
                let val = coerceValue(rawVal, from: inferExprType(arg.value, ir: ir, hint: pTy), to: pTy, into: &ir)
                argPieces.append("\(llvmType(pTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)) \(val)")
            }
        }
        let retStr = llvmType(sig.returnType, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let callSig = (isNative && key == "open") ? "i32 (ptr, i32, ...)" : retStr
        if sig.returnType == .void {
            ir.emit("call void @\(llvmSym)(\(argPieces.joined(separator: ", ")))")
            return "0"
        }
        let dst = ir.fresh("call")
        ir.emit("\(dst) = call \(callSig) @\(llvmSym)(\(argPieces.joined(separator: ", ")))")
        return dst
    }

    private static func emitBinary(
        _ op: BinaryOp,
        lhs: Expr,
        rhs: Expr,
        hint: AlType,
        into ir: inout IRBuilder
    ) -> String {
        // Pure scalar `&&` / `||`: emits `and i1` / `or i1` when RHS cannot produce poison
        // (enabling LLVM vector `and <N x i1>`), poison-safe `select` when RHS has checked math,
        // and short-circuit branching when RHS has calls/indexing/div.
        if op == .and || op == .or {
            if !exprMayHaveEffect(rhs) {
                let lVal = emitExpr(lhs, hint: .bool, into: &ir)
                let rVal = emitExpr(rhs, hint: .bool, into: &ir)
                let dst = ir.fresh("op")
                if !exprMayProducePoison(rhs) {
                    ir.emit("\(dst) = \(op == .and ? "and" : "or") i1 \(lVal), \(rVal)")
                } else if op == .and {
                    ir.emit("\(dst) = select i1 \(lVal), i1 \(rVal), i1 false")
                } else {
                    ir.emit("\(dst) = select i1 \(lVal), i1 true, i1 \(rVal)")
                }
                return dst
            }
            return emitShortCircuit(isAnd: op == .and, lhs: lhs, rhs: rhs, into: &ir)
        }

        let opTy = pickBinaryOperandType(lhs: lhs, rhs: rhs, ir: ir, hint: hint)
        let tyStr = llvmType(opTy)
        let signed = opTy.isSignedInt
        let lRaw = emitExpr(lhs, hint: opTy, into: &ir)
        let lVal = coerceValue(lRaw, from: inferExprType(lhs, ir: ir, hint: opTy), to: opTy, into: &ir)
        let rRaw = emitExpr(rhs, hint: opTy, into: &ir)
        let rVal = coerceValue(rRaw, from: inferExprType(rhs, ir: ir, hint: opTy), to: opTy, into: &ir)
        let dst = ir.fresh("op")
        let nwFlag = signed ? "nsw" : "nuw"

        switch op {
            case .add: ir.emit("\(dst) = add \(nwFlag) \(tyStr) \(lVal), \(rVal)")
            case .addWrap: ir.emit("\(dst) = add \(tyStr) \(lVal), \(rVal)")
            case .sub: ir.emit("\(dst) = sub \(nwFlag) \(tyStr) \(lVal), \(rVal)")
            case .subWrap: ir.emit("\(dst) = sub \(tyStr) \(lVal), \(rVal)")
            case .mul: ir.emit("\(dst) = mul \(nwFlag) \(tyStr) \(lVal), \(rVal)")
            case .mulWrap: ir.emit("\(dst) = mul \(tyStr) \(lVal), \(rVal)")
            case .div: ir.emit("\(dst) = \(signed ? "sdiv" : "udiv") \(tyStr) \(lVal), \(rVal)")
            case .mod: ir.emit("\(dst) = \(signed ? "srem" : "urem") \(tyStr) \(lVal), \(rVal)")
            case .shl: ir.emit("\(dst) = shl \(tyStr) \(lVal), \(rVal)")
            case .shr: ir.emit("\(dst) = \(signed ? "ashr" : "lshr") \(tyStr) \(lVal), \(rVal)")
            case .bitAnd: ir.emit("\(dst) = and \(tyStr) \(lVal), \(rVal)")
            case .bitOr: ir.emit("\(dst) = or \(tyStr) \(lVal), \(rVal)")
            case .bitXor: ir.emit("\(dst) = xor \(tyStr) \(lVal), \(rVal)")
            case .eq, .equiv: ir.emit("\(dst) = icmp eq \(tyStr) \(lVal), \(rVal)")
            case .ne: ir.emit("\(dst) = icmp ne \(tyStr) \(lVal), \(rVal)")
            case .lt: ir.emit("\(dst) = icmp \(signed ? "slt" : "ult") \(tyStr) \(lVal), \(rVal)")
            case .le: ir.emit("\(dst) = icmp \(signed ? "sle" : "ule") \(tyStr) \(lVal), \(rVal)")
            case .gt: ir.emit("\(dst) = icmp \(signed ? "sgt" : "ugt") \(tyStr) \(lVal), \(rVal)")
            case .ge: ir.emit("\(dst) = icmp \(signed ? "sge" : "uge") \(tyStr) \(lVal), \(rVal)")
            default: ir.emit("\(dst) = add \(tyStr) \(lVal), \(rVal)")
        }
        return dst
    }

    private static func emitShortCircuit(isAnd: Bool, lhs: Expr, rhs: Expr, into ir: inout IRBuilder) -> String {
        let slot = ir.fresh("sc_slot")
        ir.emit("\(slot) = alloca i1")
        let lVal = emitExpr(lhs, hint: .bool, into: &ir)
        ir.emit("store i1 \(lVal), ptr \(slot)")
        let rhsLbl = ir.freshLabel("sc_rhs")
        let endLbl = ir.freshLabel("sc_end")
        if isAnd {
            ir.emitTerminator("br i1 \(lVal), label %\(rhsLbl), label %\(endLbl)")
        } else {
            ir.emitTerminator("br i1 \(lVal), label %\(endLbl), label %\(rhsLbl)")
        }
        ir.label(rhsLbl)
        let rVal = emitExpr(rhs, hint: .bool, into: &ir)
        ir.emit("store i1 \(rVal), ptr \(slot)")
        ir.emitTerminator("br label %\(endLbl)")
        ir.label(endLbl)
        let res = ir.fresh("sc")
        ir.emit("\(res) = load i1, ptr \(slot)")
        return res
    }

    private static func pickBinaryOperandType(lhs: Expr, rhs: Expr, ir: IRBuilder, hint: AlType) -> AlType {
        if case .intLit = lhs { return inferExprType(rhs, ir: ir, hint: hint) }
        return inferExprType(lhs, ir: ir, hint: hint)
    }

    static func inferExprType(_ expr: Expr, ir: IRBuilder, hint: AlType) -> AlType {
        switch expr {
            case .ident(let name): return ir.locals[name]?.type ?? hint
            case .member(let base, let name):
                if name == "len", case .ident(let sName) = base, ir.locals[sName]?.lenName != nil { return .usize }
                if case .ident(let enumName) = base, ir.enumLayouts[enumName]?.case(name) != nil {
                    return .enumType(enumName)
                }
                if case .ident(let baseName) = base, let slot = ir.locals[baseName],
                    let owner = structTypeName(slot.type), let field = ir.structLayouts[owner]?.field(name)
                {
                    return field.type
                }
                return hint
            case .index(let base, _):
                if case .ident(let sName) = base, case .span(let elem) = ir.locals[sName]?.type.unwrappedSecret {
                    return elem
                }
                return .u8
            case .cast(_, let ty): return resolveTypeExpr(ty)
            case .call(let callee, let gArgs, _):
                return inferCallType(callee: callee, genericArgs: gArgs, ir: ir, hint: hint)
            case .boolLit: return .bool
            case .intLit: return hint == .bool ? .i64 : hint
            case .charLit: return .u8
            case .binary(let op, let lhs, let rhs):
                switch op {
                    case .eq, .ne, .lt, .le, .gt, .ge, .and, .or, .imply, .equiv: return .bool
                    default: return pickBinaryOperandType(lhs: lhs, rhs: rhs, ir: ir, hint: hint)
                }
            case .unary(.not, _): return .bool
            default: return hint
        }
    }

    private static func exprMayProducePoison(_ expr: Expr) -> Bool {
        switch expr {
            case .binary(let op, let lhs, let rhs):
                switch op {
                    case .add, .sub, .mul, .div, .mod, .shl, .shr: return true
                    default: return exprMayProducePoison(lhs) || exprMayProducePoison(rhs)
                }
            case .unary(_, let i), .cast(let i, _):
                return exprMayProducePoison(i)
            default:
                return false
        }
    }

    private static func exprMayHaveEffect(_ expr: Expr?) -> Bool {
        guard let expr else { return false }
        switch expr {
            case .call, .index, .awaitExpr, .tryPropagate, .switchExpr, .block:
                return true
            case .binary(let op, let lhs, let rhs):
                if op == .div || op == .mod { return true }
                return exprMayHaveEffect(lhs) || exprMayHaveEffect(rhs)
            case .unary(_, let i), .cast(let i, _), .moveExpr(let i), .mutExpr(let i):
                return exprMayHaveEffect(i)
            case .ifExpr(let c, let t, let e):
                return exprMayHaveEffect(c) || !t.statements.isEmpty || exprMayHaveEffect(t.trailingExpr)
                    || (e.map { !$0.statements.isEmpty || exprMayHaveEffect($0.trailingExpr) } ?? false)
            default:
                return false
        }
    }

    private static func inferCallType(callee: Expr, genericArgs: [TypeExpr], ir: IRBuilder, hint: AlType) -> AlType {
        switch callee {
            case .ident(let fnName):
                if let spec = specializeTypeName(fnName, args: genericArgs), ir.structLayouts[spec] != nil {
                    return .structType(spec)
                }
                if ir.structLayouts[fnName] != nil { return .structType(fnName) }
                if let enc = ir.enclosingType, let sig = ir.fnSigs["\(enc).\(fnName)"] { return sig.returnType }
                return ir.fnSigs[fnName]?.returnType ?? hint
            case .member(.genericType(let typeName, let gArgs), let methodName):
                if let spec = simdVectorSpec(for: typeName, genericArgs: gArgs) {
                    return .simd(lanes: spec.lanes, elem: spec.elem)
                }
                if let spec = specializeTypeName(typeName, args: gArgs), let sig = ir.fnSigs["\(spec).\(methodName)"] {
                    return sig.returnType
                }
                return ir.fnSigs["\(typeName).\(methodName)"]?.returnType ?? hint
            case .member(let baseExpr, let methodName):
                let baseTy = inferExprType(baseExpr, ir: ir, hint: .void)
                if case .simd(let lanes, let elem) = baseTy.unwrappedSecret {
                    switch methodName {
                        case "store": return .void
                        case "lane", "reduce_add", "reduce_or", "reduce_xor": return elem
                        case "any_nonzero", "all_zero": return .bool
                        default: return .simd(lanes: lanes, elem: elem)
                    }
                }
                if case .ident(let baseName) = baseExpr {
                    if baseName == "ConstantTime" {
                        switch methodName {
                            case "begin_timing_safe": return .u64
                            case "is_dit_enabled": return .bool
                            case "wipe", "end_timing_safe": return .void
                            case "barrier": return hint
                            default: break
                        }
                    }
                    if baseName == "ObjC" {
                        switch methodName {
                            case "load_u32": return .u32
                            case "void0", "void1", "void3", "set_bytes_u32", "dispatch_1d", "dispatch_2d", "store_u32":
                                return .void
                            default: return .u64
                        }
                    }
                    if baseName == "Semaphore", methodName == "create" { return .structType("Semaphore") }
                    if ir.enumLayouts[baseName]?.case(methodName) != nil { return .enumType(baseName) }
                    if let slot = ir.locals[baseName], let owner = structTypeName(slot.type) {
                        if let intrinsicTy = inferConcurrencyMethodType(owner: owner, methodName: methodName, ir: ir) {
                            return intrinsicTy
                        }
                        if let sig = ir.fnSigs["\(owner).\(methodName)"] { return sig.returnType }
                    }
                    return ir.fnSigs["\(baseName).\(methodName)"]?.returnType ?? hint
                }
                return hint
            default:
                return hint
        }
    }

    private static func inferConcurrencyMethodType(owner: String, methodName: String, ir: IRBuilder) -> AlType? {
        if owner == "Semaphore" {
            if methodName == "try_wait" { return .bool }
            if methodName == "destroy" { return .void }
            return .i64
        }
        if owner.hasPrefix("Atomic__") {
            if methodName == "compare_exchange" { return .bool }
            if methodName == "store" { return .void }
            return ir.structLayouts[owner]?.field("value")?.type
        }
        if owner.hasPrefix("Mutex__"), methodName == "with_lock" {
            return ir.structLayouts[owner]?.field("value")?.type
        }
        return nil
    }
}
