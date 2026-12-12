internal import AlLex
internal import AlParse
internal import AlVerify
internal import Foundation

extension AlDocIndexer {
    struct ExtractCtx {
        let moduleName: String
        let relFile: String
        let lines: [String]
        let receipts: [String: FunctionProofReceipt]
    }

    static func extractSymbols(
        from mod: ModuleFile,
        moduleName: String,
        relFile: String,
        lines: [String],
        receipts: [String: FunctionProofReceipt]
    ) -> [RawSymbol] {
        let ctx = ExtractCtx(moduleName: moduleName, relFile: relFile, lines: lines, receipts: receipts)
        var out: [RawSymbol] = []
        for decl in mod.declarations {
            extractDecl(decl, ctx: ctx, into: &out)
        }
        return out
    }

    private static func extractDecl(_ decl: Decl, ctx: ExtractCtx, into out: inout [RawSymbol]) {
        switch decl {
            case .function(let fn) where fn.visibility != .private:
                out.append(makeFn(fn, owner: nil, ctx: ctx))
            case .structDecl(let s) where s.visibility != .private:
                let kind = s.isLinear ? "linear struct" : "struct"
                let conf = s.conformances.isEmpty ? "" : ": \(s.conformances.map { "\($0)" }.joined(separator: ", "))"
                out.append(
                    makeType(
                        name: s.name,
                        keyword: "struct",
                        kind: kind,
                        visibility: "\(s.visibility)",
                        signature: "\(s.visibility) \(kind) \(s.name)\(conf)",
                        ctx: ctx
                    )
                )
                for m in s.methods where m.visibility != .private { out.append(makeFn(m, owner: s.name, ctx: ctx)) }
            case .enumDecl(let e):
                let cases = e.cases.map(\.name).joined(separator: ", ")
                out.append(
                    makeType(
                        name: e.name,
                        keyword: "enum",
                        kind: "enum",
                        visibility: e.isPublic ? "public" : "internal",
                        signature: "enum \(e.name) { \(cases) }",
                        ctx: ctx
                    )
                )
                for m in e.methods where m.visibility != .private { out.append(makeFn(m, owner: e.name, ctx: ctx)) }
            case .protocolDecl(let p):
                out.append(
                    makeType(
                        name: p.name,
                        keyword: "protocol",
                        kind: "protocol",
                        visibility: p.isPublic ? "public" : "internal",
                        signature: "protocol \(p.name)",
                        ctx: ctx
                    )
                )
            case .actorDecl(let a):
                let kind = a.isGlobal ? "global actor" : "actor"
                out.append(
                    makeType(
                        name: a.name,
                        keyword: "actor",
                        kind: kind,
                        visibility: a.isPublic ? "public" : "internal",
                        signature: "\(kind) \(a.name)",
                        ctx: ctx
                    )
                )
                for m in a.methods where m.visibility != .private { out.append(makeFn(m, owner: a.name, ctx: ctx)) }
            case .sessionDecl(let sess):
                let badge = ctx.receipts["session.\(sess.name)"]?.status == .proven ? "IC3 PROVEN" : nil
                out.append(
                    makeType(
                        name: sess.name,
                        keyword: "session",
                        kind: "session",
                        visibility: sess.isPublic ? "public" : "internal",
                        signature: "session \(sess.name) (\(sess.states.count) states)",
                        proofStatus: badge,
                        ctx: ctx
                    )
                )
            default:
                break
        }
    }

    private static func makeType(
        name: String,
        keyword: String,
        kind: String,
        visibility: String,
        signature: String,
        proofStatus: String? = nil,
        ctx: ExtractCtx
    ) -> RawSymbol {
        let lineNo = findLine(keyword: keyword, name: name, in: ctx.lines)
        return RawSymbol(
            name: name,
            owner: nil,
            moduleName: ctx.moduleName,
            kind: kind,
            visibility: visibility,
            signature: signature,
            specSummary: nil,
            proofStatus: proofStatus,
            filePath: ctx.relFile,
            line: lineNo,
            doc: parseDocBefore(line1Based: lineNo, in: ctx.lines)
        )
    }

    private static func makeFn(_ fn: FunctionDecl, owner: String?, ctx: ExtractCtx) -> RawSymbol {
        let qualified = owner.map { "\($0).\(fn.name)" } ?? fn.name
        let lineNo = findLine(keyword: "fun", name: fn.name, in: ctx.lines)
        let params = fn.params
            .map { p -> String in
                let mode = p.mode == .mut ? "mut " : (p.mode == .move ? "move " : "")
                return p.name == "self" ? "\(mode)self" : "\(mode)\(p.name): \(p.type)"
            }
            .joined(separator: ", ")
        let throwsPart: String =
            if let tt = fn.thrownType { " throws(\(tt))" } else if fn.isThrows { " throws" } else { "" }
        let retPart = fn.returnType.map { " -> \($0)" } ?? ""
        let asyncPart = fn.isAsync ? "async " : ""
        let sig = "\(asyncPart)fun \(qualified)(\(params))\(throwsPart)\(retPart)"

        var specParts: [String] = []
        if let spec = fn.spec {
            if !spec.effects.isEmpty {
                specParts.append("effects \(spec.effects.map { "\($0)" }.joined(separator: ", "))")
            }
            if !spec.requires.isEmpty { specParts.append("\(spec.requires.count) requires") }
            if !spec.ensures.isEmpty { specParts.append("\(spec.ensures.count) ensures") }
        }
        let proof: String? =
            if let rec = ctx.receipts[qualified], rec.status == .proven {
                rec.obligationsChecked > 0 ? "FormalSAT PROVEN (\(rec.obligationsChecked))" : "FormalSAT VERIFIED"
            } else {
                nil
            }

        return RawSymbol(
            name: fn.name,
            owner: owner,
            moduleName: ctx.moduleName,
            kind: owner == nil ? "function" : "method",
            visibility: "\(fn.visibility)",
            signature: sig,
            specSummary: specParts.isEmpty ? nil : specParts.joined(separator: " · "),
            proofStatus: proof,
            filePath: ctx.relFile,
            line: lineNo,
            doc: parseDocBefore(line1Based: lineNo, in: ctx.lines)
        )
    }

    static func collectReferences(
        source: String,
        moduleName: String,
        relFile: String,
        targets: Set<String>,
        into refs: inout [String: [AlDocReference]]
    ) {
        let lexed = Lexer.lex(source)
        let bytes = Array(source.utf8)
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var lineStarts = [0]
        for (i, b) in bytes.enumerated() where b == 0x0A { lineStarts.append(i + 1) }

        func lineNumber(for offset: Int) -> Int {
            var lo = 0
            var hi = lineStarts.count - 1
            while lo < hi {
                let mid = (lo + hi + 1) / 2
                if lineStarts[mid] <= offset { lo = mid } else { hi = mid - 1 }
            }
            return lo + 1
        }

        let toks = lexed.tokens
        for i in toks.indices where toks[i].kind == .ident {
            let start = Int(toks[i].offset)
            let end = min(start + Int(toks[i].length), bytes.count)
            let word = String(decoding: bytes[start ..< end], as: UTF8.self)
            let ln = lineNumber(for: start)
            let snippet = ln - 1 < lines.count ? lines[ln - 1].trimmingCharacters(in: .whitespaces) : ""

            if i + 2 < toks.count, toks[i + 1].kind == .dot, toks[i + 2].kind == .ident {
                let mStart = Int(toks[i + 2].offset)
                let mEnd = min(mStart + Int(toks[i + 2].length), bytes.count)
                let member = String(decoding: bytes[mStart ..< mEnd], as: UTF8.self)
                let qualified = "\(word).\(member)"
                if targets.contains(qualified) {
                    refs[qualified, default: []]
                        .append(
                            AlDocReference(fromModule: moduleName, fromFile: relFile, line: ln, snippet: snippet)
                        )
                }
            }
            if targets.contains(word) {
                refs[word, default: []]
                    .append(
                        AlDocReference(fromModule: moduleName, fromFile: relFile, line: ln, snippet: snippet)
                    )
            }
        }
    }

    static func deduplicateRefs(
        _ refs: [AlDocReference],
        excludingFile: String,
        excludingLine: Int
    ) -> [AlDocReference] {
        var seen: Set<String> = []
        var out: [AlDocReference] = []
        for r in refs {
            if r.fromFile == excludingFile, r.line == excludingLine { continue }
            let key = "\(r.fromFile):\(r.line)"
            if seen.insert(key).inserted { out.append(r) }
        }
        return out.sorted { ($0.fromFile, $0.line) < ($1.fromFile, $1.line) }
    }

    private static func findLine(keyword: String, name: String, in lines: [String]) -> Int {
        let needle = "\(keyword) \(name)"
        let backtick = "\(keyword) `\(name)`"
        for (i, line) in lines.enumerated() where line.contains(needle) || line.contains(backtick) {
            return i + 1
        }
        return 1
    }

    private static func parseDocBefore(line1Based: Int, in lines: [String]) -> AlDocComment {
        var collected: [String] = []
        var cursor = line1Based - 2
        while cursor >= 0 {
            let trimmed = lines[cursor].trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("///") else {
                break
            }
            let body = String(trimmed.dropFirst(3))
            collected.append(body.hasPrefix(" ") ? String(body.dropFirst()) : body)
            cursor -= 1
        }
        return AlDocCommentParser.parse(collected.reversed().joined(separator: "\n"))
    }
}
