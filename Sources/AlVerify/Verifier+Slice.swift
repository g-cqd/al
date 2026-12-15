internal import AlCheck
internal import AlParse

/// Sound, equisatisfiable cone-of-influence SMT context slicer (`VerifiedSCION`, Dec 2026).
///
/// Precomputes an integer-indexed dependency graph (`SliceIndex`) ONCE per function using zero-copy
/// UTF-8 byte scanning, turning per-obligation slicing from O(O * A * L) into O(A * L + O * |cone|).
extension Verifier {
    struct SlicedContext {
        let decls: [String]
        let assumptions: [String]
        let usesArrays: Bool
    }

    struct SliceIndex {
        let decls: [String]
        let assumptions: [String]
        let symToID: [String: Int]
        let declForSym: [String]
        let declIsArray: [Bool]
        let defIdxForSym: [Int]
        let defDepsForSym: [[Int]]
        let isDefAssumption: [Bool]
        let assumptionIsArray: [Bool]
        var coreReachable: [Bool]
        var coreKeptDefs: [Bool]
        var coreNeedsArrays: Bool

        init(decls: [String], assumptions: [String]) {
            self.decls = decls
            self.assumptions = assumptions

            var symToID: [String: Int] = [:]
            symToID.reserveCapacity(decls.count)
            var declForSym: [String] = []
            declForSym.reserveCapacity(decls.count)
            var declIsArray: [Bool] = []
            declIsArray.reserveCapacity(decls.count)

            for decl in decls {
                if let sym = Verifier.extractDeclaredSymbol(decl) {
                    if let existing = symToID[sym] {
                        declForSym[existing] = decl
                        declIsArray[existing] = decl.contains("(Array ")
                    } else {
                        symToID[sym] = declForSym.count
                        declForSym.append(decl)
                        declIsArray.append(decl.contains("(Array "))
                    }
                }
            }
            let symCount = declForSym.count
            self.symToID = symToID
            self.declForSym = declForSym
            self.declIsArray = declIsArray

            var assumptionIsArray = [Bool](repeating: false, count: assumptions.count)
            var defCounts = [Int](repeating: 0, count: symCount)
            var parsedDefs: [(idx: Int, symID: Int, deps: [Int])] = []
            parsedDefs.reserveCapacity(assumptions.count)

            for (idx, a) in assumptions.enumerated() {
                if a.contains("(Array ") { assumptionIsArray[idx] = true }
                if let (sym, depsExpr) = Verifier.extractSSADefinition(a), let symID = symToID[sym] {
                    let depIDs = Verifier.scanSymbolIDs(in: depsExpr, symToID: symToID)
                    if !depIDs.contains(symID) {
                        defCounts[symID] += 1
                        parsedDefs.append((idx, symID, depIDs))
                    }
                }
            }
            self.assumptionIsArray = assumptionIsArray

            var defIdxForSym = [Int](repeating: -1, count: symCount)
            var defDepsForSym = [[Int]](repeating: [], count: symCount)
            var isDefAssumption = [Bool](repeating: false, count: assumptions.count)
            for d in parsedDefs where defCounts[d.symID] == 1 {
                defIdxForSym[d.symID] = d.idx
                defDepsForSym[d.symID] = d.deps
                isDefAssumption[d.idx] = true
            }
            self.defIdxForSym = defIdxForSym
            self.defDepsForSym = defDepsForSym
            self.isDefAssumption = isDefAssumption

            var coreReachable = [Bool](repeating: false, count: symCount)
            var coreKeptDefs = [Bool](repeating: false, count: assumptions.count)
            var coreNeedsArrays = false
            self.coreReachable = coreReachable
            self.coreKeptDefs = coreKeptDefs
            self.coreNeedsArrays = false
            Self.expandCoreCone(
                index: self,
                reachable: &coreReachable,
                keptDefs: &coreKeptDefs,
                needsArrays: &coreNeedsArrays
            )
            self.coreReachable = coreReachable
            self.coreKeptDefs = coreKeptDefs
            self.coreNeedsArrays = coreNeedsArrays
        }

        private static func expandCoreCone(
            index: SliceIndex,
            reachable: inout [Bool],
            keptDefs: inout [Bool],
            needsArrays: inout Bool
        ) {
            var worklist: [Int] = []
            for (idx, a) in index.assumptions.enumerated() where !index.isDefAssumption[idx] {
                if index.assumptionIsArray[idx] { needsArrays = true }
                for id in Verifier.scanSymbolIDs(in: a, symToID: index.symToID) where !reachable[id] {
                    reachable[id] = true
                    worklist.append(id)
                }
            }
            var cursor = 0
            while cursor < worklist.count {
                let id = worklist[cursor]
                cursor += 1
                if index.declIsArray[id] { needsArrays = true }
                let defIdx = index.defIdxForSym[id]
                if defIdx >= 0 {
                    keptDefs[defIdx] = true
                    if index.assumptionIsArray[defIdx] { needsArrays = true }
                    for dep in index.defDepsForSym[id] where !reachable[dep] {
                        reachable[dep] = true
                        worklist.append(dep)
                    }
                }
            }
        }

        func slice(negatedFormula: String) -> SlicedContext {
            var reachable = coreReachable
            var keptDefs = coreKeptDefs
            var needsArrays = coreNeedsArrays || negatedFormula.contains("(Array ")
            var worklist: [Int] = []

            for id in Verifier.scanSymbolIDs(in: negatedFormula, symToID: symToID) where !reachable[id] {
                reachable[id] = true
                worklist.append(id)
            }

            var cursor = 0
            while cursor < worklist.count {
                let id = worklist[cursor]
                cursor += 1
                if declIsArray[id] { needsArrays = true }
                let defIdx = defIdxForSym[id]
                if defIdx >= 0 {
                    keptDefs[defIdx] = true
                    if assumptionIsArray[defIdx] { needsArrays = true }
                    for dep in defDepsForSym[id] where !reachable[dep] {
                        reachable[dep] = true
                        worklist.append(dep)
                    }
                }
            }

            var keptDecls: [String] = []
            keptDecls.reserveCapacity(declForSym.count)
            for id in 0 ..< declForSym.count where reachable[id] {
                keptDecls.append(declForSym[id])
            }

            var keptAssumptions: [String] = []
            keptAssumptions.reserveCapacity(assumptions.count)
            for idx in 0 ..< assumptions.count where !isDefAssumption[idx] || keptDefs[idx] {
                keptAssumptions.append(assumptions[idx])
            }

            return SlicedContext(decls: keptDecls, assumptions: keptAssumptions, usesArrays: needsArrays)
        }
    }

    static func sliceContext(
        decls: [String],
        assumptions: [String],
        negatedFormula: String
    ) -> SlicedContext {
        SliceIndex(decls: decls, assumptions: assumptions).slice(negatedFormula: negatedFormula)
    }

    fileprivate static func extractDeclaredSymbol(_ decl: String) -> String? {
        let prefix = "(declare-const "
        guard decl.hasPrefix(prefix) else { return nil }
        let rest = decl.dropFirst(prefix.count)
        guard let space = rest.firstIndex(of: " ") else { return nil }
        return String(rest[..<space])
    }

    private static func trimSpaces(_ s: Substring) -> String {
        var lo = s.startIndex
        var hi = s.endIndex
        while lo < hi && s[lo] == " " { lo = s.index(after: lo) }
        while hi > lo && s[s.index(before: hi)] == " " { hi = s.index(before: hi) }
        return String(s[lo ..< hi])
    }

    fileprivate static func extractSSADefinition(_ assertion: String) -> (String, String)? {
        guard assertion.hasPrefix("(assert "), assertion.hasSuffix(")") else { return nil }
        let body = trimSpaces(assertion.dropFirst(8).dropLast())
        if let eq = parseTopLevelEq(body) {
            return eq
        }
        if let (guardExpr, inner) = parseTopLevelImplies(body), let (sym, rhs) = parseTopLevelEq(inner) {
            return (sym, "\(guardExpr) \(rhs)")
        }
        return nil
    }

    private static func parseTopLevelEq(_ expr: String) -> (String, String)? {
        guard expr.hasPrefix("(= "), expr.hasSuffix(")") else { return nil }
        let inner = expr.dropFirst(3).dropLast()
        guard let space = inner.firstIndex(of: " ") else { return nil }
        let sym = String(inner[..<space])
        guard !sym.isEmpty, !sym.hasPrefix("(") else { return nil }
        let rhs = String(inner[inner.index(after: space)...])
        return (sym, rhs)
    }

    private static func parseTopLevelImplies(_ expr: String) -> (String, String)? {
        guard expr.hasPrefix("(=> "), expr.hasSuffix(")") else { return nil }
        let inner = expr.dropFirst(4).dropLast()
        var depth = 0
        var splitIdx: Substring.Index?
        for idx in inner.indices {
            let ch = inner[idx]
            if ch == "(" {
                depth += 1
            } else if ch == ")" {
                depth -= 1
            } else if ch == " " && depth == 0 {
                splitIdx = idx
                break
            }
        }
        guard let splitIdx else { return nil }
        let g = trimSpaces(inner[..<splitIdx])
        let body = trimSpaces(inner[inner.index(after: splitIdx)...])
        guard !g.isEmpty, !body.isEmpty else { return nil }
        return (g, body)
    }

    @inline(__always)
    private static func isIdentByte(_ b: UInt8) -> Bool {
        (b >= 97 && b <= 122) || (b >= 65 && b <= 90) || (b >= 48 && b <= 57) || b == 95 || b == 46
    }

    /// Fast UTF-8 byte scanner resolving identifier tokens directly to declared symbol IDs.
    fileprivate static func scanSymbolIDs(in expr: String, symToID: [String: Int]) -> [Int] {
        var out: [Int] = []
        let utf8 = expr.utf8
        var idx = utf8.startIndex
        let end = utf8.endIndex
        while idx < end {
            if isIdentByte(utf8[idx]) {
                let start = idx
                repeat {
                    idx = utf8.index(after: idx)
                } while idx < end && isIdentByte(utf8[idx])
                if let id = symToID[String(decoding: utf8[start ..< idx], as: UTF8.self)] {
                    out.append(id)
                }
            } else {
                idx = utf8.index(after: idx)
            }
        }
        return out
    }

    /// Mirrors `LLVMEmitter.isLiteralOnly`: literals, combined, chosen between, or the result of a block or switch
    /// whose results are all literal-only. Such an expression has no width of its own.
    static func isLiteralOnlyExpr(_ expr: Expr) -> Bool {
        switch expr {
            case .intLit, .bigIntLit, .charLit: return true
            case .unary(let op, let inner): return op != .not && isLiteralOnlyExpr(inner)
            case .binary(let op, let lhs, let rhs):
                switch op {
                    case .eq, .ne, .lt, .le, .gt, .ge, .and, .or, .imply, .equiv: return false
                    default: return isLiteralOnlyExpr(lhs) && isLiteralOnlyExpr(rhs)
                }
            case .ifExpr(_, let thenB, let elseB?):
                return isLiteralOnlyBlock(thenB) && isLiteralOnlyBlock(elseB)
            case .block(let b):
                return isLiteralOnlyBlock(b)
            case .switchExpr(_, let arms):
                return !arms.isEmpty && arms.allSatisfy { isLiteralOnlyBlock($0.body) }
            default: return false
        }
    }

    static func collectProtocolLaws(_ module: ModuleFile) -> [String: [(proto: String, ensures: [Expr])]] {
        var protocols: [String: ProtocolDecl] = [:]
        var conformances: [String: [String]] = [:]
        for decl in module.declarations {
            switch decl {
                case .protocolDecl(let p): protocols[p.name] = p
                case .structDecl(let s):
                    for c in s.conformances {
                        if case .named(let pn, _) = c { conformances[s.name, default: []].append(pn) }
                    }
                case .actorDecl(let a):
                    for c in a.conformances {
                        if case .named(let pn, _) = c { conformances[a.name, default: []].append(pn) }
                    }
                case .extendDecl(let ext):
                    for c in ext.conformances {
                        if case .named(let pn, _) = c { conformances[ext.targetTypeName, default: []].append(pn) }
                    }
                default: break
            }
        }
        var out: [String: [(proto: String, ensures: [Expr])]] = [:]
        func collectReqs(_ protoName: String, visited: inout Set<String>) -> [(String, FunctionDecl)] {
            guard visited.insert(protoName).inserted, let proto = protocols[protoName] else { return [] }
            var reqs = proto.requirements.map { (protoName, $0) }
            for parent in proto.inheritedProtocols {
                if case .named(let parentName, _) = parent {
                    reqs.append(contentsOf: collectReqs(parentName, visited: &visited))
                }
            }
            return reqs
        }
        for (typeName, protoNames) in conformances {
            for protoName in protoNames {
                var visited: Set<String> = []
                for (originProto, req) in collectReqs(protoName, visited: &visited) {
                    guard let ensures = req.spec?.ensures, !ensures.isEmpty else { continue }
                    out["\(typeName).\(req.name)", default: []].append((originProto, ensures))
                }
            }
        }
        return out
    }

    static func lowerIndexExpr(
        base: String,
        idx: Expr,
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String {
        let idxSMT = lowerExpr(idx, env: env, ctx: &ctx, hint: .usize)
        if let lenSym = ctx.spanLengths[base] {
            ctx.addSafety(name: "span_index_in_bounds", condition: "(bvult \(idxSMT) \(lenSym))")
        }
        let elemTy = ctx.spanElemTypes[base] ?? hint
        if let origin = ctx.spanSliceOrigins[base] {
            let rootArr = ctx.spanArray(for: origin.base, elemType: elemTy)
            return "(select \(rootArr) (bvadd \(origin.offsetSMT) \(idxSMT)))"
        }
        return "(select \(ctx.spanArray(for: base, elemType: elemTy)) \(idxSMT))"
    }

    static func lowerSliceExpr(
        base: Expr,
        start: Expr?,
        end: Expr?,
        inclusive: Bool,
        env: [String: SMTBinding],
        ctx: inout SMTContext
    ) -> String {
        let baseLen: String? = if case .ident(let bName) = base { ctx.spanLengths[bName] } else { nil }
        let loSMT = start.map { lowerExpr($0, env: env, ctx: &ctx, hint: .usize) } ?? "(_ bv0 64)"
        let rawHiSMT = end.map { lowerExpr($0, env: env, ctx: &ctx, hint: .usize) } ?? (baseLen ?? "(_ bv0 64)")
        let effHiSMT = inclusive ? "(bvadd \(rawHiSMT) (_ bv1 64))" : rawHiSMT
        ctx.addSafety(name: "span_slice_order", condition: "(bvule \(loSMT) \(effHiSMT))")
        if let baseLen { ctx.addSafety(name: "span_slice_in_bounds", condition: "(bvule \(effHiSMT) \(baseLen))") }
        return "(bvsub \(effHiSMT) \(loSMT))"
    }

    static func flattenMemberPath(_ base: Expr, tail: String) -> String? {
        switch base {
            case .ident(let root): return "\(root).\(tail)"
            case .member(let inner, let seg): return flattenMemberPath(inner, tail: "\(seg).\(tail)")
            default: return nil
        }
    }

    /// Type of a value `if`, `switch` or block: its first result that is not literal-only, else the context's.
    static func inferResultType(
        _ results: [Expr?],
        env: [String: SMTBinding],
        hint: AlType,
        functions: [String: (decl: FunctionDecl, sig: FunctionSignature)]
    ) -> AlType {
        let present = results.compactMap(\.self)
        guard let typed = present.first(where: { !isLiteralOnlyExpr($0) }) ?? present.first else { return hint }
        return inferExprType(typed, env: env, hint: hint, functions: functions)
    }

    private static func isLiteralOnlyBlock(_ b: BlockExpr) -> Bool {
        b.statements.isEmpty && (b.trailingExpr.map(isLiteralOnlyExpr) ?? false)
    }

    static func lowerIdentOrConst(_ name: String, env: [String: SMTBinding], ctx: inout SMTContext) -> String {
        if let bound = env[name] { return bound.smt }
        if let constEntry = ctx.functions["__const_\(name)"]
            ?? ctx.enclosingType.flatMap({ ctx.functions["\($0).__const_\(name)"] }),
            let valExpr = constEntry.decl.body.trailingExpr
        {
            return lowerExpr(valExpr, env: [:], ctx: &ctx, hint: constEntry.sig.returnType)
        }
        return name
    }

    static func lowerMemberOrConst(
        base: String,
        field: String,
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String {
        if let fieldBinding = env["\(base).\(field)"] { return fieldBinding.smt }
        if let tag = ctx.enumLayouts[base]?.case(field)?.tag {
            return bvConst(tag, width: 8)
        }
        if let constEntry = ctx.functions["\(base).__const_\(field)"],
            let valExpr = constEntry.decl.body.trailingExpr
        {
            return lowerExpr(valExpr, env: [:], ctx: &ctx, hint: constEntry.sig.returnType)
        }
        if field == "count", let lenSym = ctx.spanLengths[base] { return lenSym }
        if let owner = resolveStructOwner(name: base, env: env, ctx: ctx),
            let getterEntry = ctx.functions["\(owner).__get_\(field)"]
        {
            return lowerComputedGetter(base: base, owner: owner, entry: getterEntry, env: env, ctx: &ctx)
        }
        return ctx.havoc(hint, prefix: "unknown_member")
    }

    static func scanIdentifiers(in expr: String) -> [String] {
        var out: [String] = []
        let utf8 = expr.utf8
        var idx = utf8.startIndex
        let end = utf8.endIndex
        while idx < end {
            if isIdentByte(utf8[idx]) {
                let start = idx
                repeat {
                    idx = utf8.index(after: idx)
                } while idx < end && isIdentByte(utf8[idx])
                out.append(String(decoding: utf8[start ..< idx], as: UTF8.self))
            } else {
                idx = utf8.index(after: idx)
            }
        }
        return out
    }
}
