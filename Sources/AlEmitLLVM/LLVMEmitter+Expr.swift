internal import AlCheck
internal import AlParse

extension LLVMEmitter {
    static func emitBlock(_ block: BlockExpr, targetType: AlType, into ir: inout IRBuilder) -> String {
        for stmt in block.statements {
            emitStmt(stmt, retType: targetType, into: &ir)
        }
        if let trailing = block.trailingExpr {
            if case .ifExpr(let cond, let thenB, let elseB) = trailing, elseB == nil {
                emitIfStmt(cond: cond, thenB: thenB, elseB: nil, retType: targetType, into: &ir)
                return "0"
            }
            return emitExpr(trailing, hint: targetType, into: &ir)
        }
        return "0"
    }

    private static func emitStmt(_ stmt: Stmt, retType: AlType, into ir: inout IRBuilder) {
        switch stmt {
            case .letBind(let name, let tyExpr, let val):
                let ty = tyExpr.map(resolveTypeExpr) ?? retType
                let rhs = emitExpr(val, hint: ty, into: &ir)
                ir.locals[name] = LocalSlot(irName: rhs, type: ty, isPointer: false, lenName: nil)

            case .varBind(let name, let tyExpr, let val):
                let ty = tyExpr.map(resolveTypeExpr) ?? retType
                let ptr = ir.fresh("\(name)_slot")
                ir.emit("\(ptr) = alloca \(llvmType(ty))")
                let initVal = emitExpr(val, hint: ty, into: &ir)
                ir.emit("store \(llvmType(ty)) \(initVal), ptr \(ptr)")
                ir.locals[name] = LocalSlot(irName: ptr, type: ty, isPointer: true, lenName: nil)

            case .assign(let target, let op, let val):
                emitAssign(target: target, op: op, val: val, into: &ir)

            case .returnStmt(let expr):
                if let expr {
                    let val = emitExpr(expr, hint: retType, into: &ir)
                    ir.emit("ret \(llvmType(retType)) \(val)")
                } else {
                    ir.emit("ret void")
                }

            case .forRange(let loop):
                emitForRange(loop, retType: retType, into: &ir)

            case .forCond, .deferStmt:
                break

            case .expr(let expr):
                if case .ifExpr(let cond, let thenB, let elseB) = expr {
                    emitIfStmt(cond: cond, thenB: thenB, elseB: elseB, retType: retType, into: &ir)
                } else {
                    _ = emitExpr(expr, hint: retType, into: &ir)
                }
        }
    }

    private static func emitAssign(target: String, op: AssignOp, val: Expr, into ir: inout IRBuilder) {
        guard let slot = ir.locals[target], slot.isPointer else { return }
        let tyStr = llvmType(slot.type)
        let rhs = emitExpr(val, hint: slot.type, into: &ir)
        if op == .set {
            ir.emit("store \(tyStr) \(rhs), ptr \(slot.irName)")
            return
        }
        let cur = ir.fresh("cur")
        ir.emit("\(cur) = load \(tyStr), ptr \(slot.irName)")
        let next = ir.fresh("upd")
        let inst: String
        switch op {
            case .add: inst = "add"
            case .sub: inst = "sub"
            case .mul: inst = "mul"
            case .bitOr: inst = "or"
            case .bitAnd: inst = "and"
            case .bitXor: inst = "xor"
            case .set: inst = "add"
        }
        ir.emit("\(next) = \(inst) \(tyStr) \(cur), \(rhs)")
        ir.emit("store \(tyStr) \(next), ptr \(slot.irName)")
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

        ir.emit("br label %\(headLbl)")
        ir.label(headLbl)
        let curI = ir.fresh("i")
        ir.emit("\(curI) = load i64, ptr \(iSlot)")
        let cmp = ir.fresh("cmp")
        ir.emit("\(cmp) = icmp \(loop.inclusive ? "ule" : "ult") i64 \(curI), \(endVal)")
        ir.emit("br i1 \(cmp), label %\(bodyLbl), label %\(exitLbl)")

        ir.label(bodyLbl)
        _ = emitBlock(loop.body, targetType: retType, into: &ir)
        ir.emit("br label %\(stepLbl)")

        ir.label(stepLbl)
        let cur2 = ir.fresh("i")
        let inc = ir.fresh("inc")
        ir.emit("\(cur2) = load i64, ptr \(iSlot)")
        ir.emit("\(inc) = add i64 \(cur2), 1")
        ir.emit("store i64 \(inc), ptr \(iSlot)")
        ir.emit("br label %\(headLbl)")

        ir.label(exitLbl)
    }

    private static func emitIfStmt(
        cond: Expr,
        thenB: BlockExpr,
        elseB: BlockExpr?,
        retType: AlType,
        into ir: inout IRBuilder
    ) {
        let condVal = emitExpr(cond, hint: .bool, into: &ir)
        let thenLbl = ir.freshLabel("then")
        let elseLbl = ir.freshLabel("else")
        let mergeLbl = ir.freshLabel("endif")

        ir.emit("br i1 \(condVal), label %\(thenLbl), label %\(elseB != nil ? elseLbl : mergeLbl)")
        ir.label(thenLbl)
        _ = emitBlock(thenB, targetType: retType, into: &ir)
        let thenTerminated = thenB.statements.contains {
            if case .returnStmt = $0 { return true }
            return false
        }
        if !thenTerminated { ir.emit("br label %\(mergeLbl)") }

        if let elseB {
            ir.label(elseLbl)
            _ = emitBlock(elseB, targetType: retType, into: &ir)
            let elseTerminated = elseB.statements.contains {
                if case .returnStmt = $0 { return true }
                return false
            }
            if !elseTerminated { ir.emit("br label %\(mergeLbl)") }
        }
        ir.label(mergeLbl)
    }

    static func emitExpr(_ expr: Expr, hint: AlType, into ir: inout IRBuilder) -> String {
        switch expr {
            case .intLit(let val): return "\(val)"
            case .boolLit(let b): return b ? "true" : "false"
            case .charLit(let ch): return "\(ch)"
            case .ident(let name): return emitIdent(name, into: &ir)
            case .member(let base, let name):
                if name == "len", case .ident(let sName) = base, let len = ir.locals[sName]?.lenName {
                    return len
                }
                return "0"
            case .index(let base, let idx):
                guard case .ident(let sName) = base, let slot = ir.locals[sName] else { return "0" }
                let idxVal = emitExpr(idx, hint: .usize, into: &ir)
                let gep = ir.fresh("gep")
                let loaded = ir.fresh("byte")
                ir.emit("\(gep) = getelementptr inbounds i8, ptr \(slot.irName), i64 \(idxVal)")
                ir.emit("\(loaded) = load i8, ptr \(gep)")
                return loaded
            case .binary(let op, let lhs, let rhs):
                return emitBinary(op, lhs: lhs, rhs: rhs, hint: hint, into: &ir)
            case .ifExpr(let cond, let thenB, let elseB):
                let cVal = emitExpr(cond, hint: .bool, into: &ir)
                let tVal = thenB.trailingExpr.map { emitExpr($0, hint: hint, into: &ir) } ?? "0"
                let eVal = elseB?.trailingExpr.map { emitExpr($0, hint: hint, into: &ir) } ?? "0"
                let sel = ir.fresh("sel")
                ir.emit("\(sel) = select i1 \(cVal), \(llvmType(hint)) \(tVal), \(llvmType(hint)) \(eVal)")
                return sel
            case .moveExpr(let i), .mutExpr(let i), .tryPropagate(let i):
                return emitExpr(i, hint: hint, into: &ir)
            default:
                return "0"
        }
    }

    private static func emitIdent(_ name: String, into ir: inout IRBuilder) -> String {
        guard let slot = ir.locals[name] else { return "%\(name)" }
        if !slot.isPointer { return slot.irName }
        let loaded = ir.fresh(name)
        ir.emit("\(loaded) = load \(llvmType(slot.type)), ptr \(slot.irName)")
        return loaded
    }

    private static func emitBinary(
        _ op: BinaryOp,
        lhs: Expr,
        rhs: Expr,
        hint: AlType,
        into ir: inout IRBuilder
    ) -> String {
        let opTy = inferType(lhs, locals: ir.locals, hint: hint)
        let tyStr = llvmType(opTy)
        let signed = opTy.isSignedInt
        let lVal = emitExpr(lhs, hint: opTy, into: &ir)
        let rVal = emitExpr(rhs, hint: opTy, into: &ir)
        let dst = ir.fresh("op")

        switch op {
            case .add, .addWrap: ir.emit("\(dst) = add \(tyStr) \(lVal), \(rVal)")
            case .sub, .subWrap: ir.emit("\(dst) = sub \(tyStr) \(lVal), \(rVal)")
            case .mul, .mulWrap: ir.emit("\(dst) = mul \(tyStr) \(lVal), \(rVal)")
            case .div: ir.emit("\(dst) = \(signed ? "sdiv" : "udiv") \(tyStr) \(lVal), \(rVal)")
            case .mod: ir.emit("\(dst) = \(signed ? "srem" : "urem") \(tyStr) \(lVal), \(rVal)")
            case .shl: ir.emit("\(dst) = shl \(tyStr) \(lVal), \(rVal)")
            case .shr: ir.emit("\(dst) = \(signed ? "ashr" : "lshr") \(tyStr) \(lVal), \(rVal)")
            case .bitAnd, .and: ir.emit("\(dst) = and \(tyStr) \(lVal), \(rVal)")
            case .bitOr, .or: ir.emit("\(dst) = or \(tyStr) \(lVal), \(rVal)")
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

    private static func inferType(_ expr: Expr, locals: [String: LocalSlot], hint: AlType) -> AlType {
        if case .ident(let name) = expr, let slot = locals[name] { return slot.type }
        if case .index = expr { return .u8 }
        return hint
    }
}
