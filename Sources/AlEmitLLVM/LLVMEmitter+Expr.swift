internal import AlCheck
internal import AlParse

extension LLVMEmitter {
    static func emitExpr(_ expr: Expr, hint: AlType, into ir: inout IRBuilder) -> String {
        switch expr {
            case .intLit(let val):
                if hint == .f32 || hint == .f64 { return llvmFloatLiteral(Double(val), isF32: hint == .f32) }
                return "\(val)"
            case .bigIntLit(let value):
                // LLVM reads a decimal integer constant at the operand's width; the checker guarantees it fits.
                return value.description
            case .floatLit(let val): return llvmFloatLiteral(val, isF32: hint == .f32)
            case .boolLit(let b): return b ? "true" : "false"
            case .charLit(let ch): return "\(ch)"
            case .stringLit(let raw): return ir.stringPool.intern(raw)
            case .ident(let name):
                if case .fnType = hint.unwrappedSecret, ir.locals[name] == nil, ir.fnSigs[name] != nil {
                    return emitNamedFnClosureAdapter(fnName: name, expectedFnType: hint, into: &ir)
                }
                return emitIdent(name, into: &ir)
            case .member(let base, let name):
                return emitMemberExpr(base: base, name: name, into: &ir)
            case .index(let base, let idx):
                return emitIndex(base: base, idx: idx, into: &ir)
            case .slice:
                return emitSpanPair(expr, into: &ir)?.ptr ?? "null"
            case .range(let lo, let hi, let inc):
                return emitRangeLen(lo: lo, hi: hi, inclusive: inc, into: &ir)
            case .arrayLit, .dictLit, .spread: return "0"
            case .unary(let op, let inner):
                return emitUnary(op, inner: inner, hint: hint, into: &ir)
            case .binary(let op, let lhs, let rhs):
                return emitBinary(op, lhs: lhs, rhs: rhs, hint: hint, into: &ir)
            case .cast(let inner, let targetTy):
                let dst = resolveTypeExpr(targetTy)
                // A literal-only operand is computed at 64 bits, then converted: `(0x7FFFFFFF >> 7) as u8` is 255,
                // and `0 << 43` must not become an `i8` shift past the width.
                let src = isLiteralOnly(inner) ? Self.literalCastSource(dst) : inferExprType(inner, ir: ir, hint: dst)
                let val = emitExpr(inner, hint: src, into: &ir)
                return coerceValue(val, from: src, to: dst, into: &ir)
            case .call(let callee, let genArgs, let args):
                return emitCall(callee: callee, genericArgs: genArgs, args: args, into: &ir)
            case .ifExpr(let cond, let thenB, let elseB):
                // Branch whenever an arm has statements or effects, or could trap under runtime checks: a `select`
                // evaluates both arms, so `b < 32 ? a << b : 0` would trap on the arm it does not take.
                if let elseB,
                    !thenB.statements.isEmpty || !elseB.statements.isEmpty
                        || exprMayHaveEffect(thenB.trailingExpr) || exprMayHaveEffect(elseB.trailingExpr)
                        || (ir.emitRuntimeChecks
                            && (thenB.trailingExpr.map(mayTrapWhenChecked) == true
                                || elseB.trailingExpr.map(mayTrapWhenChecked) == true))
                {
                    return emitIfValue(cond: cond, thenB: thenB, elseB: elseB, targetType: hint, into: &ir)
                }
                let cVal = emitExpr(cond, hint: .bool, into: &ir)
                let tVal = thenB.trailingExpr.map { emitCoercedSwitchArmExpr($0, hint: hint, into: &ir) } ?? "0"
                let eVal = elseB?.trailingExpr.map { emitCoercedSwitchArmExpr($0, hint: hint, into: &ir) } ?? "0"
                let sel = ir.fresh("sel")
                let tyIR = llvmType(hint, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
                ir.emit("\(sel) = select i1 \(cVal), \(tyIR) \(tVal), \(tyIR) \(eVal)")
                return sel
            case .switchExpr(let subject, let arms):
                return emitSwitch(subject: subject, arms: arms, hint: hint, into: &ir)
            case .closure(let params, let body):
                return emitClosureThunk(params: params, body: body, expectedFnType: hint, into: &ir)
            case .block(let b):
                if case .fnType = hint.unwrappedSecret {
                    return emitClosureThunk(params: [], body: b, expectedFnType: hint, into: &ir)
                }
                return emitBlock(b, targetType: hint, into: &ir)
            case .awaitExpr(let i):
                return emitAwaitSuspended(i, hint: hint, into: &ir)
            case .tryExpr(let i):
                return emitExpr(i, hint: hint, into: &ir)
            case .doCatch(let body, let binding, let catchBody):
                return emitDoCatch(body: body, errorBinding: binding, catchBody: catchBody, hint: hint, into: &ir)
            case .tryPropagate(let i):
                return emitTryPropagate(inner: i, hint: hint, into: &ir)
            case .moveExpr(let i), .mutExpr(let i):
                return emitExpr(i, hint: hint, into: &ir)
            default:
                return "0"
        }
    }

    private static func emitMemberExpr(base: Expr, name: String, into ir: inout IRBuilder) -> String {
        if name == "count" || name == "ptr", let pair = emitSpanPair(base, into: &ir) {
            return name == "count" ? pair.len : pair.ptr
        }
        if case .ident(let enumName) = base, ir.locals[enumName] == nil, ir.enumLayouts[enumName]?.case(name) != nil {
            return emitEnumConstruct(enumName: enumName, caseName: name, payloadExpr: nil, into: &ir)
        }
        if case .ident(let owner) = base, ir.locals[owner] == nil,
            let sig = ir.fnSigs["\(owner).__const_\(name)"]
        {
            return emitConstantUse(key: "\(owner).__const_\(name)", name: name, sig: sig, into: &ir)
        }
        return emitMemberAccess(base: base, name: name, into: &ir)
    }

    private static func emitIdent(_ name: String, into ir: inout IRBuilder) -> String {
        if let handle = ir.asyncLetHandles[name] {
            return emitAsyncLetJoin(handle: handle, into: &ir)
        }
        guard let slot = ir.locals[name] else {
            let constKey: String? =
                if let enc = ir.enclosingType, ir.fnSigs["\(enc).__const_\(name)"] != nil {
                    "\(enc).__const_\(name)"
                } else if ir.fnSigs["__const_\(name)"] != nil {
                    "__const_\(name)"
                } else {
                    nil
                }
            if let constKey, let sig = ir.fnSigs[constKey] {
                return emitConstantUse(key: constKey, name: name, sig: sig, into: &ir)
            }
            if ir.fnSigs[name] != nil { return "@\(name)" }
            return "%\(name)"
        }
        if !slot.isPointer { return slot.irName }
        if case .span = slot.type.unwrappedSecret {
            return loadSpanSlotPair(slot, into: &ir).ptr
        }
        let loaded = ir.fresh(name)
        ir.emit(
            "\(loaded) = load \(llvmType(slot.type, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)), ptr \(slot.irName)"
        )
        return loaded
    }

    /// Evaluates a `Span<T>` identifier or zero-copy slice (`buf[lo..hi]`, `buf[lo..=hi]`, `buf[..hi]`,
    /// `buf[lo..]`, `buf[..]`, including nested slices) into its `(ptr, len, elemTy)` LLVM IR values.
    private static func emitRangeLen(lo: Expr, hi: Expr, inclusive: Bool, into ir: inout IRBuilder) -> String {
        let loVal = coerceValue(
            emitExpr(lo, hint: .usize, into: &ir),
            from: inferExprType(lo, ir: ir, hint: .usize),
            to: .usize,
            into: &ir
        )
        let hiVal = coerceValue(
            emitExpr(hi, hint: .usize, into: &ir),
            from: inferExprType(hi, ir: ir, hint: .usize),
            to: .usize,
            into: &ir
        )
        let effHi: String
        if inclusive {
            let h = ir.fresh("rng_hi")
            ir.emit("\(h) = add i64 \(hiVal), 1")
            effHi = h
        } else {
            effHi = hiVal
        }
        let len = ir.fresh("rng_len")
        ir.emit("\(len) = sub i64 \(effHi), \(loVal)")
        return len
    }

    private static func isCompileTimeConstIndex(_ expr: Expr) -> Bool {
        switch expr {
            case .intLit, .bigIntLit: return true
            case .cast(let inner, _): return isCompileTimeConstIndex(inner)
            case .binary(_, let lhs, let rhs): return isCompileTimeConstIndex(lhs) && isCompileTimeConstIndex(rhs)
            default: return false
        }
    }

    private static func emitIndex(base: Expr, idx: Expr, into ir: inout IRBuilder) -> String {
        guard let (basePtr, baseLen, elemTy) = emitSpanPair(base, into: &ir) else { return "0" }
        let idxRaw = emitExpr(idx, hint: .usize, into: &ir)
        var idx64 = coerceValue(idxRaw, from: inferExprType(idx, ir: ir, hint: .usize), to: .usize, into: &ir)
        if ir.emitRuntimeChecks {
            let inBounds = ir.fresh("oob_ok")
            ir.emit("\(inBounds) = icmp ult i64 \(idx64), \(baseLen)")
            emitTrapGuard(cond: inBounds, into: &ir)
        }
        if !ir.isConstantTime {
            // Standard (non-CT) path below.
        } else if !isCompileTimeConstIndex(idx) {
            // Blade/VellSSLH (Track 3 C3): speculative-load hardening inside `effects constant_time` functions.
            // Constant-offset loads (`r[0]`, `h[4]`) do not depend on speculative index values; dynamic indices
            // are masked to `[0, len)` and serialized (`csdb` without `"~{memory}"` clobber so LLVM promotes registers).
            let inRange = ir.fresh("slh_in")
            let maskedIdx = ir.fresh("slh_idx")
            ir.emit("\(inRange) = icmp ult i64 \(idx64), \(baseLen)")
            ir.emit("\(maskedIdx) = select i1 \(inRange), i64 \(idx64), i64 0")
            if ir.platform == .linuxX86_64 {
                ir.emit("call void asm sideeffect \"lfence\", \"\"()")
            } else {
                ir.emit("call void asm sideeffect \"csdb\", \"\"()")
            }
            idx64 = maskedIdx
        }
        let elemStr = llvmType(elemTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let gep = ir.fresh("gep")
        let loaded = ir.fresh("elem")
        ir.emit("\(gep) = getelementptr inbounds \(elemStr), ptr \(basePtr), i64 \(idx64)")
        if let width = elemTy.portableBitWidth {
            let align =
                exprMayBeUnalignedSpan(base, ir: ir)
                ? 1 : AlEmitLLVMContracts.scalarByteStride(bitWidth: width)
            ir.emit("\(loaded) = load \(elemStr), ptr \(gep), align \(align)")
        } else {
            ir.emit("\(loaded) = load \(elemStr), ptr \(gep)")
        }
        return loaded
    }

    private static func emitUnary(_ op: UnaryOp, inner: Expr, hint: AlType, into ir: inout IRBuilder) -> String {
        let ty = inferExprType(inner, ir: ir, hint: hint)
        let tyStr = llvmType(ty)
        let val = emitExpr(inner, hint: ty, into: &ir)
        let dst = ir.fresh("un")
        switch op {
            case .neg:
                if ty == .f32 || ty == .f64 {
                    ir.emit("\(dst) = fneg \(tyStr) \(val)")
                } else {
                    ir.emit("\(dst) = sub \(tyStr) 0, \(val)")
                }
            case .not: ir.emit("\(dst) = xor i1 \(val), true")
            case .bitNot: ir.emit("\(dst) = xor \(tyStr) \(val), -1")
        }
        return dst
    }

    private static func resolveCallTarget(
        callee: Expr,
        genericArgs: [TypeExpr],
        into ir: inout IRBuilder
    ) -> (key: String, selfArgIR: String?)? {
        if case .ident(let name) = callee {
            if !genericArgs.isEmpty, let spec = specializeTypeName(name, args: genericArgs), ir.fnSigs[spec] != nil {
                return (spec, nil)
            }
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
                let ptr = ensureStructPointer(slot: slot, into: &ir)
                return ("\(owner).\(methodName)", "ptr \(ptr)")
            }
            return ("\(baseName).\(methodName)", nil)
        }
        if case .member(let baseExpr, let methodName) = callee {
            let baseTy = inferExprType(baseExpr, ir: ir, hint: .void)
            if let owner = structTypeName(baseTy), ir.fnSigs["\(owner).\(methodName)"] != nil {
                // If the receiver is an addressable struct field chain (`self.state.absorb(...)`),
                // pass the direct field GEP pointer so `mut self` mutates in place instead of a stack copy!
                if let fieldPtr = emitAddressableFieldPointer(baseExpr, into: &ir) {
                    return ("\(owner).\(methodName)", "ptr \(fieldPtr)")
                }
                let rawVal = emitExpr(baseExpr, hint: baseTy, into: &ir)
                let tyIR = llvmType(baseTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
                let tmpPtr = ir.fresh("chain_self")
                ir.emit("\(tmpPtr) = alloca \(tyIR)")
                ir.emit("store \(tyIR) \(rawVal), ptr \(tmpPtr)")
                return ("\(owner).\(methodName)", "ptr \(tmpPtr)")
            }
        }
        return nil
    }

    private static func tryEmitSpecialCall(
        callee: Expr,
        genericArgs: [TypeExpr],
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String? {
        if let testAssert = tryEmitTestAssertionCall(callee: callee, args: args, into: &ir) {
            return testAssert
        }
        if case .member(.ident("reflect"), let rfn) = callee,
            rfn == "declassify" || rfn == "endorse", let first = args.first
        {
            let innerTy = inferExprType(first.value, ir: ir, hint: .i64).unwrappedSecret
            return emitExpr(first.value, hint: innerTy, into: &ir)
        }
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
        if let simdStatic = tryEmitSimdStaticCall(callee: callee, args: args, into: &ir) { return simdStatic }
        if let simdInst = tryEmitSimdInstanceCall(callee: callee, args: args, into: &ir) { return simdInst }
        if let bitMath = tryEmitHardwareBitOrMathCall(callee: callee, args: args, into: &ir) { return bitMath }
        if let runtimeIntrinsic = tryEmitTypeRuntimeCall(
            callee: callee,
            genericArgs: genericArgs,
            args: args,
            into: &ir
        ) {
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
        return tryEmitIndirectFnCall(callee: callee, args: args, into: &ir)
    }

    static func emitCall(
        callee: Expr,
        genericArgs: [TypeExpr],
        args: [CallArg],
        suspendActorLock: Bool = false,
        into ir: inout IRBuilder
    ) -> String {
        if let special = tryEmitSpecialCall(callee: callee, genericArgs: genericArgs, args: args, into: &ir) {
            return special
        }
        guard let target = resolveCallTarget(callee: callee, genericArgs: genericArgs, into: &ir),
            let sig = ir.fnSigs[target.key]
        else { return "0" }
        let key = target.key
        let selfArgIR = target.selfArgIR
        let isNative = ir.nativeFns.contains(key)
        // Inside an already-active `constant_time` DIT region, dispatch same-module CT calls
        // to the `internal` `__al_ct_inner` clone (keeps full SLH + VellSSLH + Blade CT, skips
        // redundant nested `timingsafe_enable_if_supported()`/`restore()` calls and enables inlining!).
        let useInnerCT = ir.isConstantTime && !isNative && ir.ctFunctions.contains(key)
        let llvmSym = useInnerCT ? "\(mangleSymbol(key))__al_ct_inner" : mangleSymbol(key)
        var argPieces: [String] = []
        var paramOffset = 0
        if let selfArgIR {
            argPieces.append(selfArgIR)
            paramOffset = 1
        }
        for (idx, arg) in args.enumerated() {
            let pIdx = idx + paramOffset
            let pTy = pIdx < sig.params.count ? sig.params[pIdx] : .i64
            let isMutParam = !isNative && pIdx < sig.paramModes.count && sig.paramModes[pIdx] == .mut
            if case .span(let elemTy) = pTy.unwrappedSecret,
                let (sPtr, sLen, _) = emitSpanPair(arg.value, expectedElemType: elemTy, into: &ir)
            {
                argPieces.append("ptr \(sPtr)")
                if !isNative { argPieces.append("i64 \(sLen)") }
            } else if isMutParam {
                let ptrIR = emitMutArgPointer(arg.value, expectedType: pTy, into: &ir)
                argPieces.append("ptr \(ptrIR)")
            } else {
                let rawVal = emitExpr(arg.value, hint: pTy, into: &ir)
                let val = coerceValue(rawVal, from: inferExprType(arg.value, ir: ir, hint: pTy), to: pTy, into: &ir)
                argPieces.append("\(llvmType(pTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)) \(val)")
            }
        }
        // RT-33 HIGH-1: When awaiting a call, ALL receiver & argument expressions (e.g. `self.count`)
        // have ALREADY been evaluated under the actor lock above. Release ONLY around the call itself,
        // and immediately re-acquire BEFORE unwrapping a throwing aggregate (RT-33 CRITICAL-1)!
        let suspended = suspendActorLock ? emitActorLockReleaseForAwait(into: &ir) : nil
        if let thrownTy = sig.thrownType {
            let aggIR = throwingReturnIRType(
                returnType: sig.returnType,
                thrownType: thrownTy,
                layouts: ir.structLayouts,
                enumLayouts: ir.enumLayouts
            )
            let rawAgg = ir.fresh("tcall")
            ir.emit("\(rawAgg) = call \(aggIR) @\(llvmSym)(\(argPieces.joined(separator: ", ")))")
            if let (desc, savedDepth) = suspended {
                emitActorLockReacquireForAwait(descriptor: desc, savedDepth: savedDepth, into: &ir)
            }
            return emitThrowingCallUnwrap(rawAgg: rawAgg, calleeSig: sig, into: &ir)
        }
        let retStr = llvmReturnType(sig.returnType, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let callSig = (isNative && key == "open") ? "i32 (ptr, i32, ...)" : retStr
        let result: String
        if sig.returnType == .void {
            ir.emit("call void @\(llvmSym)(\(argPieces.joined(separator: ", ")))")
            result = "0"
        } else {
            let dst = ir.fresh("call")
            ir.emit("\(dst) = call \(callSig) @\(llvmSym)(\(argPieces.joined(separator: ", ")))")
            result = dst
        }
        if let (desc, savedDepth) = suspended {
            emitActorLockReacquireForAwait(descriptor: desc, savedDepth: savedDepth, into: &ir)
        }
        return result
    }

    /// Pure scalar `&&` / `||`: emits `and i1` / `or i1` when RHS cannot produce poison
    /// (enabling LLVM vector `and <N x i1>`), poison-safe `select` when RHS has checked math,
    /// and short-circuit branching when RHS has calls/indexing/div.
    private static func emitLogical(isAnd: Bool, lhs: Expr, rhs: Expr, into ir: inout IRBuilder) -> String {
        guard !exprMayHaveEffect(rhs) else { return emitShortCircuit(isAnd: isAnd, lhs: lhs, rhs: rhs, into: &ir) }
        let lVal = emitExpr(lhs, hint: .bool, into: &ir)
        let rVal = emitExpr(rhs, hint: .bool, into: &ir)
        let dst = ir.fresh("op")
        if !exprMayProducePoison(rhs) {
            ir.emit("\(dst) = \(isAnd ? "and" : "or") i1 \(lVal), \(rVal)")
        } else if isAnd {
            ir.emit("\(dst) = select i1 \(lVal), i1 \(rVal), i1 false")
        } else {
            ir.emit("\(dst) = select i1 \(lVal), i1 true, i1 \(rVal)")
        }
        return dst
    }

    private static func emitBinary(
        _ op: BinaryOp,
        lhs: Expr,
        rhs: Expr,
        hint: AlType,
        into ir: inout IRBuilder
    ) -> String {
        if op == .and || op == .or {
            return emitLogical(isAnd: op == .and, lhs: lhs, rhs: rhs, into: &ir)
        }

        let opTy = pickBinaryOperandType(op, lhs: lhs, rhs: rhs, ir: ir, hint: hint)
        if op == .eq || op == .ne || op == .equiv, let enumName = enumTypeName(opTy, ir: ir) {
            return emitEnumEquality(enumName, lhs: lhs, rhs: rhs, negate: op == .ne, into: &ir)
        }
        let tyStr = llvmType(opTy)
        let isFloat = opTy == .f32 || opTy == .f64
        let signed = opTy.isSignedInt
        let lRaw = emitExpr(lhs, hint: opTy, into: &ir)
        let lVal = coerceValue(lRaw, from: inferExprType(lhs, ir: ir, hint: opTy), to: opTy, into: &ir)
        let rRaw = emitExpr(rhs, hint: opTy, into: &ir)
        let rVal = coerceValue(rRaw, from: inferExprType(rhs, ir: ir, hint: opTy), to: opTy, into: &ir)
        let dst = ir.fresh("op")
        if isFloat {
            switch op {
                case .add, .addWrap: ir.emit("\(dst) = fadd \(tyStr) \(lVal), \(rVal)")
                case .sub, .subWrap: ir.emit("\(dst) = fsub \(tyStr) \(lVal), \(rVal)")
                case .mul, .mulWrap: ir.emit("\(dst) = fmul \(tyStr) \(lVal), \(rVal)")
                case .div: ir.emit("\(dst) = fdiv \(tyStr) \(lVal), \(rVal)")
                case .mod: ir.emit("\(dst) = frem \(tyStr) \(lVal), \(rVal)")
                case .eq, .equiv: ir.emit("\(dst) = fcmp oeq \(tyStr) \(lVal), \(rVal)")
                case .ne: ir.emit("\(dst) = fcmp une \(tyStr) \(lVal), \(rVal)")
                case .lt: ir.emit("\(dst) = fcmp olt \(tyStr) \(lVal), \(rVal)")
                case .le: ir.emit("\(dst) = fcmp ole \(tyStr) \(lVal), \(rVal)")
                case .gt: ir.emit("\(dst) = fcmp ogt \(tyStr) \(lVal), \(rVal)")
                case .ge: ir.emit("\(dst) = fcmp oge \(tyStr) \(lVal), \(rVal)")
                default: ir.emit("\(dst) = fadd \(tyStr) \(lVal), \(rVal)")
            }
            return dst
        }
        switch op {
            case .add, .sub, .mul:
                let inst = op == .add ? "add" : (op == .sub ? "sub" : "mul")
                return emitCheckedIntArith(op: inst, signed: signed, tyStr: tyStr, lhs: lVal, rhs: rVal, into: &ir)
            case .addSat, .subSat:
                let inst = op == .addSat ? "add" : "sub"
                return emitSaturatingIntArith(op: inst, signed: signed, tyStr: tyStr, lhs: lVal, rhs: rVal, into: &ir)
            case .mulSat:
                return emitSaturatingMul(signed: signed, tyStr: tyStr, lhs: lVal, rhs: rVal, into: &ir)
            case .addWrap: ir.emit("\(dst) = add \(tyStr) \(lVal), \(rVal)")
            case .subWrap: ir.emit("\(dst) = sub \(tyStr) \(lVal), \(rVal)")
            case .mulWrap: ir.emit("\(dst) = mul \(tyStr) \(lVal), \(rVal)")
            case .div, .mod:
                let width = opTy.portableBitWidth ?? 64
                if ir.emitRuntimeChecks {
                    emitDivisionGuards(signed: signed, width: width, tyStr: tyStr, lhs: lVal, rhs: rVal, into: &ir)
                }
                let inst = op == .div ? (signed ? "sdiv" : "udiv") : (signed ? "srem" : "urem")
                ir.emit("\(dst) = \(inst) \(tyStr) \(lVal), \(rVal)")
            case .shl, .shr:
                if ir.emitRuntimeChecks {
                    emitShiftGuard(width: opTy.portableBitWidth ?? 64, tyStr: tyStr, amount: rVal, into: &ir)
                }
                ir.emit("\(dst) = \(op == .shl ? "shl" : (signed ? "ashr" : "lshr")) \(tyStr) \(lVal), \(rVal)")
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
        let targetOp: BinaryOp = isAnd ? .and : .or
        var operands: [Expr] = [rhs]
        var cursor = lhs
        while case .binary(let op, let innerL, let innerR) = cursor, op == targetOp {
            operands.append(innerR)
            cursor = innerL
        }
        operands.append(cursor)
        operands.reverse()

        let slot = ir.fresh("sc_slot")
        ir.emit("\(slot) = alloca i1")
        let endLbl = ir.freshLabel("sc_end")
        for (idx, expr) in operands.enumerated() {
            let val = emitExpr(expr, hint: .bool, into: &ir)
            ir.emit("store i1 \(val), ptr \(slot)")
            if idx + 1 < operands.count {
                let nextLbl = ir.freshLabel("sc_next")
                if isAnd {
                    ir.emitTerminator("br i1 \(val), label %\(nextLbl), label %\(endLbl)")
                } else {
                    ir.emitTerminator("br i1 \(val), label %\(endLbl), label %\(nextLbl)")
                }
                ir.label(nextLbl)
            } else {
                ir.emitTerminator("br label %\(endLbl)")
            }
        }
        ir.label(endLbl)
        let res = ir.fresh("sc")
        ir.emit("\(res) = load i1, ptr \(slot)")
        return res
    }
}
