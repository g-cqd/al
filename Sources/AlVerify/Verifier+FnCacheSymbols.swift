internal import AlCheck
internal import AlParse

/// AST symbol & type collector helpers for `Verifier.buildFnCacheKey`.
extension Verifier {
    struct CollectedFnSymbols {
        var idents: Set<String> = []
        var qualifiedRefs: Set<String> = []
        var instanceMethods: Set<String> = []
        var contextualMembers: Set<String> = []
        var typeNames: Set<String> = []
    }

    static func collectAlTypeNames(_ ty: AlType, into out: inout Set<String>) {
        switch ty {
            case .structType(let n), .linear(let n), .enumType(let n):
                out.insert(n)
            case .span(let elem), .secret(let elem), .untrusted(let elem), .simd(_, let elem):
                collectAlTypeNames(elem, into: &out)
            case .fnType(let params, let ret):
                for p in params { collectAlTypeNames(p, into: &out) }
                collectAlTypeNames(ret, into: &out)
            case .void, .bool, .u8, .u16, .u32, .u64, .usize, .u128, .i32, .i64, .i128, .f32, .f64:
                break
        }
    }

    static func collectTypeExprNames(_ ty: TypeExpr, into out: inout Set<String>) {
        switch ty {
            case .named(let n, let args):
                out.insert(n)
                for a in args { collectTypeExprNames(a, into: &out) }
            case .optional(let inner), .secret(let inner), .untrusted(let inner), .linear(let inner):
                collectTypeExprNames(inner, into: &out)
            case .tuple(let es):
                for e in es { collectTypeExprNames(e.type, into: &out) }
            case .comptimeFun(let params, let ret), .fnType(_, _, _, let params, let ret):
                for p in params { collectTypeExprNames(p, into: &out) }
                collectTypeExprNames(ret, into: &out)
            case .intConstant:
                break
        }
    }

    static func collectBlockSymbols(_ block: BlockExpr, into syms: inout CollectedFnSymbols) {
        for stmt in block.statements {
            collectStmtSymbols(stmt, into: &syms)
        }
        if let tail = block.trailingExpr {
            collectExprSymbols(tail, into: &syms)
        }
    }

    static func collectStmtSymbols(_ stmt: Stmt, into syms: inout CollectedFnSymbols) {
        switch stmt {
            case .letBind(_, let ty, let v), .asyncLetBind(_, let ty, let v),
                .ghostBind(_, let ty, let v), .varBind(_, let ty, let v):
                if let ty { collectTypeExprNames(ty, into: &syms.typeNames) }
                collectExprSymbols(v, into: &syms)
            case .assign(_, _, let v), .memberAssign(_, _, _, let v):
                collectExprSymbols(v, into: &syms)
            case .indexAssign(_, let idx, let v):
                collectExprSymbols(idx, into: &syms)
                collectExprSymbols(v, into: &syms)
            case .expr(let e), .throwStmt(let e):
                collectExprSymbols(e, into: &syms)
            case .returnStmt(let e):
                if let e { collectExprSymbols(e, into: &syms) }
            case .deferStmt(_, _, let b):
                collectBlockSymbols(b, into: &syms)
            case .forRange(let f):
                collectExprSymbols(f.start, into: &syms)
                collectExprSymbols(f.end, into: &syms)
                if let inv = f.invariant { collectExprSymbols(inv, into: &syms) }
                collectBlockSymbols(f.body, into: &syms)
            case .forIn(let f):
                collectExprSymbols(f.collection, into: &syms)
                if let inv = f.invariant { collectExprSymbols(inv, into: &syms) }
                collectBlockSymbols(f.body, into: &syms)
            case .forCond(let f):
                collectExprSymbols(f.cond, into: &syms)
                if let inv = f.invariant { collectExprSymbols(inv, into: &syms) }
                collectBlockSymbols(f.body, into: &syms)
            case .breakStmt, .continueStmt:
                break
        }
    }

    static func collectExprSymbols(_ expr: Expr, into syms: inout CollectedFnSymbols) {
        switch expr {
            case .ident(let n):
                syms.idents.insert(n)
            case .member(let base, let m):
                if case .ident(let owner) = base {
                    syms.idents.insert(owner)
                    syms.qualifiedRefs.insert("\(owner).\(m)")
                } else {
                    collectExprSymbols(base, into: &syms)
                }
            case .call(let callee, let gArgs, let args):
                collectCallCallee(callee, into: &syms)
                for g in gArgs { collectTypeExprNames(g, into: &syms.typeNames) }
                for a in args { collectExprSymbols(a.value, into: &syms) }
            case .genericType(let n, let gArgs):
                syms.typeNames.insert(n)
                syms.idents.insert(n)
                for g in gArgs { collectTypeExprNames(g, into: &syms.typeNames) }
            case .contextualInit(let args):
                for a in args { collectExprSymbols(a.value, into: &syms) }
            case .contextualMember(let m, let args):
                syms.idents.insert(m)
                syms.contextualMembers.insert(m)
                for a in args ?? [] { collectExprSymbols(a.value, into: &syms) }
            case .cast(let inner, let ty):
                collectTypeExprNames(ty, into: &syms.typeNames)
                collectExprSymbols(inner, into: &syms)
            case .unary(_, let e), .awaitExpr(let e), .spread(let e), .moveExpr(let e),
                .mutExpr(let e), .tryExpr(let e), .tryPropagate(let e):
                collectExprSymbols(e, into: &syms)
            case .binary(_, let l, let r), .index(let l, let r), .range(let l, let r, _):
                collectExprSymbols(l, into: &syms)
                collectExprSymbols(r, into: &syms)
            case .ifExpr, .switchExpr, .block, .doCatch, .closure, .arrayLit, .dictLit, .tupleLit, .slice:
                collectCompoundExprSymbols(expr, into: &syms)
            case .intLit, .bigIntLit, .floatLit, .boolLit, .charLit, .stringLit, .keyPath:
                break
        }
    }

    private static func collectCallCallee(_ callee: Expr, into syms: inout CollectedFnSymbols) {
        switch callee {
            case .ident(let n):
                syms.idents.insert(n)
            case .member(let base, let m):
                syms.instanceMethods.insert(m)
                if case .ident(let owner) = base {
                    syms.idents.insert(owner)
                    syms.qualifiedRefs.insert("\(owner).\(m)")
                } else if case .genericType(let owner, let gArgs) = base {
                    syms.typeNames.insert(owner)
                    syms.qualifiedRefs.insert("\(owner).\(m)")
                    for g in gArgs { collectTypeExprNames(g, into: &syms.typeNames) }
                } else {
                    collectExprSymbols(base, into: &syms)
                }
            default:
                collectExprSymbols(callee, into: &syms)
        }
    }

    private static func collectCompoundExprSymbols(_ expr: Expr, into syms: inout CollectedFnSymbols) {
        switch expr {
            case .ifExpr(let cond, let thenB, let elseB):
                collectExprSymbols(cond, into: &syms)
                collectBlockSymbols(thenB, into: &syms)
                if let elseB { collectBlockSymbols(elseB, into: &syms) }
            case .switchExpr(let subj, let arms):
                collectExprSymbols(subj, into: &syms)
                for arm in arms {
                    if let g = arm.guardExpr { collectExprSymbols(g, into: &syms) }
                    collectBlockSymbols(arm.body, into: &syms)
                }
            case .block(let b):
                collectBlockSymbols(b, into: &syms)
            case .doCatch(let tryB, _, let catchB):
                collectBlockSymbols(tryB, into: &syms)
                collectBlockSymbols(catchB, into: &syms)
            case .closure(_, let b):
                collectBlockSymbols(b, into: &syms)
            case .arrayLit(let items):
                for it in items { collectExprSymbols(it, into: &syms) }
            case .dictLit(let entries):
                for entry in entries {
                    collectExprSymbols(entry.key, into: &syms)
                    collectExprSymbols(entry.value, into: &syms)
                }
            case .tupleLit(let elems):
                for el in elems { collectExprSymbols(el.value, into: &syms) }
            case .slice(let base, let start, let end, _):
                collectExprSymbols(base, into: &syms)
                if let start { collectExprSymbols(start, into: &syms) }
                if let end { collectExprSymbols(end, into: &syms) }
            default:
                break
        }
    }

    static func collectFunctionSymbols(
        item: (qualified: String, enclosing: String?, fn: FunctionDecl),
        sig: FunctionSignature,
        lawEntries: [ProtocolLawEntry]
    ) -> CollectedFnSymbols {
        var syms = CollectedFnSymbols()
        if let enc = item.enclosing { syms.typeNames.insert(enc) }
        for p in sig.params { collectAlTypeNames(p, into: &syms.typeNames) }
        collectAlTypeNames(sig.returnType, into: &syms.typeNames)
        for p in item.fn.params {
            collectTypeExprNames(p.type, into: &syms.typeNames)
            if let defVal = p.defaultValue { collectExprSymbols(defVal, into: &syms) }
        }
        if let retExpr = item.fn.returnType { collectTypeExprNames(retExpr, into: &syms.typeNames) }
        collectBlockSymbols(item.fn.body, into: &syms)
        if let spec = item.fn.spec {
            for r in spec.requires { collectExprSymbols(r, into: &syms) }
            for e in spec.ensures { collectExprSymbols(e, into: &syms) }
        }
        for law in lawEntries {
            for e in law.ensures { collectExprSymbols(e, into: &syms) }
        }
        return syms
    }

    struct FnDepClosure {
        let selfQualified: String
        let context: FnKeyContext
        var instanceMethods: Set<String> = []
        var contextualMembers: Set<String> = []
        var depNames: Set<String> = []
        var typeQueue: [String]
        var seenTypes: Set<String> = []
        var constQueue: [String] = []
        var usedStructs: [StructLayout] = []
        var usedEnums: [EnumLayout] = []
        var usedInvariants: [StructInvariantEntry] = []

        mutating func addType(_ name: String) {
            if !seenTypes.contains(name) { typeQueue.append(name) }
        }

        mutating func addAlType(_ ty: AlType) {
            var nested: Set<String> = []
            Verifier.collectAlTypeNames(ty, into: &nested)
            for nt in nested { addType(nt) }
        }

        mutating func addInstanceMethod(_ method: String) {
            guard instanceMethods.insert(method).inserted else { return }
            for seenT in seenTypes {
                for qual in context.keyIndex.methodsByType[seenT]?[method] ?? [] { considerDep(qual) }
            }
        }

        mutating func addContextualMember(_ member: String) {
            guard contextualMembers.insert(member).inserted else { return }
            for seenT in seenTypes {
                considerDep("\(seenT).\(Parser.constantPrefix)\(member)")
                for qual in context.keyIndex.methodsByType[seenT]?[member] ?? [] { considerDep(qual) }
            }
        }

        mutating func considerDep(_ candidate: String) {
            guard candidate != selfQualified, let entry = context.fnTable[candidate] else { return }
            if depNames.insert(candidate).inserted {
                addAlType(entry.sig.returnType)
                for p in entry.sig.params { addAlType(p) }
                if candidate.contains(Parser.constantPrefix) {
                    constQueue.append(candidate)
                } else if entry.decl.isNative {
                    let owner = candidate.lastIndex(of: ".").map { String(candidate[..<$0]) }
                    for p in entry.decl.params {
                        if let defVal = p.defaultValue {
                            var dSyms = CollectedFnSymbols()
                            Verifier.collectExprSymbols(defVal, into: &dSyms)
                            seed(dSyms, enclosing: owner)
                        }
                    }
                }
            }
        }

        mutating func seed(_ syms: CollectedFnSymbols, enclosing: String?) {
            for tn in syms.typeNames { addType(tn) }
            for m in syms.instanceMethods { addInstanceMethod(m) }
            for cm in syms.contextualMembers { addContextualMember(cm) }
            for q in syms.qualifiedRefs {
                considerDep(q)
                if let dot = q.firstIndex(of: ".") {
                    let owner = String(q[..<dot])
                    let member = String(q[q.index(after: dot)...])
                    let resolvedOwner = (owner == "self" ? enclosing : owner) ?? owner
                    considerDep("\(resolvedOwner).\(member)")
                    considerDep("\(resolvedOwner).\(Parser.constantPrefix)\(member)")
                    for ov in context.keyIndex.methodsByType[resolvedOwner]?[member] ?? [] { considerDep(ov) }
                }
            }
            for name in syms.idents {
                considerDep(name)
                considerDep("\(Parser.constantPrefix)\(name)")
                for ov in context.keyIndex.freeOverloadsByName[name] ?? [] { considerDep(ov) }
                if let enc = enclosing {
                    considerDep("\(enc).\(name)")
                    considerDep("\(enc).\(Parser.constantPrefix)\(name)")
                    for ov in context.keyIndex.methodsByType[enc]?[name] ?? [] { considerDep(ov) }
                }
                if context.checked.structLayouts[name] != nil
                    || context.checked.enumLayouts[name] != nil
                    || context.checked.structInvariants[name] != nil
                {
                    addType(name)
                }
            }
        }

        mutating func expandType(_ name: String) {
            guard seenTypes.insert(name).inserted else { return }
            for initName in context.keyIndex.initsByType[name] ?? [] { considerDep(initName) }
            if let byMethod = context.keyIndex.methodsByType[name] {
                for m in instanceMethods {
                    for qual in byMethod[m] ?? [] { considerDep(qual) }
                }
                for cm in contextualMembers {
                    for qual in byMethod[cm] ?? [] { considerDep(qual) }
                }
            }
            for cm in contextualMembers {
                considerDep("\(name).\(Parser.constantPrefix)\(cm)")
            }
            if let s = context.checked.structLayouts[name] {
                usedStructs.append(s)
                for f in s.fields { addAlType(f.type) }
            }
            if let preds = context.checked.structInvariants[name], !preds.isEmpty {
                usedInvariants.append(StructInvariantEntry(typeName: name, predicates: preds))
                var invSyms = CollectedFnSymbols()
                for p in preds { Verifier.collectExprSymbols(p, into: &invSyms) }
                seed(invSyms, enclosing: name)
            }
            if let e = context.checked.enumLayouts[name] {
                usedEnums.append(e)
                for c in e.cases {
                    if let payload = c.payloadType { addAlType(payload) }
                }
            }
        }

        mutating func expandConstant(_ cname: String) {
            guard let entry = context.fnTable[cname], let val = entry.decl.body.trailingExpr else { return }
            let owner = cname.lastIndex(of: ".").map { String(cname[..<$0]) }
            var cSyms = CollectedFnSymbols()
            Verifier.collectExprSymbols(val, into: &cSyms)
            seed(cSyms, enclosing: owner)
        }
    }

    static func closeDepsAndLayouts(
        item: (qualified: String, enclosing: String?, fn: FunctionDecl),
        syms: inout CollectedFnSymbols,
        context: FnKeyContext
    ) -> FnDepClosure {
        var closure = FnDepClosure(
            selfQualified: item.qualified,
            context: context,
            typeQueue: Array(syms.typeNames)
        )
        closure.seed(syms, enclosing: item.enclosing)
        var tCursor = 0
        var cCursor = 0
        while tCursor < closure.typeQueue.count || cCursor < closure.constQueue.count {
            while tCursor < closure.typeQueue.count {
                let name = closure.typeQueue[tCursor]
                tCursor += 1
                closure.expandType(name)
            }
            while cCursor < closure.constQueue.count {
                let cname = closure.constQueue[cCursor]
                cCursor += 1
                closure.expandConstant(cname)
            }
        }
        closure.usedStructs.sort { $0.name < $1.name }
        closure.usedEnums.sort { $0.name < $1.name }
        closure.usedInvariants.sort { $0.typeName < $1.typeName }
        return closure
    }
}
