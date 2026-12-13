internal import AlParse

/// Single-pass builder that constructs `SemanticSideTable` from `ModuleFile` + `Checker` metadata.
enum SemanticSideTableBuilder {
    private struct BuilderState {
        let syntax: AlSyntaxTable?
        let functionTypes: [String: FunctionSignature]
        var nodeTypes: [AlType?]
        var nodeSymbols: [SymbolID?]
        var symbols: [SymbolRecord] = []
        var symbolByName: [String: SymbolID] = [:]
        var references: [SymbolReference] = []
        var bodies: [(owner: String, enclosingType: String?, body: BlockExpr)] = []
        var testBodies: [(displayName: String, body: BlockExpr)] = []

        mutating func addSymbol(
            name: String,
            kind: SymbolKind,
            isPublic: Bool,
            fn: FunctionDecl? = nil,
            retType: AlType? = nil
        ) {
            guard symbolByName[name] == nil else { return }
            let id = SymbolID(rawValue: UInt32(symbols.count))
            let nodeID = syntax?.declNodeIDs[name] ?? .invalid
            let span = (nodeID.isValid ? syntax?.nodeSpan(nodeID) : nil) ?? .empty
            let effects = Set(fn?.spec?.effects ?? [])
            let rec = SymbolRecord(
                id: id,
                qualifiedName: name,
                kind: kind,
                nodeID: nodeID,
                span: span,
                isPublic: isPublic,
                isConstantTime: effects.contains(.constantTime),
                isNoAlloc: effects.contains(.noAlloc),
                isNoRecursion: effects.contains(.noRecursion),
                hasSpec: fn?.spec != nil,
                hasEnsures: !(fn?.spec?.ensures.isEmpty ?? true),
                returnTypeName: retType.map { "\($0)" } ?? "void"
            )
            symbols.append(rec)
            symbolByName[name] = id
            if nodeID.isValid && nodeID.index < nodeTypes.count {
                nodeSymbols[nodeID.index] = id
                if let retType { nodeTypes[nodeID.index] = retType }
            }
            references.append(
                SymbolReference(
                    symbolID: id,
                    targetName: name,
                    nodeID: nodeID,
                    span: span,
                    role: .definition,
                    enclosingSymbol: name
                )
            )
        }

        mutating func registerMethods(_ methods: [FunctionDecl], ownerName: String) {
            for m in methods {
                let q = "\(ownerName).\(m.name)"
                let sig = functionTypes[q]
                addSymbol(name: q, kind: .method, isPublic: m.isPublic, fn: m, retType: sig?.returnType)
                if !m.isNative { bodies.append((q, ownerName, m.body)) }
            }
        }
    }

    static func build(
        module: ModuleFile,
        functionTypes: [String: FunctionSignature]
    ) -> SemanticSideTable {
        let nodeCount = module.syntax?.nodeCount ?? 0
        var state = BuilderState(
            syntax: module.syntax,
            functionTypes: functionTypes,
            nodeTypes: [AlType?](repeating: nil, count: nodeCount),
            nodeSymbols: [SymbolID?](repeating: nil, count: nodeCount)
        )
        collectDecls(module.declarations, into: &state)
        let (directCallees, directCallers) = buildCallGraph(state: &state)
        let testReachable = computeTestReachability(
            testBodies: state.testBodies,
            knownSymbols: state.symbolByName,
            directCallees: directCallees
        )
        return SemanticSideTable(
            symbols: state.symbols,
            symbolByName: state.symbolByName,
            references: state.references,
            nodeTypes: state.nodeTypes,
            nodeSymbols: state.nodeSymbols,
            directCallees: directCallees,
            directCallers: directCallers,
            testReachableFunctions: testReachable
        )
    }

    private static func collectDecls(_ decls: [Decl], into state: inout BuilderState) {
        for decl in decls {
            switch decl {
                case .function(let fn):
                    let sig = state.functionTypes[fn.name]
                    state.addSymbol(
                        name: fn.name,
                        kind: .function,
                        isPublic: fn.isPublic,
                        fn: fn,
                        retType: sig?.returnType
                    )
                    if !fn.isNative { state.bodies.append((fn.name, nil, fn.body)) }
                case .structDecl(let sd):
                    state.addSymbol(
                        name: sd.name,
                        kind: .structType,
                        isPublic: sd.isPublic,
                        retType: .structType(sd.name)
                    )
                    state.registerMethods(sd.methods, ownerName: sd.name)
                case .enumDecl(let ed):
                    state.addSymbol(name: ed.name, kind: .enumType, isPublic: ed.isPublic, retType: .enumType(ed.name))
                    state.registerMethods(ed.methods, ownerName: ed.name)
                case .actorDecl(let ad):
                    state.addSymbol(
                        name: ad.name,
                        kind: .actorType,
                        isPublic: ad.isPublic,
                        retType: .structType(ad.name)
                    )
                    state.registerMethods(ad.methods, ownerName: ad.name)
                case .protocolDecl(let pd):
                    state.addSymbol(name: pd.name, kind: .protocolType, isPublic: pd.isPublic)
                case .testDecl(let t):
                    state.testBodies.append((t.name, t.body))
                case .suiteDecl(let s):
                    for t in s.tests {
                        state.testBodies.append(("\(s.name) :: \(t.name)", t.body))
                    }
                default:
                    break
            }
        }
    }

    private static func buildCallGraph(
        state: inout BuilderState
    ) -> (callees: [String: Set<String>], callers: [String: Set<String>]) {
        var directCallees: [String: Set<String>] = [:]
        var directCallers: [String: Set<String>] = [:]
        for item in state.bodies {
            var callees: Set<String> = []
            SemanticCallCollector.collect(
                in: item.body,
                enclosingType: item.enclosingType,
                knownSymbols: state.symbolByName,
                into: &callees
            )
            directCallees[item.owner] = callees
            for callee in callees.sorted() {
                directCallers[callee, default: []].insert(item.owner)
                let symID = state.symbolByName[callee] ?? .invalid
                state.references.append(
                    SymbolReference(
                        symbolID: symID,
                        targetName: callee,
                        nodeID: .invalid,
                        span: .empty,
                        role: .call,
                        enclosingSymbol: item.owner
                    )
                )
            }
        }
        return (directCallees, directCallers)
    }

    private static func computeTestReachability(
        testBodies: [(displayName: String, body: BlockExpr)],
        knownSymbols: [String: SymbolID],
        directCallees: [String: Set<String>]
    ) -> [String: Set<String>] {
        var testReachable: [String: Set<String>] = [:]
        for testItem in testBodies {
            var direct: Set<String> = []
            SemanticCallCollector.collect(
                in: testItem.body,
                enclosingType: nil,
                knownSymbols: knownSymbols,
                into: &direct
            )
            var visited = direct
            var queue = Array(direct)
            var idx = 0
            while idx < queue.count {
                let fn = queue[idx]
                idx += 1
                for next in directCallees[fn] ?? [] where visited.insert(next).inserted {
                    queue.append(next)
                }
            }
            testReachable[testItem.displayName] = visited
        }
        return testReachable
    }
}

private enum SemanticCallCollector {
    static func collect(
        in block: BlockExpr,
        enclosingType: String?,
        knownSymbols: [String: SymbolID],
        into out: inout Set<String>
    ) {
        for stmt in block.statements {
            collectStmt(stmt, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
        }
        if let trailing = block.trailingExpr {
            collectExpr(trailing, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
        }
    }

    private static func collectStmt(
        _ stmt: Stmt,
        enclosingType: String?,
        knownSymbols: [String: SymbolID],
        into out: inout Set<String>
    ) {
        switch stmt {
            case .letBind(_, _, let v), .varBind(_, _, let v), .asyncLetBind(_, _, let v), .ghostBind(_, _, let v),
                .assign(_, _, let v), .memberAssign(_, _, _, let v), .throwStmt(let v), .expr(let v):
                collectExpr(v, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
            case .indexAssign(_, let idx, let v):
                collectExpr(idx, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
                collectExpr(v, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
            case .returnStmt(let v?):
                collectExpr(v, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
            case .deferStmt(_, let body):
                collect(in: body, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
            case .forRange(let l):
                collectExpr(l.start, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
                collectExpr(l.end, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
                collect(in: l.body, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
            case .forCond(let l):
                collectExpr(l.cond, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
                collect(in: l.body, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
            case .returnStmt(nil), .breakStmt, .continueStmt:
                break
        }
    }

    private static func collectExpr(
        _ expr: Expr,
        enclosingType: String?,
        knownSymbols: [String: SymbolID],
        into out: inout Set<String>
    ) {
        switch expr {
            case .call(let callee, _, let args):
                if let resolved = resolveCalleeName(callee, enclosingType: enclosingType, knownSymbols: knownSymbols) {
                    out.insert(resolved)
                }
                collectExpr(callee, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
                for a in args {
                    collectExpr(a.value, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
                }
            case .binary(_, let l, let r):
                collectExpr(l, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
                collectExpr(r, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
            case .unary(_, let inner), .cast(let inner, _), .mutExpr(let inner), .moveExpr(let inner),
                .awaitExpr(let inner), .tryExpr(let inner), .tryPropagate(let inner), .member(let inner, _):
                collectExpr(inner, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
            case .index(let base, let idx):
                collectExpr(base, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
                collectExpr(idx, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
            case .ifExpr(let cond, let t, let e):
                collectExpr(cond, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
                collect(in: t, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
                if let e { collect(in: e, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out) }
            case .switchExpr(let subj, let arms):
                collectExpr(subj, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
                for a in arms {
                    collect(in: a.body, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
                }
            case .doCatch(let body, _, let handler):
                collect(in: body, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
                collect(in: handler, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
            case .contextualInit(let args):
                for a in args {
                    collectExpr(a.value, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
                }
            case .contextualMember(_, let args?):
                for a in args {
                    collectExpr(a.value, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
                }
            case .closure(_, let body):
                collect(in: body, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
            case .block(let b):
                collect(in: b, enclosingType: enclosingType, knownSymbols: knownSymbols, into: &out)
            case .intLit, .floatLit, .boolLit, .charLit, .stringLit, .ident, .keyPath, .genericType,
                .contextualMember(_, nil):
                break
        }
    }

    private static func resolveCalleeName(
        _ callee: Expr,
        enclosingType: String?,
        knownSymbols: [String: SymbolID]
    ) -> String? {
        switch callee {
            case .ident(let n):
                if let enc = enclosingType, knownSymbols["\(enc).\(n)"] != nil { return "\(enc).\(n)" }
                return knownSymbols[n] != nil ? n : nil
            case .member(.ident(let base), let m):
                let q = "\(base).\(m)"
                if knownSymbols[q] != nil { return q }
                let suffix = ".\(m)"
                let matches = knownSymbols.keys.filter { $0.hasSuffix(suffix) }
                return matches.count == 1 ? matches[0] : nil
            case .member(_, let m):
                let suffix = ".\(m)"
                let matches = knownSymbols.keys.filter { $0.hasSuffix(suffix) }
                return matches.count == 1 ? matches[0] : nil
            default:
                return nil
        }
    }
}
