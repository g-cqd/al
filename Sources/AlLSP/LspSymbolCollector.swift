public import AemiLSP
internal import AlParse
internal import AlVerify

extension AlDocumentIndex {
    struct SymbolBuildContext {
        let lines: [String]
        let docs: [String: String]
        let imported: [String: (uri: DocumentURI, lines: [String])]
        let receipts: [String: FunctionProofReceipt]
        let inferredConstantTypes: [String: TypeExpr]
    }

    static func collectSymbols(from module: ModuleFile, ctx: SymbolBuildContext, into out: inout [AlSymbolInfo]) {
        for decl in module.declarations {
            collectDeclSymbols(decl, ctx: ctx, into: &out)
        }
    }

    private static func displayName(of fn: FunctionDecl) -> String {
        if fn.name.hasPrefix(Parser.constantPrefix), fn.params.isEmpty {
            return String(fn.name.dropFirst(Parser.constantPrefix.count))
        }
        return fn.name
    }

    static func declarationNames(of decl: Decl) -> [String] {
        switch decl {
            case .function(let f): return [displayName(of: f)]
            case .structDecl(let s): return [s.name] + s.methods.map { "\(s.name).\(displayName(of: $0))" }
            case .enumDecl(let e): return [e.name] + e.methods.map { "\(e.name).\(displayName(of: $0))" }
            case .actorDecl(let a): return [a.name] + a.methods.map { "\(a.name).\(displayName(of: $0))" }
            case .protocolDecl(let p): return [p.name]
            case .sessionDecl(let s): return [s.name, "session.\(s.name)"]
            case .extendDecl(let ext): return ext.methods.map { "\(ext.targetTypeName).\(displayName(of: $0))" }
            case .typeAlias(let ta): return [ta.name]
            case .macroDecl(let m): return [m.name]
            case .comptimeBlock, .testDecl, .suiteDecl: return []
        }
    }

    private static func collectDeclSymbols(_ decl: Decl, ctx: SymbolBuildContext, into out: inout [AlSymbolInfo]) {
        switch decl {
            case .function(let fn):
                out.append(makeFnSymbol(fn, owner: nil, ctx: ctx))
            case .structDecl(let s):
                let sig = "\(s.isLinear ? "linear struct" : "struct") \(s.name)"
                out.append(makeTypeSymbol(name: s.name, keyword: "struct", signature: sig, kind: .struct, ctx: ctx))
                for m in s.methods { out.append(makeFnSymbol(m, owner: s.name, ctx: ctx)) }
            case .enumDecl(let e):
                out.append(
                    makeTypeSymbol(name: e.name, keyword: "enum", signature: "enum \(e.name)", kind: .enum, ctx: ctx)
                )
                for m in e.methods { out.append(makeFnSymbol(m, owner: e.name, ctx: ctx)) }
            case .actorDecl(let a):
                let sig = "\(a.isGlobal ? "global actor" : "actor") \(a.name)"
                out.append(makeTypeSymbol(name: a.name, keyword: "actor", signature: sig, kind: .class, ctx: ctx))
                for m in a.methods { out.append(makeFnSymbol(m, owner: a.name, ctx: ctx)) }
            case .protocolDecl(let p):
                out.append(
                    makeTypeSymbol(
                        name: p.name,
                        keyword: "protocol",
                        signature: "protocol \(p.name)",
                        kind: .interface,
                        ctx: ctx
                    )
                )
            case .sessionDecl(let sess):
                out.append(makeSessionSymbol(sess, ctx: ctx))
            case .extendDecl(let ext):
                for m in ext.methods { out.append(makeFnSymbol(m, owner: ext.targetTypeName, ctx: ctx)) }
            case .typeAlias(let ta):
                out.append(
                    makeTypeSymbol(
                        name: ta.name,
                        keyword: "type",
                        signature: "type \(ta.name) = \(ta.underlying)",
                        kind: .typeParameter,
                        ctx: ctx
                    )
                )
            case .macroDecl(let m):
                out.append(
                    makeTypeSymbol(
                        name: m.name,
                        keyword: "macro",
                        signature: "macro \(m.name)(\(m.params.joined(separator: ", ")))",
                        kind: .function,
                        ctx: ctx
                    )
                )
            case .comptimeBlock, .testDecl, .suiteDecl:
                break
        }
    }

    private static func makeTypeSymbol(
        name: String,
        keyword: String,
        signature: String,
        kind: SymbolKind,
        ctx: SymbolBuildContext
    ) -> AlSymbolInfo {
        let targetLines = ctx.imported[name]?.lines ?? ctx.lines
        return AlSymbolInfo(
            name: name,
            qualifiedName: name,
            kind: kind,
            range: findDeclRange(keyword: keyword, name: name, in: targetLines),
            uri: ctx.imported[name]?.uri,
            signature: signature,
            proofBadge: nil,
            documentation: ctx.docs[name]
        )
    }

    private static func makeSessionSymbol(_ sess: SessionDecl, ctx: SymbolBuildContext) -> AlSymbolInfo {
        let key = "session.\(sess.name)"
        let badge: String? =
            if let rec = ctx.receipts[key] {
                rec.status == .proven
                    ? "AemiFormal IC3 PROVEN (\(rec.smtHash))"
                    : "AemiFormal IC3 COUNTEREXAMPLE (\(rec.status))"
            } else {
                nil
            }
        return AlSymbolInfo(
            name: sess.name,
            qualifiedName: key,
            kind: .interface,
            range: findDeclRange(keyword: "session", name: sess.name, in: ctx.lines),
            signature: "session \(sess.name) (\(sess.states.count) states)",
            proofBadge: badge,
            documentation: ctx.docs[sess.name]
        )
    }

    private static func makeFnSymbol(_ fn: FunctionDecl, owner: String?, ctx: SymbolBuildContext) -> AlSymbolInfo {
        if fn.name.hasPrefix(Parser.constantPrefix), fn.params.isEmpty {
            let sourceName = String(fn.name.dropFirst(Parser.constantPrefix.count))
            let qualified = owner.map { "\($0).\(sourceName)" } ?? sourceName
            let tyStr = (fn.returnType ?? ctx.inferredConstantTypes[qualified]).map { ": \($0)" } ?? ""
            let kw = owner == nil ? "let" : "static let"
            let targetLines = ctx.imported[qualified]?.lines ?? ctx.lines
            return AlSymbolInfo(
                name: sourceName,
                qualifiedName: qualified,
                kind: .constant,
                range: findDeclRange(keyword: "let", name: sourceName, in: targetLines),
                uri: ctx.imported[qualified]?.uri,
                signature: "\(kw) \(qualified)\(tyStr)",
                proofBadge: nil,
                documentation: ctx.docs[qualified] ?? ctx.docs[sourceName],
                params: []
            )
        }
        let qualified = owner.map { "\($0).\(fn.name)" } ?? fn.name
        let isoPrefix: String
        switch fn.isolation {
            case .inherited: isoPrefix = ""
            case .nonisolated: isoPrefix = "nonisolated "
            case .concurrent: isoPrefix = "concurrent "
            case .actor(let a): isoPrefix = "isolated(\(a)) "
        }
        let asyncPrefix = fn.isAsync ? "async " : ""
        let receiverPrefix = formatReceiverPrefix(fn, owner: owner)
        let paramStrings = fn.params.compactMap(formatParamString)
        let retSuffix = fn.returnType.map { " -> \($0)" } ?? ""
        let sig =
            "\(isoPrefix)\(receiverPrefix)\(asyncPrefix)fun \(qualified)(\(paramStrings.joined(separator: ", ")))\(retSuffix)"

        var badge: String?
        if let rec = ctx.receipts[qualified] {
            switch rec.status {
                case .proven:
                    badge =
                        rec.obligationsChecked > 0
                        ? "FormalSAT PROVEN (\(rec.obligationsChecked) obligations, #\(rec.smtHash.prefix(8)))"
                        : "FormalSAT VERIFIED (\(rec.smtHash))"
                case .deferred(let reason):
                    badge = "FormalSAT DEFERRED (\(reason))"
                case .counterexampleFound(let ob):
                    badge = "FormalSAT COUNTEREXAMPLE (\(ob))"
                case .solverError(let err):
                    badge = "FormalSAT ERROR (\(err))"
            }
        }
        let targetLines = ctx.imported[qualified]?.lines ?? ctx.lines
        return AlSymbolInfo(
            name: fn.name,
            qualifiedName: qualified,
            kind: owner == nil ? .function : .method,
            range: findDeclRange(keyword: "fun", name: fn.name, in: targetLines),
            uri: ctx.imported[qualified]?.uri,
            signature: sig,
            proofBadge: badge,
            documentation: ctx.docs[qualified] ?? ctx.docs[fn.name],
            params: paramStrings
        )
    }

    private static func formatReceiverPrefix(_ fn: FunctionDecl, owner: String?) -> String {
        if owner != nil, fn.isStatic { return "static " }
        guard let first = fn.params.first, first.name == "self" else { return "" }
        switch first.mode {
            case .mut: return "mutating "
            case .move: return "consuming "
            case .borrow, .out, .comptime: return ""
        }
    }

    private static func formatParamString(_ param: ParamDecl) -> String? {
        if param.name == "self" { return nil }
        let modePrefix: String
        switch param.mode {
            case .mut: modePrefix = "inout "
            case .move: modePrefix = "consuming "
            case .out: modePrefix = "out "
            case .comptime: modePrefix = "comptime "
            case .borrow: modePrefix = ""
        }
        let sendablePrefix = param.isSendable ? "sendable " : ""
        return "\(param.name): \(modePrefix)\(sendablePrefix)\(param.type)"
    }
}
