internal import AlCheck
internal import AlParse

extension Arm64Emitter {
    static func emitBlock(
        _ block: BlockExpr,
        targetType: AlType,
        state: inout CodegenState
    ) throws(Arm64EmitError) -> Arm64Reg {
        for stmt in block.statements {
            try emitStmt(stmt, retType: targetType, state: &state)
        }
        if let trailing = block.trailingExpr {
            return try emitExpr(trailing, hint: targetType, state: &state)
        }
        return .x0
    }

    private static func emitStmt(_ stmt: Stmt, retType: AlType, state: inout CodegenState) throws(Arm64EmitError) {
        switch stmt {
            case .letBind(let name, _, let val), .varBind(let name, _, let val):
                let reg = try emitExpr(val, hint: retType, state: &state)
                let dst = state.allocScratch()
                state.asm.movReg(dst, reg, is64: is64Bit(retType))
                state.locals[name] = LocalReg(reg: dst, type: retType, lenReg: nil)

            case .assign(let target, let op, let val):
                guard let slot = state.locals[target] else {
                    throw Arm64EmitError("unknown variable '\(target)'")
                }
                let rhs = try emitExpr(val, hint: slot.type, state: &state)
                let wide = is64Bit(slot.type)
                switch op {
                    case .set: state.asm.movReg(slot.reg, rhs, is64: wide)
                    case .add: state.asm.addReg(slot.reg, slot.reg, rhs, is64: wide)
                    case .sub: state.asm.subReg(slot.reg, slot.reg, rhs, is64: wide)
                    case .mul: state.asm.mulReg(slot.reg, slot.reg, rhs, is64: wide)
                    case .bitOr: state.asm.orrReg(slot.reg, slot.reg, rhs, is64: wide)
                    case .bitAnd: state.asm.andReg(slot.reg, slot.reg, rhs, is64: wide)
                    case .bitXor: state.asm.eorReg(slot.reg, slot.reg, rhs, is64: wide)
                }

            case .returnStmt(let expr):
                if let expr {
                    let reg = try emitExpr(expr, hint: retType, state: &state)
                    if reg != .x0 { state.asm.movReg(.x0, reg, is64: is64Bit(retType)) }
                }
                state.asm.ret()

            case .forRange(let loop):
                try emitForRange(loop, retType: retType, state: &state)

            case .forCond, .deferStmt:
                break

            case .expr(let expr):
                _ = try emitExpr(expr, hint: retType, state: &state)
        }
    }

    private static func emitForRange(
        _ loop: ForRangeStmt,
        retType: AlType,
        state: inout CodegenState
    ) throws(Arm64EmitError) {
        let iReg = state.allocScratch()
        let endReg = state.allocScratch()
        let startVal = try emitExpr(loop.start, hint: .usize, state: &state)
        state.asm.movReg(iReg, startVal, is64: true)
        let endVal = try emitExpr(loop.end, hint: .usize, state: &state)
        state.asm.movReg(endReg, endVal, is64: true)
        state.locals[loop.binding] = LocalReg(reg: iReg, type: .usize, lenReg: nil)

        let head = state.freshLabel("for_head")
        let exit = state.freshLabel("for_exit")
        state.asm.bindLabel(head)
        state.asm.cmpReg(iReg, endReg, is64: true)
        state.asm.branchCond(loop.inclusive ? .hi : .hs, exit)
        _ = try emitBlock(loop.body, targetType: retType, state: &state)
        state.asm.addImm(iReg, iReg, 1, is64: true)
        state.asm.branch(head)
        state.asm.bindLabel(exit)
    }

    static func emitExpr(
        _ expr: Expr,
        hint: AlType,
        state: inout CodegenState
    ) throws(Arm64EmitError) -> Arm64Reg {
        switch expr {
            case .intLit(let val):
                let dst = state.allocScratch()
                state.asm.movImm(dst, UInt64(bitPattern: val), is64: is64Bit(hint))
                return dst
            case .boolLit(let b):
                let dst = state.allocScratch()
                state.asm.movImm(dst, b ? 1 : 0, is64: false)
                return dst
            case .charLit(let ch):
                let dst = state.allocScratch()
                state.asm.movImm(dst, UInt64(ch), is64: false)
                return dst
            case .ident(let name):
                guard let slot = state.locals[name] else { throw Arm64EmitError("unknown ident '\(name)'") }
                return slot.reg
            case .member(let base, let name):
                if name == "len", case .ident(let sName) = base, let lenReg = state.locals[sName]?.lenReg {
                    return lenReg
                }
                throw Arm64EmitError("unsupported member '.\(name)' in ARM64 emitter")
            case .index(let base, let idx):
                guard case .ident(let sName) = base, let slot = state.locals[sName] else {
                    throw Arm64EmitError("unsupported span index")
                }
                let idxReg = try emitExpr(idx, hint: .usize, state: &state)
                let dst = state.allocScratch()
                state.asm.ldrbReg(dst, base: slot.reg, index: idxReg)
                return dst
            case .binary(let op, let lhs, let rhs):
                return try emitBinary(op, lhs: lhs, rhs: rhs, hint: hint, state: &state)
            case .ifExpr(let cond, let thenB, let elseB):
                return try emitIf(cond: cond, thenB: thenB, elseB: elseB, hint: hint, state: &state)
            case .moveExpr(let i), .mutExpr(let i), .tryPropagate(let i):
                return try emitExpr(i, hint: hint, state: &state)
            default:
                throw Arm64EmitError("unsupported expression in ARM64 emitter")
        }
    }

    private static func emitBinary(
        _ op: BinaryOp,
        lhs: Expr,
        rhs: Expr,
        hint: AlType,
        state: inout CodegenState
    ) throws(Arm64EmitError) -> Arm64Reg {
        let opTy = inferType(lhs, locals: state.locals, hint: hint)
        let wide = is64Bit(opTy)
        let signed = opTy.isSignedInt
        let lReg = try emitExpr(lhs, hint: opTy, state: &state)

        // Immediate shift fast path (`>> 1`, `>> 2`) -> 1-instruction `LSR`!
        if op == .shr, case .intLit(let sh) = rhs, sh >= 0 && sh < 64 {
            let dst = state.allocScratch()
            if wide { state.asm.lsrImm64(dst, lReg, UInt32(sh)) } else { state.asm.lsrImm32(dst, lReg, UInt32(sh)) }
            return dst
        }

        let rReg = try emitExpr(rhs, hint: opTy, state: &state)
        let dst = state.allocScratch()
        switch op {
            case .add, .addWrap: state.asm.addReg(dst, lReg, rReg, is64: wide)
            case .sub, .subWrap: state.asm.subReg(dst, lReg, rReg, is64: wide)
            case .mul, .mulWrap: state.asm.mulReg(dst, lReg, rReg, is64: wide)
            case .bitAnd, .and: state.asm.andReg(dst, lReg, rReg, is64: wide)
            case .bitOr, .or: state.asm.orrReg(dst, lReg, rReg, is64: wide)
            case .bitXor: state.asm.eorReg(dst, lReg, rReg, is64: wide)
            case .shl: state.asm.lslReg(dst, lReg, rReg, is64: wide)
            case .shr: state.asm.lsrReg(dst, lReg, rReg, is64: wide)
            case .eq, .ne, .lt, .le, .gt, .ge:
                state.asm.cmpReg(lReg, rReg, is64: wide)
                state.asm.cset(dst, condCode(op, signed: signed), is64: false)
            default:
                throw Arm64EmitError("unsupported binary op '\(op)' in ARM64 emitter")
        }
        return dst
    }

    private static func emitIf(
        cond: Expr,
        thenB: BlockExpr,
        elseB: BlockExpr?,
        hint: AlType,
        state: inout CodegenState
    ) throws(Arm64EmitError) -> Arm64Reg {
        // Branchless `CMP + CSEL` when both arms are pure expressions (zero branch mispredictions!)
        if let elseB, thenB.statements.isEmpty, elseB.statements.isEmpty,
            let thenExpr = thenB.trailingExpr, let elseExpr = elseB.trailingExpr,
            case .binary(let cmpOp, let cLhs, let cRhs) = cond,
            let cc = tryCompareCond(cmpOp, lhs: cLhs, locals: state.locals, hint: hint)
        {
            let cmpTy = inferType(cLhs, locals: state.locals, hint: hint)
            let thenReg = try emitExpr(thenExpr, hint: hint, state: &state)
            let elseReg = try emitExpr(elseExpr, hint: hint, state: &state)
            let lReg = try emitExpr(cLhs, hint: cmpTy, state: &state)
            let rReg = try emitExpr(cRhs, hint: cmpTy, state: &state)
            let dst = state.allocScratch()
            state.asm.cmpReg(lReg, rReg, is64: is64Bit(cmpTy))
            state.asm.csel(dst, thenReg, elseReg, cc, is64: is64Bit(hint))
            return dst
        }

        let condReg = try emitExpr(cond, hint: .bool, state: &state)
        let elseLbl = state.freshLabel("else")
        let endLbl = state.freshLabel("endif")
        let dst = state.allocScratch()
        state.asm.cbz(condReg, elseLbl, is64: false)
        let tReg = try emitBlock(thenB, targetType: hint, state: &state)
        state.asm.movReg(dst, tReg, is64: is64Bit(hint))
        state.asm.branch(endLbl)
        state.asm.bindLabel(elseLbl)
        if let elseB {
            let eReg = try emitBlock(elseB, targetType: hint, state: &state)
            state.asm.movReg(dst, eReg, is64: is64Bit(hint))
        }
        state.asm.bindLabel(endLbl)
        return dst
    }

    private static func tryCompareCond(
        _ op: BinaryOp,
        lhs: Expr,
        locals: [String: LocalReg],
        hint: AlType
    ) -> Arm64Cond? {
        let signed = inferType(lhs, locals: locals, hint: hint).isSignedInt
        switch op {
            case .eq, .ne, .lt, .le, .gt, .ge: return condCode(op, signed: signed)
            default: return nil
        }
    }

    private static func condCode(_ op: BinaryOp, signed: Bool) -> Arm64Cond {
        switch op {
            case .eq: return .eq
            case .ne: return .ne
            case .lt: return signed ? .lt : .lo
            case .le: return signed ? .le : .ls
            case .gt: return signed ? .gt : .hi
            case .ge: return signed ? .ge : .hs
            default: return .ne
        }
    }

    private static func inferType(_ expr: Expr, locals: [String: LocalReg], hint: AlType) -> AlType {
        if case .ident(let name) = expr, let slot = locals[name] { return slot.type }
        return hint
    }
}
