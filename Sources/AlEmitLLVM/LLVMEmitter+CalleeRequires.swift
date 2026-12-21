internal import AlCheck
internal import AlParse

/// Runtime `requires` checks at call sites in modules below `proven`.
///
/// A function verified under its `requires` may drop the bounds checks that precondition makes redundant.
/// Below `proven`, a caller is not necessarily verified, so each call to a function with `requires` re-checks
/// the precondition on the actual arguments and traps when it does not hold. In `proven` modules an unverified
/// caller is a verify error instead (`unverified precondition`), and `effects unsafe` callers are exempt
/// (an explicit trust boundary).
extension LLVMEmitter {
    struct CalleeRequires {
        let paramNames: [String]
        let requires: [Expr]
    }

    static func collectCalleeRequires(_ checked: CheckedModule) -> [String: CalleeRequires] {
        var out: [String: CalleeRequires] = [:]
        func add(_ key: String, _ fn: FunctionDecl) {
            guard let reqs = fn.spec?.requires, !reqs.isEmpty else { return }
            out[key] = CalleeRequires(paramNames: fn.params.map(\.name), requires: reqs)
        }
        for decl in checked.module.declarations {
            switch decl {
                case .function(let fn): add(fn.name, fn)
                case .structDecl(let s): for m in s.methods { add("\(s.name).\(m.name)", m) }
                case .enumDecl(let e): for m in e.methods { add("\(e.name).\(m.name)", m) }
                case .actorDecl(let a): for m in a.methods { add("\(a.name).\(m.name)", m) }
                case .extendDecl(let ext): for m in ext.methods { add("\(ext.targetTypeName).\(m.name)", m) }
                default: break
            }
        }
        for fn in checked.specializedFunctions { add(fn.name, fn) }
        for s in checked.specializedStructs { for m in s.methods { add("\(s.name).\(m.name)", m) } }
        return out
    }

    /// The slot a callee parameter is bound to while its `requires` is evaluated at the call site.
    static func receiverSlot(_ selfArgIR: String, type: AlType) -> LocalSlot {
        let isPtr = selfArgIR.hasPrefix("ptr ")
        let name = String(selfArgIR.split(separator: " ").last ?? Substring(selfArgIR))
        return LocalSlot(irName: name, type: type, isPointer: isPtr, lenName: nil)
    }

    /// Evaluates `key`'s `requires` with its parameters bound to `bound` and traps when any is false.
    static func emitCalleeRequiresCheck(key: String, bound: [String: LocalSlot], into ir: inout IRBuilder) {
        guard ir.checksCalleeRequires, let info = ir.calleeRequires[key] else { return }
        let saved = info.paramNames.map { ($0, ir.locals[$0]) }
        for name in info.paramNames {
            if let slot = bound[name] { ir.locals[name] = slot } else { ir.locals.removeValue(forKey: name) }
        }
        // Nested calls inside a `requires` are checked too, but never re-enter this callee's own check.
        let savedFlag = ir.checksCalleeRequires
        defer {
            ir.checksCalleeRequires = savedFlag
            for (name, slot) in saved {
                if let slot { ir.locals[name] = slot } else { ir.locals.removeValue(forKey: name) }
            }
        }
        ir.calleeRequires.removeValue(forKey: key)
        defer { ir.calleeRequires[key] = info }
        for pred in info.requires {
            let cond = emitExpr(pred, hint: .bool, into: &ir)
            let okLbl = ir.freshLabel("req_ok")
            let failLbl = ir.freshLabel("req_trap")
            ir.runtime.needsTrap = true
            ir.runtime.needsUnlikelyBranchWeights = true
            ir.emitTerminator("br i1 \(cond), label %\(okLbl), label %\(failLbl), !prof !9")
            ir.label(failLbl)
            ir.emit("call void @llvm.trap()")
            ir.emitTerminator("unreachable")
            ir.label(okLbl)
        }
    }

    struct CallArgsContext {
        let sig: FunctionSignature
        let paramOffset: Int
        let isNative: Bool
        let paramNames: [String]?
    }
    /// Emits call arguments; records each one under its callee parameter name for a call-site `requires` check.
    static func emitCallArgs(
        _ args: [CallArg],
        _ c: CallArgsContext,
        pieces argPieces: inout [String],
        bound: inout [String: LocalSlot],
        into ir: inout IRBuilder
    ) {
        let sig = c.sig
        let paramOffset = c.paramOffset
        let isNative = c.isNative
        let paramNames = c.paramNames
        for (idx, arg) in args.enumerated() {
            let pIdx = idx + paramOffset
            let pTy = pIdx < sig.params.count ? sig.params[pIdx] : .i64
            let isMutParam = !isNative && pIdx < sig.paramModes.count && sig.paramModes[pIdx] == .mut
            if case .span(let elemTy) = pTy.unwrappedSecret,
                let (sPtr, sLen, _) = emitSpanPair(arg.value, expectedElemType: elemTy, into: &ir)
            {
                argPieces.append("ptr \(sPtr)")
                if !isNative { argPieces.append("\(LLVMEmitter.usizeIR) \(sLen)") }
                if let paramNames, pIdx < paramNames.count {
                    bound[paramNames[pIdx]] = LocalSlot(irName: sPtr, type: pTy, isPointer: false, lenName: sLen)
                }
            } else if isMutParam {
                let ptrIR = emitMutArgPointer(arg.value, expectedType: pTy, into: &ir)
                argPieces.append("ptr \(ptrIR)")
                if let paramNames, pIdx < paramNames.count {
                    bound[paramNames[pIdx]] = LocalSlot(irName: ptrIR, type: pTy, isPointer: true, lenName: nil)
                }
            } else {
                let rawVal = emitExpr(arg.value, hint: pTy, into: &ir)
                let val = coerceValue(rawVal, from: inferExprType(arg.value, ir: ir, hint: pTy), to: pTy, into: &ir)
                argPieces.append("\(llvmType(pTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)) \(val)")
                if let paramNames, pIdx < paramNames.count {
                    bound[paramNames[pIdx]] = LocalSlot(irName: val, type: pTy, isPointer: false, lenName: nil)
                }
            }
        }
    }
}
