internal import AlCheck
internal import AlParse
internal import Foundation

extension MetalAIREmitter {
    static func emitBlock(_ block: BlockExpr, into b: inout AIRBuilder) {
        for stmt in block.statements {
            if b.terminated { break }
            emitStmt(stmt, into: &b)
        }
        if !b.terminated, let trailing = block.trailingExpr {
            _ = emitExpr(trailing, hint: .void, into: &b)
        }
    }

    private static func emitStmt(_ stmt: Stmt, into b: inout AIRBuilder) {
        switch stmt {
            case .letBind(let name, let tyExpr, let val):
                let ty = resolveHint(tyExpr) ?? inferType(val, b: b, hint: .f32)
                let v = emitExpr(val, hint: ty, into: &b)
                b.locals[name] = (v, ty, false)
            case .varBind(let name, let tyExpr, let val):
                let ty = resolveHint(tyExpr) ?? inferType(val, b: b, hint: .f32)
                let irTy = airScalarType(ty) ?? "float"
                let ptr = b.fresh("var_\(name)")
                b.emitAlloca(ptr, irType: irTy)
                let v = emitExpr(val, hint: ty, into: &b)
                b.emit("store \(irTy) \(v), \(irTy)* \(ptr)")
                b.locals[name] = (ptr, ty, true)
            case .assign(let target, let op, let val):
                emitAssign(target: target, op: op, val: val, into: &b)
            case .indexAssign(let target, let idx, let val):
                emitIndexAssign(target: target, idx: idx, val: val, into: &b)
            case .forRange(let loop):
                emitForRange(loop, into: &b)
            case .returnStmt:
                b.emit("ret void")
                b.terminated = true
            case .expr(let e):
                _ = emitExpr(e, hint: .void, into: &b)
            default:
                break
        }
    }

    private static func emitAssign(target: String, op: AssignOp, val: Expr, into b: inout AIRBuilder) {
        guard let slot = b.locals[target], slot.isPtr, let irTy = airScalarType(slot.type) else { return }
        let rhs = emitExpr(val, hint: slot.type, into: &b)
        if op == .set {
            b.emit("store \(irTy) \(rhs), \(irTy)* \(slot.irName)")
            return
        }
        let cur = b.fresh("cur")
        b.emit("\(cur) = load \(irTy), \(irTy)* \(slot.irName)")
        let binOp = assignToBinaryOp(op)
        let next = emitBinaryVal(op: binOp, lhs: cur, rhs: rhs, type: slot.type, into: &b)
        b.emit("store \(irTy) \(next), \(irTy)* \(slot.irName)")
    }

    private static func emitIndexAssign(target: String, idx: Expr, val: Expr, into b: inout AIRBuilder) {
        guard let buf = b.buffers[target], let elemIR = airScalarType(buf.elemType) else { return }
        let idxVal = emitIndexI64(idx, into: &b)
        let elemVal = emitExpr(val, hint: buf.elemType, into: &b)
        let gep = b.fresh("gep")
        let align = airByteSize(buf.elemType)
        b.emit("\(gep) = getelementptr inbounds \(elemIR), \(elemIR) addrspace(1)* \(buf.irName), i64 \(idxVal)")
        b.emit("store \(elemIR) \(elemVal), \(elemIR) addrspace(1)* \(gep), align \(align)")
    }

    private static func emitForRange(_ loop: ForRangeStmt, into b: inout AIRBuilder) {
        let startVal = emitExpr(loop.start, hint: .u32, into: &b)
        let endVal = emitExpr(loop.end, hint: .u32, into: &b)
        let ptr = b.fresh("loop_\(loop.binding)")
        b.emitAlloca(ptr, irType: "i32")
        b.emit("store i32 \(startVal), i32* \(ptr)")
        let prev = b.locals[loop.binding]
        b.locals[loop.binding] = (ptr, .u32, true)

        let condLbl = b.freshLabel("for_cond")
        let bodyLbl = b.freshLabel("for_body")
        let doneLbl = b.freshLabel("for_done")
        b.emit("br label %\(condLbl)")
        b.lines.append("\(condLbl):")
        let cur = b.fresh("idx")
        b.emit("\(cur) = load i32, i32* \(ptr)")
        let cmp = b.fresh("cmp")
        let pred = loop.inclusive ? "ule" : "ult"
        b.emit("\(cmp) = icmp \(pred) i32 \(cur), \(endVal)")
        b.emit("br i1 \(cmp), label %\(bodyLbl), label %\(doneLbl)")
        b.lines.append("\(bodyLbl):")
        emitBlock(loop.body, into: &b)
        if !b.terminated {
            let cur2 = b.fresh("idx")
            let next = b.fresh("next")
            b.emit("\(cur2) = load i32, i32* \(ptr)")
            b.emit("\(next) = add i32 \(cur2), 1")
            b.emit("store i32 \(next), i32* \(ptr)")
            b.emit("br label %\(condLbl)")
        }
        b.terminated = false
        b.lines.append("\(doneLbl):")
        b.locals[loop.binding] = prev
    }

    static func emitExpr(_ expr: Expr, hint: AlType, into b: inout AIRBuilder) -> String {
        switch expr {
            case .intLit(let n):
                if hint == .f32 || hint == .f64 { return formatAIRFloat(Double(n)) }
                return "\(n)"
            case .floatLit(let d):
                return formatAIRFloat(d)
            case .boolLit(let v):
                return v ? "true" : "false"
            case .ident(let name):
                guard let slot = b.locals[name] else { return "0" }
                if !slot.isPtr { return slot.irName }
                let irTy = airScalarType(slot.type) ?? "float"
                let ld = b.fresh("ld")
                b.emit("\(ld) = load \(irTy), \(irTy)* \(slot.irName)")
                return ld
            case .index(.ident(let base), let idx):
                guard let buf = b.buffers[base], let elemIR = airScalarType(buf.elemType) else { return "0" }
                let idx64 = emitIndexI64(idx, into: &b)
                let gep = b.fresh("gep")
                let ld = b.fresh("val")
                let align = airByteSize(buf.elemType)
                b.emit("\(gep) = getelementptr inbounds \(elemIR), \(elemIR) addrspace(1)* \(buf.irName), i64 \(idx64)")
                b.emit("\(ld) = load \(elemIR), \(elemIR) addrspace(1)* \(gep), align \(align)")
                return ld
            case .binary(let op, let lhs, let rhs):
                let opTy = inferType(lhs, b: b, hint: hint)
                let l = emitExpr(lhs, hint: opTy, into: &b)
                let r = emitExpr(rhs, hint: opTy, into: &b)
                return emitBinaryVal(op: op, lhs: l, rhs: r, type: opTy, into: &b)
            case .unary(let op, let inner):
                let ty = inferType(inner, b: b, hint: hint)
                let v = emitExpr(inner, hint: ty, into: &b)
                let res = b.fresh("un")
                if op == .neg {
                    if ty == .f32 || ty == .f64 {
                        b.emit("\(res) = fneg fast \(airScalarType(ty) ?? "float") \(v)")
                    } else {
                        b.emit("\(res) = sub \(airScalarType(ty) ?? "i32") 0, \(v)")
                    }
                    return res
                }
                if op == .not {
                    b.emit("\(res) = xor i1 \(v), true")
                    return res
                }
                b.emit("\(res) = xor \(airScalarType(ty) ?? "i32") \(v), -1")
                return res
            case .cast(let inner, let targetTyExpr):
                return emitCast(inner: inner, to: resolveHint(targetTyExpr) ?? hint, into: &b)
            case .ifExpr(let cond, let thenB, let elseB):
                return emitIfExpr(cond: cond, thenB: thenB, elseB: elseB, hint: hint, into: &b)
            case .call(let callee, _, let args):
                return emitIntrinsicCall(callee: callee, args: args, into: &b)
            default:
                return "0"
        }
    }

    private static func emitIntrinsicCall(callee: Expr, args: [CallArg], into b: inout AIRBuilder) -> String {
        guard case .member(.ident("Gpu"), let name) = callee else { return "0" }
        switch name {
            case "fma" where args.count >= 3:
                b.intrinsics.insert("air.fma.f32")
                let a = emitExpr(args[0].value, hint: .f32, into: &b)
                let x = emitExpr(args[1].value, hint: .f32, into: &b)
                let c = emitExpr(args[2].value, hint: .f32, into: &b)
                let r = b.fresh("fma")
                b.emit("\(r) = tail call fast float @air.fma.f32(float \(a), float \(x), float \(c))")
                return r
            case "simd_sum" where args.count >= 1:
                b.intrinsics.insert("air.simd_sum.f32")
                let v = emitExpr(args[0].value, hint: .f32, into: &b)
                let r = b.fresh("ssum")
                b.emit("\(r) = tail call fast float @air.simd_sum.f32(float \(v))")
                return r
            case "simd_min" where args.count >= 1:
                b.intrinsics.insert("air.simd_min.f32")
                let v = emitExpr(args[0].value, hint: .f32, into: &b)
                let r = b.fresh("smin")
                b.emit("\(r) = tail call fast float @air.simd_min.f32(float \(v))")
                return r
            case "simd_max" where args.count >= 1:
                b.intrinsics.insert("air.simd_max.f32")
                let v = emitExpr(args[0].value, hint: .f32, into: &b)
                let r = b.fresh("smax")
                b.emit("\(r) = tail call fast float @air.simd_max.f32(float \(v))")
                return r
            case "barrier":
                b.intrinsics.insert("air.wg.barrier")
                b.emit("tail call void @air.wg.barrier(i32 2, i32 5, i32 1)")
                return "0"
            case "device_barrier":
                b.intrinsics.insert("air.wg.barrier")
                b.emit("tail call void @air.wg.barrier(i32 1, i32 5, i32 1)")
                return "0"
            default:
                return "0"
        }
    }

    private static func emitIfExpr(
        cond: Expr,
        thenB: BlockExpr,
        elseB: BlockExpr?,
        hint: AlType,
        into b: inout AIRBuilder
    ) -> String {
        let condVal = emitExpr(cond, hint: .bool, into: &b)
        let thenLbl = b.freshLabel("if_then")
        let elseLbl = b.freshLabel("if_else")
        let endLbl = b.freshLabel("if_end")
        if hint == .void || elseB == nil {
            b.emit("br i1 \(condVal), label %\(thenLbl), label %\(elseB != nil ? elseLbl : endLbl)")
            b.lines.append("\(thenLbl):")
            emitBlock(thenB, into: &b)
            if !b.terminated { b.emit("br label %\(endLbl)") }
            b.terminated = false
            if let elseB {
                b.lines.append("\(elseLbl):")
                emitBlock(elseB, into: &b)
                if !b.terminated { b.emit("br label %\(endLbl)") }
                b.terminated = false
            }
            b.lines.append("\(endLbl):")
            return "0"
        }
        let tVal = thenB.trailingExpr.map { emitExpr($0, hint: hint, into: &b) } ?? "0"
        let eVal = elseB?.trailingExpr.map { emitExpr($0, hint: hint, into: &b) } ?? "0"
        let sel = b.fresh("sel")
        let irTy = airScalarType(hint) ?? "float"
        b.emit("\(sel) = select i1 \(condVal), \(irTy) \(tVal), \(irTy) \(eVal)")
        return sel
    }

    private static func emitIndexI64(_ idx: Expr, into b: inout AIRBuilder) -> String {
        let ty = inferType(idx, b: b, hint: .u32)
        let raw = emitExpr(idx, hint: ty, into: &b)
        if ty == .u64 || ty == .i64 || ty == .usize { return raw }
        let ext = b.fresh("idx64")
        let srcIR = airScalarType(ty) ?? "i32"
        b.emit("\(ext) = zext \(srcIR) \(raw) to i64")
        return ext
    }

    private static func emitCast(inner: Expr, to target: AlType, into b: inout AIRBuilder) -> String {
        let srcTy = inferType(inner, b: b, hint: target)
        let v = emitExpr(inner, hint: srcTy, into: &b)
        guard let srcIR = airScalarType(srcTy), let dstIR = airScalarType(target), srcIR != dstIR else { return v }
        let r = b.fresh("cast")
        let srcFloat = srcTy == .f32 || srcTy == .f64
        let dstFloat = target == .f32 || target == .f64
        if !srcFloat && dstFloat {
            let op = srcTy.isSignedInt ? "sitofp" : "uitofp"
            b.emit("\(r) = \(op) \(srcIR) \(v) to \(dstIR)")
        } else if srcFloat && !dstFloat {
            let op = target.isSignedInt ? "fptosi" : "fptoui"
            b.emit("\(r) = \(op) \(srcIR) \(v) to \(dstIR)")
        } else if srcFloat && dstFloat {
            let op = srcTy == .f32 ? "fpext" : "fptrunc"
            b.emit("\(r) = \(op) \(srcIR) \(v) to \(dstIR)")
        } else {
            let srcW = airByteSize(srcTy)
            let dstW = airByteSize(target)
            let op = srcW < dstW ? (srcTy.isSignedInt ? "sext" : "zext") : "trunc"
            b.emit("\(r) = \(op) \(srcIR) \(v) to \(dstIR)")
        }
        return r
    }

    private static func emitBinaryVal(
        op: BinaryOp,
        lhs: String,
        rhs: String,
        type: AlType,
        into b: inout AIRBuilder
    ) -> String {
        let irTy = airScalarType(type) ?? "float"
        let isFloat = type == .f32 || type == .f64
        let r = b.fresh("op")
        if isFloat {
            emitFloatBinary(op: op, lhs: lhs, rhs: rhs, irTy: irTy, dst: r, into: &b)
            return r
        }
        emitIntBinary(op: op, lhs: lhs, rhs: rhs, type: type, dst: r, into: &b)
        return r
    }

    private static func emitFloatBinary(
        op: BinaryOp,
        lhs: String,
        rhs: String,
        irTy: String,
        dst: String,
        into b: inout AIRBuilder
    ) {
        switch op {
            case .add, .addWrap, .addSat: b.emit("\(dst) = fadd fast \(irTy) \(lhs), \(rhs)")
            case .sub, .subWrap, .subSat: b.emit("\(dst) = fsub fast \(irTy) \(lhs), \(rhs)")
            case .mul, .mulWrap, .mulSat: b.emit("\(dst) = fmul fast \(irTy) \(lhs), \(rhs)")
            case .div: b.emit("\(dst) = fdiv fast \(irTy) \(lhs), \(rhs)")
            case .eq: b.emit("\(dst) = fcmp oeq \(irTy) \(lhs), \(rhs)")
            case .ne: b.emit("\(dst) = fcmp one \(irTy) \(lhs), \(rhs)")
            case .lt: b.emit("\(dst) = fcmp olt \(irTy) \(lhs), \(rhs)")
            case .le: b.emit("\(dst) = fcmp ole \(irTy) \(lhs), \(rhs)")
            case .gt: b.emit("\(dst) = fcmp ogt \(irTy) \(lhs), \(rhs)")
            case .ge: b.emit("\(dst) = fcmp oge \(irTy) \(lhs), \(rhs)")
            default: b.emit("\(dst) = fadd fast \(irTy) \(lhs), \(rhs)")
        }
    }

    private static func emitIntBinary(
        op: BinaryOp,
        lhs: String,
        rhs: String,
        type: AlType,
        dst: String,
        into b: inout AIRBuilder
    ) {
        let irTy = airScalarType(type) ?? "i32"
        let signed = type.isSignedInt
        switch op {
            case .add, .addWrap, .addSat: b.emit("\(dst) = add \(irTy) \(lhs), \(rhs)")
            case .sub, .subWrap, .subSat: b.emit("\(dst) = sub \(irTy) \(lhs), \(rhs)")
            case .mul, .mulWrap, .mulSat: b.emit("\(dst) = mul \(irTy) \(lhs), \(rhs)")
            case .div: b.emit("\(dst) = \(signed ? "sdiv" : "udiv") \(irTy) \(lhs), \(rhs)")
            case .mod: b.emit("\(dst) = \(signed ? "srem" : "urem") \(irTy) \(lhs), \(rhs)")
            case .bitAnd, .and: b.emit("\(dst) = and \(irTy) \(lhs), \(rhs)")
            case .bitOr, .or: b.emit("\(dst) = or \(irTy) \(lhs), \(rhs)")
            case .bitXor: b.emit("\(dst) = xor \(irTy) \(lhs), \(rhs)")
            case .shl: b.emit("\(dst) = shl \(irTy) \(lhs), \(rhs)")
            case .shr: b.emit("\(dst) = \(signed ? "ashr" : "lshr") \(irTy) \(lhs), \(rhs)")
            case .eq: b.emit("\(dst) = icmp eq \(irTy) \(lhs), \(rhs)")
            case .ne: b.emit("\(dst) = icmp ne \(irTy) \(lhs), \(rhs)")
            case .lt: b.emit("\(dst) = icmp \(signed ? "slt" : "ult") \(irTy) \(lhs), \(rhs)")
            case .le: b.emit("\(dst) = icmp \(signed ? "sle" : "ule") \(irTy) \(lhs), \(rhs)")
            case .gt: b.emit("\(dst) = icmp \(signed ? "sgt" : "ugt") \(irTy) \(lhs), \(rhs)")
            case .ge: b.emit("\(dst) = icmp \(signed ? "sge" : "uge") \(irTy) \(lhs), \(rhs)")
            default: b.emit("\(dst) = add \(irTy) \(lhs), \(rhs)")
        }
    }

    private static func inferType(_ expr: Expr, b: AIRBuilder, hint: AlType) -> AlType {
        switch expr {
            case .floatLit: return .f32
            case .boolLit: return .bool
            case .ident(let n): return b.locals[n]?.type ?? hint
            case .index(.ident(let base), _): return b.buffers[base]?.elemType ?? hint
            case .cast(_, let ty): return resolveHint(ty) ?? hint
            case .call(.member(.ident("Gpu"), _), _, _): return .f32
            case .binary(let op, let l, _):
                if [.eq, .ne, .lt, .le, .gt, .ge, .and, .or].contains(op) { return .bool }
                return inferType(l, b: b, hint: hint)
            default: return hint
        }
    }

    private static func resolveHint(_ ty: TypeExpr?) -> AlType? {
        guard case .named(let n, _) = ty else { return nil }
        switch n {
            case "bool": return .bool
            case "u8": return .u8
            case "u16": return .u16
            case "u32": return .u32
            case "i32": return .i32
            case "u64": return .u64
            case "i64": return .i64
            case "usize": return .usize
            case "f32": return .f32
            case "f64": return .f64
            default: return nil
        }
    }

    private static func assignToBinaryOp(_ op: AssignOp) -> BinaryOp {
        switch op {
            case .add, .set: return .add
            case .sub: return .sub
            case .mul: return .mul
            case .bitAnd: return .bitAnd
            case .bitOr: return .bitOr
            case .bitXor: return .bitXor
        }
    }

    private static func formatAIRFloat(_ d: Double) -> String {
        let bits = Double(Float(d)).bitPattern
        return String(format: "0x%016llX", bits)
    }
}
