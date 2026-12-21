internal import AlCheck
internal import AlParse

/// Hardware concurrency lowering for Lane-2 LLVM IR:
///   - `Atomic<T>` (`load` -> `LDAR`, `store` -> `STLR`, `fetch_add`/`fetch_sub` -> ARM64 LSE `LDADDAL`,
///     `compare_exchange` -> ARM64 LSE `CASAL`)
///   - `Mutex<T>` (`with_lock { val in ... }` -> direct Darwin `os_unfair_lock_lock` / `os_unfair_lock_unlock`
///     with zero-cost inline closure body!)
extension LLVMEmitter {
    static func inferTrailingType(_ block: BlockExpr, ir: IRBuilder, fallback: AlType) -> AlType {
        guard let trailing = block.trailingExpr else { return fallback }
        return inferExprType(trailing, ir: ir, hint: fallback)
    }

    static func functionAttributes(
        for fn: FunctionDecl,
        sig: FunctionSignature,
        emitRuntimeChecks: Bool,
        isImpure: Bool,
        layouts: [String: StructLayout],
        enumLayouts: [String: EnumLayout],
        sanitizeThread: Bool = false
    ) -> String {
        var attrs = ["nounwind"]
        if sanitizeThread {
            attrs.append("sanitize_thread")
        }
        let effects = Set(fn.spec?.effects ?? [])
        if effects.contains(.constantTime) {
            attrs.append("speculative_load_hardening")
        }
        let hasMut = fn.params.contains { $0.mode == .mut }
        var hasDirectPtr = false
        var hasIndirectPtr = false
        for (param, ty) in zip(fn.params, sig.params) {
            if param.isGhost { continue }
            if param.name == "self" {
                hasDirectPtr = true
                if typeContainsPointer(ty, layouts: layouts, enums: enumLayouts) {
                    hasIndirectPtr = true
                }
                continue
            }
            switch ty.unwrappedSecret {
                case .span:
                    hasDirectPtr = true
                default:
                    if typeContainsPointer(ty, layouts: layouts, enums: enumLayouts) {
                        hasIndirectPtr = true
                    }
            }
        }
        // Soundness: NEVER emit `willreturn` or `memory(...)` when runtime `@llvm.trap()` checks are present
        // (calling a `noreturn` trap inside `willreturn` is LLVM UB!), when `sanitize_thread` is enabled
        // (TSan instrumentation calls `__tsan_func_entry`/`__tsan_read*`/`__tsan_write*`), or when the
        // function (or any callee) is impure.
        // Also downgrade `argmem` to full `read`/`readwrite` whenever a parameter carries nested/indirect pointers
        // (`Str`, or `struct`/`enum` containing `Span`/`Str` fields — LLVM `argmem` only covers direct pointer args!).
        if !emitRuntimeChecks && !isImpure && !sanitizeThread && !fn.name.hasPrefix("__al_test_") {
            // AL-BUG-17: Never emit `willreturn` when a function contains an unbounded `forCond` loop!
            if !blockHasUnboundedLoop(fn.body) {
                attrs.append("willreturn")
            }
            if !hasMut && !hasDirectPtr && !hasIndirectPtr {
                attrs.append("memory(none)")
            } else if hasIndirectPtr {
                attrs.append(hasMut ? "memory(readwrite)" : "memory(read)")
            } else if !hasMut {
                attrs.append("memory(argmem: read)")
            } else {
                attrs.append("memory(argmem: readwrite)")
            }
        }
        if let explicit = explicitInlineAttribute(for: fn) {
            attrs.append(explicit)
        } else {
            let isLeaf = !blockHasLoop(fn.body)
            let isSelfRecursive = blockCallsName(fn.body, name: fn.name)
            if !isSelfRecursive, isLeaf, fn.visibility != .public,
                fn.body.statements.isEmpty || (fn.name == "init" && fn.body.statements.count <= 4)
            {
                attrs.append("alwaysinline")
            } else if !isSelfRecursive,
                (isLeaf && fn.body.statements.count <= 4)
                    || (fn.body.statements.count <= 2 && fn.body.trailingExpr == nil)
                    || (!isLeaf && fn.body.statements.count <= 8 && hasOnlySmallConstLoops(fn.body))
            {
                attrs.append("inlinehint")
            }
        }
        return attrs.joined(separator: " ")
    }

    private static func explicitInlineAttribute(for fn: FunctionDecl) -> String? {
        guard let attr = fn.attributes.first(where: { $0.name == "inline" }),
            let arg = attr.args.first?.value
        else { return nil }
        let mode: String? =
            switch arg {
                case .ident(let n), .contextualMember(let n, _): n
                default: nil
            }
        switch mode {
            case "always": return "alwaysinline"
            case "never": return "noinline"
            case "hint": return "inlinehint"
            default: return nil
        }
    }

    private static func hasOnlySmallConstLoops(_ block: BlockExpr) -> Bool {
        var sawLoop = false
        for stmt in block.statements {
            switch stmt {
                case .forCond:
                    return false
                case .forRange(let loop):
                    guard case .intLit(let lo) = loop.start,
                        case .intLit(let hi) = loop.end
                    else { return false }
                    let trip = hi - lo + (loop.inclusive ? 1 : 0)
                    guard trip >= 0, trip <= 8,
                        loop.body.statements.count <= 8,
                        !blockHasLoop(loop.body)
                    else { return false }
                    sawLoop = true
                case .expr(.ifExpr(_, let t, let e)):
                    if blockHasLoop(t) || (e.map(blockHasLoop) ?? false) { return false }
                default:
                    break
            }
        }
        return sawLoop
    }

    private static func blockCallsName(_ block: BlockExpr, name: String) -> Bool {
        for stmt in block.statements where stmtCallsName(stmt, name: name) {
            return true
        }
        if let tr = block.trailingExpr, exprCallsName(tr, name: name) { return true }
        return false
    }

    private static func stmtCallsName(_ stmt: Stmt, name: String) -> Bool {
        switch stmt {
            case .letBind(_, _, let v), .varBind(_, _, let v):
                return exprCallsName(v, name: name)
            case .assign(_, _, let v):
                return exprCallsName(v, name: name)
            case .returnStmt(let v):
                return v.map { exprCallsName($0, name: name) } ?? false
            case .expr(let e):
                return exprCallsName(e, name: name)
            case .forRange(let loop):
                return blockCallsName(loop.body, name: name)
            case .forCond(let loop):
                return exprCallsName(loop.cond, name: name) || blockCallsName(loop.body, name: name)
            default:
                return false
        }
    }

    private static func exprCallsName(_ expr: Expr, name: String) -> Bool {
        switch expr {
            case .call(let callee, _, let args):
                if case .ident(let n) = callee, n == name { return true }
                if case .member(_, let m) = callee, m == name { return true }
                return args.contains { exprCallsName($0.value, name: name) }
            case .binary(_, let l, let r):
                return exprCallsName(l, name: name) || exprCallsName(r, name: name)
            case .unary(_, let inner):
                return exprCallsName(inner, name: name)
            case .ifExpr(let c, let t, let e):
                return exprCallsName(c, name: name) || blockCallsName(t, name: name)
                    || (e.map { blockCallsName($0, name: name) } ?? false)
            case .block(let b):
                return blockCallsName(b, name: name)
            default:
                return false
        }
    }

    private static func typeContainsPointer(
        _ type: AlType,
        layouts: [String: StructLayout],
        enums: [String: EnumLayout],
        visited: Set<String> = []
    ) -> Bool {
        switch type.unwrappedSecret {
            case .span, .fnType:
                return true
            case .structType("Str"):
                return true
            case .structType(let name), .linear(let name):
                guard !visited.contains(name), let layout = layouts[name] else { return false }
                var next = visited
                next.insert(name)
                return layout.fields.contains {
                    typeContainsPointer($0.type, layouts: layouts, enums: enums, visited: next)
                }
            case .enumType(let name):
                guard !visited.contains(name), let layout = enums[name] else { return false }
                var next = visited
                next.insert(name)
                return layout.cases.contains { c in
                    c.payloadType.map {
                        typeContainsPointer($0, layouts: layouts, enums: enums, visited: next)
                    } ?? false
                }
            default:
                return false
        }
    }

    private static func blockHasUnboundedLoop(_ block: BlockExpr) -> Bool {
        for stmt in block.statements {
            switch stmt {
                case .forCond(let fc):
                    if fc.limit == nil { return true }
                    if blockHasUnboundedLoop(fc.body) { return true }
                case .forRange(let fr):
                    if blockHasUnboundedLoop(fr.body) { return true }
                case .forIn(let fi):
                    if blockHasUnboundedLoop(fi.body) { return true }
                case .expr(.ifExpr(_, let t, let e)):
                    if blockHasUnboundedLoop(t) || (e.map(blockHasUnboundedLoop) ?? false) { return true }
                default: break
            }
        }
        if case .ifExpr(_, let t, let e) = block.trailingExpr {
            if blockHasUnboundedLoop(t) || (e.map(blockHasUnboundedLoop) ?? false) { return true }
        }
        return false
    }

    private static func blockHasLoop(_ block: BlockExpr) -> Bool {
        for stmt in block.statements {
            switch stmt {
                case .forRange, .forCond: return true
                case .expr(.ifExpr(_, let t, let e)):
                    if blockHasLoop(t) || (e.map(blockHasLoop) ?? false) { return true }
                default: break
            }
        }
        return false
    }

    /// Translates FormalSAT-proven `spec { ensures result <= K }` into LLVM `noundef range(iN 0, K+1)`!
    static func returnAttributes(for fn: FunctionDecl, returnType: AlType, policy: SafetyPolicy) -> String {
        let base = returnType.unwrappedSecret
        if base == .bool { return "noundef zeroext " }
        guard base.isInt else { return "" }
        guard let width = base.portableBitWidth, !base.isSignedInt else { return "noundef " }
        // Soundness (K1): NEVER emit LLVM `range(...)` hints from unverified `draft` specs!
        guard policy >= .safe else { return "noundef " }
        let irW = base == .usize ? 64 : width
        for ens in fn.spec?.ensures ?? [] {
            if case .binary(.le, .ident("result"), .intLit(let hi)) = ens, hi >= 0 {
                let maxVal: Int64 = irW == 8 ? 255 : (irW == 16 ? 65535 : Int64.max - 1)
                if hi < maxVal {
                    return "noundef range(i\(irW) 0, \(hi + 1)) "
                }
            }
        }
        return "noundef "
    }

    static func specializeTypeName(_ base: String, args: [TypeExpr]) -> String? {
        guard !args.isEmpty else { return nil }
        var parts: [String] = []
        for arg in args {
            guard let part = mangledLLVMTypeArg(arg) else { return nil }
            parts.append(part)
        }
        return "\(base)__\(parts.joined(separator: "__"))"
    }

    private static func mangledLLVMTypeArg(_ arg: TypeExpr) -> String? {
        switch arg {
            case .intConstant(let v):
                return "\(v)"
            case .named(let n, let inner):
                if inner.isEmpty {
                    if n.count == 1, n.first?.isUppercase == true { return nil }
                    return n
                }
                return specializeTypeName(n, args: inner)
            default:
                return nil
        }
    }

    /// Intercepts hardware-intrinsic concurrency calls on `Atomic<T>` and `Mutex<T>`.
    /// Returns `nil` for normal calls so standard dispatch proceeds untouched.
    static func tryEmitConcurrencyCall(
        baseName: String,
        methodName: String,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String? {
        guard let slot = ir.locals[baseName],
            slot.isPointer,
            let owner = structTypeName(slot.type),
            let layout = ir.structLayouts[owner]
        else { return nil }

        if owner.hasPrefix("Atomic__"), let field = layout.field("value") {
            return emitAtomicIntrinsic(
                slot: slot,
                owner: owner,
                valueType: field.type,
                methodName: methodName,
                args: args,
                into: &ir
            )
        }
        if owner.hasPrefix("Mutex__"), let field = layout.field("value"),
            methodName == "with_lock" || methodName == "withLock"
        {
            ir.runtime.needsUnfairLock = true
            return emitMutexWithLock(
                slot: slot,
                owner: owner,
                valueType: field.type,
                args: args,
                into: &ir
            )
        }
        if owner == "Semaphore" {
            return tryEmitSemaphoreCall(slot: slot, methodName: methodName, into: &ir)
        }
        return nil
    }

    private static func emitAtomicIntrinsic(
        slot: LocalSlot,
        owner: String,
        valueType: AlType,
        methodName: String,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String? {
        let irTy = llvmType(valueType, layouts: ir.structLayouts)
        let align = max(bitWidth(valueType) / 8, 1)
        let gep = ir.fresh("atom_ptr")
        ir.emit("\(gep) = getelementptr inbounds %struct.\(owner), ptr \(slot.irName), i32 0, i32 0")

        if ir.demoteSingleThreadAtomics {
            let target = AtomicTargetInfo(gep: gep, irTy: irTy, align: align, valueType: valueType)
            return emitDemotedAtomicMethod(target: target, methodName: methodName, args: args, into: &ir)
        }
        return emitHardwareAtomicMethod(
            target: AtomicTargetInfo(gep: gep, irTy: irTy, align: align, valueType: valueType),
            methodName: methodName,
            args: args,
            into: &ir
        )
    }

    private static func emitHardwareAtomicMethod(
        target: AtomicTargetInfo,
        methodName: String,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String? {
        let gep = target.gep
        let irTy = target.irTy
        let align = target.align
        let valueType = target.valueType
        switch methodName {
            case "load":
                let dst = ir.fresh("aload")
                ir.emit("\(dst) = load atomic \(irTy), ptr \(gep) acquire, align \(align)")
                return dst

            case "store":
                guard let first = args.first?.value else { return "0" }
                let raw = emitExpr(first, hint: valueType, into: &ir)
                let val = coerceValue(
                    raw,
                    from: inferExprType(first, ir: ir, hint: valueType),
                    to: valueType,
                    into: &ir
                )
                ir.emit("store atomic \(irTy) \(val), ptr \(gep) release, align \(align)")
                return "0"

            case "load_seq_cst":
                let dst = ir.fresh("aload_sc")
                ir.emit("\(dst) = load atomic \(irTy), ptr \(gep) seq_cst, align \(align)")
                return dst

            case "store_seq_cst":
                guard let first = args.first?.value else { return "0" }
                let raw = emitExpr(first, hint: valueType, into: &ir)
                let val = coerceValue(
                    raw,
                    from: inferExprType(first, ir: ir, hint: valueType),
                    to: valueType,
                    into: &ir
                )
                ir.emit("store atomic \(irTy) \(val), ptr \(gep) seq_cst, align \(align)")
                return "0"

            case "fence_seq_cst":
                ir.emit("fence seq_cst")
                return "0"

            case "fetch_add", "fetch_sub":
                guard let first = args.first?.value else { return "0" }
                let raw = emitExpr(first, hint: valueType, into: &ir)
                let val = coerceValue(
                    raw,
                    from: inferExprType(first, ir: ir, hint: valueType),
                    to: valueType,
                    into: &ir
                )
                let op = methodName == "fetch_add" ? "add" : "sub"
                let old = ir.fresh("armw")
                ir.emit("\(old) = atomicrmw \(op) ptr \(gep), \(irTy) \(val) seq_cst, align \(align)")
                return old

            case "compare_exchange":
                guard args.count >= 2 else { return "0" }
                let expExpr = args.first(where: { $0.label == "expected" })?.value ?? args[0].value
                let desExpr = args.first(where: { $0.label == "desired" })?.value ?? args[1].value
                let rawExp = emitExpr(expExpr, hint: valueType, into: &ir)
                let exp = coerceValue(
                    rawExp,
                    from: inferExprType(expExpr, ir: ir, hint: valueType),
                    to: valueType,
                    into: &ir
                )
                let rawDes = emitExpr(desExpr, hint: valueType, into: &ir)
                let des = coerceValue(
                    rawDes,
                    from: inferExprType(desExpr, ir: ir, hint: valueType),
                    to: valueType,
                    into: &ir
                )
                let pair = ir.fresh("cmpxchg")
                let ok = ir.fresh("cxok")
                ir.emit("\(pair) = cmpxchg ptr \(gep), \(irTy) \(exp), \(irTy) \(des) seq_cst seq_cst, align \(align)")
                ir.emit("\(ok) = extractvalue { \(irTy), i1 } \(pair), 1")
                return ok

            default:
                return nil
        }
    }

    /// AL-SEC-10: Linux TTAS lock loop (load-poll before cmpxchg + `pause`/`yield` backoff — avoids
    /// bare-CAS cacheline ping-pong AND avoids P-core `isb` pipeline flushes!).
    static func emitLinuxTTASLockIR(lockPtr: String, labelPrefix: String, into ir: inout IRBuilder) {
        let pollLbl = ir.freshLabel("\(labelPrefix)_poll")
        let tryLbl = ir.freshLabel("\(labelPrefix)_try")
        let waitLbl = ir.freshLabel("\(labelPrefix)_wait")
        let heldLbl = ir.freshLabel("\(labelPrefix)_held")
        ir.emitTerminator("br label %\(pollLbl)")
        ir.label(pollLbl)
        let cur = ir.fresh("\(labelPrefix)_v")
        let isFree = ir.fresh("\(labelPrefix)_free")
        ir.emit("\(cur) = load atomic i32, ptr \(lockPtr) monotonic, align 4")
        ir.emit("\(isFree) = icmp eq i32 \(cur), 0")
        ir.emitTerminator("br i1 \(isFree), label %\(tryLbl), label %\(waitLbl)")
        ir.label(waitLbl)
        if ir.platform == .linuxX86_64 {
            ir.emit("call void asm sideeffect \"pause\", \"~{memory}\"()")
        } else {
            ir.emit("call void asm sideeffect \"yield\", \"~{memory}\"()")
        }
        ir.emitTerminator("br label %\(pollLbl)")
        ir.label(tryLbl)
        let cas = ir.fresh("\(labelPrefix)_cas")
        let ok = ir.fresh("\(labelPrefix)_ok")
        ir.emit("\(cas) = cmpxchg ptr \(lockPtr), i32 0, i32 1 acquire monotonic")
        ir.emit("\(ok) = extractvalue { i32, i1 } \(cas), 1")
        ir.emitTerminator("br i1 \(ok), label %\(heldLbl), label %\(waitLbl)")
        ir.label(heldLbl)
    }

    static func emitMutexLockIR(lockPtr: String, into ir: inout IRBuilder) {
        if ir.platform.isLinux {
            emitLinuxTTASLockIR(lockPtr: lockPtr, labelPrefix: "mtx", into: &ir)
        } else {
            ir.emit("call void @os_unfair_lock_lock(ptr \(lockPtr))")
        }
    }

    static func emitMutexUnlockIR(lockPtr: String, into ir: inout IRBuilder) {
        if ir.platform.isLinux {
            ir.emit("store atomic i32 0, ptr \(lockPtr) release, align 4")
        } else {
            ir.emit("call void @os_unfair_lock_unlock(ptr \(lockPtr))")
        }
    }

    private static func emitMutexWithLock(
        slot: LocalSlot,
        owner: String,
        valueType: AlType,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String {
        guard let closureArg = args.first?.value, case .closure(let params, let body) = closureArg else {
            return "0"
        }
        let lockPtr = ir.fresh("lock_ptr")
        let valPtr = ir.fresh("val_ptr")
        ir.emit("\(lockPtr) = getelementptr inbounds %struct.\(owner), ptr \(slot.irName), i32 0, i32 0")
        ir.emit("\(valPtr) = getelementptr inbounds %struct.\(owner), ptr \(slot.irName), i32 0, i32 1")
        emitMutexLockIR(lockPtr: lockPtr, into: &ir)

        // Register unlock on `ir.deferScopes` so ANY early `return`, `throw`, `try` unwind, `break`,
        // or `continue` inside `withLock` unlocks in LIFO order with zero deadlock!
        ir.deferScopes.append([DeferEntry(mutexUnlockPtr: lockPtr)])
        let savedLocals = ir.locals
        if let paramName = params.first {
            ir.locals[paramName] = LocalSlot(irName: valPtr, type: valueType, isPointer: true, lenName: nil)
        }
        let result = emitBlock(body, targetType: valueType, into: &ir)
        ir.locals = savedLocals
        _ = ir.deferScopes.popLast()
        if !ir.terminated {
            emitMutexUnlockIR(lockPtr: lockPtr, into: &ir)
        }
        return result
    }
}
