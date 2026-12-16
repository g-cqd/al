internal import AlCheck
internal import AlParse
internal import Foundation

/// First-class test assertion lowering (`expect`, `require`, `expectTrap`) for native `al test` execution.
extension LLVMEmitter {
    static func tryEmitTestAssertionCall(
        callee: Expr,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String? {
        guard case .ident(let name) = callee, ir.fnSigs[name] == nil else { return nil }
        if name == "__al_test_fail_uncaught" {
            ir.runtime.needsTestRuntime = true
            ir.emit("call void @__al_test_append_msg(ptr @.al_test_uncaught)")
            return "false"
        }
        guard name == "expect" || name == "require" || name == "expectTrap" else { return nil }
        ir.runtime.needsTestRuntime = true
        if name == "expectTrap" {
            emitExpectTrap(args: args, into: &ir)
            return "0"
        }
        guard let condExpr = args.first?.value else { return "0" }
        let noteExpr = args.count >= 2 ? args[1].value : nil
        emitExpectOrRequire(
            kind: name,
            isRequire: name == "require",
            condExpr: condExpr,
            noteExpr: noteExpr,
            into: &ir
        )
        return "0"
    }

    private static func emitExpectTrap(args: [CallArg], into ir: inout IRBuilder) {
        ir.runtime.needsTestTrapRuntime = true
        let noteExpr: Expr? = args.count == 2 ? args[0].value : nil
        let blockArg: Expr? = args.count == 2 ? args[1].value : args.first?.value
        let body: BlockExpr
        switch blockArg {
            case .block(let b)?:
                body = b
            case .closure(let params, let b)? where params.isEmpty:
                body = b
            default:
                return
        }
        // Discard any trailing expression value inside the trap thunk so the thunk signature is strictly `void(ptr)`.
        let voidBody = BlockExpr(
            statements: body.statements + (body.trailingExpr.map { [Stmt.expr($0)] } ?? []),
            trailingExpr: nil
        )
        let closureVal = emitClosureThunk(
            params: [],
            body: voidBody,
            expectedFnType: .fnType(params: [], returnType: .void),
            forceRuntimeChecks: true,
            into: &ir
        )
        let fnPtr = ir.fresh("trap_fn")
        let envPtr = ir.fresh("trap_env")
        ir.emit("\(fnPtr) = extractvalue { ptr, ptr } \(closureVal), 0")
        ir.emit("\(envPtr) = extractvalue { ptr, ptr } \(closureVal), 1")
        let notePtr = emitTestNotePtr(noteExpr, into: &ir)
        ir.emit("call void @__al_test_expect_trap(ptr \(fnPtr), ptr \(envPtr), ptr \(notePtr))")
    }

    private static func emitExpectOrRequire(
        kind: String,
        isRequire: Bool,
        condExpr: Expr,
        noteExpr: Expr?,
        into ir: inout IRBuilder
    ) {
        let headText = "\(kind) failed: (\(describeExprForDiagnostic(condExpr)))"
        let headSym = ir.stringPool.intern("\"\(escapeForAlString(headText))\"")
        let notePtr = emitTestNotePtr(noteExpr, into: &ir)

        if case .binary(let op, let lhsExpr, let rhsExpr) = condExpr,
            isComparisonOp(op),
            let cmpInfo = emitSingleEvalComparison(op: op, lhsExpr: lhsExpr, rhsExpr: rhsExpr, into: &ir)
        {
            let failLbl = ir.freshLabel("assert_fail")
            let okLbl = ir.freshLabel("assert_ok")
            ir.emitTerminator("br i1 \(cmpInfo.condReg), label %\(okLbl), label %\(failLbl)")
            ir.label(failLbl)
            emitComparisonFailureCall(headSym: headSym, notePtr: notePtr, info: cmpInfo, into: &ir)
            if isRequire {
                emitRequireAbort(fallbackLabel: okLbl, into: &ir)
            } else {
                ir.emitTerminator("br label %\(okLbl)")
            }
            ir.label(okLbl)
            return
        }

        let condVal = emitExpr(condExpr, hint: .bool, into: &ir)
        let condBool = coerceValue(condVal, from: inferExprType(condExpr, ir: ir, hint: .bool), to: .bool, into: &ir)
        let failLbl = ir.freshLabel("assert_fail")
        let okLbl = ir.freshLabel("assert_ok")
        ir.emitTerminator("br i1 \(condBool), label %\(okLbl), label %\(failLbl)")
        ir.label(failLbl)
        ir.emit("call void @__al_test_record_note(ptr \(headSym), ptr \(notePtr))")
        if isRequire {
            emitRequireAbort(fallbackLabel: okLbl, into: &ir)
        } else {
            ir.emitTerminator("br label %\(okLbl)")
        }
        ir.label(okLbl)
    }

    private static func emitRequireAbort(fallbackLabel: String, into ir: inout IRBuilder) {
        if let deferTarget = ir.deferReturnTargets.last {
            emitActiveDefers(fromDepth: deferTarget.deferDepth, isErrorPath: false, retType: .void, into: &ir)
            ir.emitTerminator("br label %\(deferTarget.label)")
            return
        }
        if ir.isTestFunction {
            emitReturnSuccess(value: "false", into: &ir)
        } else {
            // Defense-in-depth: never emit a mismatched `ret` inside a detached worker/closure thunk.
            ir.emitTerminator("br label %\(fallbackLabel)")
        }
    }

    private enum CompareFormatKind {
        case signed64
        case unsigned64
        case float64
        case boolVal
    }

    private struct EvaluatedComparison {
        let condReg: String
        let lhsVal: String
        let rhsVal: String
        let formatKind: CompareFormatKind
    }

    private static func isComparisonOp(_ op: BinaryOp) -> Bool {
        switch op {
            case .eq, .ne, .lt, .le, .gt, .ge: return true
            default: return false
        }
    }

    private static func emitSingleEvalComparison(
        op: BinaryOp,
        lhsExpr: Expr,
        rhsExpr: Expr,
        into ir: inout IRBuilder
    ) -> EvaluatedComparison? {
        let opTy = pickBinaryOperandType(lhs: lhsExpr, rhs: rhsExpr, ir: ir, hint: .i64).unwrappedSecret
        let fmt: CompareFormatKind
        switch opTy {
            case .i32, .i64: fmt = .signed64
            case .u8, .u16, .u32, .u64, .usize: fmt = .unsigned64
            case .f32, .f64: fmt = .float64
            case .bool: fmt = .boolVal
            default: return nil
        }

        let lRaw = emitExpr(lhsExpr, hint: opTy, into: &ir)
        let rRaw = emitExpr(rhsExpr, hint: opTy, into: &ir)
        let lCoerced = coerceValue(lRaw, from: inferExprType(lhsExpr, ir: ir, hint: opTy), to: opTy, into: &ir)
        let rCoerced = coerceValue(rRaw, from: inferExprType(rhsExpr, ir: ir, hint: opTy), to: opTy, into: &ir)
        let tyIR = llvmType(opTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)

        let condReg = ir.fresh("acmp")
        if opTy == .f32 || opTy == .f64 {
            let pred = floatComparePred(op)
            ir.emit("\(condReg) = fcmp \(pred) \(tyIR) \(lCoerced), \(rCoerced)")
        } else {
            let pred = intComparePred(op, signed: opTy.isSignedInt)
            ir.emit("\(condReg) = icmp \(pred) \(tyIR) \(lCoerced), \(rCoerced)")
        }

        let lhsPromoted = promoteForDiagnostic(lCoerced, from: opTy, format: fmt, into: &ir)
        let rhsPromoted = promoteForDiagnostic(rCoerced, from: opTy, format: fmt, into: &ir)
        return EvaluatedComparison(condReg: condReg, lhsVal: lhsPromoted, rhsVal: rhsPromoted, formatKind: fmt)
    }

    private static func promoteForDiagnostic(
        _ val: String,
        from ty: AlType,
        format: CompareFormatKind,
        into ir: inout IRBuilder
    ) -> String {
        switch format {
            case .signed64:
                return coerceValue(val, from: ty, to: .i64, into: &ir)
            case .unsigned64:
                return coerceValue(val, from: ty, to: .u64, into: &ir)
            case .float64:
                return coerceValue(val, from: ty, to: .f64, into: &ir)
            case .boolVal:
                return coerceValue(val, from: ty, to: .bool, into: &ir)
        }
    }

    private static func emitComparisonFailureCall(
        headSym: String,
        notePtr: String,
        info: EvaluatedComparison,
        into ir: inout IRBuilder
    ) {
        switch info.formatKind {
            case .signed64:
                ir.emit(
                    "call void @__al_test_record_cmp_i64(ptr \(headSym), ptr \(notePtr), i64 \(info.lhsVal), i64 \(info.rhsVal))"
                )
            case .unsigned64:
                ir.emit(
                    "call void @__al_test_record_cmp_u64(ptr \(headSym), ptr \(notePtr), i64 \(info.lhsVal), i64 \(info.rhsVal))"
                )
            case .float64:
                ir.emit(
                    "call void @__al_test_record_cmp_f64(ptr \(headSym), ptr \(notePtr), double \(info.lhsVal), double \(info.rhsVal))"
                )
            case .boolVal:
                ir.emit(
                    "call void @__al_test_record_cmp_bool(ptr \(headSym), ptr \(notePtr), i1 \(info.lhsVal), i1 \(info.rhsVal))"
                )
        }
    }

    private static func emitTestNotePtr(_ noteExpr: Expr?, into ir: inout IRBuilder) -> String {
        guard let noteExpr else { return "@.al_test_empty" }
        return emitExpr(noteExpr, hint: .structType("Str"), into: &ir)
    }

    private static func floatComparePred(_ op: BinaryOp) -> String {
        switch op {
            case .eq: return "oeq"
            case .ne: return "une"
            case .lt: return "olt"
            case .le: return "ole"
            case .gt: return "ogt"
            case .ge: return "oge"
            default: return "oeq"
        }
    }

    private static func intComparePred(_ op: BinaryOp, signed: Bool) -> String {
        switch op {
            case .eq: return "eq"
            case .ne: return "ne"
            case .lt: return signed ? "slt" : "ult"
            case .le: return signed ? "sle" : "ule"
            case .gt: return signed ? "sgt" : "ugt"
            case .ge: return signed ? "sge" : "uge"
            default: return "eq"
        }
    }

    private static func escapeForAlString(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
    }

    private static func describeExprForDiagnostic(_ expr: Expr) -> String {
        switch expr {
            case .ident(let n): return n
            case .intLit(let v): return "\(v)"
            case .bigIntLit(let v): return v.description
            case .floatLit(let f): return "\(f)"
            case .boolLit(let b): return b ? "true" : "false"
            case .stringLit(let s): return s
            case .unary(.neg, let inner): return "-\(describeExprForDiagnostic(inner))"
            case .unary(.not, let inner): return "!\(describeExprForDiagnostic(inner))"
            case .member(let base, let field): return "\(describeExprForDiagnostic(base)).\(field)"
            case .index(let base, let idx):
                return "\(describeExprForDiagnostic(base))[\(describeExprForDiagnostic(idx))]"
            case .call(let callee, _, let args):
                let renderedArgs = args.map { describeExprForDiagnostic($0.value) }.joined(separator: ", ")
                return "\(describeExprForDiagnostic(callee))(\(renderedArgs))"
            case .binary(let op, let l, let r):
                return "\(describeExprForDiagnostic(l)) \(binaryOpSymbol(op)) \(describeExprForDiagnostic(r))"
            default:
                return "<expr>"
        }
    }

    private static func binaryOpSymbol(_ op: BinaryOp) -> String {
        switch op {
            case .eq: return "=="
            case .ne: return "!="
            case .lt: return "<"
            case .le: return "<="
            case .gt: return ">"
            case .ge: return ">="
            case .add, .addWrap, .addSat: return "+"
            case .sub, .subWrap, .subSat: return "-"
            case .mul, .mulWrap, .mulSat: return "*"
            case .div: return "/"
            case .mod: return "%"
            case .and: return "&&"
            case .or: return "||"
            default: return "?"
        }
    }
}
