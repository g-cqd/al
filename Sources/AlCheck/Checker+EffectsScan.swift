internal import AlParse

extension Checker {
    static func collectCallsAndAllocs(in block: BlockExpr, state: inout EffectScanState) {
        let prevUnsafe = state.inUnsafeBlock
        if block.isUnsafe {
            state.inUnsafeBlock = true
            state.hasUnsafeBlock = true
        }
        defer { state.inUnsafeBlock = prevUnsafe }
        for stmt in block.statements {
            switch stmt {
                case .letBind(_, _, let v), .varBind(_, _, let v), .asyncLetBind(_, _, let v),
                    .ghostBind(_, _, let v),
                    .assign(_, _, let v), .expr(let v), .throwStmt(let v):
                    scanExprForEffects(v, state: &state)
                case .memberAssign(let target, let field, _, let v):
                    if target == "self", let enc = state.enclosing {
                        let setName = "\(enc).__set_\(field)"
                        if state.knownNames.contains(setName) { state.calls.insert(setName) }
                        let getName = "\(enc).__get_\(field)"
                        if state.knownNames.contains(getName) { state.calls.insert(getName) }
                    }
                    scanExprForEffects(v, state: &state)
                case .indexAssign(_, let idx, let v):
                    scanExprForEffects(idx, state: &state)
                    scanExprForEffects(v, state: &state)
                case .returnStmt(let v):
                    if let v { scanExprForEffects(v, state: &state) }
                case .forRange(let l):
                    scanExprForEffects(l.start, state: &state)
                    scanExprForEffects(l.end, state: &state)
                    collectCallsAndAllocs(in: l.body, state: &state)
                case .forCond(let l):
                    scanExprForEffects(l.cond, state: &state)
                    collectCallsAndAllocs(in: l.body, state: &state)
                case .forIn(let l):
                    scanExprForEffects(l.collection, state: &state)
                    collectCallsAndAllocs(in: l.body, state: &state)
                case .deferStmt(_, _, let db):
                    collectCallsAndAllocs(in: db, state: &state)
                case .breakStmt, .continueStmt: break
            }
        }
        if let t = block.trailingExpr { scanExprForEffects(t, state: &state) }
    }

    static func scanExprForEffects(_ expr: Expr, state: inout EffectScanState) {
        switch expr {
            case .call(let callee, _, let args):
                recordCalleeEffect(callee, state: &state)
                scanExprForEffects(callee, state: &state)
                for a in args { scanExprForEffects(a.value, state: &state) }
            case .member(let b, let m):
                if case .ident("self") = b, let enc = state.enclosing {
                    let getterName = "\(enc).__get_\(m)"
                    if state.knownNames.contains(getterName) { state.calls.insert(getterName) }
                }
                scanExprForEffects(b, state: &state)
            case .index(let b, let i):
                scanExprForEffects(b, state: &state)
                scanExprForEffects(i, state: &state)
            case .slice(let b, let s, let e, _):
                scanExprForEffects(b, state: &state)
                if let s { scanExprForEffects(s, state: &state) }
                if let e { scanExprForEffects(e, state: &state) }
            case .arrayLit(let elems):
                for e in elems { scanExprForEffects(e, state: &state) }
            case .dictLit(let entries):
                for entry in entries {
                    scanExprForEffects(entry.key, state: &state)
                    scanExprForEffects(entry.value, state: &state)
                }
            case .tupleLit(let elems):
                for el in elems { scanExprForEffects(el.value, state: &state) }
            case .range(let lo, let hi, _):
                scanExprForEffects(lo, state: &state)
                scanExprForEffects(hi, state: &state)
            case .spread(let inner):
                scanExprForEffects(inner, state: &state)
            case .unary(_, let i), .cast(let i, _), .moveExpr(let i), .mutExpr(let i), .awaitExpr(let i),
                .tryExpr(let i), .tryPropagate(let i):
                scanExprForEffects(i, state: &state)
            case .binary(_, let l, let r):
                scanExprForEffects(l, state: &state)
                scanExprForEffects(r, state: &state)
            case .ifExpr(let c, let t, let e):
                scanExprForEffects(c, state: &state)
                collectCallsAndAllocs(in: t, state: &state)
                if let e { collectCallsAndAllocs(in: e, state: &state) }
            case .switchExpr(let s, let arms):
                scanExprForEffects(s, state: &state)
                for a in arms { collectCallsAndAllocs(in: a.body, state: &state) }
            case .block(let b), .closure(_, let b): collectCallsAndAllocs(in: b, state: &state)
            case .doCatch(let b, _, let c):
                collectCallsAndAllocs(in: b, state: &state)
                collectCallsAndAllocs(in: c, state: &state)
            default: break
        }
    }

    static func recordUnsafeSite(_ site: String, state: inout EffectScanState) {
        if state.firstUnsafePrimitive == nil { state.firstUnsafePrimitive = site }
        if !state.inUnsafeBlock, state.firstUnguardedUnsafePrimitive == nil {
            state.firstUnguardedUnsafePrimitive = site
        }
    }

    static func recordCalleeEffect(_ callee: Expr, state: inout EffectScanState) {
        switch callee {
            case .ident(let n) where state.knownNames.contains(n):
                state.calls.insert(n)
                if state.unsafeNames.contains(n) { recordUnsafeSite(n, state: &state) }
            case .ident(let n) where state.fnParamNames.contains(n): state.calls.insert("<indirect:\(n)>")
            case .member(.ident("HeapBuf"), let m) where m.hasPrefix("alloc"):
                if state.firstAlloc == nil { state.firstAlloc = "HeapBuf.\(m)" }
            case .member(.ident("UnsafeRawBuffer"), let m):
                recordUnsafeSite("UnsafeRawBuffer.\(m)", state: &state)
                if m == "alloc" || m == "realloc", state.firstAlloc == nil { state.firstAlloc = "UnsafeRawBuffer.\(m)" }
            case .member(.ident("ObjC"), let m): recordUnsafeSite("ObjC.\(m)", state: &state)
            case .member(.ident(let base), let m):
                let q = (base == "self" ? (state.enclosing ?? base) : base) + ".\(m)"
                if state.knownNames.contains(q) { state.calls.insert(q) }
                if state.unsafeNames.contains(q) { recordUnsafeSite(q, state: &state) }
            default: break
        }
    }
}
