internal import AlCheck
internal import AlParse

extension LLVMEmitter {
    /// Evaluates a `Span<T>` identifier, string literal (`"Hello"`), `string.utf8` view, or zero-copy slice
    /// (`buf[lo..hi]`, `buf[lo..=hi]`, `buf[..hi]`, `buf[lo..]`, `buf[..]`, including nested slices)
    /// into its `(ptr, len, elemTy)` LLVM IR values.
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
            default:
                return nil
        }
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
