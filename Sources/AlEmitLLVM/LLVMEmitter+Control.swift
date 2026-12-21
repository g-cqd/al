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

    static func emitLoopJump(isBreak: Bool, retType: AlType, into ir: inout IRBuilder) {
        guard let loop = ir.loopStack.last else { return }
        emitActiveDefers(fromDepth: loop.deferDepth, isErrorPath: false, retType: retType, into: &ir)
        ir.emitTerminator("br label %\(isBreak ? loop.breakLabel : loop.continueLabel)")
    }

    static func emitVarBindStmt(
        name: String,
        tyExpr: TypeExpr?,
        val: Expr,
        retType: AlType,
        into ir: inout IRBuilder
    ) {
        let expectedSpanElem: AlType? =
            if case .named("Span", let args) = tyExpr, let first = args.first {
                resolveTypeExpr(first)
            } else {
                nil
            }
        if emitBufferBindingIfNeeded(name: name, val: val, expectedElem: expectedSpanElem, into: &ir) {
            if let cur = ir.locals[name], case .span(let elemTy) = cur.type.unwrappedSecret, !cur.isPointer {
                if !ir.reassignedBindings.contains(name) {
                    // Handle is never reassigned (`var buf = StackBuf.alloc(N)`): keep direct SSA ptr+len.
                    return
                }
                storeVarSpanSlot(name: name, ptr: cur.irName, len: cur.lenName ?? "0", elemTy: elemTy, into: &ir)
            }
            return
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

    static func emitForIn(_ loop: ForInStmt, retType: AlType, into ir: inout IRBuilder) {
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

    static func emitMmapAlloc(name: String, fn: String, first: Expr, into ir: inout IRBuilder) -> Bool {
        let elem: AlType = fn == "mmap_u64" ? .u64 : .u8
        let elemBytes = fn == "mmap_u64" ? 8 : 1
        let rawCount = emitExpr(first, hint: .usize, into: &ir)
        let countVal = coerceValue(
            rawCount,
            from: inferExprType(first, ir: ir, hint: .usize),
            to: .usize,
            into: &ir
        )
        if ir.platform.isWasm32 {
            ir.runtime.needsTrap = true
            ir.emit("call void @llvm.trap()")
            ir.emitTerminator("unreachable")
            ir.label(ir.freshLabel("after_wasm_mmap_trap"))
            ir.locals[name] = LocalSlot(irName: "null", type: .span(elem), isPointer: false, lenName: countVal)
            return true
        }
        ir.runtime.needsMmap = true
        let szTy = LLVMEmitter.usizeIR
        let sizeOk = ir.fresh("mmap_size_ok")
        ir.emit("\(sizeOk) = icmp ule \(szTy) \(countVal), \(UInt64.max / UInt64(elemBytes))")
        emitTrapGuard(cond: sizeOk, into: &ir)
        let bytes = ir.fresh("mmap_bytes")
        let ptr = ir.fresh("\(name)_mmap")
        ir.emit("\(bytes) = mul nuw \(szTy) \(countVal), \(elemBytes)")
        let mmapFlags = ir.platform.isLinux ? 34 : 4098
        ir.emit("\(ptr) = call ptr @mmap(ptr null, \(szTy) \(bytes), i32 3, i32 \(mmapFlags), i32 -1, i64 0)")
        emitAllocationFailureGuard(ptr: ptr, failure: "inttoptr (\(szTy) -1 to ptr)", count: countVal, into: &ir)
        ir.locals[name] = LocalSlot(irName: ptr, type: .span(elem), isPointer: false, lenName: countVal)
        return true
    }

    static let bufferAllocSpecs: [String: (elem: AlType, irTy: String, stride: Int64)] = [
        "alloc": (.u8, "i8", 1), "alloc_u32": (.u32, "i32", 4), "alloc_f32": (.f32, "float", 4),
        "alloc_u64": (.u64, "i64", 8), "alloc_i64": (.i64, "i64", 8), "alloc_f64": (.f64, "double", 8)
    ]

    static func emitBufferBindingIfNeeded(
        name: String,
        val: Expr,
        expectedElem: AlType? = nil,
        into ir: inout IRBuilder
    ) -> Bool {
        guard case .call(.member(.ident(let base), let fn), _, let args) = val, let first = args.first?.value else {
            return false
        }
        if base == "StackBuf", case .intLit(let cap) = first, let spec = bufferAllocSpecs[fn] {
            let ptr = ir.fresh("\(name)_buf")
            ir.emit("\(ptr) = alloca [\(cap) x \(spec.irTy)], align 16")
            ir.runtime.needsVolatileMemset = true
            ir.emit(
                "call void @llvm.memset.p0.\(LLVMEmitter.usizeIR)(ptr align 16 \(ptr), i8 0, \(LLVMEmitter.usizeIR) \(cap * spec.stride), i1 false)"
            )
            ir.locals[name] = LocalSlot(
                irName: ptr,
                type: .span(expectedElem ?? spec.elem),
                isPointer: false,
                lenName: "\(cap)"
            )
            return true
        }
        if base == "HeapBuf" {
            if fn == "mmap" || fn == "mmap_u64" {
                return emitMmapAlloc(name: name, fn: fn, first: first, into: &ir)
            }
            guard let spec = bufferAllocSpecs[fn] else { return false }
            ir.runtime.needsHeapAlloc = true
            let rawCount = emitExpr(first, hint: .usize, into: &ir)
            let count64 = coerceValue(rawCount, from: inferExprType(first, ir: ir, hint: .usize), to: .usize, into: &ir)
            let ptr = ir.fresh("\(name)_hbuf")
            let szTy = LLVMEmitter.usizeIR
            if ir.checkLeaks {
                ir.runtime.needsTestRuntime = true
                ir.runtime.needsTestLeakCheck = true
                ir.emit("\(ptr) = call ptr @__al_test_alloc(i64 \(count64), i64 \(spec.stride))")
            } else {
                ir.emit("\(ptr) = call ptr @calloc(\(szTy) \(count64), \(szTy) \(spec.stride))")
            }
            // calloc returns null when it cannot allocate (or when count * size overflows): trap, so a span
            // never pairs a null base with a non-zero length.
            emitAllocationFailureGuard(ptr: ptr, failure: "null", count: count64, into: &ir)
            ir.locals[name] = LocalSlot(
                irName: ptr,
                type: .span(expectedElem ?? spec.elem),
                isPointer: false,
                lenName: count64
            )
            return true
        }
        return false
    }

    /// Traps when an allocation of `count` elements failed (`ptr == failure`). A zero-element request may
    /// legitimately return the failure value; its span has length zero, so no access can reach the base.
    static func emitAllocationFailureGuard(
        ptr: String,
        failure: String,
        count: String,
        into ir: inout IRBuilder
    ) {
        let succeeded = ir.fresh("alloc_succeeded")
        let empty = ir.fresh("alloc_empty")
        let ok = ir.fresh("alloc_ok")
        ir.emit("\(succeeded) = icmp ne ptr \(ptr), \(failure)")
        ir.emit("\(empty) = icmp eq \(LLVMEmitter.usizeIR) \(count), 0")
        ir.emit("\(ok) = or i1 \(empty), \(succeeded)")
        emitTrapGuard(cond: ok, into: &ir)
    }

    static func emitAssign(target: String, op: AssignOp, val: Expr, into ir: inout IRBuilder) {
        guard let slot = ir.locals[target], slot.isPointer else { return }
        if case .span(let elemTy) = slot.type.unwrappedSecret {
            let agg = emitSpanAggregate(val, expectedElemType: elemTy, into: &ir)
            ir.emit("store \(LLVMEmitter.spanAggIR) \(agg), ptr \(slot.irName)")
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
}
