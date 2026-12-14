internal import AlCheck
internal import AlParse

extension LLVMEmitter {
    /// Evaluates a `Span<T>` identifier, string literal (`"Hello"`), `string.utf8` view, or zero-copy slice
    /// (`buf[lo..hi]`, `buf[lo..=hi]`, `buf[..hi]`, `buf[lo..]`, `buf[..]`, including nested slices)
    /// into its `(ptr, len, elemTy)` LLVM IR values.
    static func emitObservableVersionBump(
        typeName: String,
        slotPtr: String,
        layout: StructLayout,
        fieldIndex: Int,
        into ir: inout IRBuilder
    ) {
        if let vIdx = layout.fieldIndex("__obs_version") {
            let vGep = ir.fresh("obs_vgep")
            let vCur = ir.fresh("obs_vcur")
            let vNext = ir.fresh("obs_vnext")
            ir.emit("\(vGep) = getelementptr inbounds %struct.\(typeName), ptr \(slotPtr), i32 0, i32 \(vIdx)")
            ir.emit("\(vCur) = load i64, ptr \(vGep)")
            ir.emit("\(vNext) = add i64 \(vCur), 1")
            ir.emit("store i64 \(vNext), ptr \(vGep)")
        }
        if let mIdx = layout.fieldIndex("__obs_dirty_mask"), fieldIndex < 64 {
            let mGep = ir.fresh("obs_mgep")
            let mCur = ir.fresh("obs_mcur")
            let mNext = ir.fresh("obs_mnext")
            ir.emit("\(mGep) = getelementptr inbounds %struct.\(typeName), ptr \(slotPtr), i32 0, i32 \(mIdx)")
            ir.emit("\(mCur) = load i64, ptr \(mGep)")
            ir.emit("\(mNext) = or i64 \(mCur), \(UInt64(1) << UInt64(fieldIndex))")
            ir.emit("store i64 \(mNext), ptr \(mGep)")
        }
    }

    static func emitSpanAggregate(
        _ expr: Expr,
        expectedElemType: AlType?,
        into ir: inout IRBuilder
    ) -> String {
        guard let (sPtr, sLen, _) = emitSpanPair(expr, expectedElemType: expectedElemType, into: &ir) else {
            return "zeroinitializer"
        }
        let sp1 = ir.fresh("sp")
        let sp2 = ir.fresh("sp")
        ir.emit("\(sp1) = insertvalue { ptr, i64 } undef, ptr \(sPtr), 0")
        ir.emit("\(sp2) = insertvalue { ptr, i64 } \(sp1), i64 \(sLen), 1")
        return sp2
    }

    static func emitSpanPair(
        _ expr: Expr,
        expectedElemType: AlType? = nil,
        into ir: inout IRBuilder
    ) -> (ptr: String, len: String, elemTy: AlType)? {
        switch expr {
            case .ident(let sName):
                guard let slot = ir.locals[sName],
                    case .span(let elemTy) = slot.type.unwrappedSecret
                else { return nil }
                return (slot.irName, slot.lenName ?? "0", elemTy)
            case .stringLit(let raw):
                let (sym, byteLen) = ir.stringPool.internWithLength(raw)
                return (sym, "\(byteLen)", .u8)
            case .arrayLit(let elems) where !elems.isEmpty:
                guard let constVals = extractConstScalarInts(elems) else { return nil }
                let elemTy = expectedElemType ?? .u64
                let (sym, count) = ir.stringPool.internConstArray(elemTy: elemTy, values: constVals)
                return (sym, "\(count)", elemTy)
            case .member(let base, let field) where field == "utf8":
                if let pair = emitSpanPair(base, expectedElemType: expectedElemType, into: &ir) { return pair }
                return emitStringUtf8SpanPair(base, into: &ir)
            case .member(let base, let field):
                return emitStructSpanFieldPair(base: base, field: field, into: &ir)
            case .call(.member(.ident("RawBuf"), let method), _, let args)
            where method == "makeSpan" || method == "makeSpanU32" || method == "makeSpanU64":
                guard args.count >= 2 else { return nil }
                let ptrVal = emitExpr(args[0].value, hint: .structType("Str"), into: &ir)
                let rawLen = emitExpr(args[1].value, hint: .usize, into: &ir)
                let lenVal = coerceValue(
                    rawLen,
                    from: inferExprType(args[1].value, ir: ir, hint: .usize),
                    to: .usize,
                    into: &ir
                )
                let elemTy: AlType = method == "makeSpanU64" ? .u64 : (method == "makeSpanU32" ? .u32 : .u8)
                return (ptrVal, lenVal, elemTy)
            case .slice(let base, let startExpr, let endExpr, let inclusive):
                return emitSliceSpanPair(
                    base: base,
                    startExpr: startExpr,
                    endExpr: endExpr,
                    inclusive: inclusive,
                    into: &ir
                )
            case .ifExpr(let cond, let thenB, let elseB?):
                let tSpan = thenB.trailingExpr.map { exprProducesSpan($0, ir: ir) } ?? false
                let eSpan = elseB.trailingExpr.map { exprProducesSpan($0, ir: ir) } ?? false
                guard tSpan || eSpan else { return nil }
                return emitIfSpanPair(
                    cond: cond,
                    thenB: thenB,
                    elseB: elseB,
                    expectedElemType: expectedElemType,
                    into: &ir
                )
            case .switchExpr(let subject, let arms):
                guard arms.contains(where: { $0.body.trailingExpr.map { exprProducesSpan($0, ir: ir) } == true }) else {
                    return nil
                }
                return emitSwitchSpanPair(
                    subject: subject,
                    arms: arms,
                    expectedElemType: expectedElemType,
                    into: &ir
                )
            case .block(let b):
                guard let trail = b.trailingExpr, exprProducesSpan(trail, ir: ir) else { return nil }
                for stmt in b.statements { emitStmt(stmt, retType: .void, into: &ir) }
                return emitSpanPair(trail, expectedElemType: expectedElemType, into: &ir)
            default:
                return nil
        }
    }

    private static func exprProducesSpan(_ expr: Expr, ir: IRBuilder) -> Bool {
        switch expr {
            case .ident(let n):
                if let slot = ir.locals[n], case .span = slot.type.unwrappedSecret { return true }
                return false
            case .stringLit, .slice:
                return true
            case .member(let base, let field):
                if field == "utf8" { return true }
                let baseTy = inferExprType(base, ir: ir, hint: .void)
                if let owner = structTypeName(baseTy),
                    let f = ir.structLayouts[owner]?.field(field),
                    case .span = f.type.unwrappedSecret
                {
                    return true
                }
                return false
            case .ifExpr(_, let t, let e?):
                return (t.trailingExpr.map { exprProducesSpan($0, ir: ir) } ?? false)
                    || (e.trailingExpr.map { exprProducesSpan($0, ir: ir) } ?? false)
            case .switchExpr(_, let arms):
                return arms.contains { $0.body.trailingExpr.map { exprProducesSpan($0, ir: ir) } == true }
            case .block(let b):
                return b.trailingExpr.map { exprProducesSpan($0, ir: ir) } ?? false
            default:
                return false
        }
    }

    private static func emitIfSpanPair(
        cond: Expr,
        thenB: BlockExpr,
        elseB: BlockExpr,
        expectedElemType: AlType?,
        into ir: inout IRBuilder
    ) -> (ptr: String, len: String, elemTy: AlType)? {
        let slot = ir.fresh("if_sp")
        ir.emit("\(slot) = alloca { ptr, i64 }")
        ir.emit("store { ptr, i64 } zeroinitializer, ptr \(slot)")
        let condVal = emitExpr(cond, hint: .bool, into: &ir)
        let thenLbl = ir.freshLabel("sp_then")
        let elseLbl = ir.freshLabel("sp_else")
        let mergeLbl = ir.freshLabel("sp_end")
        var resolvedElem = expectedElemType ?? .u8

        ir.emitTerminator("br i1 \(condVal), label %\(thenLbl), label %\(elseLbl)")
        ir.label(thenLbl)
        for s in thenB.statements { emitStmt(s, retType: ir.currentReturnType, into: &ir) }
        if !ir.terminated {
            if let tExpr = thenB.trailingExpr,
                let (tp, tl, tElem) = emitSpanPair(tExpr, expectedElemType: expectedElemType, into: &ir)
            {
                resolvedElem = tElem
                let a1 = ir.fresh("sp")
                let a2 = ir.fresh("sp")
                ir.emit("\(a1) = insertvalue { ptr, i64 } undef, ptr \(tp), 0")
                ir.emit("\(a2) = insertvalue { ptr, i64 } \(a1), i64 \(tl), 1")
                ir.emit("store { ptr, i64 } \(a2), ptr \(slot)")
            }
            ir.emitTerminator("br label %\(mergeLbl)")
        }

        ir.label(elseLbl)
        for s in elseB.statements { emitStmt(s, retType: ir.currentReturnType, into: &ir) }
        if !ir.terminated {
            if let eExpr = elseB.trailingExpr,
                let (ep, el, eElem) = emitSpanPair(eExpr, expectedElemType: resolvedElem, into: &ir)
            {
                resolvedElem = eElem
                let b1 = ir.fresh("sp")
                let b2 = ir.fresh("sp")
                ir.emit("\(b1) = insertvalue { ptr, i64 } undef, ptr \(ep), 0")
                ir.emit("\(b2) = insertvalue { ptr, i64 } \(b1), i64 \(el), 1")
                ir.emit("store { ptr, i64 } \(b2), ptr \(slot)")
            }
            ir.emitTerminator("br label %\(mergeLbl)")
        }

        ir.label(mergeLbl)
        let loaded = ir.fresh("if_spv")
        let p = ir.fresh("sp_ptr")
        let l = ir.fresh("sp_len")
        ir.emit("\(loaded) = load { ptr, i64 }, ptr \(slot)")
        ir.emit("\(p) = extractvalue { ptr, i64 } \(loaded), 0")
        ir.emit("\(l) = extractvalue { ptr, i64 } \(loaded), 1")
        return (p, l, resolvedElem)
    }

    private struct SwitchSpanDisc {
        let val: String
        let irTy: String
        let enumName: String?
        let enumVal: String?
        let enumLayout: EnumLayout?
    }

    private static func emitSwitchSpanMatchTag(subject: Expr, into ir: inout IRBuilder) -> SwitchSpanDisc {
        let subTy: AlType = isLiteralOnly(subject) ? .i64 : inferExprType(subject, ir: ir, hint: .i64)
        let enumName: String? =
            switch subTy.unwrappedSecret {
                case .enumType(let n) where ir.enumLayouts[n] != nil: n
                case .structType(let n) where ir.enumLayouts[n] != nil: n
                default: nil
            }
        if let eName = enumName, let layout = ir.enumLayouts[eName] {
            let eVal = emitExpr(subject, hint: .enumType(eName), into: &ir)
            let tag = ir.fresh("swsp_tag")
            ir.emit("\(tag) = extractvalue %enum.\(eName) \(eVal), 0")
            return SwitchSpanDisc(val: tag, irTy: "i8", enumName: eName, enumVal: eVal, enumLayout: layout)
        }
        let subVal = emitExpr(subject, hint: subTy, into: &ir)
        let subIR = llvmType(subTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        return SwitchSpanDisc(val: subVal, irTy: subIR, enumName: nil, enumVal: nil, enumLayout: nil)
    }

    private static func emitSwitchSpanArmCondition(
        arm: SwitchArm,
        disc: SwitchSpanDisc,
        bodyLbl: String,
        nextLbl: String,
        into ir: inout IRBuilder
    ) {
        let isWild = arm.isDefault || arm.patterns.contains { if case .wildcard = $0 { true } else { false } }
        if isWild && arm.guardExpr == nil {
            ir.emitTerminator("br label %\(bodyLbl)")
            return
        }
        var cond = isWild ? "true" : "false"
        for pat in arm.patterns {
            let v: Int64? =
                switch pat {
                    case .intLit(let n): n
                    case .charLit(let c): Int64(c)
                    case .enumCase(let cName, _): disc.enumLayout?.case(cName)?.tag
                    case .wildcard: nil
                }
            guard let v else { continue }
            let eq = ir.fresh("swsp_eq")
            ir.emit("\(eq) = icmp eq \(disc.irTy) \(disc.val), \(v)")
            if cond == "false" {
                cond = eq
            } else {
                let orV = ir.fresh("swsp_or")
                ir.emit("\(orV) = or i1 \(cond), \(eq)")
                cond = orV
            }
        }
        if let guardExpr = arm.guardExpr {
            let gLbl = ir.freshLabel("swsp_grd")
            ir.emitTerminator("br i1 \(cond), label %\(gLbl), label %\(nextLbl)")
            ir.label(gLbl)
            let gVal = emitExpr(guardExpr, hint: .bool, into: &ir)
            ir.emitTerminator("br i1 \(gVal), label %\(bodyLbl), label %\(nextLbl)")
        } else {
            ir.emitTerminator("br i1 \(cond), label %\(bodyLbl), label %\(nextLbl)")
        }
    }

    private static func emitSwitchSpanPair(
        subject: Expr,
        arms: [SwitchArm],
        expectedElemType: AlType?,
        into ir: inout IRBuilder
    ) -> (ptr: String, len: String, elemTy: AlType)? {
        let slot = ir.fresh("sw_sp")
        ir.emit("\(slot) = alloca { ptr, i64 }")
        ir.emit("store { ptr, i64 } zeroinitializer, ptr \(slot)")
        let disc = emitSwitchSpanMatchTag(subject: subject, into: &ir)
        let endLbl = ir.freshLabel("swsp_end")
        var resolvedElem = expectedElemType ?? .u8

        for arm in arms {
            let bodyLbl = ir.freshLabel("swsp_arm")
            let nextLbl = ir.freshLabel("swsp_nxt")
            emitSwitchSpanArmCondition(arm: arm, disc: disc, bodyLbl: bodyLbl, nextLbl: nextLbl, into: &ir)
            ir.label(bodyLbl)
            let savedLocals = ir.locals
            if let eName = disc.enumName, let eVal = disc.enumVal, let layout = disc.enumLayout,
                case .enumCase(let cName, let bindings)? = arm.patterns.first,
                let bindName = bindings.first,
                let cLayout = layout.case(cName),
                let pTy = cLayout.payloadType
            {
                bindEnumCasePayload(
                    enumName: eName,
                    subVal: eVal,
                    bindName: bindName,
                    payloadType: pTy,
                    into: &ir
                )
            }
            for s in arm.body.statements { emitStmt(s, retType: ir.currentReturnType, into: &ir) }
            if !ir.terminated {
                if let tExpr = arm.body.trailingExpr,
                    let (ap, al, aElem) = emitSpanPair(tExpr, expectedElemType: expectedElemType, into: &ir)
                {
                    resolvedElem = aElem
                    let a1 = ir.fresh("sp")
                    let a2 = ir.fresh("sp")
                    ir.emit("\(a1) = insertvalue { ptr, i64 } undef, ptr \(ap), 0")
                    ir.emit("\(a2) = insertvalue { ptr, i64 } \(a1), i64 \(al), 1")
                    ir.emit("store { ptr, i64 } \(a2), ptr \(slot)")
                }
                ir.emitTerminator("br label %\(endLbl)")
            }
            ir.locals = savedLocals
            ir.label(nextLbl)
        }
        ir.emitTerminator("br label %\(endLbl)")
        ir.label(endLbl)
        let loaded = ir.fresh("sw_spv")
        let p = ir.fresh("sp_ptr")
        let l = ir.fresh("sp_len")
        ir.emit("\(loaded) = load { ptr, i64 }, ptr \(slot)")
        ir.emit("\(p) = extractvalue { ptr, i64 } \(loaded), 0")
        ir.emit("\(l) = extractvalue { ptr, i64 } \(loaded), 1")
        return (p, l, resolvedElem)
    }

    private static func emitStructSpanFieldPair(
        base: Expr,
        field: String,
        into ir: inout IRBuilder
    ) -> (ptr: String, len: String, elemTy: AlType)? {
        let baseTy = inferExprType(base, ir: ir, hint: .void)
        guard let owner = structTypeName(baseTy),
            let layout = ir.structLayouts[owner],
            let idx = layout.fieldIndex(field),
            case .span(let elemTy) = layout.fields[idx].type.unwrappedSecret,
            isConcreteStruct(owner, layouts: ir.structLayouts)
        else { return nil }
        let spanAgg: String
        if case .ident(let baseName) = base, let slot = ir.locals[baseName] {
            if slot.isPointer {
                let gep = ir.fresh("spf_p")
                let loaded = ir.fresh("spf_v")
                ir.emit("\(gep) = getelementptr inbounds %struct.\(owner), ptr \(slot.irName), i32 0, i32 \(idx)")
                ir.emit("\(loaded) = load { ptr, i64 }, ptr \(gep)")
                spanAgg = loaded
            } else {
                let ext = ir.fresh("spf_v")
                ir.emit("\(ext) = extractvalue %struct.\(owner) \(slot.irName), \(idx)")
                spanAgg = ext
            }
        } else {
            let raw = emitExpr(base, hint: baseTy, into: &ir)
            let ext = ir.fresh("spf_v")
            ir.emit("\(ext) = extractvalue %struct.\(owner) \(raw), \(idx)")
            spanAgg = ext
        }
        let p = ir.fresh("sp_ptr")
        let l = ir.fresh("sp_len")
        ir.emit("\(p) = extractvalue { ptr, i64 } \(spanAgg), 0")
        ir.emit("\(l) = extractvalue { ptr, i64 } \(spanAgg), 1")
        return (p, l, elemTy)
    }

    private static func extractConstScalarInts(_ elems: [Expr]) -> [Int64]? {
        var vals: [Int64] = []
        vals.reserveCapacity(elems.count)
        for e in elems {
            switch e {
                case .intLit(let v): vals.append(v)
                case .charLit(let c): vals.append(Int64(c))
                case .boolLit(let b): vals.append(b ? 1 : 0)
                case .unary(.neg, .intLit(let v)): vals.append(-v)
                default: return nil
            }
        }
        return vals
    }

    private static func emitSliceSpanPair(
        base: Expr,
        startExpr: Expr?,
        endExpr: Expr?,
        inclusive: Bool,
        into ir: inout IRBuilder
    ) -> (ptr: String, len: String, elemTy: AlType)? {
        guard let (basePtr, baseLen, elemTy) = emitSpanPair(base, into: &ir) else { return nil }
        let loVal: String
        if let startExpr {
            let raw = emitExpr(startExpr, hint: .usize, into: &ir)
            loVal = coerceValue(raw, from: inferExprType(startExpr, ir: ir, hint: .usize), to: .usize, into: &ir)
        } else {
            loVal = "0"
        }
        let rawHi: String
        if let endExpr {
            let raw = emitExpr(endExpr, hint: .usize, into: &ir)
            rawHi = coerceValue(raw, from: inferExprType(endExpr, ir: ir, hint: .usize), to: .usize, into: &ir)
        } else {
            rawHi = baseLen
        }
        let effHi: String
        if inclusive {
            let inc = ir.fresh("slice_hi")
            ir.emit("\(inc) = add i64 \(rawHi), 1")
            effHi = inc
        } else {
            effHi = rawHi
        }
        if ir.emitRuntimeChecks {
            let ordOk = ir.fresh("slice_ord")
            let hiOk = ir.fresh("slice_bnd")
            let bothOk = ir.fresh("slice_ok")
            ir.emit("\(ordOk) = icmp ule i64 \(loVal), \(effHi)")
            ir.emit("\(hiOk) = icmp ule i64 \(effHi), \(baseLen)")
            ir.emit("\(bothOk) = and i1 \(ordOk), \(hiOk)")
            emitTrapGuard(cond: bothOk, into: &ir)
        }
        let elemStr = llvmType(elemTy)
        let newPtr = ir.fresh("slice_ptr")
        let newLen = ir.fresh("slice_len")
        ir.emit("\(newPtr) = getelementptr inbounds \(elemStr), ptr \(basePtr), i64 \(loVal)")
        ir.emit("\(newLen) = sub i64 \(effHi), \(loVal)")
        return (newPtr, newLen, elemTy)
    }

    /// Zero-copy `string.utf8` view: supports both 24-byte inline SSO (`byteCapacity & 0x8000_0000_0000_0000 != 0`)
    /// and heap-backed `String` (as well as `Array` with `dataPtr`/`elementCount`).
    private static func emitStringUtf8SpanPair(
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
