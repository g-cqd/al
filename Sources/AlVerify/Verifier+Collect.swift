internal import AlCheck
internal import AlParse

extension Verifier {
    static func collectVerifiableFunctions(
        _ checked: CheckedModule
    ) -> (
        items: [(qualified: String, enclosing: String?, fn: FunctionDecl)],
        table: [String: (decl: FunctionDecl, sig: FunctionSignature)],
        localNames: Set<String>
    ) {
        var table: [String: (decl: FunctionDecl, sig: FunctionSignature)] = [:]
        var items: [(qualified: String, enclosing: String?, fn: FunctionDecl)] = []
        var localNames: Set<String> = []
        let localStart = min(checked.module.localDeclStartIndex, checked.module.declarations.count)
        func append(_ qualified: String, enclosing: String?, fn: FunctionDecl, isLocal: Bool) {
            guard let sig = checked.functionTypes[qualified] else { return }
            table[qualified] = (fn, sig)
            items.append((qualified, enclosing, fn))
            if isLocal { localNames.insert(qualified) }
        }
        for (declIdx, decl) in checked.module.declarations.enumerated() {
            let isLocal = declIdx >= localStart
            switch decl {
                case .function(let fn): append(fn.name, enclosing: nil, fn: fn, isLocal: isLocal)
                case .structDecl(let s):
                    guard !Checker.requiresSpecialization(s) else { continue }
                    for m in s.methods { append("\(s.name).\(m.name)", enclosing: s.name, fn: m, isLocal: isLocal) }
                case .enumDecl(let e):
                    for m in e.methods { append("\(e.name).\(m.name)", enclosing: e.name, fn: m, isLocal: isLocal) }
                case .actorDecl(let a):
                    for m in a.methods { append("\(a.name).\(m.name)", enclosing: a.name, fn: m, isLocal: isLocal) }
                case .extendDecl(let ext):
                    for m in ext.methods {
                        append(
                            "\(ext.targetTypeName).\(m.name)",
                            enclosing: ext.targetTypeName,
                            fn: m,
                            isLocal: isLocal
                        )
                    }
                case .protocolDecl, .sessionDecl, .comptimeBlock, .testDecl, .suiteDecl, .typeAlias, .macroDecl:
                    break
            }
        }
        for fn in checked.specializedFunctions {
            append(fn.name, enclosing: nil, fn: fn, isLocal: true)
        }
        for s in checked.specializedStructs {
            for m in s.methods { append("\(s.name).\(m.name)", enclosing: s.name, fn: m, isLocal: true) }
        }
        return (items, table, localNames)
    }
}
