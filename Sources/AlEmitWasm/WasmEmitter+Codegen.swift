internal import AlCheck
internal import AlParse

extension WasmEmitter {
    static func compileFunction(_ fn: FunctionDecl, sig: FunctionSignature) throws(WasmEmitError) -> [UInt8] {
        var comp = FnCompiler()
        for (param, ty) in zip(fn.params, sig.params) {
            if case .span = ty.unwrappedSecret {
                let ptrIdx = comp.nextLocalIndex
                let lenIdx = comp.nextLocalIndex + 1
                comp.nextLocalIndex += 2
                comp.locals[param.name] = LocalSlot(index: ptrIdx, type: ty, lenIndex: lenIdx)
            } else {
                let idx = comp.nextLocalIndex
                comp.nextLocalIndex += 1
                comp.locals[param.name] = LocalSlot(index: idx, type: ty, lenIndex: nil)
            }
        }

        try compileBlock(fn.body, expectValue: sig.returnType != .void, expectedType: sig.returnType, into: &comp)
        comp.emit(0x0B)

        var out: [UInt8] = []
        appendULEB(UInt32(comp.extraLocalTypes.count), to: &out)
        for ty in comp.extraLocalTypes {
            appendULEB(1, to: &out)
            out.append(ty)
        }
        out.append(contentsOf: comp.code)
        return out
    }

    static func compileBlock(
        _ block: BlockExpr,
        expectValue: Bool,
        expectedType: AlType,
        into comp: inout FnCompiler
    ) throws(WasmEmitError) {
        for stmt in block.statements {
            try compileStmt(stmt, retType: expectedType, into: &comp)
        }
        if let trailing = block.trailingExpr {
            try compileExpr(trailing, hint: expectedType, into: &comp)
            if !expectValue { comp.emit(0x1A) }
        } else if expectValue {
            if wasmValType(expectedType) == valI64 { comp.emitI64Const(0) } else { comp.emitI32Const(0) }
        }
    }

    private static func compileStmt(_ stmt: Stmt, retType: AlType, into comp: inout FnCompiler) throws(WasmEmitError) {
        switch stmt {
            case .ghostBind:
                break  // 0-graded ghost binding: erased at WASM codegen!
            case .letBind(let name, let tyExpr, let val), .asyncLetBind(let name, let tyExpr, let val),
                .varBind(let name, let tyExpr, let val):
                let ty = tyExpr.map(resolveScalar) ?? .i32
                let idx = comp.allocLocal(name: name, type: ty)
                try compileExpr(val, hint: ty, into: &comp)
                comp.emitLocalSet(idx)

            case .memberAssign:
                break
            case .assign(let target, let op, let val):
                try compileAssign(target: target, op: op, val: val, into: &comp)

            case .returnStmt(let expr):
                if let expr { try compileExpr(expr, hint: retType, into: &comp) }
                comp.emit(0x0F)

            case .forRange(let loop):
                try compileForRange(loop, into: &comp)

            case .forCond(let loop):
                try compileForCond(loop, into: &comp)

            case .forIn, .deferStmt, .throwStmt, .indexAssign, .breakStmt, .continueStmt:
                break

            case .expr(let expr):
                try compileExprStmt(expr, into: &comp)
        }
    }

    private static func compileAssign(
        target: String,
        op: AssignOp,
        val: Expr,
        into comp: inout FnCompiler
    ) throws(WasmEmitError) {
        guard let slot = comp.locals[target] else {
            throw WasmEmitError("unknown variable '\(target)'")
        }
        let is64 = wasmValType(slot.type) == valI64
        if op == .set {
            try compileExpr(val, hint: slot.type, into: &comp)
            comp.emitLocalSet(slot.index)
            return
        }
        comp.emitLocalGet(slot.index)
        try compileExpr(val, hint: slot.type, into: &comp)
        switch op {
            case .add: comp.emit(is64 ? 0x7C : 0x6A)
            case .sub: comp.emit(is64 ? 0x7D : 0x6B)
            case .mul: comp.emit(is64 ? 0x7E : 0x6C)
            case .bitAnd: comp.emit(is64 ? 0x83 : 0x71)
            case .bitOr: comp.emit(is64 ? 0x84 : 0x72)
            case .bitXor: comp.emit(is64 ? 0x85 : 0x73)
            case .set: break
        }
        comp.emitLocalSet(slot.index)
    }

    private static func compileForRange(_ loop: ForRangeStmt, into comp: inout FnCompiler) throws(WasmEmitError) {
        let iIdx = comp.allocLocal(name: loop.binding, type: .usize)
        let endIdx = comp.allocLocal(name: "__end_\(comp.nextLocalIndex)", type: .usize)
        try compileExpr(loop.start, hint: .usize, into: &comp)
        comp.emitLocalSet(iIdx)
        try compileExpr(loop.end, hint: .usize, into: &comp)
        comp.emitLocalSet(endIdx)

        comp.emit(0x02)
        comp.emit(0x40)
        comp.emit(0x03)
        comp.emit(0x40)
        comp.emitLocalGet(iIdx)
        comp.emitLocalGet(endIdx)
        comp.emit(loop.inclusive ? 0x4B : 0x4F)
        comp.emit(0x0D)
        appendULEB(1, to: &comp.code)

        try compileBlock(loop.body, expectValue: false, expectedType: .void, into: &comp)

        comp.emitLocalGet(iIdx)
        comp.emitI32Const(1)
        comp.emit(0x6A)
        comp.emitLocalSet(iIdx)
        comp.emit(0x0C)
        appendULEB(0, to: &comp.code)
        comp.emit(0x0B)
        comp.emit(0x0B)
    }

    private static func compileForCond(_ loop: ForCondStmt, into comp: inout FnCompiler) throws(WasmEmitError) {
        comp.emit(0x02)
        comp.emit(0x40)
        comp.emit(0x03)
        comp.emit(0x40)
        try compileExpr(loop.cond, hint: .bool, into: &comp)
        comp.emit(0x45)
        comp.emit(0x0D)
        appendULEB(1, to: &comp.code)
        try compileBlock(loop.body, expectValue: false, expectedType: .void, into: &comp)
        comp.emit(0x0C)
        appendULEB(0, to: &comp.code)
        comp.emit(0x0B)
        comp.emit(0x0B)
    }

    private static func compileExprStmt(_ expr: Expr, into comp: inout FnCompiler) throws(WasmEmitError) {
        if case .ifExpr(let cond, let thenB, let elseB) = expr {
            try compileExpr(cond, hint: .bool, into: &comp)
            comp.emit(0x04)
            comp.emit(0x40)
            try compileBlock(thenB, expectValue: false, expectedType: .void, into: &comp)
            if let elseB {
                comp.emit(0x05)
                try compileBlock(elseB, expectValue: false, expectedType: .void, into: &comp)
            }
            comp.emit(0x0B)
            return
        }
        try compileExpr(expr, hint: .i32, into: &comp)
        comp.emit(0x1A)
    }

    static func compileExpr(_ expr: Expr, hint: AlType, into comp: inout FnCompiler) throws(WasmEmitError) {
        let is64 = wasmValType(hint) == valI64
        switch expr {
            case .intLit(let val):
                if is64 { comp.emitI64Const(val) } else { comp.emitI32Const(Int32(truncatingIfNeeded: val)) }
            case .boolLit(let b):
                comp.emitI32Const(b ? 1 : 0)
            case .charLit(let ch):
                comp.emitI32Const(Int32(ch))
            case .ident(let name):
                guard let slot = comp.locals[name] else { throw WasmEmitError("unknown identifier '\(name)'") }
                comp.emitLocalGet(slot.index)
            case .member(let base, let name):
                try compileMember(base: base, name: name, into: &comp)
            case .index(let base, let idx):
                try compileIndex(base: base, idx: idx, into: &comp)
            case .unary(let op, let inner):
                try compileUnary(op, inner: inner, hint: hint, into: &comp)
            case .binary(let op, let lhs, let rhs):
                try compileBinary(op, lhs: lhs, rhs: rhs, hint: hint, into: &comp)
            case .ifExpr(let cond, let thenB, let elseB):
                try compileIfExpr(cond: cond, thenB: thenB, elseB: elseB, hint: hint, into: &comp)
            case .cast(let inner, let targetTy):
                try compileCast(inner: inner, targetTy: targetTy, hint: hint, into: &comp)
            case .moveExpr(let i), .mutExpr(let i), .tryExpr(let i), .tryPropagate(let i):
                try compileExpr(i, hint: hint, into: &comp)
            default:
                throw WasmEmitError("unsupported expression in al-0 wasm emitter")
        }
    }

    private static func compileMember(base: Expr, name: String, into comp: inout FnCompiler) throws(WasmEmitError) {
        if name == "count", case .ident(let spanName) = base,
            let slot = comp.locals[spanName], let lenIdx = slot.lenIndex
        {
            comp.emitLocalGet(lenIdx)
            return
        }
        throw WasmEmitError("unsupported member '.\(name)' in al-0 wasm emitter")
    }

    private static func compileIndex(base: Expr, idx: Expr, into comp: inout FnCompiler) throws(WasmEmitError) {
        guard case .ident(let spanName) = base, let slot = comp.locals[spanName] else {
            throw WasmEmitError("unsupported span index target")
        }
        comp.emitLocalGet(slot.index)
        try compileExpr(idx, hint: .usize, into: &comp)
        comp.emit(0x6A)
        comp.emit(0x2D)
        appendULEB(0, to: &comp.code)
        appendULEB(0, to: &comp.code)
    }

    private static func compileUnary(_ op: UnaryOp, inner: Expr, hint: AlType, into comp: inout FnCompiler)
        throws(WasmEmitError)
    {
        let is64 = wasmValType(hint) == valI64
        switch op {
            case .neg:
                if is64 { comp.emitI64Const(0) } else { comp.emitI32Const(0) }
                try compileExpr(inner, hint: hint, into: &comp)
                comp.emit(is64 ? 0x7D : 0x6B)
            case .not:
                try compileExpr(inner, hint: .bool, into: &comp)
                comp.emit(0x45)
            case .bitNot:
                try compileExpr(inner, hint: hint, into: &comp)
                if is64 {
                    comp.emitI64Const(-1)
                    comp.emit(0x85)
                } else {
                    comp.emitI32Const(-1)
                    comp.emit(0x73)
                }
        }
    }

    private static func compileBinary(
        _ op: BinaryOp,
        lhs: Expr,
        rhs: Expr,
        hint: AlType,
        into comp: inout FnCompiler
    ) throws(WasmEmitError) {
        let opTy = inferType(lhs, locals: comp.locals, hint: hint)
        let op64 = wasmValType(opTy) == valI64
        let signed = opTy.isSignedInt
        try compileExpr(lhs, hint: opTy, into: &comp)
        try compileExpr(rhs, hint: opTy, into: &comp)

        switch op {
            case .add, .addWrap: comp.emit(op64 ? 0x7C : 0x6A)
            case .sub, .subWrap: comp.emit(op64 ? 0x7D : 0x6B)
            case .mul, .mulWrap: comp.emit(op64 ? 0x7E : 0x6C)
            case .div: comp.emit(op64 ? (signed ? 0x7F : 0x80) : (signed ? 0x6D : 0x6E))
            case .mod: comp.emit(op64 ? (signed ? 0x81 : 0x82) : (signed ? 0x6F : 0x70))
            case .bitAnd, .and: comp.emit(op64 ? 0x83 : 0x71)
            case .bitOr, .or: comp.emit(op64 ? 0x84 : 0x72)
            case .bitXor: comp.emit(op64 ? 0x85 : 0x73)
            case .shl: comp.emit(op64 ? 0x86 : 0x74)
            case .shr: comp.emit(op64 ? (signed ? 0x87 : 0x88) : (signed ? 0x75 : 0x76))
            case .eq, .equiv: comp.emit(op64 ? 0x51 : 0x46)
            case .ne: comp.emit(op64 ? 0x52 : 0x47)
            case .lt: comp.emit(op64 ? (signed ? 0x53 : 0x54) : (signed ? 0x48 : 0x49))
            case .gt: comp.emit(op64 ? (signed ? 0x55 : 0x56) : (signed ? 0x4A : 0x4B))
            case .le: comp.emit(op64 ? (signed ? 0x57 : 0x58) : (signed ? 0x4C : 0x4D))
            case .ge: comp.emit(op64 ? (signed ? 0x59 : 0x5A) : (signed ? 0x4E : 0x4F))
            case .addSat: compileAddSat(opTy: opTy, into: &comp)
            case .subSat: compileSubSat(opTy: opTy, into: &comp)
            default: throw WasmEmitError("unsupported binary op \(op) in al-0 wasm emitter")
        }
    }

    private static func compileAddSat(opTy: AlType, into comp: inout FnCompiler) {
        let rTmp = comp.allocLocal(name: "__sat_r_\(comp.nextLocalIndex)", type: opTy)
        let lTmp = comp.allocLocal(name: "__sat_l_\(comp.nextLocalIndex)", type: opTy)
        let sTmp = comp.allocLocal(name: "__sat_s_\(comp.nextLocalIndex)", type: opTy)
        comp.emitLocalSet(rTmp)
        comp.emitLocalSet(lTmp)
        comp.emitLocalGet(lTmp)
        comp.emitLocalGet(rTmp)
        comp.emit(0x6A)
        comp.emitLocalSet(sTmp)
        if opTy.unwrappedSecret == .u8 {
            comp.emitI32Const(255)
            comp.emitLocalGet(sTmp)
            comp.emitLocalGet(sTmp)
            comp.emitI32Const(255)
            comp.emit(0x4B)
            comp.emit(0x1B)
        } else {
            comp.emitI32Const(-1)
            comp.emitLocalGet(sTmp)
            comp.emitLocalGet(sTmp)
            comp.emitLocalGet(lTmp)
            comp.emit(0x49)
            comp.emit(0x1B)
        }
    }

    private static func compileSubSat(opTy: AlType, into comp: inout FnCompiler) {
        let rTmp = comp.allocLocal(name: "__sub_r_\(comp.nextLocalIndex)", type: opTy)
        let lTmp = comp.allocLocal(name: "__sub_l_\(comp.nextLocalIndex)", type: opTy)
        comp.emitLocalSet(rTmp)
        comp.emitLocalSet(lTmp)
        comp.emitI32Const(0)
        comp.emitLocalGet(lTmp)
        comp.emitLocalGet(rTmp)
        comp.emit(0x6B)
        comp.emitLocalGet(lTmp)
        comp.emitLocalGet(rTmp)
        comp.emit(0x49)
        comp.emit(0x1B)
    }

    private static func compileIfExpr(
        cond: Expr,
        thenB: BlockExpr,
        elseB: BlockExpr?,
        hint: AlType,
        into comp: inout FnCompiler
    ) throws(WasmEmitError) {
        try compileExpr(cond, hint: .bool, into: &comp)
        comp.emit(0x04)
        comp.emit(wasmValType(hint))
        try compileBlock(thenB, expectValue: true, expectedType: hint, into: &comp)
        comp.emit(0x05)
        if let elseB {
            try compileBlock(elseB, expectValue: true, expectedType: hint, into: &comp)
        } else if wasmValType(hint) == valI64 {
            comp.emitI64Const(0)
        } else {
            comp.emitI32Const(0)
        }
        comp.emit(0x0B)
    }

    private static func compileCast(
        inner: Expr,
        targetTy: TypeExpr,
        hint: AlType,
        into comp: inout FnCompiler
    ) throws(WasmEmitError) {
        let dst = resolveScalar(targetTy)
        let src = inferType(inner, locals: comp.locals, hint: hint)
        try compileExpr(inner, hint: src, into: &comp)
        if wasmValType(src) == valI32 && wasmValType(dst) == valI64 {
            comp.emit(src.isSignedInt ? 0xAC : 0xAD)
        } else if wasmValType(src) == valI64 && wasmValType(dst) == valI32 {
            comp.emit(0xA7)
        }
    }
}
