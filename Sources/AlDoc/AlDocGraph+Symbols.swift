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

    static func extractModuleSummary(lines: [String], symbols: [RawSymbol]) -> String {
        var modDocLines: [String] = []
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("///") {
                let body = String(trimmed.dropFirst(3))
                modDocLines.append(body.hasPrefix(" ") ? String(body.dropFirst()) : body)
            } else if trimmed.hasPrefix("//!") {
                let body = String(trimmed.dropFirst(3))
                modDocLines.append(body.hasPrefix(" ") ? String(body.dropFirst()) : body)
            } else if trimmed.isEmpty {
                continue
            } else if trimmed.hasPrefix("mod ") || trimmed.contains(" mod ") {
                break
            } else {
                modDocLines.removeAll()
                break
            }
        }
        let parsed = AlDocCommentParser.parse(modDocLines.joined(separator: "\n")).summary
        if !parsed.isEmpty { return parsed }
        if let primary = symbols.first(where: { $0.owner == nil && !$0.isNative && !$0.doc.summary.isEmpty }) {
            return primary.doc.summary
        }
        return "Standard library module."
    }

    private static func extractDecl(_ decl: Decl, ctx: ExtractCtx, into out: inout [RawSymbol]) {
        switch decl {
            case .function(let fn) where fn.visibility != .private && (!fn.isNative || fn.visibility == .public):
                let range = 1 ... max(1, ctx.lines.count)
                out.append(makeFn(fn, owner: nil, scopeLines: range, ctx: ctx))
            case .structDecl(let s) where s.visibility != .private:
                extractStruct(s, ctx: ctx, into: &out)
            case .enumDecl(let e):
                extractEnum(e, ctx: ctx, into: &out)
            case .protocolDecl(let p):
                extractProtocol(p, ctx: ctx, into: &out)
            case .actorDecl(let a):
                extractActor(a, ctx: ctx, into: &out)
            case .sessionDecl(let sess):
                extractSession(sess, ctx: ctx, into: &out)
            case .extendDecl(let ext):
                let range = findTypeScope(keyword: "extend", name: ext.targetTypeName, in: ctx.lines)
                for m in ext.methods where m.visibility != .private {
                    out.append(makeFn(m, owner: ext.targetTypeName, scopeLines: range, ctx: ctx))
                }
            default:
                break
        }
    }

    private static func extractStruct(_ s: StructDecl, ctx: ExtractCtx, into out: inout [RawSymbol]) {
        let range = findTypeScope(keyword: "struct", name: s.name, in: ctx.lines)
        let kind = s.isLinear ? "linear struct" : "struct"
        let gen = formatGenerics(s.genericParams)
        let conf = s.conformances.isEmpty ? "" : ": \(s.conformances.map(\.description).joined(separator: ", "))"
        let vis = s.visibility == .public ? "pub " : ""
        let fields = s.fields.filter { $0.visibility != .private }
            .map { f in
                let kw = f.isMutable ? "var" : "let"
                return AlDocMemberDetail(kind: "field", signature: "\(kw) \(f.name): \(f.type)", summary: nil)
            }
        out.append(
            RawSymbol(
                name: s.name,
                owner: nil,
                moduleName: ctx.moduleName,
                kind: kind,
                visibility: "\(s.visibility)",
                isNative: false,
                signature: "\(vis)\(kind) \(s.name)\(gen)\(conf)",
                specSummary: nil,
                proofStatus: nil,
                filePath: ctx.relFile,
                line: range.lowerBound,
                doc: parseDocBefore(line1Based: range.lowerBound, in: ctx.lines),
                members: fields
            )
        )
        for m in s.methods where m.visibility != .private {
            out.append(makeFn(m, owner: s.name, scopeLines: range, ctx: ctx))
        }
    }

    private static func extractEnum(_ e: EnumDecl, ctx: ExtractCtx, into out: inout [RawSymbol]) {
        let range = findTypeScope(keyword: "enum", name: e.name, in: ctx.lines)
        let gen = formatGenerics(e.genericParams)
        let raw = e.rawType.map { ": \($0)" } ?? ""
        let vis = e.isPublic ? "pub " : ""
        let cases = e.cases.map { c -> AlDocMemberDetail in
            let payloadStr: String
            if c.payload.isEmpty {
                payloadStr = ""
            } else {
                let inner = c.payload
                    .map { pf in
                        pf.label.map { "\($0): \(pf.type)" } ?? "\(pf.type)"
                    }
                    .joined(separator: ", ")
                payloadStr = "(\(inner))"
            }
            return AlDocMemberDetail(kind: "case", signature: "case \(c.name)\(payloadStr)", summary: nil)
        }
        out.append(
            RawSymbol(
                name: e.name,
                owner: nil,
                moduleName: ctx.moduleName,
                kind: "enum",
                visibility: e.isPublic ? "public" : "internal",
                isNative: false,
                signature: "\(vis)enum \(e.name)\(gen)\(raw)",
                specSummary: nil,
                proofStatus: nil,
                filePath: ctx.relFile,
                line: range.lowerBound,
                doc: parseDocBefore(line1Based: range.lowerBound, in: ctx.lines),
                members: cases
            )
        )
        for m in e.methods where m.visibility != .private {
            out.append(makeFn(m, owner: e.name, scopeLines: range, ctx: ctx))
        }
    }

    private static func extractProtocol(_ p: ProtocolDecl, ctx: ExtractCtx, into out: inout [RawSymbol]) {
        let range = findTypeScope(keyword: "protocol", name: p.name, in: ctx.lines)
        let gen = formatGenerics(p.genericParams)
        let inh =
            p.inheritedProtocols.isEmpty
            ? "" : ": \(p.inheritedProtocols.map(\.description).joined(separator: ", "))"
        let vis = p.isPublic ? "pub " : ""
        let reqs = p.requirements.map { req -> AlDocMemberDetail in
            AlDocMemberDetail(kind: "requirement", signature: formatFnSignature(req, owner: nil), summary: nil)
        }
        out.append(
            RawSymbol(
                name: p.name,
                owner: nil,
                moduleName: ctx.moduleName,
                kind: "protocol",
                visibility: p.isPublic ? "public" : "internal",
                isNative: false,
                signature: "\(vis)protocol \(p.name)\(gen)\(inh)",
                specSummary: nil,
                proofStatus: nil,
                filePath: ctx.relFile,
                line: range.lowerBound,
                doc: parseDocBefore(line1Based: range.lowerBound, in: ctx.lines),
                members: reqs
            )
        )
    }

    private static func extractActor(_ a: ActorDecl, ctx: ExtractCtx, into out: inout [RawSymbol]) {
        let range = findTypeScope(keyword: "actor", name: a.name, in: ctx.lines)
        let kind = a.isGlobal ? "global actor" : "actor"
        let vis = a.isPublic ? "pub " : ""
        let fields = a.fields.filter { $0.visibility != .private }
            .map { f in
                AlDocMemberDetail(
                    kind: "field",
                    signature: "\(f.isMutable ? "var" : "let") \(f.name): \(f.type)",
                    summary: nil
                )
            }
        out.append(
            RawSymbol(
                name: a.name,
                owner: nil,
                moduleName: ctx.moduleName,
                kind: kind,
                visibility: a.isPublic ? "public" : "internal",
                isNative: false,
                signature: "\(vis)\(kind) \(a.name)\(formatGenerics(a.genericParams))",
                specSummary: nil,
                proofStatus: nil,
                filePath: ctx.relFile,
                line: range.lowerBound,
                doc: parseDocBefore(line1Based: range.lowerBound, in: ctx.lines),
                members: fields
            )
        )
        for m in a.methods where m.visibility != .private {
            out.append(makeFn(m, owner: a.name, scopeLines: range, ctx: ctx))
        }
    }

    private static func extractSession(_ sess: SessionDecl, ctx: ExtractCtx, into out: inout [RawSymbol]) {
        let range = findTypeScope(keyword: "session", name: sess.name, in: ctx.lines)
        let badge = ctx.receipts["session.\(sess.name)"]?.status == .proven ? "IC3 PROVEN" : nil
        let vis = sess.isPublic ? "pub " : ""
        let transitions = sess.transitions.map { t in
            AlDocMemberDetail(
                kind: "transition",
                signature: "state \(t.from) -> \(t.targets.joined(separator: " | "))",
                summary: nil
            )
        }
        out.append(
            RawSymbol(
                name: sess.name,
                owner: nil,
                moduleName: ctx.moduleName,
                kind: "session",
                visibility: sess.isPublic ? "public" : "internal",
                isNative: false,
                signature: "\(vis)session \(sess.name)",
                specSummary: "\(sess.states.count) states",
                proofStatus: badge,
                filePath: ctx.relFile,
                line: range.lowerBound,
                doc: parseDocBefore(line1Based: range.lowerBound, in: ctx.lines),
                members: transitions
            )
        )
    }

    private static func makeFn(
        _ fn: FunctionDecl,
        owner: String?,
        scopeLines: ClosedRange<Int>,
        ctx: ExtractCtx
    ) -> RawSymbol {
        let qualified = owner.map { "\($0).\(fn.name)" } ?? fn.name
        let lineNo = findScopedFunLine(name: fn.name, in: ctx.lines, within: scopeLines)
        let sig = formatFnSignature(fn, owner: nil)

        var specParts: [String] = []
        if let spec = fn.spec {
            if !spec.effects.isEmpty {
                specParts.append("effects \(spec.effects.map(\.description).joined(separator: ", "))")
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
            kind: fn.isNative ? "native fun" : (owner == nil ? "function" : "method"),
            visibility: "\(fn.visibility)",
            isNative: fn.isNative,
            signature: sig,
            specSummary: specParts.isEmpty ? nil : specParts.joined(separator: " · "),
            proofStatus: proof,
            filePath: ctx.relFile,
            line: lineNo,
            doc: parseDocBefore(line1Based: lineNo, in: ctx.lines),
            members: []
        )
    }

    private static func formatGenerics(_ params: [GenericParam]) -> String {
        guard !params.isEmpty else { return "" }
        let items = params.map { gp -> String in
            let prefix = gp.isComptime ? "#" : ""
            if let c = gp.constraint { return "\(prefix)\(gp.name): \(c)" }
            return "\(prefix)\(gp.name)"
        }
        return "<\(items.joined(separator: ", "))>"
    }

    private static func formatFnSignature(_ fn: FunctionDecl, owner: String?) -> String {
        var prefix = ""
        if fn.isNative { prefix += "native " } else if fn.visibility == .public { prefix += "pub " }
        switch fn.isolation {
            case .inherited: break
            case .nonisolated: prefix += "nonisolated "
            case .concurrent: prefix += "concurrent "
            case .actor(let a): prefix += "isolated(\(a)) "
        }
        if fn.isAsync { prefix += "async " }
        let params = fn.params
            .map { p -> String in
                let mode = p.mode == .mut ? "mut " : (p.mode == .move ? "move " : "")
                if p.name == "self" { return "\(mode)self" }
                let labelPrefix: String =
                    if let ext = p.externalLabel {
                        ext == p.name ? "" : "\(ext) "
                    } else {
                        ""
                    }
                return "\(labelPrefix)\(mode)\(p.name): \(p.type)"
            }
            .joined(separator: ", ")
        let throwsPart: String =
            if let tt = fn.thrownType { " throws(\(tt))" } else if fn.isThrows { " throws" } else { "" }
        let retPart = fn.returnType.map { " -> \($0)" } ?? ""
        let namePart = owner.map { "\($0).\(fn.name)" } ?? fn.name
        return "\(prefix)fun \(namePart)\(formatGenerics(fn.genericParams))(\(params))\(throwsPart)\(retPart)"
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

    /// Finds the exact 1-based line range `{ ... }` of a top-level type declaration using word boundaries.
    private static func findTypeScope(keyword: String, name: String, in lines: [String]) -> ClosedRange<Int> {
        let total = max(1, lines.count)
        for idx in lines.indices {
            let line = lines[idx]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("//") { continue }
            if matchesDeclHeader(line, keyword: keyword, name: name, requireParen: false) {
                let startLine = idx + 1
                var depth = 0
                var sawOpen = false
                for j in idx ..< lines.count {
                    for ch in stripLineComment(lines[j]) {
                        if ch == "{" {
                            depth += 1
                            sawOpen = true
                        } else if ch == "}" {
                            depth -= 1
                            if sawOpen, depth <= 0 {
                                return startLine ... (j + 1)
                            }
                        }
                    }
                }
                return startLine ... total
            }
        }
        return 1 ... total
    }

    /// Finds the exact 1-based line of `fun <name>(` strictly within `scopeLines`.
    private static func findScopedFunLine(name: String, in lines: [String], within scopeLines: ClosedRange<Int>) -> Int
    {
        let lo = max(0, scopeLines.lowerBound - 1)
        let hi = min(lines.count - 1, scopeLines.upperBound - 1)
        guard lo <= hi else { return scopeLines.lowerBound }
        for idx in lo ... hi {
            let trimmed = lines[idx].trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("//") { continue }
            if matchesDeclHeader(lines[idx], keyword: "fun", name: name, requireParen: true) {
                return idx + 1
            }
        }
        return scopeLines.lowerBound
    }

    private static func matchesDeclHeader(
        _ line: String,
        keyword: String,
        name: String,
        requireParen: Bool
    ) -> Bool {
        let code = stripLineComment(line)
        let targets = ["\(keyword) \(name)", "\(keyword) `\(name)`"]
        for needle in targets {
            var searchStart = code.startIndex
            while let range = code.range(of: needle, range: searchStart ..< code.endIndex) {
                let beforeOk =
                    range.lowerBound == code.startIndex
                    || !isIdentChar(code[code.index(before: range.lowerBound)])
                let afterIdx = range.upperBound
                let afterOk: Bool
                if afterIdx == code.endIndex {
                    afterOk = !requireParen
                } else {
                    let nextCh = code[afterIdx]
                    if requireParen {
                        afterOk = nextCh == "(" || nextCh == "<"
                    } else {
                        afterOk = !isIdentChar(nextCh)
                    }
                }
                if beforeOk, afterOk { return true }
                searchStart = range.upperBound
            }
        }
        return false
    }

    private static func isIdentChar(_ ch: Character) -> Bool {
        ch.isLetter || ch.isNumber || ch == "_"
    }

    private static func stripLineComment(_ line: String) -> String {
        if let r = line.range(of: "//") { return String(line[..<r.lowerBound]) }
        return line
    }

    private static func parseDocBefore(line1Based: Int, in lines: [String]) -> AlDocComment {
        var collected: [String] = []
        var cursor = line1Based - 2
        while cursor >= 0 {
            let trimmed = lines[cursor].trimmingCharacters(in: .whitespaces)
            guard isStandaloneModifierLine(trimmed) else {
                break
            }
            cursor -= 1
        }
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

    private static func isStandaloneModifierLine(_ trimmed: String) -> Bool {
        if trimmed == "nonisolated" || trimmed == "concurrent" || trimmed == "serialized" { return true }
        if trimmed.hasPrefix("target("), trimmed.hasSuffix(")") { return true }
        if trimmed.hasPrefix("isolated("), trimmed.hasSuffix(")") { return true }
        return false
    }
}
