internal import AlCheck
internal import AlParse

extension LLVMEmitter {
    static func emitBlock(
        _ block: BlockExpr,
        targetType: AlType,
        fnReturnType: AlType? = nil,
        into ir: inout IRBuilder
    ) -> String {
        let retTy = fnReturnType ?? targetType
        ir.deferScopes.append([])
        for stmt in block.statements {
            if ir.terminated { break }
            emitStmt(stmt, retType: retTy, into: &ir)
        }
        var result = "0"
        if !ir.terminated, let trailing = block.trailingExpr {
            if case .ifExpr(let cond, let thenB, let elseB) = trailing {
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
        if !ir.terminated {
            for deferred in scopeDefers.reversed() {
                _ = emitBlock(deferred, targetType: .void, fnReturnType: retTy, into: &ir)
            }
        }
        return result
    }

    private static func emitAllActiveDefers(retType: AlType, into ir: inout IRBuilder) {
        let scopes = ir.deferScopes
        ir.deferScopes = []
        for scope in scopes.reversed() {
            for deferred in scope.reversed() {
                _ = emitBlock(deferred, targetType: .void, fnReturnType: retType, into: &ir)
            }
        }
        ir.deferScopes = scopes
    }

    private static func emitStmt(_ stmt: Stmt, retType: AlType, into ir: inout IRBuilder) {
        switch stmt {
            case .letBind(let name, let tyExpr, let val):
                let ty = tyExpr.map(resolveTypeExpr) ?? inferExprType(val, ir: ir, hint: retType)
                let rhs = emitExpr(val, hint: ty, into: &ir)
                let coerced = coerceValue(rhs, from: inferExprType(val, ir: ir, hint: ty), to: ty, into: &ir)
                if let sName = structTypeName(ty), isConcreteStruct(sName, layouts: ir.structLayouts) {
                    let ptr = ir.fresh("\(name)_slot")
                    let tyIR = llvmType(ty, layouts: ir.structLayouts)
                    ir.emit("\(ptr) = alloca \(tyIR)")
                    ir.emit("store \(tyIR) \(coerced), ptr \(ptr)")
                    ir.locals[name] = LocalSlot(irName: ptr, type: ty, isPointer: true, lenName: nil)
                } else {
                    ir.locals[name] = LocalSlot(irName: coerced, type: ty, isPointer: false, lenName: nil)
                }

            case .asyncLetBind(let name, let tyExpr, let val):
                let ty = tyExpr.map(resolveTypeExpr) ?? inferExprType(val, ir: ir, hint: retType)
                emitAsyncLetSpawn(name: name, type: ty, value: val, into: &ir)

            case .varBind(let name, let tyExpr, let val):
                if emitBufferBindingIfNeeded(name: name, val: val, into: &ir) {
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

            case .assign(let target, let op, let val):
                emitAssign(target: target, op: op, val: val, into: &ir)

            case .memberAssign(let target, let field, let op, let val):
                emitMemberAssign(target: target, fieldName: field, op: op, val: val, into: &ir)

            case .indexAssign(let target, let idx, let val):
                emitIndexAssign(target: target, idx: idx, val: val, into: &ir)

            case .returnStmt(let expr):
                let fnRet = ir.currentReturnType
                if let expr {
                    let val = emitExpr(expr, hint: fnRet, into: &ir)
                    let coerced = coerceValue(
                        val,
                        from: inferExprType(expr, ir: ir, hint: fnRet),
                        to: fnRet,
                        into: &ir
                    )
                    emitAllActiveDefers(retType: fnRet, into: &ir)
                    emitFunctionEpilogueGuards(into: &ir)
                    ir.emitTerminator(
                        "ret \(llvmType(fnRet, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)) \(coerced)"
                    )
                } else {
                    emitAllActiveDefers(retType: fnRet, into: &ir)
                    emitFunctionEpilogueGuards(into: &ir)
                    ir.emitTerminator("ret void")
                }

            case .breakStmt:
                if let loop = ir.loopStack.last { ir.emitTerminator("br label %\(loop.breakLabel)") }

            case .continueStmt:
                if let loop = ir.loopStack.last { ir.emitTerminator("br label %\(loop.continueLabel)") }

            case .forRange(let loop):
                emitForRange(loop, retType: retType, into: &ir)

            case .forCond(let loop):
                emitForCond(loop, retType: retType, into: &ir)

            case .deferStmt(let onError, let body):
                if !onError, !ir.deferScopes.isEmpty {
                    ir.deferScopes[ir.deferScopes.count - 1].append(body)
                }

            case .expr(let expr):
                if case .ifExpr(let cond, let thenB, let elseB) = expr {
                    emitIfStmt(cond: cond, thenB: thenB, elseB: elseB, retType: retType, into: &ir)
                } else {
                    _ = emitExpr(expr, hint: retType, into: &ir)
                }
        }
    }

    private static func emitBufferBindingIfNeeded(name: String, val: Expr, into ir: inout IRBuilder) -> Bool {
        guard case .call(.member(.ident(let base), let fn), _, let args) = val, let first = args.first?.value else {
            return false
        }
        if base == "StackBuf", case .intLit(let cap) = first {
            let spec: (elem: AlType, irTy: String)? =
                switch fn {
                    case "alloc": (.u8, "i8")
                    case "alloc_u32": (.u32, "i32")
                    case "alloc_u64": (.u64, "i64")
                    default: nil
                }
            guard let spec else { return false }
            let ptr = ir.fresh("\(name)_buf")
            ir.emit("\(ptr) = alloca [\(cap) x \(spec.irTy)], align 16")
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
                let bytes = ir.fresh("mmap_bytes")
                let ptr = ir.fresh("\(name)_mmap")
                ir.emit("\(bytes) = mul i64 \(count64), \(elemBytes)")
                // Darwin: PROT_READ|PROT_WRITE (3), MAP_PRIVATE|MAP_ANON (0x1002 = 4098), fd = -1, off = 0
                ir.emit("\(ptr) = call ptr @mmap(ptr null, i64 \(bytes), i32 3, i32 4098, i32 -1, i64 0)")
                ir.locals[name] = LocalSlot(irName: ptr, type: .span(elem), isPointer: false, lenName: count64)
                return true
            }
            let spec: (elem: AlType, bytes: Int)? =
                switch fn {
                    case "alloc": (.u8, 1)
                    case "alloc_u32": (.u32, 4)
                    case "alloc_u64": (.u64, 8)
                    default: nil
                }
            guard let spec else { return false }
            ir.runtime.needsHeapAlloc = true
            let rawCount = emitExpr(first, hint: .usize, into: &ir)
            let count64 = coerceValue(rawCount, from: inferExprType(first, ir: ir, hint: .usize), to: .usize, into: &ir)
            let ptr = ir.fresh("\(name)_hbuf")
            ir.emit("\(ptr) = call ptr @calloc(i64 \(count64), i64 \(spec.bytes))")
            ir.locals[name] = LocalSlot(irName: ptr, type: .span(spec.elem), isPointer: false, lenName: count64)
            return true
        }
        return false
    }

    private static func emitAssign(target: String, op: AssignOp, val: Expr, into ir: inout IRBuilder) {
        guard let slot = ir.locals[target], slot.isPointer else { return }
        let tyStr = llvmType(slot.type)
        let rawRhs = emitExpr(val, hint: slot.type, into: &ir)
        let rhs = coerceValue(rawRhs, from: inferExprType(val, ir: ir, hint: slot.type), to: slot.type, into: &ir)
        if op == .set {
            ir.emit("store \(tyStr) \(rhs), ptr \(slot.irName)")
            return
        }
        let cur = ir.fresh("cur")
        ir.emit("\(cur) = load \(tyStr), ptr \(slot.irName)")
        let next = ir.fresh("upd")
        let nwFlag = slot.type.isSignedInt ? "nsw" : "nuw"
        let inst: String
        switch op {
            case .add: inst = "add \(nwFlag)"
            case .sub: inst = "sub \(nwFlag)"
            case .mul: inst = "mul \(nwFlag)"
            case .bitOr: inst = "or"
            case .bitAnd: inst = "and"
            case .bitXor: inst = "xor"
            case .set: inst = "add"
        }
        ir.emit("\(next) = \(inst) \(tyStr) \(cur), \(rhs)")
        ir.emit("store \(tyStr) \(next), ptr \(slot.irName)")
    }

    private static func emitIndexAssign(target: String, idx: Expr, val: Expr, into ir: inout IRBuilder) {
        guard let slot = ir.locals[target], case .span(let elemTy) = slot.type.unwrappedSecret else { return }
        let idxRaw = emitExpr(idx, hint: .usize, into: &ir)
        let idx64 = coerceValue(idxRaw, from: inferExprType(idx, ir: ir, hint: .usize), to: .usize, into: &ir)
        let valRaw = emitExpr(val, hint: elemTy, into: &ir)
        let valCoerced = coerceValue(valRaw, from: inferExprType(val, ir: ir, hint: elemTy), to: elemTy, into: &ir)
        let elemStr = llvmType(elemTy)
        let gep = ir.fresh("gep")
        ir.emit("\(gep) = getelementptr inbounds \(elemStr), ptr \(slot.irName), i64 \(idx64)")
        ir.emit("store \(elemStr) \(valCoerced), ptr \(gep)")
    }

    private static func emitForRange(_ loop: ForRangeStmt, retType: AlType, into ir: inout IRBuilder) {
        let iSlot = ir.fresh("i_slot")
        ir.emit("\(iSlot) = alloca i64")
        let startVal = emitExpr(loop.start, hint: .usize, into: &ir)
        let endVal = emitExpr(loop.end, hint: .usize, into: &ir)
        ir.emit("store i64 \(startVal), ptr \(iSlot)")
        ir.locals[loop.binding] = LocalSlot(irName: iSlot, type: .usize, isPointer: true, lenName: nil)

        let headLbl = ir.freshLabel("for_head")
        let bodyLbl = ir.freshLabel("for_body")
        let stepLbl = ir.freshLabel("for_step")
        let exitLbl = ir.freshLabel("for_exit")

        ir.emitTerminator("br label %\(headLbl)")
        ir.label(headLbl)
        let curI = ir.fresh("i")
        ir.emit("\(curI) = load i64, ptr \(iSlot)")
        let cmp = ir.fresh("cmp")
        ir.emit("\(cmp) = icmp \(loop.inclusive ? "ule" : "ult") i64 \(curI), \(endVal)")
        ir.emitTerminator("br i1 \(cmp), label %\(bodyLbl), label %\(exitLbl)")

        ir.label(bodyLbl)
        ir.loopStack.append(LoopLabels(continueLabel: stepLbl, breakLabel: exitLbl))
        _ = emitBlock(loop.body, targetType: .void, fnReturnType: retType, into: &ir)
        ir.loopStack.removeLast()
        ir.emitTerminator("br label %\(stepLbl)")

        ir.label(stepLbl)
        let cur2 = ir.fresh("i")
        let inc = ir.fresh("inc")
        ir.emit("\(cur2) = load i64, ptr \(iSlot)")
        ir.emit("\(inc) = add \(loop.inclusive ? "" : "nuw ")i64 \(cur2), 1")
        ir.emit("store i64 \(inc), ptr \(iSlot)")
        ir.emitTerminator("br label %\(headLbl)")

        ir.label(exitLbl)
    }

    private static func emitForCond(_ loop: ForCondStmt, retType: AlType, into ir: inout IRBuilder) {
        let headLbl = ir.freshLabel("while_head")
        let bodyLbl = ir.freshLabel("while_body")
        let exitLbl = ir.freshLabel("while_exit")

        ir.emitTerminator("br label %\(headLbl)")
        ir.label(headLbl)
        let condVal = emitExpr(loop.cond, hint: .bool, into: &ir)
        ir.emitTerminator("br i1 \(condVal), label %\(bodyLbl), label %\(exitLbl)")

        ir.label(bodyLbl)
        ir.loopStack.append(LoopLabels(continueLabel: headLbl, breakLabel: exitLbl))
        _ = emitBlock(loop.body, targetType: .void, fnReturnType: retType, into: &ir)
        ir.loopStack.removeLast()
        ir.emitTerminator("br label %\(headLbl)")

        ir.label(exitLbl)
    }

    static func emitIfStmt(
        cond: Expr,
        thenB: BlockExpr,
        elseB: BlockExpr?,
        retType: AlType,
        into ir: inout IRBuilder
    ) {
        // Branchless conditional increment: `if cond { v += K }` -> `select` + `add`!
        if elseB == nil, thenB.trailingExpr == nil, thenB.statements.count == 1,
            case .assign(let target, .add, .intLit(let delta)) = thenB.statements[0],
            let slot = ir.locals[target], slot.isPointer, slot.type.isInt
        {
            let condVal = emitExpr(cond, hint: .bool, into: &ir)
            let tyStr = llvmType(slot.type)
            let cur = ir.fresh("cur")
            let inc = ir.fresh("cinc")
            let upd = ir.fresh("upd")
            ir.emit("\(cur) = load \(tyStr), ptr \(slot.irName)")
            ir.emit("\(inc) = select i1 \(condVal), \(tyStr) \(delta), \(tyStr) 0")
            ir.emit("\(upd) = add \(slot.type.isSignedInt ? "nsw" : "nuw") \(tyStr) \(cur), \(inc)")
            ir.emit("store \(tyStr) \(upd), ptr \(slot.irName)")
            return
        }
        let condVal = emitExpr(cond, hint: .bool, into: &ir)
        let thenLbl = ir.freshLabel("then")
        let elseLbl = ir.freshLabel("else")
        let mergeLbl = ir.freshLabel("endif")

        ir.emitTerminator("br i1 \(condVal), label %\(thenLbl), label %\(elseB != nil ? elseLbl : mergeLbl)")
        ir.label(thenLbl)
        _ = emitBlock(thenB, targetType: .void, fnReturnType: retType, into: &ir)
        ir.emitTerminator("br label %\(mergeLbl)")

        if let elseB {
            ir.label(elseLbl)
            _ = emitBlock(elseB, targetType: .void, fnReturnType: retType, into: &ir)
            ir.emitTerminator("br label %\(mergeLbl)")
        }
        ir.label(mergeLbl)
    }

    static func emitIfValue(
        cond: Expr,
        thenB: BlockExpr,
        elseB: BlockExpr,
        targetType: AlType,
        fnReturnType: AlType? = nil,
        into ir: inout IRBuilder
    ) -> String {
        let resSlot = ir.fresh("if_res")
        let tyStr = llvmType(targetType)
        ir.emit("\(resSlot) = alloca \(tyStr)")
        let condVal = emitExpr(cond, hint: .bool, into: &ir)
        let thenLbl = ir.freshLabel("then")
        let elseLbl = ir.freshLabel("else")
        let mergeLbl = ir.freshLabel("endif")

        ir.emitTerminator("br i1 \(condVal), label %\(thenLbl), label %\(elseLbl)")
        ir.label(thenLbl)
        let tVal = emitBlock(thenB, targetType: targetType, fnReturnType: fnReturnType ?? targetType, into: &ir)
        ir.emit("store \(tyStr) \(tVal), ptr \(resSlot)")
        ir.emitTerminator("br label %\(mergeLbl)")

        ir.label(elseLbl)
        let eVal = emitBlock(elseB, targetType: targetType, fnReturnType: fnReturnType ?? targetType, into: &ir)
        ir.emit("store \(tyStr) \(eVal), ptr \(resSlot)")
        ir.emitTerminator("br label %\(mergeLbl)")

        ir.label(mergeLbl)
        let loaded = ir.fresh("if_val")
        ir.emit("\(loaded) = load \(tyStr), ptr \(resSlot)")
        return loaded
    }

    static func emitSwitch(subject: Expr, arms: [SwitchArm], hint: AlType, into ir: inout IRBuilder) -> String {
        let subTy = inferExprType(subject, ir: ir, hint: .i64)
        if case .enumType(let enumName) = subTy.unwrappedSecret, ir.enumLayouts[enumName] != nil {
            return emitEnumSwitch(enumName: enumName, subject: subject, arms: arms, hint: hint, into: &ir)
        }
        if case .structType(let enumName) = subTy.unwrappedSecret, ir.enumLayouts[enumName] != nil {
            return emitEnumSwitch(enumName: enumName, subject: subject, arms: arms, hint: hint, into: &ir)
        }
        let subStr = llvmType(subTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let subVal = emitExpr(subject, hint: subTy, into: &ir)
        let hasValue = hint != .void
        let resTyStr = llvmType(hint)
        let resSlot = hasValue ? ir.fresh("sw_res") : ""
        if hasValue { ir.emit("\(resSlot) = alloca \(resTyStr)") }

        let endLbl = ir.freshLabel("sw_end")
        var defaultLbl = endLbl
        var armLabels: [String] = []
        var cases: [(val: Int64, label: String)] = []

        for arm in arms {
            let lbl = ir.freshLabel("sw_arm")
            armLabels.append(lbl)
            if arm.isDefault {
                defaultLbl = lbl
            } else {
                for pat in arm.patterns {
                    switch pat {
                        case .intLit(let v): cases.append((v, lbl))
                        case .charLit(let c): cases.append((Int64(c), lbl))
                        case .wildcard: defaultLbl = lbl
                        case .enumCase: break
                    }
                }
            }
        }

        let table = cases.map { "\(subStr) \($0.val), label %\($0.label)" }.joined(separator: " ")
        ir.emitTerminator("switch \(subStr) \(subVal), label %\(defaultLbl) [ \(table) ]")

        for (arm, lbl) in zip(arms, armLabels) {
            ir.label(lbl)
            let val = emitBlock(arm.body, targetType: hint, into: &ir)
            if hasValue, !ir.terminated {
                let coerced = coerceValue(
                    val,
                    from: arm.body.trailingExpr.map { inferExprType($0, ir: ir, hint: hint) } ?? hint,
                    to: hint,
                    into: &ir
                )
                ir.emit("store \(resTyStr) \(coerced), ptr \(resSlot)")
            }
            ir.emitTerminator("br label %\(endLbl)")
        }

        ir.label(endLbl)
        if !hasValue { return "0" }
        let out = ir.fresh("sw_val")
        ir.emit("\(out) = load \(resTyStr), ptr \(resSlot)")
        return out
    }
}
