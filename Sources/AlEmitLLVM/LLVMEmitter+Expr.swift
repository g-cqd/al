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
            case .arrayLit, .dictLit, .tupleLit, .spread: return "0"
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

    static func emitMemberExpr(base: Expr, name: String, into ir: inout IRBuilder) -> String {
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
        if case .ident(let owner) = base, ir.locals[owner] == nil,
            let getterSig = ir.fnSigs["\(owner).__get_\(name)"],
            getterSig.params.isEmpty
        {
            let sym = mangleSymbol("\(owner).__get_\(name)")
            let retIR = llvmType(getterSig.returnType, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
            let dst = ir.fresh("sprop")
            ir.emit("\(dst) = call \(retIR) @\(sym)()")
            return dst
        }
        return emitMemberAccess(base: base, name: name, into: &ir)
    }

    static func emitIdent(_ name: String, into ir: inout IRBuilder) -> String {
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
    static func emitRangeLen(lo: Expr, hi: Expr, inclusive: Bool, into ir: inout IRBuilder) -> String {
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
        let idxTy = LLVMEmitter.usizeIR
        let effHi: String
        if inclusive {
            let h = ir.fresh("rng_hi")
            ir.emit("\(h) = add \(idxTy) \(hiVal), 1")
            effHi = h
        } else {
            effHi = hiVal
        }
        let len = ir.fresh("rng_len")
        ir.emit("\(len) = sub \(idxTy) \(effHi), \(loVal)")
        return len
    }

    static func isCompileTimeConstIndex(_ expr: Expr) -> Bool {
        switch expr {
            case .intLit, .bigIntLit: return true
            case .cast(let inner, _): return isCompileTimeConstIndex(inner)
            case .binary(_, let lhs, let rhs): return isCompileTimeConstIndex(lhs) && isCompileTimeConstIndex(rhs)
            default: return false
        }
    }

    static func emitIndex(base: Expr, idx: Expr, into ir: inout IRBuilder) -> String {
        guard let (basePtr, baseLen, elemTy) = emitSpanPair(base, into: &ir) else { return "0" }
        let idxTy = LLVMEmitter.usizeIR
        let idxRaw = emitExpr(idx, hint: .usize, into: &ir)
        var idxVal = coerceValue(idxRaw, from: inferExprType(idx, ir: ir, hint: .usize), to: .usize, into: &ir)
        if ir.emitRuntimeChecks {
            let inBounds = ir.fresh("oob_ok")
            ir.emit("\(inBounds) = icmp ult \(idxTy) \(idxVal), \(baseLen)")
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
            ir.emit("\(inRange) = icmp ult \(idxTy) \(idxVal), \(baseLen)")
            ir.emit("\(maskedIdx) = select i1 \(inRange), \(idxTy) \(idxVal), \(idxTy) 0")
            if ir.platform == .linuxX86_64 {
                ir.emit("call void asm sideeffect \"lfence\", \"\"()")
            } else if !ir.platform.isWasm32 {
                ir.emit("call void asm sideeffect \"csdb\", \"\"()")
            }
            idxVal = maskedIdx
        }
        let elemStr = llvmType(elemTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let gep = ir.fresh("gep")
        ir.emit("\(gep) = getelementptr inbounds \(elemStr), ptr \(basePtr), \(idxTy) \(idxVal)")
        if shouldSplitSecretWord(elemTy, ir: ir) {
            let align = exprMayBeUnalignedSpan(base, ir: ir) ? 1 : 8
            return emitSplitSecretLoad64(gep: gep, align: align, into: &ir)
        }
        let loaded = ir.fresh("elem")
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

    static func emitUnary(_ op: UnaryOp, inner: Expr, hint: AlType, into ir: inout IRBuilder) -> String {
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

    static func resolveCallTarget(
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
            if let slot = ir.locals[baseName], let owner = receiverTypeName(slot.type),
                ir.fnSigs["\(owner).\(methodName)"] != nil
            {
                let ptr = ensureStructPointer(slot: slot, into: &ir)
                return ("\(owner).\(methodName)", "ptr \(ptr)")
            }
            return ("\(baseName).\(methodName)", nil)
        }
        if case .member(let baseExpr, let methodName) = callee {
            let baseTy = inferExprType(baseExpr, ir: ir, hint: .void)
            if let owner = receiverTypeName(baseTy), ir.fnSigs["\(owner).\(methodName)"] != nil {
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

    static func tryEmitSpecialCall(
        callee: Expr,
        genericArgs: [TypeExpr],
        args: [CallArg],
        suspendActorLock: Bool = false,
        into ir: inout IRBuilder
    ) -> String? {
        if case .ident("assert") = callee, let first = args.first {
            let cVal = emitExpr(first.value, hint: .bool, into: &ir)
            emitTrapGuard(cond: cVal, into: &ir)
            return "0"
        }
        if case .ident("trap") = callee {
            ir.runtime.needsTrap = true
            ir.emit("call void @llvm.trap()")
            ir.emitTerminator("unreachable")
            ir.label(ir.freshLabel("after_trap"))
            return "0"
        }
        if case .ident(let bName) = callee, bName == "likely" || bName == "unlikely", let first = args.first {
            return emitExpr(first.value, hint: .bool, into: &ir)
        }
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
            suspendActorLock: suspendActorLock,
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
        if let special = tryEmitSpecialCall(
            callee: callee,
            genericArgs: genericArgs,
            args: args,
            suspendActorLock: suspendActorLock,
            into: &ir
        ) {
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
        let paramNames = ir.checksCalleeRequires ? ir.calleeRequires[key]?.paramNames : nil
        var bound: [String: LocalSlot] = [:]
        if let selfArgIR {
            argPieces.append(selfArgIR)
            paramOffset = 1
            if let paramNames, let first = paramNames.first, let selfTy = sig.params.first {
                bound[first] = receiverSlot(selfArgIR, type: selfTy)
            }
        }
        emitCallArgs(
            args,
            CallArgsContext(sig: sig, paramOffset: paramOffset, isNative: isNative, paramNames: paramNames),
            pieces: &argPieces,
            bound: &bound,
            into: &ir
        )
        if paramNames != nil { emitCalleeRequiresCheck(key: key, bound: bound, into: &ir) }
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
}
