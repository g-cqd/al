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
            }
        }
    }

    static func build(
        module: ModuleFile,
        functionTypes: [String: FunctionSignature],
        resolvedCalls: [String: Set<String>],
        testCalls: [String: Set<String>]
    ) -> SemanticSideTable {
        let nodeCount = module.syntax?.nodeCount ?? 0
        var state = BuilderState(
            syntax: module.syntax,
            functionTypes: functionTypes,
            nodeTypes: [AlType?](repeating: nil, count: nodeCount),
            nodeSymbols: [SymbolID?](repeating: nil, count: nodeCount)
        )
        collectDecls(module.declarations, into: &state)
        let (directCallees, directCallers) = buildCallGraph(resolvedCalls, state: &state)
        let testReachable = computeTestReachability(
            testCalls,
            known: state.symbolByName,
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
                default:
                    break
            }
        }
    }

    /// Maps checker names (overload-mangled, generic-specialized) to the declared symbol they belong to.
    static func canonical(_ name: String, known: [String: SymbolID]) -> String {
        if known[name] != nil { return name }
        return CheckedModule.sourceNames(for: name).first { known[$0] != nil } ?? name
    }

    private static func buildCallGraph(
        _ resolvedCalls: [String: Set<String>],
        state: inout BuilderState
    ) -> (callees: [String: Set<String>], callers: [String: Set<String>]) {
        var directCallees: [String: Set<String>] = [:]
        var directCallers: [String: Set<String>] = [:]
        for (rawCaller, rawCallees) in resolvedCalls.sorted(by: { $0.key < $1.key }) {
            let caller = canonical(rawCaller, known: state.symbolByName)
            for rawCallee in rawCallees.sorted() {
                let callee = canonical(rawCallee, known: state.symbolByName)
                guard callee != caller || rawCallee == rawCaller else { continue }
                guard directCallees[caller, default: []].insert(callee).inserted else { continue }
                directCallers[callee, default: []].insert(caller)
                state.references.append(
                    SymbolReference(
                        symbolID: state.symbolByName[callee] ?? .invalid,
                        targetName: callee,
                        nodeID: .invalid,
                        span: .empty,
                        role: .call,
                        enclosingSymbol: caller
                    )
                )
            }
        }
        return (directCallees, directCallers)
    }

    private static func computeTestReachability(
        _ testCalls: [String: Set<String>],
        known: [String: SymbolID],
        directCallees: [String: Set<String>]
    ) -> [String: Set<String>] {
        var testReachable: [String: Set<String>] = [:]
        for (testName, rawCallees) in testCalls {
            var visited = Set(rawCallees.map { canonical($0, known: known) })
            var queue = Array(visited)
            var idx = 0
            while idx < queue.count {
                let fn = queue[idx]
                idx += 1
                for next in directCallees[fn] ?? [] where visited.insert(next).inserted {
                    queue.append(next)
                }
            }
            testReachable[testName] = visited
        }
        return testReachable
    }
}
