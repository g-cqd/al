internal import AlCheck
internal import AlParse

extension X64Emitter {
    static func emitBlock(
        _ block: BlockExpr,
        targetType: AlType,
        state: inout CodegenState
    ) throws(X64EmitError) -> X64Reg {
        for stmt in block.statements {
            try emitStmt(stmt, retType: targetType, state: &state)
        }
        if let trailing = block.trailingExpr {
            return try emitExpr(trailing, hint: targetType, state: &state)
        }
        return .rax
    }

    private static func emitStmt(_ stmt: Stmt, retType: AlType, state: inout CodegenState) throws(X64EmitError) {
        switch stmt {
            case .ghostBind:
                break  // 0-graded ghost binding: erased at native codegen!
            case .letBind(let name, _, let val), .asyncLetBind(let name, _, let val),
                .varBind(let name, _, let val):
                let reg = try emitExpr(val, hint: retType, state: &state)
                let dst = state.allocScratch()
                if dst != reg { state.asm.movReg(dst, reg, is64: is64Bit(retType)) }
                state.locals[name] = LocalReg(reg: dst, type: retType, lenReg: nil)

            case .memberAssign:
                break
            case .assign(let target, let op, let val):
                guard let slot = state.locals[target] else { throw X64EmitError("unknown variable '\(target)'") }
                let rhs = try emitExpr(val, hint: slot.type, state: &state)
                let wide = is64Bit(slot.type)
                switch op {
                    case .set: state.asm.movReg(slot.reg, rhs, is64: wide)
                    case .add: state.asm.addReg(slot.reg, rhs, is64: wide)
                    case .sub: state.asm.subReg(slot.reg, rhs, is64: wide)
                    case .mul: state.asm.imulReg(slot.reg, rhs, is64: wide)
                    case .bitOr: state.asm.orReg(slot.reg, rhs, is64: wide)
                    case .bitAnd: state.asm.andReg(slot.reg, rhs, is64: wide)
                    case .bitXor: state.asm.xorReg(slot.reg, rhs, is64: wide)
                }

            case .returnStmt(let expr):
                if let expr {
                    let reg = try emitExpr(expr, hint: retType, state: &state)
                    if reg != .rax { state.asm.movReg(.rax, reg, is64: is64Bit(retType)) }
                }
                state.asm.ret()

            case .forRange, .forIn, .forCond, .deferStmt, .throwStmt, .indexAssign, .breakStmt, .continueStmt:
                break

            case .expr(let expr):
                _ = try emitExpr(expr, hint: retType, state: &state)
        }
    }

    static func emitExpr(_ expr: Expr, hint: AlType, state: inout CodegenState) throws(X64EmitError) -> X64Reg {
        switch expr {
            case .intLit(let val):
                let dst = state.allocScratch()
                state.asm.movImm32(dst, Int32(truncatingIfNeeded: val))
                return dst
            case .boolLit(let b):
                let dst = state.allocScratch()
                state.asm.movImm32(dst, b ? 1 : 0)
                return dst
            case .charLit(let ch):
                let dst = state.allocScratch()
                state.asm.movImm32(dst, Int32(ch))
                return dst
            case .ident(let name):
                guard let slot = state.locals[name] else { throw X64EmitError("unknown ident '\(name)'") }
                return slot.reg
            case .binary(let op, let lhs, let rhs):
                return try emitBinary(op, lhs: lhs, rhs: rhs, hint: hint, state: &state)
            case .ifExpr(let cond, let thenB, let elseB):
                return try emitIf(cond: cond, thenB: thenB, elseB: elseB, hint: hint, state: &state)
            case .moveExpr(let i), .mutExpr(let i), .tryExpr(let i), .tryPropagate(let i):
                return try emitExpr(i, hint: hint, state: &state)
            default:
                throw X64EmitError("unsupported expression in x86-64 emitter")
        }
    }

    private static func emitBinary(
        _ op: BinaryOp,
        lhs: Expr,
        rhs: Expr,
        hint: AlType,
        state: inout CodegenState
    ) throws(X64EmitError) -> X64Reg {
        let opTy = inferType(lhs, locals: state.locals, hint: hint)
        let wide = is64Bit(opTy)
        let lReg = try emitExpr(lhs, hint: opTy, state: &state)
        let dst = state.allocScratch()
        if dst != lReg { state.asm.movReg(dst, lReg, is64: wide) }

        if op == .shr, case .intLit(let sh) = rhs, sh >= 0 && sh < 64 {
            state.asm.shrImm(dst, UInt8(sh), is64: wide)
            return dst
        }

        let rReg = try emitExpr(rhs, hint: opTy, state: &state)
        switch op {
            case .add, .addWrap: state.asm.addReg(dst, rReg, is64: wide)
            case .sub, .subWrap: state.asm.subReg(dst, rReg, is64: wide)
            case .mul, .mulWrap: state.asm.imulReg(dst, rReg, is64: wide)
            case .bitAnd, .and: state.asm.andReg(dst, rReg, is64: wide)
            case .bitOr, .or: state.asm.orReg(dst, rReg, is64: wide)
            case .bitXor: state.asm.xorReg(dst, rReg, is64: wide)
            default: throw X64EmitError("unsupported binary op '\(op)' in x86-64 emitter")
        }
        return dst
    }

    private static func emitIf(
        cond: Expr,
        thenB: BlockExpr,
        elseB: BlockExpr?,
        hint: AlType,
        state: inout CodegenState
    ) throws(X64EmitError) -> X64Reg {
        // Branchless `CMP + CMOVcc` for pure conditional expressions (e.g. `clamp`!)
        if let elseB, thenB.statements.isEmpty, elseB.statements.isEmpty,
            let thenExpr = thenB.trailingExpr, let elseExpr = elseB.trailingExpr,
            case .binary(let cmpOp, let cLhs, let cRhs) = cond,
            let cc = condCode(cmpOp, signed: inferType(cLhs, locals: state.locals, hint: hint).isSignedInt)
        {
            let cmpTy = inferType(cLhs, locals: state.locals, hint: hint)
            let elseReg = try emitExpr(elseExpr, hint: hint, state: &state)
            let thenReg = try emitExpr(thenExpr, hint: hint, state: &state)
            let dst = state.allocScratch()
            if dst != elseReg { state.asm.movReg(dst, elseReg, is64: is64Bit(hint)) }
            let lReg = try emitExpr(cLhs, hint: cmpTy, state: &state)
            let rReg = try emitExpr(cRhs, hint: cmpTy, state: &state)
            state.asm.cmpReg(lReg, rReg, is64: is64Bit(cmpTy))
            state.asm.cmov(cc, dst: dst, src: thenReg, is64: is64Bit(hint))
            return dst
        }
        throw X64EmitError("complex control-flow 'if' not yet lowered in x86-64 emitter")
    }

    private static func condCode(_ op: BinaryOp, signed: Bool) -> X64Cond? {
        switch op {
            case .eq: return .e
            case .ne: return .ne
            case .lt: return signed ? .l : .b
            case .le: return signed ? .le : .be
            case .gt: return signed ? .g : .a
            case .ge: return signed ? .ge : .ae
            default: return nil
        }
    }

    private static func inferType(_ expr: Expr, locals: [String: LocalReg], hint: AlType) -> AlType {
        if case .ident(let name) = expr, let slot = locals[name] { return slot.type }
        return hint
    }
}
