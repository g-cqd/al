internal import AlCheck
internal import AlParse

/// Mutable `var Span<T>` stack slots, `Span` element assignment, and zero-copy SSO `String.utf8` views.
extension LLVMEmitter {
    /// Collects qualified names of all non-native, non-generic `effects constant_time` functions
    /// defined in `checked` so intra-CT calls can dispatch to their `internal` `__al_ct_inner` clones
    /// (preserving `speculative_load_hardening`, VellSSLH, and Blade CT while eliminating redundant
    /// nested `timingsafe_enable_if_supported()`/`restore()` calls inside inner crypto loops).
    static func makeFunctionIRBuilder(
        fn: FunctionDecl,
        spec: FunctionEmitSpec,
        ctx: inout EmitContext
    ) -> (ir: IRBuilder, dbgTag: String) {
        var ir = IRBuilder()
        ir.platform = ctx.platform
        ir.fnSigs = ctx.allSigs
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
        ir.omitDitGuards = spec.omitDitGuards
        let verifiableSig = isFormallyVerifiableSignature(spec.sig, layouts: ir.structLayouts)
        ir.emitRuntimeChecks =
            spec.forceSchemaSafe || !verifiableSig
            || Checker.keepsRuntimeChecks(fn, policy: ctx.checked.module.policy)
        ir.reassignedBindings = collectReassignedBindings(in: fn.body)
        ir.unalignedSpans = collectUnalignedSpans(in: fn.body)
        return (ir, dbgTag)
    }

    static func collectConstantTimeFunctions(in checked: CheckedModule) -> Set<String> {
        var out: Set<String> = []
        func consider(_ fn: FunctionDecl, owner: String?) {
            guard !fn.isNative, fn.genericParams.isEmpty,
                fn.spec?.effects.contains(.constantTime) == true
            else { return }
            let q = owner.map { "\($0).\(fn.name)" } ?? fn.name
            if checked.functionTypes[q] != nil { out.insert(q) }
        }
        for decl in checked.module.declarations {
            switch decl {
                case .function(let fn): consider(fn, owner: nil)
                case .structDecl(let s) where s.genericParams.isEmpty:
                    for m in s.methods { consider(m, owner: s.name) }
                case .enumDecl(let e) where e.genericParams.isEmpty:
                    for m in e.methods { consider(m, owner: e.name) }
                case .extendDecl(let ext) where ext.genericParams.isEmpty && ext.whereConstraints.isEmpty:
                    for m in ext.methods { consider(m, owner: ext.targetTypeName) }
                default: break
            }
        }
        for fn in checked.specializedFunctions { consider(fn, owner: nil) }
        for s in checked.specializedStructs {
            for m in s.methods { consider(m, owner: s.name) }
        }
        return out
    }

    /// Whole-module inter-procedural fixpoint computing which functions may capture a pointer parameter.
    ///
    /// A function `f` is placed in the `mayCapture` set if ANY of the following holds:
    /// 1. `f` returns a `Span` (single-input Span return tying).
    /// 2. `f`'s body contains `RawBuf.pointerToU64` / `RawBuf.makeSpan*` / `.ptr` / `async let` /
    ///    `TaskGroup` / `.closure` (which pack pointers into heap/worker/closure environments).
    /// 3. `f` calls any `native fun` or external (cross-module) function not defined in `checked`.
    /// 4. `f` calls any same-module function `g` already in `mayCapture` (fixpoint closure).
    ///
    /// Only functions NOT in `mayCapture` receive LLVM `nocapture` on pointer parameters — making
    /// direct and transitive capture UB impossible!
    static func computeMayCapturePointerFunctions(
        in checked: CheckedModule,
        nativeFns: Set<String>
    ) -> Set<String> {
        var definedFns: [(name: String, owner: String?, decl: FunctionDecl)] = []
        var definedNames: Set<String> = []
        func register(_ fn: FunctionDecl, owner: String?) {
            guard !fn.isNative, fn.genericParams.isEmpty else { return }
            let q = owner.map { "\($0).\(fn.name)" } ?? fn.name
            definedFns.append((q, owner, fn))
            definedNames.insert(q)
        }
        for decl in checked.module.declarations {
            switch decl {
                case .function(let fn): register(fn, owner: nil)
                case .structDecl(let s) where s.genericParams.isEmpty:
                    for m in s.methods { register(m, owner: s.name) }
                case .enumDecl(let e) where e.genericParams.isEmpty:
                    for m in e.methods { register(m, owner: e.name) }
                case .actorDecl(let a):
                    for m in a.methods { register(m, owner: a.name) }
                case .extendDecl(let ext) where ext.genericParams.isEmpty && ext.whereConstraints.isEmpty:
                    for m in ext.methods { register(m, owner: ext.targetTypeName) }
                default: break
            }
        }
        for fn in checked.specializedFunctions { register(fn, owner: nil) }
        for s in checked.specializedStructs {
            for m in s.methods { register(m, owner: s.name) }
        }

        var mayCapture: Set<String> = nativeFns
        var calleesByFn: [String: Set<String>] = [:]
        for entry in definedFns {
            let (direct, callees) = scanDirectPointerCaptureAndCallees(
                entry.decl,
                owner: entry.owner,
                sig: checked.functionTypes[entry.name],
                definedNames: definedNames,
                nativeFns: nativeFns
            )
            if direct { mayCapture.insert(entry.name) }
            if !callees.isEmpty { calleesByFn[entry.name] = callees }
        }
        var changed = true
        while changed {
            changed = false
            for (fnName, callees) in calleesByFn where !mayCapture.contains(fnName) {
                if callees.contains(where: { mayCapture.contains($0) }) {
                    mayCapture.insert(fnName)
                    changed = true
                }
            }
        }
        return mayCapture
    }

    private static func scanDirectPointerCaptureAndCallees(
        _ fn: FunctionDecl,
        owner: String?,
        sig: FunctionSignature?,
        definedNames: Set<String>,
        nativeFns: Set<String>
    ) -> (directCapture: Bool, callees: Set<String>) {
        var direct = false
        if let ret = sig?.returnType, case .span = ret.unwrappedSecret { direct = true }
        var callees: Set<String> = []
        let builtinStaticBases: Set<String> = [
            "StackBuf", "HeapBuf", "RawBuf", "ConstantTime", "Bits", "Math",
            "Simd2", "Simd4", "Simd16", "Atomic", "Mutex"
        ]
        ExprWalker.visitAll(
            fn.body,
            onStmt: { stmt in
                if case .asyncLetBind = stmt { direct = true }
            },
            onExpr: { expr in
                switch expr {
                    case .closure:
                        direct = true
                    case .member(.ident("TaskGroup"), _):
                        direct = true
                    case .member(.ident("RawBuf"), let m)
                    where m == "pointerToU64" || m == "makeSpan" || m == "makeSpanU32" || m == "makeSpanU64":
                        direct = true
                    case .member(_, "ptr"):
                        direct = true
                    case .call(.ident(let name), _, _):
                        if nativeFns.contains(name) {
                            direct = true
                        } else if let owner, definedNames.contains("\(owner).\(name)") {
                            callees.insert("\(owner).\(name)")
                        } else if definedNames.contains(name) {
                            callees.insert(name)
                        } else if name.first?.isUppercase != true {
                            // External or indirect call — conservatively treat as potentially capturing.
                            direct = true
                        }
                    case .call(.member(.ident(let base), let m), _, _):
                        let q = "\(base).\(m)"
                        if builtinStaticBases.contains(base) {
                            break
                        } else if definedNames.contains(q) {
                            callees.insert(q)
                        } else if let owner, definedNames.contains("\(owner).\(m)") {
                            callees.insert("\(owner).\(m)")
                        } else {
                            // Instance method or external call — collect any matching defined method by suffix,
                            // or conservatively mark direct capture if unknown.
                            let matches = definedNames.filter { $0.hasSuffix(".\(m)") }
                            if matches.isEmpty { direct = true } else { callees.formUnion(matches) }
                        }
                    case .call:
                        direct = true
                    default:
                        break
                }
            }
        )
        return (direct, callees)
    }

    static func bindFunctionParams(
        fn: FunctionDecl,
        sig: FunctionSignature,
        layouts: [String: StructLayout],
        enums: [String: EnumLayout],
        mayCapturePointers: Bool,
        into ir: inout IRBuilder
    ) -> [String] {
        var paramDecls: [String] = []
        let capAttr = mayCapturePointers ? "" : " nocapture"
        for (param, ty) in zip(fn.params, sig.params) {
            if param.isGhost { continue }  // 0-graded ghost parameter: erased completely from native ABI!
            if param.name == "self" {
                let isActorSelf = structTypeName(ty).map({ layouts[$0]?.isActor == true }) == true
                let attr =
                    (param.mode == .mut || isActorSelf)
                    ? "ptr noalias nonnull\(capAttr)"
                    : "ptr readonly nonnull\(capAttr)"
                paramDecls.append("\(attr) %self")
                ir.locals["self"] = LocalSlot(irName: "%self", type: ty, isPointer: true, lenName: nil)
            } else if case .span = ty.unwrappedSecret {
                let (pName, lName) = ("%\(param.name).ptr", "%\(param.name).count")
                let mutAttr = param.mode == .mut ? "" : " readonly"
                paramDecls.append("ptr\(capAttr)\(mutAttr) \(pName)")
                paramDecls.append("i64 noundef \(lName)")
                ir.locals[param.name] = LocalSlot(irName: pName, type: ty, isPointer: false, lenName: lName)
            } else if param.mode == .mut {
                let pName = "%\(param.name)"
                paramDecls.append("ptr noalias nonnull\(capAttr) \(pName)")
                ir.locals[param.name] = LocalSlot(irName: pName, type: ty, isPointer: true, lenName: nil)
            } else if let sName = structTypeName(ty), isConcreteStruct(sName, layouts: layouts) || enums[sName] != nil {
                let (pName, tyIR) = ("%\(param.name).arg", llvmType(ty, layouts: layouts, enumLayouts: enums))
                paramDecls.append("\(tyIR) \(pName)")
                let slot = ir.fresh("\(param.name)_slot")
                ir.emit("\(slot) = alloca \(tyIR)")
                ir.emit("store \(tyIR) \(pName), ptr \(slot)")
                ir.locals[param.name] = LocalSlot(irName: slot, type: ty, isPointer: true, lenName: nil)
            } else {
                let pName = "%\(param.name)"
                let irTy = llvmType(ty, layouts: layouts, enumLayouts: enums)
                let scalarAttr = (ty.portableBitWidth != nil || ty.unwrappedSecret == .bool) ? " noundef" : ""
                paramDecls.append("\(irTy)\(scalarAttr) \(pName)")
                ir.locals[param.name] = LocalSlot(irName: pName, type: ty, isPointer: false, lenName: nil)
            }
        }
        return paramDecls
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
                case .call(.member(.ident("RawBuf"), let m), _, _)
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
            case .call(.member(.ident("RawBuf"), let m), _, _)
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
        if case .span = type.unwrappedSecret { return "{ ptr, i64 }" }
        return llvmType(type, layouts: layouts, enumLayouts: enumLayouts)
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
        ir.emit("\(p) = extractvalue { ptr, i64 } \(agg), 0")
        ir.emit("\(l) = extractvalue { ptr, i64 } \(agg), 1")
        return (p, l, elemTy)
    }

    static func emitReturnStmt(_ expr: Expr?, into ir: inout IRBuilder) {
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
            ir.emit("\(loaded) = load { ptr, i64 }, ptr \(slot.irName)")
            ir.emit("\(p) = extractvalue { ptr, i64 } \(loaded), 0")
            ir.emit("\(l) = extractvalue { ptr, i64 } \(loaded), 1")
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
        ir.emit("\(slot) = alloca { ptr, i64 }")
        ir.emit("\(a1) = insertvalue { ptr, i64 } undef, ptr \(ptr), 0")
        ir.emit("\(a2) = insertvalue { ptr, i64 } \(a1), i64 \(len), 1")
        ir.emit("store { ptr, i64 } \(a2), ptr \(slot)")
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
        let idxRaw = emitExpr(idx, hint: .usize, into: &ir)
        let idx64 = coerceValue(idxRaw, from: inferExprType(idx, ir: ir, hint: .usize), to: .usize, into: &ir)
        if ir.emitRuntimeChecks, let lenName = baseLen {
            let inBounds = ir.fresh("oob_ok")
            ir.emit("\(inBounds) = icmp ult i64 \(idx64), \(lenName)")
            emitTrapGuard(cond: inBounds, into: &ir)
        }
        let valRaw = emitExpr(val, hint: elemTy, into: &ir)
        let valCoerced = coerceValue(valRaw, from: inferExprType(val, ir: ir, hint: elemTy), to: elemTy, into: &ir)
        let elemStr = llvmType(elemTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let gep = ir.fresh("gep")
        ir.emit("\(gep) = getelementptr inbounds \(elemStr), ptr \(basePtr), i64 \(idx64)")
        if let width = elemTy.portableBitWidth {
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
}
