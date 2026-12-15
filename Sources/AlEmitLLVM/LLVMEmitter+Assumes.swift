internal import AlCheck
internal import AlParse

/// Sound proof-guided `@llvm.assume(i1 ...)` emission for FormalSAT-verified `private` functions.
///
/// Soundness invariants (RT-6 hardened):
/// 1. Only active when `policy >= .proven`, `!ir.emitRuntimeChecks`, `!ir.isConstantTime`,
///    `fn.visibility == .private`, AND every non-native function in the module is formally verified
///    (zero `test` blocks, zero unverified `unsafe`/`async`/`throws`/non-verifiable siblings).
/// 2. Integer literals are NEVER unconditionally typed as `.usize`: each literal is typed to the
///    exact type of its sibling operand and range-checked for that type's signed/unsigned bit-width.
/// 3. Comparing two typed operands requires `lTy.isSignedInt == rTy.isSignedInt` (zero signed/unsigned
///    promotion UB!).
extension LLVMEmitter {
    /// Returns `true` iff every non-native function in `checked.module` is covered by FormalSAT
    /// verification and the module contains zero unverified `test` blocks.
    static func moduleAllowsVerifiedAssumes(
        in checked: CheckedModule,
        layouts: [String: StructLayout]
    ) -> Bool {
        guard checked.module.policy >= .proven else { return false }
        func isVerifiedFn(_ fn: FunctionDecl, owner: String?) -> Bool {
            if fn.isNative || !fn.genericParams.isEmpty { return true }
            let q = owner.map { "\($0).\(fn.name)" } ?? fn.name
            guard let sig = checked.functionTypes[q] else { return false }
            if fn.isAsync || fn.isThrows || fn.isolation.canonicalActorName != nil { return false }
            if !isFormallyVerifiableSignature(sig, layouts: layouts) { return false }
            if Checker.keepsRuntimeChecks(fn, policy: checked.module.policy) { return false }
            return true
        }
        for decl in checked.module.declarations {
            switch decl {
                case .testDecl, .suiteDecl, .actorDecl:
                    return false
                case .function(let fn):
                    if !isVerifiedFn(fn, owner: nil) { return false }
                case .structDecl(let s) where s.genericParams.isEmpty:
                    for m in s.methods where !isVerifiedFn(m, owner: s.name) { return false }
                case .enumDecl(let e) where e.genericParams.isEmpty:
                    for m in e.methods where !isVerifiedFn(m, owner: e.name) { return false }
                case .extendDecl(let ext) where ext.genericParams.isEmpty && ext.whereConstraints.isEmpty:
                    for m in ext.methods where !isVerifiedFn(m, owner: ext.targetTypeName) { return false }
                default:
                    break
            }
        }
        for fn in checked.specializedFunctions where !isVerifiedFn(fn, owner: nil) { return false }
        for s in checked.specializedStructs {
            for m in s.methods where !isVerifiedFn(m, owner: s.name) { return false }
        }
        return true
    }

    static func emitVerifiedRequiresAssumes(
        _ fn: FunctionDecl,
        moduleAllowsAssumes: Bool,
        into ir: inout IRBuilder
    ) {
        guard moduleAllowsAssumes, !ir.emitRuntimeChecks, !ir.isConstantTime, fn.visibility == .private,
            let reqs = fn.spec?.requires, !reqs.isEmpty
        else { return }
        var clauses: [Expr] = []
        func flattenAnd(_ expr: Expr) {
            if case .binary(.and, let l, let r) = expr {
                flattenAnd(l)
                flattenAnd(r)
            } else {
                clauses.append(expr)
            }
        }
        for r in reqs { flattenAnd(r) }
        for clause in clauses {
            emitSingleAssumeClause(clause, into: &ir)
        }
    }

    private static func emitSingleAssumeClause(_ clause: Expr, into ir: inout IRBuilder) {
        guard case .binary(let op, let lhs, let rhs) = clause else { return }
        let lLit = extractAssumeIntLiteral(lhs)
        let rLit = extractAssumeIntLiteral(rhs)
        if lLit != nil && rLit != nil { return }

        let targetTy: AlType
        let lv: String
        let rv: String
        if let lConst = lLit {
            guard let (rVal, rTy) = emitTypedAssumeOperand(rhs, into: &ir),
                intLiteralFits(lConst, in: rTy)
            else { return }
            targetTy = rTy
            lv = "\(lConst)"
            rv = rVal
        } else if let rConst = rLit {
            guard let (lVal, lTy) = emitTypedAssumeOperand(lhs, into: &ir),
                intLiteralFits(rConst, in: lTy)
            else { return }
            targetTy = lTy
            lv = lVal
            rv = "\(rConst)"
        } else {
            guard let (lVal, lTy) = emitTypedAssumeOperand(lhs, into: &ir),
                let (rVal, rTy) = emitTypedAssumeOperand(rhs, into: &ir),
                lTy.isSignedInt == rTy.isSignedInt
            else { return }
            let lw = lTy.portableBitWidth ?? 0
            let rw = rTy.portableBitWidth ?? 0
            targetTy = lw >= rw ? lTy : rTy
            lv = coerceValue(lVal, from: lTy, to: targetTy, into: &ir)
            rv = coerceValue(rVal, from: rTy, to: targetTy, into: &ir)
        }
        guard targetTy.isInt, !targetTy.isSecret, let cmpOp = assumeCmpOp(op, signed: targetTy.isSignedInt) else {
            return
        }
        let cond = ir.fresh("req_asm")
        ir.runtime.needsAssume = true
        ir.emit("\(cond) = icmp \(cmpOp) \(llvmType(targetTy)) \(lv), \(rv)")
        ir.emit("call void @llvm.assume(i1 \(cond))")
    }

    private static func assumeCmpOp(_ op: BinaryOp, signed: Bool) -> String? {
        switch op {
            case .eq: "eq"
            case .ne: "ne"
            case .lt: signed ? "slt" : "ult"
            case .le: signed ? "sle" : "ule"
            case .gt: signed ? "sgt" : "ugt"
            case .ge: signed ? "sge" : "uge"
            default: nil
        }
    }

    private static func extractAssumeIntLiteral(_ expr: Expr) -> Int64? {
        switch expr {
            case .intLit(let v):
                return v
            case .unary(.neg, .intLit(let v)):
                return v == Int64.min ? nil : -v
            default:
                return nil
        }
    }

    private static func intLiteralFits(_ value: Int64, in type: AlType) -> Bool {
        guard type.isInt, let width = type.portableBitWidth else { return false }
        guard type.isSignedInt else {
            guard value >= 0 else { return false }
            if width >= 64 { return true }
            let maxVal = (Int64(1) << width) - 1
            return value <= maxVal
        }
        if width >= 64 { return true }
        let minVal = -(Int64(1) << (width - 1))
        let maxVal = (Int64(1) << (width - 1)) - 1
        return value >= minVal && value <= maxVal
    }

    private static func emitTypedAssumeOperand(_ expr: Expr, into ir: inout IRBuilder) -> (String, AlType)? {
        switch expr {
            case .ident(let name):
                guard let slot = ir.locals[name], !slot.isPointer, !slot.type.isSecret, slot.type.isInt else {
                    return nil
                }
                return (slot.irName, slot.type)
            case .member(.ident(let name), "count"):
                guard let slot = ir.locals[name], !slot.isPointer, !slot.type.isSecret, let len = slot.lenName else {
                    return nil
                }
                return (len, .usize)
            case .binary(.bitAnd, let inner, let maskExpr):
                guard let (v, ty) = emitTypedAssumeOperand(inner, into: &ir), !ty.isSecret,
                    let mask = extractAssumeIntLiteral(maskExpr), mask >= 0, intLiteralFits(mask, in: ty)
                else { return nil }
                let dst = ir.fresh("req_and")
                ir.emit("\(dst) = and \(llvmType(ty)) \(v), \(mask)")
                return (dst, ty)
            default:
                return nil
        }
    }
}
