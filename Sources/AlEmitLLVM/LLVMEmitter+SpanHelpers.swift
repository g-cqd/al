internal import AlCheck
internal import AlParse

/// Mutable `var Span<T>` stack slots, `Span` element assignment, and zero-copy SSO `String.utf8` views.
extension LLVMEmitter {
    /// Collects qualified names of all non-native, non-generic `effects constant_time` functions
    /// defined in `checked` so intra-CT calls can dispatch to their `internal` `__al_ct_inner` clones
    /// (preserving `speculative_load_hardening`, VellSSLH, and Blade CT while eliminating redundant
    /// nested `timingsafe_enable_if_supported()`/`restore()` calls inside inner crypto loops).
    static func emitTrapGuard(cond: String, into ir: inout IRBuilder) {
        ir.runtime.needsTrap = true
        ir.runtime.needsUnlikelyBranchWeights = true
        let okLbl = ir.freshLabel("chk_ok")
        let trapLbl = ir.freshLabel("chk_trap")
        ir.emitTerminator("br i1 \(cond), label %\(okLbl), label %\(trapLbl), !prof !9")
        ir.label(trapLbl)
        ir.emit("call void @llvm.trap()")
        ir.emitTerminator("unreachable")
        ir.label(okLbl)
    }

    static func makeFunctionIRBuilder(
        fn: FunctionDecl,
        spec: FunctionEmitSpec,
        ctx: inout EmitContext
    ) -> (ir: IRBuilder, dbgTag: String) {
        var ir = IRBuilder()
        ir.platform = ctx.platform
        ir.sanitizeThread = ctx.sanitizeThread
        ir.demoteSingleThreadAtomics = ctx.demoteSingleThreadAtomics
        ir.splitSecretsForDMP = ctx.splitSecretsForDMP
        ir.checkLeaks = ctx.checkLeaks
        ir.fnSigs = ctx.allSigs
        ir.constantValues = ctx.constantValues
        ir.nativeFns = ctx.nativeFns
        ir.ctFunctions = ctx.ctFunctions
        ir.structLayouts = ctx.checked.structLayouts
        ir.enumLayouts = ctx.checked.enumLayouts
        ir.stringPool = ctx.pool
        ir.runtime = ctx.runtime
        ir.enclosingType = spec.enclosingType
        let dbgTag: String
        if var dbg = ctx.debugInfo {
            let (spID, locID) = dbg.registerSubprogram(name: spec.symbolName, line: dbg.subprograms.count + 1)
            ctx.debugInfo = dbg
            ir.activeDebugLocID = locID
            dbgTag = " !dbg !\(spID)"
        } else {
            dbgTag = ""
        }
        ir.currentReturnType = spec.sig.returnType
        ir.currentThrownType = spec.sig.thrownType
        ir.isConstantTime = fn.spec?.effects.contains(.constantTime) == true
        ir.isExternABI = fn.nativeABI != nil
        ir.isDraftModule = ctx.checked.module.policy == .draft
        ir.provenFieldRanges = ctx.provenFieldRanges
        ir.structInvariants = ctx.checked.structInvariants
        ir.calleeRequires = ctx.calleeRequires
        // A caller that is not verified (any function below `proven`, and every `effects unsafe` function) checks
        // the callee's `requires` at each call, so a callee that dropped bounds checks on the strength of its
        // precondition is never entered with a violated one. `constant_time` code skips the check (no branching).
        let callerUnverified = ctx.checked.module.policy < .proven || fn.spec?.effects.contains(.unsafe) == true
        ir.checksCalleeRequires = callerUnverified && !ir.isConstantTime
        ir.omitDitGuards = spec.omitDitGuards
        let verifiableSig = isFormallyVerifiableSignature(spec.sig, layouts: ir.structLayouts)
        ir.emitRuntimeChecks =
            spec.forceSchemaSafe || !verifiableSig
            || Checker.keepsRuntimeChecks(fn, policy: ctx.checked.module.policy)
        ir.needsRuntimeInvariantGuards =
            ir.isDraftModule || fn.spec?.effects.contains(.unsafe) == true || !verifiableSig
        if ir.needsRuntimeInvariantGuards, fn.name != "init", !fn.name.hasPrefix("init__ov") {
            if let owner = spec.enclosingType, !(ir.structInvariants[owner]?.isEmpty ?? true) {
                let isMutSelf = fn.params.first(where: { $0.name == "self" })?.mode == .mut
                let isActor = ir.structLayouts[owner]?.isActor == true
                if isMutSelf || isActor {
                    ir.epilogueInvariantChecks.append((localName: "self", typeName: owner))
                }
            }
            for (param, pTy) in zip(fn.params, spec.sig.params) where param.name != "self" && param.mode == .mut {
                let tn: String? =
                    switch pTy.unwrappedSecret {
                        case .structType(let n), .linear(let n): n
                        default: nil
                    }
                if let tn, !(ir.structInvariants[tn]?.isEmpty ?? true) {
                    ir.epilogueInvariantChecks.append((localName: param.name, typeName: tn))
                }
            }
        }
        ir.reassignedBindings = collectReassignedBindings(in: fn.body)
        ir.unalignedSpans = collectUnalignedSpans(in: fn.body)
        return (ir, dbgTag)
    }

    static func collectReassignedBindings(in block: BlockExpr) -> Set<String> {
        var names: Set<String> = []
        ExprWalker.visitAll(
            block,
            onStmt: { stmt in
                if case .assign(let target, _, _) = stmt {
                    names.insert(target)
                }
            },
            onExpr: { _ in }
        )
        return names
    }

    static func collectUnalignedSpans(in block: BlockExpr) -> Set<String> {
        var names: Set<String> = []
        func isRawMakeSpan(_ e: Expr) -> Bool {
            switch e {
                case .call(.member(.ident("UnsafeRawBuffer"), let m), _, _)
                where m == "makeSpan" || m == "makeSpanU32" || m == "makeSpanU64":
                    return true
                case .slice(let base, _, _, _):
                    return isRawMakeSpan(base)
                case .ident(let n):
                    return names.contains(n)
                default:
                    return false
            }
        }
        ExprWalker.visitAll(
            block,
            onStmt: { stmt in
                switch stmt {
                    case .letBind(let n, _, let v), .varBind(let n, _, let v), .assign(let n, _, let v):
                        if isRawMakeSpan(v) { names.insert(n) }
                    default: break
                }
            },
            onExpr: { _ in }
        )
        return names
    }

    static func exprMayBeUnalignedSpan(_ expr: Expr, ir: IRBuilder) -> Bool {
        switch expr {
            case .ident(let n): return ir.unalignedSpans.contains(n)
            case .slice(let base, _, _, _): return exprMayBeUnalignedSpan(base, ir: ir)
            case .call(.member(.ident("UnsafeRawBuffer"), let m), _, _)
            where m == "makeSpan" || m == "makeSpanU32" || m == "makeSpanU64":
                return true
            default: return false
        }
    }

    static func llvmReturnType(
        _ type: AlType,
        layouts: [String: StructLayout] = [:],
        enumLayouts: [String: EnumLayout] = [:]
    ) -> String {
        if case .span = type.unwrappedSecret { return LLVMEmitter.spanAggIR }
        return llvmType(type, layouts: layouts, enumLayouts: enumLayouts)
    }

    static func emitMakeSpanPair(
        method: String,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> (ptr: String, len: String, elemTy: AlType)? {
        guard args.count >= 2 else { return nil }
        let rawAddr = emitExpr(args[0].value, hint: .structType("Str"), into: &ir)
        let addrTy = inferExprType(args[0].value, ir: ir, hint: .structType("Str"))
        let ptrVal: String
        let addrInt: String
        if addrTy.isInt {
            let i64 = coerceValue(rawAddr, from: addrTy, to: .u64, into: &ir)
            let cast = ir.fresh("msp_p")
            ir.emit("\(cast) = inttoptr i64 \(i64) to ptr")
            ptrVal = cast
            addrInt = i64
        } else {
            ptrVal = rawAddr
            let asInt = ir.fresh("msp_i")
            ir.emit("\(asInt) = ptrtoint ptr \(rawAddr) to i64")
            addrInt = asInt
        }
        let rawLen = emitExpr(args[1].value, hint: .usize, into: &ir)
        let lenVal = coerceValue(
            rawLen,
            from: inferExprType(args[1].value, ir: ir, hint: .usize),
            to: .usize,
            into: &ir
        )
        let elemTy: AlType = method == "makeSpanU64" ? .u64 : (method == "makeSpanU32" ? .u32 : .u8)
        let reqAlign: UInt64 = elemTy == .u64 ? 8 : (elemTy == .u32 ? 4 : 1)
        if reqAlign > 1 {
            let rem = ir.fresh("al_rem")
            let isAligned = ir.fresh("al_ok")
            let isEmpty = ir.fresh("al_empty")
            let okCond = ir.fresh("al_guard")
            ir.emit("\(rem) = and i64 \(addrInt), \(reqAlign - 1)")
            ir.emit("\(isAligned) = icmp eq i64 \(rem), 0")
            ir.emit("\(isEmpty) = icmp eq \(LLVMEmitter.usizeIR) \(lenVal), 0")
            ir.emit("\(okCond) = or i1 \(isEmpty), \(isAligned)")
            emitTrapGuard(cond: okCond, into: &ir)
        }
        return (ptrVal, lenVal, elemTy)
    }

    static func emitArrayLitSpanPair(
        _ elems: [Expr],
        expectedElemType: AlType?,
        into ir: inout IRBuilder
    ) -> (ptr: String, len: String, elemTy: AlType) {
        let elemTy = expectedElemType ?? inferExprType(elems[0], ir: ir, hint: .u64)
        if let constVals = extractConstScalarInts(elems), elemTy.portableBitWidth != nil {
            let (sym, count) = ir.stringPool.internConstArray(elemTy: elemTy, values: constVals)
            return (sym, "\(count)", elemTy)
        }
        let elemIR = llvmType(elemTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let arrPtr = ir.fresh("arr_lit")
        ir.emit("\(arrPtr) = alloca [\(elems.count) x \(elemIR)], align 16")
        for (idx, elemExpr) in elems.enumerated() {
            let raw = emitExpr(elemExpr, hint: elemTy, into: &ir)
            let val = coerceValue(raw, from: inferExprType(elemExpr, ir: ir, hint: elemTy), to: elemTy, into: &ir)
            let gep = ir.fresh("arr_el")
            ir.emit("\(gep) = getelementptr inbounds [\(elems.count) x \(elemIR)], ptr \(arrPtr), i64 0, i64 \(idx)")
            ir.emit("store \(elemIR) \(val), ptr \(gep)")
        }
        return (arrPtr, "\(elems.count)", elemTy)
    }

    static func emitCallSpanPair(_ expr: Expr, into ir: inout IRBuilder) -> (ptr: String, len: String, elemTy: AlType)?
    {
        let cTy = inferExprType(expr, ir: ir, hint: .void)
        guard case .span(let elemTy) = cTy.unwrappedSecret else { return nil }
        let agg = emitExpr(expr, hint: .span(elemTy), into: &ir)
        let p = ir.fresh("csp_ptr")
        let l = ir.fresh("csp_len")
        ir.emit("\(p) = extractvalue \(LLVMEmitter.spanAggIR) \(agg), 0")
        ir.emit("\(l) = extractvalue \(LLVMEmitter.spanAggIR) \(agg), 1")
        return (p, l, elemTy)
    }

    static func emitReturnStmt(_ expr: Expr?, into ir: inout IRBuilder) {
        if expr == nil, let deferTarget = ir.deferReturnTargets.last {
            emitActiveDefers(fromDepth: deferTarget.deferDepth, isErrorPath: false, retType: .void, into: &ir)
            ir.emitTerminator("br label %\(deferTarget.label)")
            return
        }
        let fnRet = ir.currentReturnType
        guard let expr else {
            emitReturnSuccess(value: nil, into: &ir)
            return
        }
        if case .span(let elemTy) = fnRet.unwrappedSecret {
            let agg = emitSpanAggregate(expr, expectedElemType: elemTy, into: &ir)
            emitReturnSuccess(value: agg, into: &ir)
            return
        }
        let val = emitExpr(expr, hint: fnRet, into: &ir)
        let coerced = coerceValue(val, from: inferExprType(expr, ir: ir, hint: fnRet), to: fnRet, into: &ir)
        emitReturnSuccess(value: coerced, into: &ir)
    }

    static func loadSpanSlotPair(_ slot: LocalSlot, into ir: inout IRBuilder) -> (ptr: String, len: String) {
        if slot.isPointer, case .span = slot.type.unwrappedSecret {
            let loaded = ir.fresh("sp_ld")
            let p = ir.fresh("sp_ptr")
            let l = ir.fresh("sp_len")
            ir.emit("\(loaded) = load \(LLVMEmitter.spanAggIR), ptr \(slot.irName)")
            ir.emit("\(p) = extractvalue \(LLVMEmitter.spanAggIR) \(loaded), 0")
            ir.emit("\(l) = extractvalue \(LLVMEmitter.spanAggIR) \(loaded), 1")
            return (p, l)
        }
        return (slot.irName, slot.lenName ?? "0")
    }

    static func storeVarSpanSlot(
        name: String,
        ptr: String,
        len: String,
        elemTy: AlType,
        into ir: inout IRBuilder
    ) {
        let slot = ir.fresh("\(name)_sp")
        let a1 = ir.fresh("sp")
        let a2 = ir.fresh("sp")
        ir.emit("\(slot) = alloca \(LLVMEmitter.spanAggIR)")
        ir.emit("\(a1) = insertvalue \(LLVMEmitter.spanAggIR) undef, ptr \(ptr), 0")
        ir.emit("\(a2) = insertvalue \(LLVMEmitter.spanAggIR) \(a1), \(LLVMEmitter.usizeIR) \(len), 1")
        ir.emit("store \(LLVMEmitter.spanAggIR) \(a2), ptr \(slot)")
        ir.locals[name] = LocalSlot(irName: slot, type: .span(elemTy), isPointer: true, lenName: nil)
    }

    static func emitIndexAssign(target: String, idx: Expr, val: Expr, into ir: inout IRBuilder) {
        let basePtr: String
        let baseLen: String?
        let elemTy: AlType
        if target.contains(".") {
            let parts = target.split(separator: ".").map(String.init)
            guard parts.count >= 2 else { return }
            var expr = Expr.ident(parts[0])
            for seg in parts.dropFirst() {
                expr = .member(base: expr, name: seg)
            }
            guard let pair = emitSpanPair(expr, into: &ir) else { return }
            basePtr = pair.ptr
            baseLen = pair.len
            elemTy = pair.elemTy
        } else {
            guard let pair = emitSpanPair(.ident(target), into: &ir) else { return }
            basePtr = pair.ptr
            baseLen = pair.len
            elemTy = pair.elemTy
        }
        let idxTy = LLVMEmitter.usizeIR
        let idxRaw = emitExpr(idx, hint: .usize, into: &ir)
        let idxVal = coerceValue(idxRaw, from: inferExprType(idx, ir: ir, hint: .usize), to: .usize, into: &ir)
        if ir.emitRuntimeChecks, let lenName = baseLen {
            let inBounds = ir.fresh("oob_ok")
            ir.emit("\(inBounds) = icmp ult \(idxTy) \(idxVal), \(lenName)")
            emitTrapGuard(cond: inBounds, into: &ir)
        }
        let valRaw = emitExpr(val, hint: elemTy, into: &ir)
        let valCoerced = coerceValue(valRaw, from: inferExprType(val, ir: ir, hint: elemTy), to: elemTy, into: &ir)
        let elemStr = llvmType(elemTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let gep = ir.fresh("gep")
        ir.emit("\(gep) = getelementptr inbounds \(elemStr), ptr \(basePtr), \(idxTy) \(idxVal)")
        if shouldSplitSecretWord(elemTy, ir: ir) {
            let align = ir.unalignedSpans.contains(target) ? 1 : 8
            emitSplitSecretStore64(value: valCoerced, gep: gep, align: align, into: &ir)
        } else if let width = elemTy.portableBitWidth {
            let align =
                ir.unalignedSpans.contains(target)
                ? 1 : AlEmitLLVMContracts.scalarByteStride(bitWidth: width)
            ir.emit("store \(elemStr) \(valCoerced), ptr \(gep), align \(align)")
        } else {
            ir.emit("store \(elemStr) \(valCoerced), ptr \(gep)")
        }
    }

    /// Zero-copy `string.utf8` view: supports both 24-byte inline SSO (`byteCapacity & 0x8000_0000_0000_0000 != 0`)
    /// and heap-backed `String` (as well as `Array` with `dataPtr`/`elementCount`).
    static func emitStringUtf8SpanPair(
        _ base: Expr,
        into ir: inout IRBuilder
    ) -> (ptr: String, len: String, elemTy: AlType)? {
        let baseTy = inferExprType(base, ir: ir, hint: .linear("String"))
        let typeName: String? =
            switch baseTy.unwrappedSecret {
                case .linear(let n), .structType(let n): n
                default: nil
            }
        guard let typeName, let layout = ir.structLayouts[typeName],
            let ptrIdx = layout.fields.firstIndex(where: { $0.name == "dataPtr" }),
            let lenIdx = layout.fields.firstIndex(where: { $0.name == "elementCount" || $0.name == "byteCount" })
        else { return nil }
        let stIR = "%struct.\(typeName)"
        let capIdx = layout.fields.firstIndex(where: { $0.name == "byteCapacity" })
        let basePtr: String
        if case .ident(let name) = base, let slot = ir.locals[name], slot.isPointer {
            basePtr = slot.irName
        } else {
            let stVal = emitExpr(base, hint: baseTy, into: &ir)
            let tmp = ir.fresh("utf8_tmp")
            ir.emit("\(tmp) = alloca \(stIR)")
            ir.emit("store \(stIR) \(stVal), ptr \(tmp)")
            basePtr = tmp
        }
        let pGep = ir.fresh("utf8_pgep")
        let pVal = ir.fresh("utf8_pi64")
        let lGep = ir.fresh("utf8_lgep")
        let lVal = ir.fresh("utf8_len")
        ir.emit("\(pGep) = getelementptr inbounds \(stIR), ptr \(basePtr), i32 0, i32 \(ptrIdx)")
        ir.emit("\(pVal) = load i64, ptr \(pGep)")
        ir.emit("\(lGep) = getelementptr inbounds \(stIR), ptr \(basePtr), i32 0, i32 \(lenIdx)")
        ir.emit("\(lVal) = load i64, ptr \(lGep)")
        let heapPtr = ir.fresh("utf8_hptr")
        ir.emit("\(heapPtr) = inttoptr i64 \(pVal) to ptr")
        if let capIdx {
            // 24-byte inline SSO check: high bit of `byteCapacity` (`(cap >> 63) != 0`) marks inline storage!
            // When inline, bytes live right at `&self` (field 0..15) and length is `(cap >> 56) & 0x7F`.
            let cGep = ir.fresh("utf8_cgep")
            let cVal = ir.fresh("utf8_cap")
            let isSSO = ir.fresh("utf8_sso")
            let ssoSh = ir.fresh("utf8_sh")
            let ssoLen = ir.fresh("utf8_slen")
            let finalPtr = ir.fresh("utf8_ptr")
            let finalLen = ir.fresh("utf8_flen")
            ir.emit("\(cGep) = getelementptr inbounds \(stIR), ptr \(basePtr), i32 0, i32 \(capIdx)")
            ir.emit("\(cVal) = load i64, ptr \(cGep)")
            ir.emit("\(isSSO) = icmp slt i64 \(cVal), 0")
            ir.emit("\(ssoSh) = lshr i64 \(cVal), 56")
            ir.emit("\(ssoLen) = and i64 \(ssoSh), 127")
            ir.emit("\(finalPtr) = select i1 \(isSSO), ptr \(basePtr), ptr \(heapPtr)")
            ir.emit("\(finalLen) = select i1 \(isSSO), i64 \(ssoLen), i64 \(lVal)")
            return (finalPtr, finalLen, .u8)
        }
        return (heapPtr, lVal, .u8)
    }

    /// Resolves a chain of struct member accesses rooted at a pointer-backed local (`self.state`, `a.b.c`)
    /// into a direct LLVM `getelementptr inbounds` pointer for in-place `mut self` / zero-copy method dispatch.
    static func emitAddressableFieldPointer(_ expr: Expr, into ir: inout IRBuilder) -> String? {
        switch expr {
            case .ident(let name):
                guard let slot = ir.locals[name], slot.isPointer, structTypeName(slot.type) != nil else { return nil }
                return slot.irName
            case .member(let parent, let fieldName):
                guard let parentPtr = emitAddressableFieldPointer(parent, into: &ir),
                    let parentTy = structTypeName(inferExprType(parent, ir: ir, hint: .void)),
                    let layout = ir.structLayouts[parentTy],
                    let idx = layout.fieldIndex(fieldName),
                    isConcreteStruct(parentTy, layouts: ir.structLayouts)
                else { return nil }
                let gep = ir.fresh("fld_self")
                ir.emit("\(gep) = getelementptr inbounds %struct.\(parentTy), ptr \(parentPtr), i32 0, i32 \(idx)")
                return gep
            default:
                return nil
        }
    }

    static func isNonGenericSignature(_ fn: FunctionDecl, genericParams: [GenericParam]) -> Bool {
        let gpNames = Set(genericParams.map(\.name))
        func mentionsGeneric(_ ty: TypeExpr) -> Bool {
            switch ty {
                case .named(let n, let args): return gpNames.contains(n) || args.contains(where: mentionsGeneric)
                case .optional(let i), .secret(let i), .untrusted(let i), .linear(let i): return mentionsGeneric(i)
                case .tuple(let es): return es.contains { mentionsGeneric($0.type) }
                case .fnType(_, _, _, let ps, let r), .comptimeFun(let ps, let r):
                    return ps.contains(where: mentionsGeneric) || mentionsGeneric(r)
                case .intConstant: return false
            }
        }
        if fn.params.contains(where: { mentionsGeneric($0.type) }) { return false }
        if let ret = fn.returnType, mentionsGeneric(ret) { return false }
        return true
    }

    static func emitShortCircuit(isAnd: Bool, lhs: Expr, rhs: Expr, into ir: inout IRBuilder) -> String {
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
