internal import AlLex
internal import AlParse
internal import AlVerify
internal import Foundation

extension AlDocIndexer {
    struct ExtractCtx {
        let moduleName: String
        let relFile: String
        let lines: [String]
        let strippedLines: [StrippedLine]
        let receipts: [String: FunctionProofReceipt]
        let inferredConstantTypes: [String: TypeExpr]
    }

    static func extractSymbols(
        from mod: ModuleFile,
        moduleName: String,
        relFile: String,
        lines: [String],
        receipts: [String: FunctionProofReceipt],
        inferredConstantTypes: [String: TypeExpr] = [:]
    ) -> [RawSymbol] {
        let ctx = ExtractCtx(
            moduleName: moduleName,
            relFile: relFile,
            lines: lines,
            strippedLines: precomputeStrippedLines(lines),
            receipts: receipts,
            inferredConstantTypes: inferredConstantTypes
        )
        var out: [RawSymbol] = []
        for decl in mod.declarations {
            if case .function(let fn) = decl, fn.target != nil, fn.target != .scalar {
                // Skip target-specialized duplicate bodies (`target(neon|avx2|avx512)`); document the portable `target(scalar)` signature once!
                continue
            }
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
                let range = findTypeScope(
                    keyword: "extend",
                    name: ext.targetTypeName,
                    in: ctx.lines,
                    stripped: ctx.strippedLines
                )
                var usedLines: Set<Int> = [range.lowerBound]
                for m in ext.methods where m.visibility != .private {
                    let sym = makeFn(m, owner: ext.targetTypeName, scopeLines: range, ctx: ctx, excluding: usedLines)
                    usedLines.insert(sym.line)
                    out.append(sym)
                }
            default:
                break
        }
    }

    private static func memberSummary(line: Int?, in lines: [String]) -> String? {
        guard let line else { return nil }
        let s = parseDocBefore(line1Based: line, in: lines).summary
        return s.isEmpty ? nil : s
    }

    private static func extractStruct(_ s: StructDecl, ctx: ExtractCtx, into out: inout [RawSymbol]) {
        let range = findTypeScope(keyword: "struct", name: s.name, in: ctx.lines, stripped: ctx.strippedLines)
        let kind = s.isLinear ? "linear struct" : "struct"
        let gen = formatGenerics(s.genericParams)
        let conf = s.conformances.isEmpty ? "" : ": \(s.conformances.map(\.description).joined(separator: ", "))"
        let vis = s.visibility == .public ? "pub " : ""
        var usedFieldLines: Set<Int> = [range.lowerBound]
        let fields = s.fields.filter { $0.visibility != .private }
            .map { f -> AlDocMemberDetail in
                let kw = f.isMutable ? "var" : "let"
                let line = findScopedMemberLine(
                    kind: .field(isMutable: f.isMutable),
                    name: f.name,
                    in: ctx.lines,
                    stripped: ctx.strippedLines,
                    within: range,
                    excluding: usedFieldLines
                )
                if let line { usedFieldLines.insert(line) }
                return AlDocMemberDetail(
                    kind: "field",
                    signature: "\(kw) \(f.name): \(f.type)",
                    summary: memberSummary(line: line, in: ctx.lines)
                )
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
        var usedLines: Set<Int> = [range.lowerBound]
        for m in s.methods where m.visibility != .private {
            let sym = makeFn(m, owner: s.name, scopeLines: range, ctx: ctx, excluding: usedLines)
            usedLines.insert(sym.line)
            out.append(sym)
        }
    }

    private static func extractEnum(_ e: EnumDecl, ctx: ExtractCtx, into out: inout [RawSymbol]) {
        let range = findTypeScope(keyword: "enum", name: e.name, in: ctx.lines, stripped: ctx.strippedLines)
        let gen = formatGenerics(e.genericParams)
        let raw = e.rawType.map { ": \($0)" } ?? ""
        let vis = e.isPublic ? "pub " : ""
        var usedCaseLines: Set<Int> = [range.lowerBound]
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
            let line = findScopedMemberLine(
                kind: .enumCase,
                name: c.name,
                in: ctx.lines,
                stripped: ctx.strippedLines,
                within: range,
                excluding: usedCaseLines
            )
            if let line { usedCaseLines.insert(line) }
            return AlDocMemberDetail(
                kind: "case",
                signature: "case \(c.name)\(payloadStr)",
                summary: memberSummary(line: line, in: ctx.lines)
            )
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
        var usedLines: Set<Int> = [range.lowerBound]
        for m in e.methods where m.visibility != .private {
            let sym = makeFn(m, owner: e.name, scopeLines: range, ctx: ctx, excluding: usedLines)
            usedLines.insert(sym.line)
            out.append(sym)
        }
    }

    private static func extractProtocol(_ p: ProtocolDecl, ctx: ExtractCtx, into out: inout [RawSymbol]) {
        let range = findTypeScope(keyword: "protocol", name: p.name, in: ctx.lines, stripped: ctx.strippedLines)
        let gen = formatGenerics(p.genericParams)
        let inh =
            p.inheritedProtocols.isEmpty
            ? "" : ": \(p.inheritedProtocols.map(\.description).joined(separator: ", "))"
        let vis = p.isPublic ? "pub " : ""
        var usedReqLines: Set<Int> = [range.lowerBound]
        let reqs = p.requirements.map { req -> AlDocMemberDetail in
            let line = findScopedMemberLine(
                kind: .protocolRequirement(rawName: req.name),
                name: req.name,
                in: ctx.lines,
                stripped: ctx.strippedLines,
                within: range,
                excluding: usedReqLines
            )
            if let line { usedReqLines.insert(line) }
            return AlDocMemberDetail(
                kind: "requirement",
                signature: formatFnSignature(req, owner: nil),
                summary: memberSummary(line: line, in: ctx.lines)
            )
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
        let range = findTypeScope(keyword: "actor", name: a.name, in: ctx.lines, stripped: ctx.strippedLines)
        let kind = a.isGlobal ? "global actor" : "actor"
        let vis = a.isPublic ? "pub " : ""
        var usedFieldLines: Set<Int> = [range.lowerBound]
        let fields = a.fields.filter { $0.visibility != .private }
            .map { f -> AlDocMemberDetail in
                let line = findScopedMemberLine(
                    kind: .field(isMutable: f.isMutable),
                    name: f.name,
                    in: ctx.lines,
                    stripped: ctx.strippedLines,
                    within: range,
                    excluding: usedFieldLines
                )
                if let line { usedFieldLines.insert(line) }
                return AlDocMemberDetail(
                    kind: "field",
                    signature: "\(f.isMutable ? "var" : "let") \(f.name): \(f.type)",
                    summary: memberSummary(line: line, in: ctx.lines)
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
        var usedLines: Set<Int> = [range.lowerBound]
        for m in a.methods where m.visibility != .private {
            let sym = makeFn(m, owner: a.name, scopeLines: range, ctx: ctx, excluding: usedLines)
            usedLines.insert(sym.line)
            out.append(sym)
        }
    }

    private static func extractSession(_ sess: SessionDecl, ctx: ExtractCtx, into out: inout [RawSymbol]) {
        let range = findTypeScope(keyword: "session", name: sess.name, in: ctx.lines, stripped: ctx.strippedLines)
        let badge = ctx.receipts["session.\(sess.name)"]?.status == .proven ? "IC3 PROVEN" : nil
        let vis = sess.isPublic ? "pub " : ""
        var usedTransLines: Set<Int> = [range.lowerBound]
        let transitions = sess.transitions.map { t -> AlDocMemberDetail in
            let line = findScopedMemberLine(
                kind: .sessionTransition,
                name: t.from,
                in: ctx.lines,
                stripped: ctx.strippedLines,
                within: range,
                excluding: usedTransLines
            )
            if let line { usedTransLines.insert(line) }
            return AlDocMemberDetail(
                kind: "transition",
                signature: "state \(t.from) -> \(t.targets.joined(separator: " | "))",
                summary: memberSummary(line: line, in: ctx.lines)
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
        ctx: ExtractCtx,
        excluding usedLines: Set<Int> = []
    ) -> RawSymbol {
        if fn.name.hasPrefix(Parser.constantPrefix), fn.params.isEmpty {
            return makeConstantSymbol(fn, owner: owner, scopeLines: scopeLines, ctx: ctx, excluding: usedLines)
        }
        let qualified = owner.map { "\($0).\(fn.name)" } ?? fn.name
        let lineNo = findScopedFunLine(name: fn.name, in: ctx.lines, within: scopeLines, excluding: usedLines)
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

        let isInit = isInitializerName(fn.name)
        return RawSymbol(
            name: isInit ? "init" : fn.name,
            owner: owner,
            moduleName: ctx.moduleName,
            kind: isInit ? "initializer" : (fn.isNative ? "native fun" : (owner == nil ? "function" : "method")),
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
        if owner != nil, fn.isStatic, !isInitializerName(fn.name) { prefix += "static " }
        switch fn.isolation {
            case .inherited: break
            case .nonisolated: prefix += "nonisolated "
            case .concurrent: prefix += "concurrent "
            case .actor(let a): prefix += "isolated(\(a)) "
        }
        if let first = fn.params.first, first.name == "self" {
            if first.mode == .mut { prefix += "mutating " } else if first.mode == .move { prefix += "consuming " }
        }
        if fn.isAsync { prefix += "async " }
        let params = fn.params
            .compactMap { p -> String? in
                if p.name == "self" { return nil }
                let labelPrefix = p.externalLabel.flatMap { $0 == p.name ? nil : "\($0) " } ?? ""
                let modePrefix =
                    p.mode == .mut
                    ? "inout "
                    : (p.mode == .move
                        ? "consuming " : (p.mode == .out ? "out " : (p.mode == .comptime ? "comptime " : "")))
                let marker = p.isSendable ? "sendable " : ""
                return "\(labelPrefix)\(p.name): \(modePrefix)\(marker)\(p.type)"
            }
            .joined(separator: ", ")
        let throwsPart: String =
            if let tt = fn.thrownType { " throws(\(tt))" } else if fn.isThrows { " throws" } else { "" }
        if isInitializerName(fn.name) {
            return "\(prefix)init\(formatGenerics(fn.genericParams))(\(params))\(throwsPart)"
        }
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
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
        var lineStarts = [0]
        lineStarts.reserveCapacity(lines.count)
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

        var trimmedCache: [Int: String] = [:]
        func trimmedLine(_ ln: Int) -> String {
            if let cached = trimmedCache[ln] { return cached }
            let val = ln - 1 < lines.count ? lines[ln - 1].trimmingCharacters(in: .whitespaces) : ""
            trimmedCache[ln] = val
            return val
        }

        let toks = lexed.tokens
        for i in toks.indices where toks[i].kind == .ident {
            let start = Int(toks[i].offset)
            let end = min(start + Int(toks[i].length), bytes.count)
            let word = String(decoding: bytes[start ..< end], as: UTF8.self)
            var matchedQualified: String?
            if i + 2 < toks.count, toks[i + 1].kind == .dot, toks[i + 2].kind == .ident {
                let mStart = Int(toks[i + 2].offset)
                let mEnd = min(mStart + Int(toks[i + 2].length), bytes.count)
                let member = String(decoding: bytes[mStart ..< mEnd], as: UTF8.self)
                let qualified = "\(word).\(member)"
                if targets.contains(qualified) {
                    matchedQualified = qualified
                }
            }
            let matchedWord = targets.contains(word)
            guard matchedQualified != nil || matchedWord else { continue }

            let ln = lineNumber(for: start)
            let ref = AlDocReference(fromModule: moduleName, fromFile: relFile, line: ln, snippet: trimmedLine(ln))
            if let qualified = matchedQualified {
                refs[qualified, default: []].append(ref)
            }
            if matchedWord {
                refs[word, default: []].append(ref)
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
}
