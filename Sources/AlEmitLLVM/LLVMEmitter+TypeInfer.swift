internal import AlCheck
internal import AlParse

/// Expression type inference, poison/effect purity analysis, and call return-type inference for LLVM IR.
extension LLVMEmitter {
    /// Operand type of a binary operator. A literal-only operand takes the other side's type; when both sides are
    /// literal-only, a comparison is evaluated as `i64` (the verifier uses the same rule) and arithmetic takes the
    /// context's integer type, else `i64`. When one non-literal side can losslessly widen to the other (e.g. `u8 +% u64`),
    /// both operands promote to the wider type so zero truncation occurs!
    static func pickBinaryOperandType(
        _ op: BinaryOp? = nil,
        lhs: Expr,
        rhs: Expr,
        ir: IRBuilder,
        hint: AlType
    ) -> AlType {
        if isLiteralOnly(lhs), isLiteralOnly(rhs) {
            if let op, comparisonOps.contains(op) { return .i64 }
            return hint.portableBitWidth != nil ? hint : .i64
        }
        if isLiteralOnly(lhs) { return inferExprType(rhs, ir: ir, hint: hint) }
        let lt = inferExprType(lhs, ir: ir, hint: hint)
        if isLiteralOnly(rhs) { return lt }
        let rt = inferExprType(rhs, ir: ir, hint: hint)
        if lt.canLosslesslyWiden(to: rt) { return rt }
        return lt
    }

    static let comparisonOps: Set<BinaryOp> = [.eq, .ne, .lt, .le, .gt, .ge, .equiv]

    /// The type a literal-only cast operand is evaluated at: 128 bits for 128-bit targets, else 64 bits.
    static func literalCastSource(_ target: AlType) -> AlType {
        let u = target.unwrappedSecret
        if u == .u128 || u == .i128 { return u }
        return u.isSignedInt ? .i64 : .u64
    }

    /// Integer literals (possibly negated, combined, chosen between, or the result of a block or switch whose
    /// results are all literal-only) have no type of their own; they take it from context.
    static func isLiteralOnly(_ expr: Expr) -> Bool {
        switch expr {
            case .intLit, .bigIntLit: return true
            case .unary(.neg, let inner), .unary(.bitNot, let inner): return isLiteralOnly(inner)
            case .binary(let op, let l, let r):
                return ![.eq, .ne, .lt, .le, .gt, .ge, .and, .or].contains(op) && isLiteralOnly(l) && isLiteralOnly(r)
            case .ifExpr(_, let t, let e?):
                return isLiteralOnlyBlock(t) && isLiteralOnlyBlock(e)
            case .block(let b):
                return isLiteralOnlyBlock(b)
            case .switchExpr(_, let arms):
                return !arms.isEmpty && arms.allSatisfy { isLiteralOnlyBlock($0.body) }
            default: return false
        }
    }

    private static func isLiteralOnlyBlock(_ b: BlockExpr) -> Bool {
        b.statements.isEmpty && (b.trailingExpr.map(isLiteralOnly) ?? false)
    }

    /// Type of a value-producing `if` / `switch` / block: widened join across non-literal branch results.
    private static func inferBranchType(_ results: [Expr?], ir: IRBuilder, hint: AlType) -> AlType {
        var merged: AlType?
        for case let result? in results where !isLiteralOnly(result) {
            let next = inferExprType(result, ir: ir, hint: hint)
            if let cur = merged {
                if cur.canLosslesslyWiden(to: next) { merged = next }
            } else {
                merged = next
            }
        }
        return merged ?? hint
    }

    private static func inferIdentOrMemberType(ident name: String, ir: IRBuilder, hint: AlType) -> AlType {
        if let ty = ir.locals[name]?.type { return ty }
        if let sig = ir.enclosingType.flatMap({ ir.fnSigs["\($0).__const_\(name)"] })
            ?? ir.fnSigs["__const_\(name)"]
        {
            return sig.returnType
        }
        return hint
    }

    private static func inferMemberExprType(base: Expr, name: String, ir: IRBuilder, hint: AlType) -> AlType {
        if name == "count", case .ident(let sName) = base, ir.locals[sName]?.lenName != nil { return .usize }
        if name == "ptr", case .ident(let sName) = base, ir.locals[sName]?.lenName != nil {
            return .structType("Str")
        }
        if case .ident(let enumName) = base, ir.locals[enumName] == nil, ir.enumLayouts[enumName]?.case(name) != nil {
            return .enumType(enumName)
        }
        if case .ident(let owner) = base, ir.locals[owner] == nil, let sig = ir.fnSigs["\(owner).__const_\(name)"] {
            return sig.returnType
        }
        if case .ident(let owner) = base, ir.locals[owner] == nil,
            let getter = ir.fnSigs["\(owner).__get_\(name)"], getter.params.isEmpty
        {
            return getter.returnType
        }
        let baseTy = inferExprType(base, ir: ir, hint: .void)
        if name == "count", case .span = baseTy.unwrappedSecret { return .usize }
        if name == "ptr", case .span = baseTy.unwrappedSecret { return .structType("Str") }
        if name == "utf8" { return .span(.u8) }
        if let owner = receiverTypeName(baseTy) {
            if let field = ir.structLayouts[owner]?.field(name) { return field.type }
            if let getter = ir.fnSigs["\(owner).__get_\(name)"] { return getter.returnType }
        }
        return hint
    }

    static func inferExprType(_ expr: Expr, ir: IRBuilder, hint: AlType) -> AlType {
        switch expr {
            case .ident(let name): return inferIdentOrMemberType(ident: name, ir: ir, hint: hint)
            case .member(let base, let name):
                return inferMemberExprType(base: base, name: name, ir: ir, hint: hint)
            case .index(let base, _):
                if case .span(let elem) = inferExprType(base, ir: ir, hint: .span(.u8)).unwrappedSecret {
                    return elem
                }
                return .u8
            case .slice(let base, _, _, _):
                let bt = inferExprType(base, ir: ir, hint: .span(.u8))
                if case .span(let elem) = bt.unwrappedSecret { return .span(elem) }
                return .span(.u8)
            case .range:
                return .usize
            case .arrayLit(let elems):
                if let first = elems.first { return .span(inferExprType(first, ir: ir, hint: .u64)) }
                return .span(.u64)
            case .dictLit:
                return .structType("Dictionary__u64__u64")
            case .tupleLit:
                return .void
            case .spread(let inner):
                return inferExprType(inner, ir: ir, hint: hint)
            case .cast(_, let ty): return resolveTypeExpr(ty)
            case .call(let callee, let gArgs, let args):
                if case .ident(let n) = callee,
                    n == "expect" || n == "require" || n == "expectTrap",
                    ir.fnSigs[n] == nil
                {
                    return .void
                }
                if case .ident("__al_test_fail_uncaught") = callee { return .bool }
                if case .member(.ident("reflect"), let rfn) = callee,
                    rfn == "declassify" || rfn == "endorse", let first = args.first
                {
                    return inferExprType(first.value, ir: ir, hint: hint).unwrappedSecret
                }
                return inferCallType(callee: callee, genericArgs: gArgs, ir: ir, hint: hint)
            case .tryExpr(let i):
                return inferExprType(i, ir: ir, hint: hint)
            case .doCatch(let body, _, let catchBody):
                return body.trailingExpr.map { inferExprType($0, ir: ir, hint: hint) }
                    ?? catchBody.trailingExpr.map { inferExprType($0, ir: ir, hint: hint) } ?? hint
            case .floatLit:
                return hint == .f32 ? .f32 : .f64
            case .boolLit: return .bool
            case .intLit, .bigIntLit: return hint == .bool ? .i64 : hint
            case .charLit: return .u8
            case .stringLit: return .structType("Str")
            case .binary(let op, let lhs, let rhs):
                switch op {
                    case .eq, .ne, .lt, .le, .gt, .ge, .and, .or, .imply, .equiv: return .bool
                    default: return pickBinaryOperandType(lhs: lhs, rhs: rhs, ir: ir, hint: hint)
                }
            case .tryPropagate(let inner):
                let srcTy = inferExprType(inner, ir: ir, hint: hint)
                if case .enumType(let enumName) = srcTy.unwrappedSecret,
                    let layout = ir.enumLayouts[enumName],
                    let okCase = layout.case("ok") ?? layout.case("some"),
                    let payloadTy = okCase.payloadType
                {
                    return payloadTy
                }
                return hint
            case .unary(.not, _): return .bool
            case .unary(_, let inner), .awaitExpr(let inner), .moveExpr(let inner), .mutExpr(let inner):
                return inferExprType(inner, ir: ir, hint: hint)
            case .ifExpr(_, let thenB, let elseB):
                return inferBranchType([thenB.trailingExpr, elseB?.trailingExpr], ir: ir, hint: hint)
            case .switchExpr(let subject, let arms):
                return inferSwitchBranchType(subject: subject, arms: arms, ir: ir, hint: hint)
            case .block(let b):
                return inferBranchType([b.trailingExpr], ir: ir, hint: hint)
            default: return hint
        }
    }

    private static func inferSwitchBranchType(
        subject: Expr,
        arms: [SwitchArm],
        ir: IRBuilder,
        hint: AlType
    ) -> AlType {
        let subTy = inferExprType(subject, ir: ir, hint: .i32)
        let enumLayout: EnumLayout? =
            if case .enumType(let enumName) = subTy.unwrappedSecret {
                ir.enumLayouts[enumName]
            } else {
                nil
            }
        var concrete: [AlType] = []
        for arm in arms {
            guard let trail = arm.body.trailingExpr, !isLiteralOnly(trail) else { continue }
            var armIR = ir
            if let layout = enumLayout,
                case .enumCase(let cName, let bindings)? = arm.patterns.first,
                let bindName = bindings.first,
                let payloadTy = layout.case(cName)?.payloadType
            {
                armIR.locals[bindName] = LocalSlot(
                    irName: "%\(bindName)",
                    type: payloadTy,
                    isPointer: false,
                    lenName: nil
                )
            }
            let ty = inferExprType(trail, ir: armIR, hint: hint)
            if ty != .void { concrete.append(ty) }
        }
        guard var joined = concrete.first else { return hint }
        for ty in concrete.dropFirst() where joined.canLosslesslyWiden(to: ty) {
            joined = ty
        }
        return joined
    }

    static func exprMayProducePoison(_ expr: Expr) -> Bool {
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

    static func exprMayHaveEffect(_ expr: Expr?) -> Bool {
        guard let expr else { return false }
        switch expr {
            case .call, .index, .awaitExpr, .tryExpr, .doCatch, .tryPropagate, .switchExpr, .block:
                return true
            case .binary(let op, let lhs, let rhs):
                if op == .div || op == .mod || op == .add || op == .sub || op == .mul { return true }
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
                if !genericArgs.isEmpty, let spec = specializeTypeName(fnName, args: genericArgs) {
                    if ir.structLayouts[spec] != nil { return .structType(spec) }
                    if let sig = ir.fnSigs[spec] { return sig.returnType }
                }
                if let localTy = ir.locals[fnName]?.type, case .fnType(_, let retTy) = localTy.unwrappedSecret {
                    return retTy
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
                return inferMemberCallType(
                    baseExpr: baseExpr,
                    methodName: methodName,
                    genericArgs: genericArgs,
                    ir: ir,
                    hint: hint
                )
            default:
                return hint
        }
    }

    private static func inferMemberCallType(
        baseExpr: Expr,
        methodName: String,
        genericArgs: [TypeExpr],
        ir: IRBuilder,
        hint: AlType
    ) -> AlType {
        let baseTy = inferExprType(baseExpr, ir: ir, hint: .void)
        if case .simd(let lanes, let elem) = baseTy.unwrappedSecret {
            switch methodName {
                case "store": return .void
                case "lane", "reduce_add", "reduce_or", "reduce_xor": return elem
                case "any_nonzero", "all_zero": return .bool
                case "movemask": return .u32
                default: return .simd(lanes: lanes, elem: elem)
            }
        }
        if case .ident(let baseName) = baseExpr {
            if let builtinTy = inferBuiltinCallType(
                baseName: baseName,
                methodName: methodName,
                genericArgs: genericArgs,
                hint: hint
            ) {
                return builtinTy
            }
            if ir.enumLayouts[baseName]?.case(methodName) != nil { return .enumType(baseName) }
            if let slot = ir.locals[baseName], let owner = receiverTypeName(slot.type) {
                if let intrinsicTy = inferConcurrencyMethodType(owner: owner, methodName: methodName, ir: ir) {
                    return intrinsicTy
                }
                if let sig = ir.fnSigs["\(owner).\(methodName)"] { return sig.returnType }
            }
            return ir.fnSigs["\(baseName).\(methodName)"]?.returnType ?? hint
        }
        if let owner = receiverTypeName(baseTy), let sig = ir.fnSigs["\(owner).\(methodName)"] {
            return sig.returnType
        }
        return hint
    }

    private static func inferBuiltinCallType(
        baseName: String,
        methodName: String,
        genericArgs: [TypeExpr],
        hint: AlType
    ) -> AlType? {
        switch baseName {
            case "Bits", "Math":
                return Checker.checkBitsOrMathIntrinsic(base: baseName, method: methodName)
            case "ConstantTime":
                switch methodName {
                    case "begin_timing_safe", "select_u64": return .u64
                    case "select_u32": return .u32
                    case "is_dit_enabled": return .bool
                    case "wipe", "end_timing_safe": return .void
                    case "barrier": return hint
                    default: return nil
                }
            case "UnsafeRawBuffer":
                switch methodName {
                    case "load": return genericArgs.first.map(resolveTypeExpr) ?? .u64
                    case "load_u8", "str_byte": return .u8
                    case "load_simd16": return .simd(lanes: 16, elem: .u8)
                    case "argvAt", "u64ToPointer": return .structType("Str")
                    case "makeSpan": return .span(.u8)
                    case "makeSpanU32": return .span(.u32)
                    case "makeSpanU64": return .span(.u64)
                    case "free", "store", "store_u8", "store_u64", "trap": return .void
                    default: return .u64
                }
            case "ObjC":
                switch methodName {
                    case "load_u32": return .u32
                    case "load_f32": return .f32
                    case "msg_f64_0": return .f64
                    case "void0", "void1", "void2", "void3", "void_f64_1", "void_f64_2", "void_f64_4",
                        "msg_point0", "msg_rect0", "autorelease_pop",
                        "set_bytes_u32", "dispatch_1d", "dispatch_2d", "store_u32", "store_f32":
                        return .void
                    default: return .u64
                }
            case "Semaphore" where methodName == "create":
                return .structType("Semaphore")
            default:
                return nil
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
            if methodName == "store" || methodName == "store_seq_cst" || methodName == "fence_seq_cst" { return .void }
            return ir.structLayouts[owner]?.field("value")?.type
        }
        if owner.hasPrefix("Mutex__"), methodName == "with_lock" || methodName == "withLock" {
            return ir.structLayouts[owner]?.field("value")?.type
        }
        return nil
    }
}
