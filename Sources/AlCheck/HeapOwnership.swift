internal import AlParse

/// Flow-sensitive ownership of spans allocated with `HeapBuf` (`alloc*` → `free*`, `mmap_u64` → `munmap_u64`).
///
/// An allocation bound to a local variable is owned by the function that made it. On every path out of
/// its scope (fall-through, `return`, `throw`, `try` failure, `break`, `continue`) it must have been
/// released exactly once, directly or by a `defer`. It cannot be used after release, released twice,
/// released with the wrong deallocator, released inside a loop it was not allocated in, copied to
/// another variable, reassigned, or captured by a closure. Spans that were not allocated here (parameters,
/// `StackBuf`) cannot be released here.
struct HeapOwnership {
    enum Family: Equatable {
        case heap
        case mapped
    }

    enum Status: Hashable {
        case live
        case freed
        /// Freed inside a loop deeper than its allocation: fine on a path that then leaves the function, an error
        /// on one that goes round the loop again (end of body, `continue`, `break`).
        case freedInLoop
    }

    static let freedStates: Set<Status> = [.freed, .freedInLoop]
    static let loopFreeMessage = "cannot be freed inside a loop that may run zero or several times"

    struct Owned {
        let family: Family
        let loopDepth: Int
    }

    enum ScopeKind: Equatable {
        case function
        case plain
        case loopBody
        case catchBody
    }

    struct Scope {
        let kind: ScopeKind
        let loopDepth: Int
        var owned: [String] = []
        var shadowed: [String] = []
        var defers: [(onError: Bool, body: BlockExpr)] = []
        /// Borrow entries of names bound in this scope, as they were before; restored when it ends.
        var savedBorrows: [(name: String, previous: Set<String>?)] = []
    }

    struct CatchFrame {
        let scopeIndex: Int
        var states: [[String: Set<Status>]] = []
    }

    let functionName: String
    var owned: [String: Owned] = [:]
    var status: [String: Set<Status>] = [:]
    var shadowCount: [String: Int] = [:]
    /// Locals that may refer into owned buffers (see `derivedOwners`), mapped to those buffers.
    var borrows: [String: Set<String>] = [:]
    /// Owners borrowed by the values of blocks walked since the last binding or assignment consumed them.
    var blockResultBorrows: Set<String> = []
    var scopes: [Scope] = []
    var loopDepth = 0
    var catchFrames: [CatchFrame] = []
    var messages: [String] = []

    init(functionName: String) {
        self.functionName = functionName
    }

    /// Ownership diagnostics for one function body.
    static func check(_ fn: FunctionDecl, qualifiedName: String) -> [CheckDiagnostic] {
        guard !fn.isNative, ExprWalker.mentionsHeapBuf(fn.body) else { return [] }
        var checker = HeapOwnership(functionName: qualifiedName)
        _ = checker.walkBlock(fn.body, kind: .function)
        var seen: Set<String> = []
        return checker.messages.filter { seen.insert($0).inserted }
            .map { CheckDiagnostic(message: $0, functionName: qualifiedName, code: "heap-ownership") }
    }

    mutating func report(_ message: String) {
        messages.append(message)
    }

    func isTracked(_ name: String) -> Bool {
        owned[name] != nil && shadowCount[name, default: 0] == 0
    }

    static func allocationFamily(_ expr: Expr) -> (family: Family, args: [CallArg])? {
        guard case .call(.member(.ident("HeapBuf"), let method), _, let args) = expr else { return nil }
        if method.hasPrefix("alloc") { return (.heap, args) }
        if method.hasPrefix("mmap") { return (.mapped, args) }
        return nil
    }

    static func releaseFamily(_ expr: Expr) -> (family: Family, args: [CallArg])? {
        guard case .call(.member(.ident("HeapBuf"), let method), _, let args) = expr else { return nil }
        if method.hasPrefix("free") { return (.heap, args) }
        if method.hasPrefix("munmap") { return (.mapped, args) }
        return nil
    }

    static func describe(_ family: Family) -> String {
        family == .heap ? "HeapBuf.alloc / HeapBuf.free" : "HeapBuf.mmap_u64 / HeapBuf.munmap_u64"
    }
}

// MARK: - Statements and expressions

extension HeapOwnership {
    /// Walks `block` in a new scope. Returns `false` when no path falls through its end.
    mutating func walkBlock(_ block: BlockExpr, kind: ScopeKind) -> Bool {
        scopes.append(Scope(kind: kind, loopDepth: loopDepth))
        for stmt in block.statements where !walkStmt(stmt) {
            discardScope()
            return false
        }
        if let trailing = block.trailingExpr, !walkExpr(trailing) {
            discardScope()
            return false
        }
        // The block's value may borrow through locals of this block (`{ let t = buf[0..4]; t }`): resolve them
        // to their owners before the scope ends and those locals' borrow entries are dropped.
        let yielded = block.trailingExpr.map(derivedOwners) ?? []
        closeScope()
        blockResultBorrows.formUnion(yielded)
        return true
    }

    mutating func walkStmt(_ stmt: Stmt) -> Bool {
        switch stmt {
            case .letBind(let name, _, let value), .varBind(let name, _, let value),
                .asyncLetBind(let name, _, let value):
                return bind(name, to: value)
            case .assign(let target, _, let value):
                blockResultBorrows = []
                let fallsThrough = walkExpr(value)
                if isTracked(target) {
                    report("heap span '\(target)' cannot be reassigned; free it and bind the new buffer to a new name")
                }
                addBorrows(assigning: target, value: value, extra: blockResultBorrows)
                blockResultBorrows = []
                return fallsThrough
            case .memberAssign(let target, _, _, let value):
                blockResultBorrows = []
                let fallsThrough = walkExpr(value)
                addBorrows(assigning: target, value: value, extra: blockResultBorrows)
                blockResultBorrows = []
                return fallsThrough
            case .ghostBind(_, _, let value):
                // Ghost bindings are erased at runtime; their uses are still checked.
                return walkExpr(value)
            case .indexAssign(let target, let index, let value):
                use(target)
                return walkExpr(index) && walkExpr(value)
            case .returnStmt(let value):
                if let value, !walkExpr(value) { return false }
                leaveFunction(thrown: false)
                return false
            case .throwStmt(let value):
                _ = walkExpr(value)
                leaveByError()
                return false
            case .breakStmt, .continueStmt:
                leaveLoopIteration(isBreak: stmt == .breakStmt)
                return false
            case .expr(let expr):
                return walkExpr(expr)
            case .deferStmt(let onError, let body):
                scopes[scopes.count - 1].defers.append((onError, body))
                return true
            case .forRange(let loop):
                guard walkExpr(loop.start), walkExpr(loop.end) else { return false }
                walkLoopBody(loop.body)
                return true
            case .forCond(let loop):
                guard walkExpr(loop.cond) else { return false }
                walkLoopBody(loop.body)
                return true
            case .forIn(let loop):
                guard walkExpr(loop.collection) else { return false }
                walkLoopBody(loop.body)
                return true
        }
    }

    private mutating func bind(_ name: String, to value: Expr) -> Bool {
        if let alloc = Self.allocationFamily(value) {
            for arg in alloc.args where !walkExpr(arg.value) { return false }
            if isTracked(name) {
                report("heap span '\(name)' is shadowed by another allocation before it is freed")
            }
            owned[name] = Owned(family: alloc.family, loopDepth: loopDepth)
            status[name] = [.live]
            shadowCount[name] = 0
            scopes[scopes.count - 1].owned.append(name)
            return true
        }
        blockResultBorrows = []
        guard walkExpr(value) else { return false }
        if case .ident(let src) = value, isTracked(src) {
            report("heap span '\(src)' cannot be copied to '\(name)' (that would alias it); pass it as an argument")
        }
        recordBorrows(binding: name, value: value, extra: blockResultBorrows)
        blockResultBorrows = []
        if owned[name] != nil {
            shadowCount[name, default: 0] += 1
            scopes[scopes.count - 1].shadowed.append(name)
        }
        return true
    }

    private mutating func walkLoopBody(_ body: BlockExpr) {
        let before = status
        loopDepth += 1
        if walkBlock(body, kind: .loopBody) { rejectLoopFrees(in: status) }
        loopDepth -= 1
        // Outer buffers cannot be released inside the loop, so the loop leaves their state unchanged.
        status = before
    }

    /// Returns `false` when no path through `expr` falls through.
    mutating func walkExpr(_ expr: Expr) -> Bool {
        if let release = Self.releaseFamily(expr) {
            releaseCall(release.family, args: release.args)
            return true
        }
        if let alloc = Self.allocationFamily(expr) {
            report("the buffer returned by HeapBuf allocation must be bound to a local variable so it can be freed")
            return alloc.args.allSatisfy { walkExpr($0.value) }
        }
        switch expr {
            case .ident(let name):
                use(name)
                return true
            case .ifExpr(let cond, let thenB, let elseB):
                return walkExpr(cond) && walkIf(thenB: thenB, elseB: elseB)
            case .switchExpr(let subject, let arms):
                return walkExpr(subject) && walkSwitch(arms)
            case .block(let b):
                return walkBlock(b, kind: .plain)
            case .doCatch(let body, _, let handler):
                return walkDoCatch(body: body, handler: handler)
            case .closure(_, let body):
                checkClosure(body)
                return true
            case .tryExpr(let inner), .tryPropagate(let inner):
                guard walkExpr(inner) else { return false }
                leaveByError(fallsThrough: true)
                return true
            default:
                return walkChildren(of: expr)
        }
    }

    private mutating func walkChildren(of expr: Expr) -> Bool {
        switch expr {
            case .call(let callee, _, let args):
                if case .member(.ident(let base), _) = callee { use(base) } else if !walkExpr(callee) { return false }
                return args.allSatisfy { walkExpr($0.value) }
            case .binary(_, let lhs, let rhs), .index(let lhs, let rhs):
                return walkExpr(lhs) && walkExpr(rhs)
            case .slice(let base, let lo, let hi, _):
                return walkExpr(base) && (lo.map { walkExpr($0) } ?? true) && (hi.map { walkExpr($0) } ?? true)
            case .unary(_, let inner), .cast(let inner, _), .mutExpr(let inner), .moveExpr(let inner),
                .awaitExpr(let inner), .member(let inner, _):
                return walkExpr(inner)
            case .contextualInit(let args):
                return args.allSatisfy { walkExpr($0.value) }
            case .contextualMember(_, let args?):
                return args.allSatisfy { walkExpr($0.value) }
            default:
                return true
        }
    }

    static func statusMask(for states: Set<Status>) -> Int {
        var mask = 0
        if states.contains(.live) { mask |= 1 }
        if states.contains(.freed) { mask |= 2 }
        if states.contains(.freedInLoop) { mask |= 4 }
        return mask
    }

    mutating func use(_ name: String) {
        if let owner = freedOwner(borrowedBy: name) {
            report("'\(name)' refers into heap span '\(owner)' and is used after '\(owner)' may be freed")
            return
        }
        guard isTracked(name), let state = status[name] else { return }
        let mask = Self.statusMask(for: state)
        guard !AlCheckContracts.heapStateAllowsUse(mask) else { return }
        if !AlCheckContracts.heapStateLeaksOnExit(mask) {
            report("heap span '\(name)' is used after it is freed")
        } else {
            report("heap span '\(name)' is used on a path where it may already be freed")
        }
    }

    private mutating func releaseCall(_ family: Family, args: [CallArg]) {
        guard let first = args.first, let name = Self.rootName(first.value) else {
            report("HeapBuf release expects the name of a buffer allocated in this function")
            return
        }
        guard isTracked(name), let info = owned[name] else {
            report("'\(name)' was not allocated with HeapBuf in this function, so it cannot be released here")
            return
        }
        if info.family != family {
            report("'\(name)' must be released with the matching call (\(Self.describe(info.family)))")
            return
        }
        let state = status[name] ?? [.live]
        let mask = Self.statusMask(for: state)
        if !AlCheckContracts.heapStateAllowsUse(mask) {
            if !AlCheckContracts.heapStateLeaksOnExit(mask) {
                report("heap span '\(name)' is freed twice")
            } else {
                report("heap span '\(name)' may be freed twice")
            }
        }
        let inDeeperLoop = info.loopDepth < loopDepth
        status[name] = [inDeeperLoop ? .freedInLoop : .freed]
    }

    static func rootName(_ expr: Expr) -> String? {
        switch expr {
            case .ident(let n): return n
            case .mutExpr(let inner), .moveExpr(let inner): return rootName(inner)
            default: return nil
        }
    }
}
