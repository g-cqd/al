public import AlCheck
internal import AlParse

/// Whole-program single-thread reachability analysis & atomic demotion pass (modeled on Rattle `passes/atomics/`).
///
/// When `wholeProgram == true` and no concurrency primitive (`actor`, `async` function, `async let`, `TaskGroup`,
/// `Thread`, `pthread_create`, or `native` thread-spawning FFI) is present or reachable in the closed module,
/// every `Atomic<T>` operation (`load`, `store`, `load_seq_cst`, `store_seq_cst`, `fetch_add`, `fetch_sub`,
/// `compare_exchange`, `fence_seq_cst`) is guaranteed to execute on a single OS thread and can be demoted
/// soundly to plain non-atomic scalar loads/stores/arithmetic with zero lock/barrier overhead.
extension LLVMEmitter {
    /// Returns `true` iff `checked` is provably single-threaded under closed-world whole-program compilation.
    public static func isProvablySingleThreaded(_ checked: CheckedModule) -> Bool {
        if checked.module.isSeam { return false }
        for decl in checked.module.declarations where declMaySpawnThreads(decl) {
            return false
        }
        for specFn in checked.specializedFunctions where functionMaySpawnThreads(specFn) {
            return false
        }
        for specStruct in checked.specializedStructs where specStruct.methods.contains(where: functionMaySpawnThreads) {
            return false
        }
        return true
    }

    private static func declMaySpawnThreads(_ decl: Decl) -> Bool {
        switch decl {
            case .actorDecl:
                return true
            case .function(let fn):
                return functionMaySpawnThreads(fn)
            case .structDecl(let sd):
                return sd.methods.contains(where: functionMaySpawnThreads)
            case .enumDecl(let ed):
                return ed.methods.contains(where: functionMaySpawnThreads)
            case .extendDecl(let ext):
                return ext.methods.contains(where: functionMaySpawnThreads)
            case .testDecl(let td):
                return blockMaySpawnThreads(td.body)
            case .suiteDecl(let sd):
                return sd.tests.contains { blockMaySpawnThreads($0.body) }
            default:
                return false
        }
    }

    private static func functionMaySpawnThreads(_ fn: FunctionDecl) -> Bool {
        if fn.isAsync { return true }
        if fn.isNative, fn.nativeABI != "intrinsic" { return true }
        return blockMaySpawnThreads(fn.body)
    }

    private static func blockMaySpawnThreads(_ block: BlockExpr) -> Bool {
        for stmt in block.statements where stmtMaySpawnThreads(stmt) { return true }
        if let trailing = block.trailingExpr, exprMaySpawnThreads(trailing) { return true }
        return false
    }

    private static func stmtMaySpawnThreads(_ stmt: Stmt) -> Bool {
        switch stmt {
            case .asyncLetBind:
                return true
            case .letBind(_, _, let val), .varBind(_, _, let val), .ghostBind(_, _, let val),
                .assign(_, _, let val), .memberAssign(_, _, _, let val), .throwStmt(let val):
                return exprMaySpawnThreads(val)
            case .indexAssign(_, let idx, let val):
                return exprMaySpawnThreads(idx) || exprMaySpawnThreads(val)
            case .returnStmt(let expr):
                return expr.map(exprMaySpawnThreads) ?? false
            case .forRange(let fr):
                return exprMaySpawnThreads(fr.start) || exprMaySpawnThreads(fr.end) || blockMaySpawnThreads(fr.body)
            case .forCond(let fc):
                return exprMaySpawnThreads(fc.cond) || blockMaySpawnThreads(fc.body)
            case .forIn(let fi):
                return exprMaySpawnThreads(fi.collection) || blockMaySpawnThreads(fi.body)
            case .deferStmt(_, _, let body):
                return blockMaySpawnThreads(body)
            case .expr(let expr):
                return exprMaySpawnThreads(expr)
            case .breakStmt, .continueStmt:
                return false
        }
    }

    private static func exprMaySpawnThreads(_ expr: Expr) -> Bool {
        switch expr {
            case .awaitExpr:
                return true
            case .call(let callee, _, let args):
                if isThreadSpawnCallee(callee) { return true }
                return exprMaySpawnThreads(callee) || args.contains { exprMaySpawnThreads($0.value) }
            case .binary(_, let l, let r):
                return exprMaySpawnThreads(l) || exprMaySpawnThreads(r)
            case .unary(_, let inner), .tryExpr(let inner), .tryPropagate(let inner), .moveExpr(let inner),
                .mutExpr(let inner), .spread(let inner), .cast(let inner, _):
                return exprMaySpawnThreads(inner)
            case .member(let base, _):
                return exprMaySpawnThreads(base)
            case .index(let base, let idx):
                return exprMaySpawnThreads(base) || exprMaySpawnThreads(idx)
            case .slice(let base, let s, let e, _):
                return exprMaySpawnThreads(base) || (s.map(exprMaySpawnThreads) ?? false)
                    || (e.map(exprMaySpawnThreads) ?? false)
            case .ifExpr(let cond, let thenB, let elseB):
                return exprMaySpawnThreads(cond) || blockMaySpawnThreads(thenB)
                    || (elseB.map(blockMaySpawnThreads) ?? false)
            case .switchExpr(let subj, let arms):
                return exprMaySpawnThreads(subj)
                    || arms.contains {
                        ($0.guardExpr.map(exprMaySpawnThreads) ?? false) || blockMaySpawnThreads($0.body)
                    }
            case .block(let b):
                return blockMaySpawnThreads(b)
            case .doCatch(let b, _, let catchB):
                return blockMaySpawnThreads(b) || blockMaySpawnThreads(catchB)
            case .closure(_, let body):
                return blockMaySpawnThreads(body)
            case .arrayLit(let elems):
                return elems.contains(where: exprMaySpawnThreads)
            case .dictLit(let entries):
                return entries.contains { exprMaySpawnThreads($0.key) || exprMaySpawnThreads($0.value) }
            case .contextualInit(let args):
                return args.contains { exprMaySpawnThreads($0.value) }
            case .contextualMember(_, let args):
                return args?.contains { exprMaySpawnThreads($0.value) } ?? false
            default:
                return false
        }
    }

    private static func isThreadSpawnCallee(_ expr: Expr) -> Bool {
        switch expr {
            case .ident(let n):
                return n == "pthread_create" || n == "al_thread_spawn" || n == "spawn"
                    || n == "withTaskGroup" || n == "TaskGroup"
            case .member(let base, let member):
                if case .ident(let b) = base, b == "Thread" || b == "Task" || b == "TaskGroup" {
                    return true
                }
                return member == "spawn" || member == "spawnDetached" || member == "addTask"
            default:
                return false
        }
    }

    struct AtomicTargetInfo {
        let gep: String
        let irTy: String
        let align: Int
        let valueType: AlType
    }

    /// Emits a demoted (plain non-atomic) scalar replacement for an `Atomic<T>` method when
    /// `ir.demoteSingleThreadAtomics` is enabled.
    static func emitDemotedAtomicMethod(
        target: AtomicTargetInfo,
        methodName: String,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String? {
        switch methodName {
            case "load", "load_seq_cst":
                let dst = ir.fresh("aload_demoted")
                ir.emit("\(dst) = load \(target.irTy), ptr \(target.gep), align \(target.align)")
                return dst
            case "store", "store_seq_cst":
                guard let first = args.first?.value else { return "0" }
                let raw = emitExpr(first, hint: target.valueType, into: &ir)
                let val = coerceValue(
                    raw,
                    from: inferExprType(first, ir: ir, hint: target.valueType),
                    to: target.valueType,
                    into: &ir
                )
                ir.emit("store \(target.irTy) \(val), ptr \(target.gep), align \(target.align)")
                return "0"
            case "fence_seq_cst":
                return "0"
            case "fetch_add", "fetch_sub":
                return emitDemotedFetchOp(
                    target: target,
                    op: methodName == "fetch_add" ? "add" : "sub",
                    args: args,
                    into: &ir
                )
            case "compare_exchange":
                return emitDemotedCompareExchange(target: target, args: args, into: &ir)
            default:
                return nil
        }
    }

    private static func emitDemotedFetchOp(
        target: AtomicTargetInfo,
        op: String,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String {
        guard let first = args.first?.value else { return "0" }
        let raw = emitExpr(first, hint: target.valueType, into: &ir)
        let val = coerceValue(
            raw,
            from: inferExprType(first, ir: ir, hint: target.valueType),
            to: target.valueType,
            into: &ir
        )
        let old = ir.fresh("armw_old")
        let next = ir.fresh("armw_next")
        ir.emit("\(old) = load \(target.irTy), ptr \(target.gep), align \(target.align)")
        ir.emit("\(next) = \(op) \(target.irTy) \(old), \(val)")
        ir.emit("store \(target.irTy) \(next), ptr \(target.gep), align \(target.align)")
        return old
    }

    private static func emitDemotedCompareExchange(
        target: AtomicTargetInfo,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String {
        guard args.count >= 2 else { return "0" }
        let expExpr = args.first(where: { $0.label == "expected" })?.value ?? args[0].value
        let desExpr = args.first(where: { $0.label == "desired" })?.value ?? args[1].value
        let rawExp = emitExpr(expExpr, hint: target.valueType, into: &ir)
        let exp = coerceValue(
            rawExp,
            from: inferExprType(expExpr, ir: ir, hint: target.valueType),
            to: target.valueType,
            into: &ir
        )
        let rawDes = emitExpr(desExpr, hint: target.valueType, into: &ir)
        let des = coerceValue(
            rawDes,
            from: inferExprType(desExpr, ir: ir, hint: target.valueType),
            to: target.valueType,
            into: &ir
        )
        let cur = ir.fresh("cx_cur")
        let ok = ir.fresh("cx_ok")
        let next = ir.fresh("cx_next")
        ir.emit("\(cur) = load \(target.irTy), ptr \(target.gep), align \(target.align)")
        ir.emit("\(ok) = icmp eq \(target.irTy) \(cur), \(exp)")
        ir.emit("\(next) = select i1 \(ok), \(target.irTy) \(des), \(target.irTy) \(cur)")
        ir.emit("store \(target.irTy) \(next), ptr \(target.gep), align \(target.align)")
        return ok
    }
}
