internal import AlCheck
internal import AlParse

extension LLVMEmitter {
    static func emitBlock(
        _ block: BlockExpr,
        targetType: AlType,
        fnReturnType: AlType? = nil,
        scoped: Bool = true,
        into ir: inout IRBuilder
    ) -> String {
        let retTy = fnReturnType ?? targetType
        // A binding that shadows an outer name ends with the block: the outer name is read from its own slot again
        // afterwards. (Names new to the block stay in the table, as the callers that infer a result type from the
        // block's final expression read them; a function or test body is not scoped at all: nothing follows it.)
        let outerLocals = scoped ? ir.locals : [:]
        defer {
            for (name, slot) in outerLocals where ir.locals[name]?.irName != slot.irName { ir.locals[name] = slot }
        }
        ir.deferScopes.append([])
        ir.asyncLetScopes.append([])
        for stmt in block.statements {
            if ir.terminated { break }
            emitStmt(stmt, retType: retTy, into: &ir)
        }
        var result = "0"
        if !ir.terminated, let trailing = block.trailingExpr {
            if case .span(let elemTy) = targetType.unwrappedSecret {
                result = emitSpanAggregate(trailing, expectedElemType: elemTy, into: &ir)
            } else if case .ifExpr(let cond, let thenB, let elseB) = trailing {
                if elseB == nil || targetType == .void {
                    emitIfStmt(cond: cond, thenB: thenB, elseB: elseB, retType: retTy, into: &ir)
                } else if let elseB, !thenB.statements.isEmpty || !elseB.statements.isEmpty {
                    result = emitIfValue(
                        cond: cond,
                        thenB: thenB,
                        elseB: elseB,
                        targetType: targetType,
                        fnReturnType: retTy,
                        into: &ir
                    )
                } else {
                    result = emitExpr(trailing, hint: targetType, into: &ir)
                }
            } else {
                result = emitExpr(trailing, hint: targetType, into: &ir)
            }
        }
        let scopeDefers = ir.deferScopes.popLast() ?? []
        let scopeAsyncLets = ir.asyncLetScopes.popLast() ?? []
        if !ir.terminated {
            for handle in scopeAsyncLets.reversed() {
                emitAsyncLetJoinOnly(handle: handle, into: &ir)
            }
            for entry in scopeDefers.reversed() where !entry.onError {
                emitDeferEntry(entry, retType: retTy, into: &ir)
            }
        }
        return result
    }

    static func emitMutArgPointer(_ expr: Expr, expectedType: AlType, into ir: inout IRBuilder) -> String {
        let target: Expr
        if case .mutExpr(let inner) = expr {
            target = inner
        } else {
            target = expr
        }
        if case .ident(let varName) = target, let slot = ir.locals[varName], slot.isPointer {
            return slot.irName
        }
        if let place = emitFieldPlacePointer(target, into: &ir) { return place.pointer }
        let rawVal = emitExpr(target, hint: expectedType, into: &ir)
        let coerced = coerceValue(
            rawVal,
            from: inferExprType(target, ir: ir, hint: expectedType),
            to: expectedType,
            into: &ir
        )
        let tyIR = llvmType(expectedType, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let tmp = ir.fresh("mut_tmp")
        ir.emit("\(tmp) = alloca \(tyIR)")
        ir.emit("store \(tyIR) \(coerced), ptr \(tmp)")
        return tmp
    }

    /// The address of a stored-field place `root.f.g...` whose root is a pointer local: every step is a GEP into the
    /// same storage, so a callee writing through it writes the caller's field (`inout s.r.w`), never a copy.
    static func emitFieldPlacePointer(_ expr: Expr, into ir: inout IRBuilder) -> (pointer: String, type: AlType)? {
        switch expr {
            case .ident(let name):
                guard let slot = ir.locals[name], slot.isPointer else { return nil }
                return (slot.irName, slot.type)
            case .member(let base, let fieldName):
                guard let parent = emitFieldPlacePointer(base, into: &ir),
                    let sName = structTypeName(parent.type),
                    let layout = ir.structLayouts[sName],
                    isConcreteStruct(sName, layouts: ir.structLayouts),
                    let fIdx = layout.fieldIndex(fieldName)
                else { return nil }
                let fPtr = ir.fresh("mut_fp")
                ir.emit("\(fPtr) = getelementptr inbounds %struct.\(sName), ptr \(parent.pointer), i32 0, i32 \(fIdx)")
                return (fPtr, layout.fields[fIdx].type)
            default:
                return nil
        }
    }

    static func emitAllActiveDefers(retType: AlType, into ir: inout IRBuilder) {
        emitActiveDefers(fromDepth: 0, isErrorPath: false, retType: retType, into: &ir)
    }

    static func emitStmt(_ stmt: Stmt, retType: AlType, into ir: inout IRBuilder) {
        switch stmt {
            case .letBind(let name, let tyExpr, let val):
                // `let b = StackBuf.alloc(n)` binds a buffer exactly like `var` does (the span is immutable, not the bytes).
                if emitBufferBindingIfNeeded(name: name, val: val, into: &ir) { return }
                let expectedSpanElem: AlType? =
                    if case .named("Span", let args) = tyExpr, let first = args.first {
                        resolveTypeExpr(first)
                    } else {
                        nil
                    }
                if let (sPtr, sLen, elemTy) = emitSpanPair(val, expectedElemType: expectedSpanElem, into: &ir) {
                    ir.locals[name] = LocalSlot(irName: sPtr, type: .span(elemTy), isPointer: false, lenName: sLen)
                    return
                }
                let ty = tyExpr.map(resolveTypeExpr) ?? inferExprType(val, ir: ir, hint: retType)
                let rhs = emitExpr(val, hint: ty, into: &ir)
                let coerced = coerceValue(rhs, from: inferExprType(val, ir: ir, hint: ty), to: ty, into: &ir)
                if let sName = structTypeName(ty),
                    isConcreteStruct(sName, layouts: ir.structLayouts) || ir.enumLayouts[sName] != nil
                {
                    let ptr = ir.fresh("\(name)_slot")
                    let tyIR = llvmType(ty, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
                    ir.emit("\(ptr) = alloca \(tyIR)")
                    ir.emit("store \(tyIR) \(coerced), ptr \(ptr)")
                    ir.locals[name] = LocalSlot(irName: ptr, type: ty, isPointer: true, lenName: nil)
                } else {
                    ir.locals[name] = LocalSlot(irName: coerced, type: ty, isPointer: false, lenName: nil)
                }

            case .asyncLetBind(let name, let tyExpr, let val):
                let ty = tyExpr.map(resolveTypeExpr) ?? inferExprType(val, ir: ir, hint: retType)
                emitAsyncLetSpawn(name: name, type: ty, value: val, into: &ir)

            case .ghostBind:
                return  // 0-graded ghost binding: erased at native LLVM codegen!

            case .varBind(let name, let tyExpr, let val):
                emitVarBindStmt(name: name, tyExpr: tyExpr, val: val, retType: retType, into: &ir)

            case .assign(let target, let op, let val):
                emitAssign(target: target, op: op, val: val, into: &ir)

            case .memberAssign(let target, let field, let op, let val):
                emitMemberAssign(target: target, fieldName: field, op: op, val: val, into: &ir)

            case .indexAssign(let target, let idx, let val):
                emitIndexAssign(target: target, idx: idx, val: val, into: &ir)

            case .returnStmt(let expr):
                emitReturnStmt(expr, into: &ir)

            case .throwStmt(let expr):
                emitThrowStmt(expr, into: &ir)

            case .breakStmt:
                emitLoopJump(isBreak: true, retType: retType, into: &ir)

            case .continueStmt:
                emitLoopJump(isBreak: false, retType: retType, into: &ir)

            case .forRange(let loop):
                emitForRange(loop, retType: retType, into: &ir)

            case .forIn(let loop):
                emitForIn(loop, retType: retType, into: &ir)

            case .forCond(let loop):
                emitForCond(loop, retType: retType, into: &ir)

            case .deferStmt(let onError, let errorBinding, let body):
                if !ir.deferScopes.isEmpty {
                    ir.deferScopes[ir.deferScopes.count - 1]
                        .append(
                            DeferEntry(onError: onError, errorBinding: errorBinding, body: body)
                        )
                }

            case .expr(let expr):
                if case .ifExpr(let cond, let thenB, let elseB) = expr {
                    emitIfStmt(cond: cond, thenB: thenB, elseB: elseB, retType: retType, into: &ir)
                } else if case .doCatch(let body, let binding, let catchBody) = expr {
                    _ = emitDoCatch(body: body, errorBinding: binding, catchBody: catchBody, hint: .void, into: &ir)
                } else if case .switchExpr = expr {
                    _ = emitExpr(expr, hint: .void, into: &ir)
                } else {
                    _ = emitExpr(expr, hint: retType, into: &ir)
                }
        }
    }

    private static func emitLoopJump(isBreak: Bool, retType: AlType, into ir: inout IRBuilder) {
        guard let loop = ir.loopStack.last else { return }
        emitActiveDefers(fromDepth: loop.deferDepth, isErrorPath: false, retType: retType, into: &ir)
        ir.emitTerminator("br label %\(isBreak ? loop.breakLabel : loop.continueLabel)")
    }

    private static func emitVarBindStmt(
        name: String,
        tyExpr: TypeExpr?,
        val: Expr,
        retType: AlType,
        into ir: inout IRBuilder
    ) {
        if emitBufferBindingIfNeeded(name: name, val: val, into: &ir) {
            if let cur = ir.locals[name], case .span(let elemTy) = cur.type.unwrappedSecret, !cur.isPointer {
                if !ir.reassignedBindings.contains(name) {
                    // Handle is never reassigned (`var buf = StackBuf.alloc(N)`): keep direct SSA ptr+len.
                    return
                }
                storeVarSpanSlot(name: name, ptr: cur.irName, len: cur.lenName ?? "0", elemTy: elemTy, into: &ir)
            }
            return
        }
        let expectedSpanElem: AlType? =
            if case .named("Span", let args) = tyExpr, let first = args.first {
                resolveTypeExpr(first)
            } else {
                nil
            }
        if let (sPtr, sLen, elemTy) = emitSpanPair(val, expectedElemType: expectedSpanElem, into: &ir) {
            if !ir.reassignedBindings.contains(name) {
                ir.locals[name] = LocalSlot(irName: sPtr, type: .span(elemTy), isPointer: false, lenName: sLen)
            } else {
                storeVarSpanSlot(name: name, ptr: sPtr, len: sLen, elemTy: elemTy, into: &ir)
            }
            return
        }
        let ty = tyExpr.map(resolveTypeExpr) ?? inferExprType(val, ir: ir, hint: retType)
        let ptr = ir.fresh("\(name)_slot")
        let tyIR = llvmType(ty, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        ir.emit("\(ptr) = alloca \(tyIR)")
        let initVal = emitExpr(val, hint: ty, into: &ir)
        let coerced = coerceValue(initVal, from: inferExprType(val, ir: ir, hint: ty), to: ty, into: &ir)
        ir.emit("store \(tyIR) \(coerced), ptr \(ptr)")
        ir.locals[name] = LocalSlot(irName: ptr, type: ty, isPointer: true, lenName: nil)
    }

    private static func emitForIn(_ loop: ForInStmt, retType: AlType, into ir: inout IRBuilder) {
        let idxName = "__al_fi_\(ir.fresh("i").dropFirst())"
        let bind = Stmt.letBind(
            name: loop.binding,
            type: nil,
            value: .index(base: loop.collection, index: .ident(idxName))
        )
        let body = BlockExpr(statements: [bind] + loop.body.statements, trailingExpr: loop.body.trailingExpr)
        emitForRange(
            ForRangeStmt(
                binding: idxName,
                start: .intLit(0),
                end: .member(base: loop.collection, name: "count"),
                inclusive: false,
                invariant: loop.invariant,
                limit: loop.limit,
                body: body
            ),
            retType: retType,
            into: &ir
        )
    }

    private static func emitBufferBindingIfNeeded(name: String, val: Expr, into ir: inout IRBuilder) -> Bool {
        guard case .call(.member(.ident(let base), let fn), _, let args) = val, let first = args.first?.value else {
            return false
        }
        if base == "StackBuf", case .intLit(let cap) = first {
            let spec: (elem: AlType, irTy: String, stride: Int64)? =
                switch fn {
                    case "alloc": (.u8, "i8", 1)
                    case "alloc_u32": (.u32, "i32", 4)
                    case "alloc_f32": (.f32, "float", 4)
                    case "alloc_u64": (.u64, "i64", 8)
                    case "alloc_i64": (.i64, "i64", 8)
                    case "alloc_f64": (.f64, "double", 8)
                    default: nil
                }
            guard let spec else { return false }
            let ptr = ir.fresh("\(name)_buf")
            ir.emit("\(ptr) = alloca [\(cap) x \(spec.irTy)], align 16")
            ir.runtime.needsVolatileMemset = true
            ir.emit("call void @llvm.memset.p0.i64(ptr align 16 \(ptr), i8 0, i64 \(cap * spec.stride), i1 false)")
            ir.locals[name] = LocalSlot(irName: ptr, type: .span(spec.elem), isPointer: false, lenName: "\(cap)")
            return true
        }
        if base == "HeapBuf" {
            if fn == "mmap" || fn == "mmap_u64" {
                ir.runtime.needsMmap = true
                let elem: AlType = fn == "mmap_u64" ? .u64 : .u8
                let elemBytes = fn == "mmap_u64" ? 8 : 1
                let rawCount = emitExpr(first, hint: .usize, into: &ir)
                let count64 = coerceValue(
                    rawCount,
                    from: inferExprType(first, ir: ir, hint: .usize),
                    to: .usize,
                    into: &ir
                )
                // The byte size must not wrap: a wrapped size maps fewer bytes than the span claims.
                let sizeOk = ir.fresh("mmap_size_ok")
                ir.emit("\(sizeOk) = icmp ule i64 \(count64), \(UInt64.max / UInt64(elemBytes))")
                emitTrapGuard(cond: sizeOk, into: &ir)
                let bytes = ir.fresh("mmap_bytes")
                let ptr = ir.fresh("\(name)_mmap")
                ir.emit("\(bytes) = mul nuw i64 \(count64), \(elemBytes)")
                // Darwin MAP_PRIVATE|MAP_ANON = 0x1002 (4098); Linux MAP_PRIVATE|MAP_ANONYMOUS = 0x22 (34)
                let mmapFlags = ir.platform == .linuxX86_64 ? 34 : 4098
                ir.emit("\(ptr) = call ptr @mmap(ptr null, i64 \(bytes), i32 3, i32 \(mmapFlags), i32 -1, i64 0)")
                // MAP_FAILED is (void *)-1: a failed mapping must trap, never become a span base.
                emitAllocationFailureGuard(ptr: ptr, failure: "inttoptr (i64 -1 to ptr)", count: count64, into: &ir)
                ir.locals[name] = LocalSlot(irName: ptr, type: .span(elem), isPointer: false, lenName: count64)
                return true
            }
            let spec: (elem: AlType, bytes: Int)? =
                switch fn {
                    case "alloc": (.u8, 1)
                    case "alloc_u32": (.u32, 4)
                    case "alloc_f32": (.f32, 4)
                    case "alloc_u64": (.u64, 8)
                    case "alloc_i64": (.i64, 8)
                    case "alloc_f64": (.f64, 8)
                    default: nil
                }
            guard let spec else { return false }
            ir.runtime.needsHeapAlloc = true
            let rawCount = emitExpr(first, hint: .usize, into: &ir)
            let count64 = coerceValue(rawCount, from: inferExprType(first, ir: ir, hint: .usize), to: .usize, into: &ir)
            let ptr = ir.fresh("\(name)_hbuf")
            if ir.checkLeaks {
                ir.runtime.needsTestRuntime = true
                ir.runtime.needsTestLeakCheck = true
                ir.emit("\(ptr) = call ptr @__al_test_alloc(i64 \(count64), i64 \(spec.bytes))")
            } else {
                ir.emit("\(ptr) = call ptr @calloc(i64 \(count64), i64 \(spec.bytes))")
            }
            // calloc returns null when it cannot allocate (or when count * size overflows): trap, so a span
            // never pairs a null base with a non-zero length.
            emitAllocationFailureGuard(ptr: ptr, failure: "null", count: count64, into: &ir)
            ir.locals[name] = LocalSlot(irName: ptr, type: .span(spec.elem), isPointer: false, lenName: count64)
            return true
        }
        return false
    }

    /// Traps when an allocation of `count` elements failed (`ptr == failure`). A zero-element request may
    /// legitimately return the failure value; its span has length zero, so no access can reach the base.
    private static func emitAllocationFailureGuard(
        ptr: String,
        failure: String,
        count: String,
        into ir: inout IRBuilder
    ) {
        let succeeded = ir.fresh("alloc_succeeded")
        let empty = ir.fresh("alloc_empty")
        let ok = ir.fresh("alloc_ok")
        ir.emit("\(succeeded) = icmp ne ptr \(ptr), \(failure)")
        ir.emit("\(empty) = icmp eq i64 \(count), 0")
        ir.emit("\(ok) = or i1 \(empty), \(succeeded)")
        emitTrapGuard(cond: ok, into: &ir)
    }

    private static func emitAssign(target: String, op: AssignOp, val: Expr, into ir: inout IRBuilder) {
        guard let slot = ir.locals[target], slot.isPointer else { return }
        if case .span(let elemTy) = slot.type.unwrappedSecret {
            let agg = emitSpanAggregate(val, expectedElemType: elemTy, into: &ir)
            ir.emit("store { ptr, i64 } \(agg), ptr \(slot.irName)")
            return
        }
        let tyStr = llvmType(slot.type, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let rawRhs = emitExpr(val, hint: slot.type, into: &ir)
        let rhs = coerceValue(rawRhs, from: inferExprType(val, ir: ir, hint: slot.type), to: slot.type, into: &ir)
        if op == .set {
            ir.emit("store \(tyStr) \(rhs), ptr \(slot.irName)")
            return
        }
        let cur = ir.fresh("cur")
        ir.emit("\(cur) = load \(tyStr), ptr \(slot.irName)")
        let next: String
        switch op {
            case .add:
                next = emitCheckedIntArith(
                    op: "add",
                    signed: slot.type.isSignedInt,
                    tyStr: tyStr,
                    lhs: cur,
                    rhs: rhs,
                    into: &ir
                )
            case .sub:
                next = emitCheckedIntArith(
                    op: "sub",
                    signed: slot.type.isSignedInt,
                    tyStr: tyStr,
                    lhs: cur,
                    rhs: rhs,
                    into: &ir
                )
            case .mul:
                next = emitCheckedIntArith(
                    op: "mul",
                    signed: slot.type.isSignedInt,
                    tyStr: tyStr,
                    lhs: cur,
                    rhs: rhs,
                    into: &ir
                )
            case .bitOr, .bitAnd, .bitXor, .set:
                let upd = ir.fresh("upd")
                let bitInst = op == .bitOr ? "or" : (op == .bitAnd ? "and" : "xor")
                ir.emit("\(upd) = \(bitInst) \(tyStr) \(cur), \(rhs)")
                next = upd
        }
        ir.emit("store \(tyStr) \(next), ptr \(slot.irName)")
    }

    static func assignInstruction(op: AssignOp, type: AlType) -> String {
        let isFloat = type.unwrappedSecret == .f32 || type.unwrappedSecret == .f64
        switch op {
            case .add: return isFloat ? "fadd" : "add"
            case .sub: return isFloat ? "fsub" : "sub"
            case .mul: return isFloat ? "fmul" : "mul"
            case .bitOr: return "or"
            case .bitAnd: return "and"
            case .bitXor: return "xor"
            case .set: return isFloat ? "fadd" : "add"
        }
    }

    static func emitCompoundAssignValue(
        op: AssignOp,
        type: AlType,
        lhs: String,
        rhs: String,
        into ir: inout IRBuilder
    ) -> String {
        let tyStr = llvmType(type, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let isFloat = type.unwrappedSecret == .f32 || type.unwrappedSecret == .f64
        if !isFloat, type.isInt, op == .add || op == .sub || op == .mul {
            let opName = op == .add ? "add" : (op == .sub ? "sub" : "mul")
            return emitCheckedIntArith(
                op: opName,
                signed: type.isSignedInt,
                tyStr: tyStr,
                lhs: lhs,
                rhs: rhs,
                into: &ir
            )
        }
        let res = ir.fresh("upd")
        let inst = assignInstruction(op: op, type: type)
        ir.emit("\(res) = \(inst) \(tyStr) \(lhs), \(rhs)")
        return res
    }

    static func emitNestedMemberAssign(
        slotPtr: String,
        rootTypeName: String,
        fieldPath: String,
        op: AssignOp,
        val: Expr,
        into ir: inout IRBuilder
    ) {
        let segments = fieldPath.split(separator: ".").map(String.init)
        guard !segments.isEmpty else { return }
        var curPtr = slotPtr
        var curTypeName = rootTypeName
        var curFieldType: AlType = .structType(rootTypeName)
        var firstFieldIdx: Int?
        for (step, seg) in segments.enumerated() {
            if step == segments.count - 1, ir.structLayouts[curTypeName]?.fieldIndex(seg) == nil,
                ir.fnSigs["\(curTypeName).__set_\(seg)"] != nil
            {
                // `base.path.prop = v`: call the setter on the address of `base.path`, never on a copy.
                emitPropertySetterAssign(
                    receiverPtr: curPtr,
                    typeName: curTypeName,
                    fieldName: seg,
                    op: op,
                    val: val,
                    into: &ir
                )
                return
            }
            guard let layout = ir.structLayouts[curTypeName],
                let idx = layout.fieldIndex(seg),
                isConcreteStruct(curTypeName, layouts: ir.structLayouts)
            else { return }
            if firstFieldIdx == nil { firstFieldIdx = idx }
            let gep = ir.fresh("ngep")
            ir.emit("\(gep) = getelementptr inbounds %struct.\(curTypeName), ptr \(curPtr), i32 0, i32 \(idx)")
            curPtr = gep
            curFieldType = layout.fields[idx].type
            if let nextOwner = structTypeName(curFieldType) {
                curTypeName = nextOwner
            }
        }
        if case .span(let elemTy) = curFieldType.unwrappedSecret {
            let agg = emitSpanAggregate(val, expectedElemType: elemTy, into: &ir)
            ir.emit("store { ptr, i64 } \(agg), ptr \(curPtr)")
            if let rootLayout = ir.structLayouts[rootTypeName], rootLayout.isObservable, let fIdx = firstFieldIdx {
                emitObservableVersionBump(
                    typeName: rootTypeName,
                    slotPtr: slotPtr,
                    layout: rootLayout,
                    fieldIndex: fIdx,
                    into: &ir
                )
            }
            return
        }
        let fIR = llvmFieldType(curFieldType, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let rawRhs = emitExpr(val, hint: curFieldType, into: &ir)
        let rhs = coerceValue(rawRhs, from: inferExprType(val, ir: ir, hint: curFieldType), to: curFieldType, into: &ir)
        let finalVal: String
        if op == .set {
            finalVal = rhs
        } else {
            let cur = ir.fresh("ncur")
            ir.emit("\(cur) = load \(fIR), ptr \(curPtr)")
            finalVal = emitCompoundAssignValue(op: op, type: curFieldType, lhs: cur, rhs: rhs, into: &ir)
        }
        ir.emit("store \(fIR) \(finalVal), ptr \(curPtr)")
        if let rootLayout = ir.structLayouts[rootTypeName], rootLayout.isObservable, let fIdx = firstFieldIdx {
            emitObservableVersionBump(
                typeName: rootTypeName,
                slotPtr: slotPtr,
                layout: rootLayout,
                fieldIndex: fIdx,
                into: &ir
            )
        }
    }
}
