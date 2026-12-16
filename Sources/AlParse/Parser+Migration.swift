internal import AlLex

/// One textual rewrite of a source file: replace `length` bytes at `offset` with `replacement`.
public struct MigrationEdit: Sendable, Equatable {
    public let offset: Int
    public let length: Int
    public let replacement: String

    public init(offset: Int, length: Int, replacement: String) {
        self.offset = offset
        self.length = length
        self.replacement = replacement
    }
}

/// What `Migration.plan` found in one file.
public struct MigrationPlan: Sendable, Equatable {
    /// Rewrites that keep the parsed program identical (parameter modes, call-site `inout` / `consume`, receivers).
    public var edits: [MigrationEdit] = []
    /// Offsets of `fun name(self, ...)` methods whose body never names `self`. After the cutover a plain `fun` always
    /// has an implicit `self`, so these become `fun name(...)` only then; until it they stay as written.
    public var deferredUnusedSelf: [Int] = []
    /// The edits that finish those deferred methods (drop the `self` parameter). Apply them only at the cutover.
    public var cutoverEdits: [MigrationEdit] = []
    /// Offsets of callable forms the tool leaves alone (operators, subscripts).
    public var unsupported: [Int] = []

    public init() {}
}

/// Records the legacy Family 1 spellings the parser meets, as exact byte-offset edits (never regexes).
struct MigrationRecorder: Sendable {
    var isEnabled = false
    var plan = MigrationPlan()
    /// `static` insertions waiting for the whole file: a method that satisfies an instance requirement is not static.
    var staticCandidates: [StaticCandidate] = []
}

/// A receiver-less member that will become `static fun` unless a protocol in the file asks for it as an instance method.
struct StaticCandidate: Sendable {
    let edit: MigrationEdit
    let owner: String
    let name: String
}

extension Parser {
    /// The modifier word of a legacy parameter written before its name (`mut x: T`, `move x: T`), or nil.
    func legacyPrefixMode(at index: Int) -> String? {
        guard index < lex.tokens.count else { return nil }
        let token = lex.tokens[index]
        guard token.kind == .kwMut || token.kind == .ident,
            lex.tokens[min(index + 1, lex.tokens.count - 1)].kind != .colon
        else { return nil }
        switch text(token) {
            case "mut", "inout": return "inout"
            case "move", "consuming": return "consuming"
            default: return nil
        }
    }

    mutating func noteEdit(offset: Int, length: Int, _ replacement: String) {
        guard migration.isEnabled else { return }
        migration.plan.edits.append(MigrationEdit(offset: offset, length: length, replacement: replacement))
    }

    /// Replaces the token at `index` (`mut` becomes `inout`, `move` becomes `consume`).
    mutating func noteRename(tokenAt index: Int, to word: String) {
        guard migration.isEnabled, index < lex.tokens.count else { return }
        let token = lex.tokens[index]
        noteEdit(offset: token.offset, length: token.length, word)
    }

    /// `mut x: T` becomes `x: inout T`: the mode word moves behind the colon (the parsed parameter is identical).
    mutating func noteParamModeMove(prefixIndex: Int, word: String, typeIndex: Int) {
        guard migration.isEnabled, prefixIndex + 1 < lex.tokens.count, typeIndex < lex.tokens.count else { return }
        let prefix = lex.tokens[prefixIndex]
        let next = lex.tokens[prefixIndex + 1]
        noteEdit(offset: prefix.offset, length: next.offset - prefix.offset, "")
        noteEdit(offset: lex.tokens[typeIndex].offset, length: 0, "\(word) ")
    }

    /// Records the receiver spelling of the callable just parsed (see `noteReceiver(_:)`).
    mutating func noteReceiver(
        of rawName: String,
        _ mods: DeclModifiers,
        introducer: Int,
        _ params: [ParamDecl],
        _ first: FirstParamTokens,
        _ parts: (body: BlockExpr, spec: SpecBlock?),
        isRequirement: Bool = false
    ) {
        guard migration.isEnabled else { return }
        noteReceiver(
            ReceiverSite(
                rawName: rawName,
                mods: mods,
                introducerIndex: introducer,
                hasExplicitSelf: params.first?.name == "self",
                selfWord: lastSelfParamWord,
                firstParamStart: first.start,
                firstParamEnd: first.end,
                firstParamNext: first.next,
                body: parts.body,
                spec: parts.spec,
                isRequirement: isRequirement
            )
        )
    }

    /// Decides the receiver spelling of one member function from what it wrote (see `MigrationPlan`).
    mutating func noteReceiver(_ site: ReceiverSite) {
        guard migration.isEnabled, currentTypeScope != nil, site.rawName != "init" else { return }
        let introducer = text(lex.tokens[site.introducerIndex])
        let start = lex.tokens[site.introducerIndex].offset
        if site.mods.isStatic || site.mods.isMutating || site.mods.isConsuming { return }
        if introducer == "operator" || introducer == "subscript" {
            if site.selfWord != nil || site.hasExplicitSelf { migration.plan.unsupported.append(start) }
            return
        }
        let namesSelf = site.isRequirement || Self.functionReferencesSelf(body: site.body, spec: site.spec)
        guard site.hasExplicitSelf else {
            // A legacy receiver-less actor method is isolated to its actor; `static` alone would make it `nonisolated`.
            let isolation = defaultedActorIsolation.map { "isolated(\($0)) " } ?? ""
            if !namesSelf, migration.isEnabled {
                let edit = MigrationEdit(offset: start, length: 0, replacement: "static \(isolation)")
                migration.staticCandidates.append(
                    StaticCandidate(edit: edit, owner: currentTypeScope ?? "", name: site.rawName)
                )
            }
            return
        }
        if site.selfWord == nil && !namesSelf {
            migration.plan.deferredUnusedSelf.append(start)
            migration.plan.cutoverEdits.append(selfParamRemoval(site))
            return
        }
        if let word = site.selfWord { noteEdit(offset: start, length: 0, word == "inout" ? "mutating " : "consuming ") }
        noteSelfParamRemoval(site)
    }

    private mutating func noteSelfParamRemoval(_ site: ReceiverSite) {
        let edit = selfParamRemoval(site)
        noteEdit(offset: edit.offset, length: edit.length, edit.replacement)
    }

    private func selfParamRemoval(_ site: ReceiverSite) -> MigrationEdit {
        let first = lex.tokens[site.firstParamStart]
        let end = site.firstParamNext ?? site.firstParamEnd
        return MigrationEdit(offset: first.offset, length: lex.tokens[end].offset - first.offset, replacement: "")
    }
}

/// Token indices of a callable's first parameter: its first token, the token after it, and the one after the comma.
struct FirstParamTokens {
    var start: Int
    var end: Int
    var next: Int?
}

/// What `parseFunctionDecl` knew about one member's receiver when its body had been parsed.
struct ReceiverSite {
    let rawName: String
    let mods: Parser.DeclModifiers
    let introducerIndex: Int
    let hasExplicitSelf: Bool
    /// `inout` for `mut self`, `consuming` for `move self`, nil for a plain `self`.
    let selfWord: String?
    let firstParamStart: Int
    let firstParamEnd: Int
    /// Index of the token that starts the second parameter (past the comma), or nil when `self` is the only one.
    let firstParamNext: Int?
    let body: BlockExpr
    let spec: SpecBlock?
    /// A protocol requirement: every non-`static` one already has an implicit `self`, so it never gains `static`.
    var isRequirement = false
}

public enum Migration {
    /// Parses `source` as Family 1 migration input and returns the edits that turn legacy spellings into the new ones.
    public static func plan(for source: String) throws(ParseError) -> MigrationPlan {
        let lexed = Lexer.lex(source)
        if let first = lexed.diagnostics.first {
            throw ParseError(message: first.message, offset: first.offset)
        }
        var parser = Parser(lex: lexed)
        parser.strictFamily1 = false
        parser.migration.isEnabled = true
        let module = try parser.parseFile()
        let instanceMembers = instanceRequirementMembers(of: module)
        for candidate in parser.migration.staticCandidates
        where !instanceMembers.contains(MemberKey(owner: candidate.owner, name: candidate.name)) {
            parser.migration.plan.edits.append(candidate.edit)
        }
        var plan = parser.migration.plan
        plan.edits.sort { ($0.offset, $0.length) < ($1.offset, $1.length) }
        plan.cutoverEdits.sort { ($0.offset, $0.length) < ($1.offset, $1.length) }
        return plan
    }

    struct MemberKey: Hashable {
        let owner: String
        let name: String
    }

    /// `(type, method)` pairs that implement a non-`static` requirement of a protocol declared in `module`
    /// (through the type's own conformances, an `extend T: P`, or a parent protocol).
    static func instanceRequirementMembers(of module: ModuleFile) -> Set<MemberKey> {
        var own: [String: Set<String>] = [:]
        var parents: [String: [String]] = [:]
        for case .protocolDecl(let p) in module.declarations {
            own[p.name] = Set(p.requirements.filter { $0.params.first?.name == "self" }.map(\.name))
            parents[p.name] = p.inheritedProtocols.compactMap(conformanceName)
        }
        func required(by name: String) -> Set<String> {
            var seen: Set<String> = []
            var stack = [name]
            var out: Set<String> = []
            while let next = stack.popLast() {
                guard seen.insert(next).inserted else { continue }
                out.formUnion(own[next] ?? [])
                stack += parents[next] ?? []
            }
            return out
        }
        var result: Set<MemberKey> = []
        func add(_ owner: String, _ conformances: [TypeExpr]) {
            for proto in conformances.compactMap(conformanceName) {
                for name in required(by: proto) { result.insert(MemberKey(owner: owner, name: name)) }
            }
        }
        for decl in module.declarations {
            switch decl {
                case .structDecl(let s): add(s.name, s.conformances)
                case .actorDecl(let a): add(a.name, a.conformances)
                case .extendDecl(let x): add(x.targetTypeName, x.conformances)
                default: break
            }
        }
        return result
    }

    private static func conformanceName(_ type: TypeExpr) -> String? {
        if case .named(let name, _) = type { return name }
        return nil
    }

    /// Applies `edits` (sorted, non-overlapping) to `source`; returns nil when two edits overlap.
    public static func apply(_ edits: [MigrationEdit], to source: String) -> String? {
        let bytes = Array(source.utf8)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count + edits.count * 8)
        var cursor = 0
        for edit in edits.sorted(by: { ($0.offset, $0.length) < ($1.offset, $1.length) }) {
            guard edit.offset >= cursor, edit.offset + edit.length <= bytes.count else { return nil }
            out.append(contentsOf: bytes[cursor ..< edit.offset])
            out.append(contentsOf: Array(edit.replacement.utf8))
            cursor = edit.offset + edit.length
        }
        out.append(contentsOf: bytes[cursor...])
        return String(decoding: out, as: UTF8.self)
    }

    /// Whether `legacy` and `migrated` parse to the same program. `static` is the one intended difference: a legacy
    /// receiver-less member is implicitly static, so `isStatic` is ignored (the parameter lists are still compared).
    public static func sameProgram(_ legacy: String, _ migrated: String) -> Bool {
        firstDifference(legacy, migrated) == nil
    }

    /// Describes the first declaration (and member) that differs after ignoring `static`, or nil when they are equal.
    public static func firstDifference(_ legacy: String, _ migrated: String, migratedIsStrict: Bool = false) -> String?
    {
        guard let a = try? Parser.parse(legacy, acceptLegacy: true) else { return "legacy source does not parse" }
        guard let b = try? Parser.parse(migrated, acceptLegacy: true) else {
            return "migrated source does not parse"
        }
        if a.name != b.name || a.imports != b.imports { return "module header" }
        let left = a.declarations.map(ignoringStatic)
        let right = b.declarations.map(ignoringStatic)
        if left.count != right.count { return "declaration count \(left.count) vs \(right.count)" }
        for (index, pair) in zip(left, right).enumerated() where pair.0 != pair.1 {
            // Decomposition temporaries are named after their source offset, which an edit legitimately moves.
            if offsetFree(String(reflecting: pair.0)) == offsetFree(String(reflecting: pair.1)) { continue }
            return "declaration #\(index): \(describe(pair.0, pair.1))"
        }
        return nil
    }

    private static func offsetFree(_ dump: String) -> String {
        let marker = Array("__al_decomp_")
        let chars = Array(dump)
        var out: [Character] = []
        var index = 0
        while index < chars.count {
            out.append(chars[index])
            index += 1
            if out.count >= marker.count, Array(out.suffix(marker.count)) == marker {
                while index < chars.count, chars[index].isNumber { index += 1 }
            }
        }
        return String(out)
    }

    private static func describe(_ a: Decl, _ b: Decl) -> String {
        func members(_ x: [FunctionDecl], _ y: [FunctionDecl]) -> String {
            guard x.count == y.count else { return "member count \(x.count) vs \(y.count)" }
            for (m, n) in zip(x, y) where m != n { return "member '\(m.name)': \(diffFields(m, n))" }
            return "non-method members"
        }
        switch (a, b) {
            case (.structDecl(let x), .structDecl(let y)): return "struct \(x.name) \(members(x.methods, y.methods))"
            case (.enumDecl(let x), .enumDecl(let y)): return "enum \(x.name) \(members(x.methods, y.methods))"
            case (.actorDecl(let x), .actorDecl(let y)): return "actor \(x.name) \(members(x.methods, y.methods))"
            case (.extendDecl(let x), .extendDecl(let y)):
                return "extend \(x.targetTypeName) \(members(x.methods, y.methods))"
            case (.function(let x), .function(let y)): return "fun \(x.name): \(diffFields(x, y))"
            case (.protocolDecl(let x), .protocolDecl(let y)):
                let fields =
                    x.requirements.count == y.requirements.count
                    ? members(x.requirements, y.requirements) : "requirement count"
                return "protocol \(x.name) \(fields)"
            default: return "other declaration at \(firstTextDifference(String(reflecting: a), String(reflecting: b)))"
        }
    }

    /// The first point where two textual dumps diverge, with a little context from each side.
    private static func firstTextDifference(_ x: String, _ y: String) -> String {
        let left = Array(x)
        let right = Array(y)
        var index = 0
        while index < left.count, index < right.count, left[index] == right[index] { index += 1 }
        let lo = max(0, index - 60)
        return
            "\(String(left[lo..<min(left.count, index + 90)])) <<>> \(String(right[lo..<min(right.count, index + 90)]))"
    }

    private static func diffFields(_ m: FunctionDecl, _ n: FunctionDecl) -> String {
        if m.params != n.params {
            return
                "params \(m.params.map(\.name)) \(m.params.map(\.mode)) vs \(n.params.map(\.name)) \(n.params.map(\.mode))"
        }
        if m.body != n.body { return "body" }
        if m.spec != n.spec { return "spec" }
        return "attributes"
    }

    private static func ignoringStatic(_ decl: Decl) -> Decl {
        func plain(_ methods: [FunctionDecl]) -> [FunctionDecl] { methods.map { $0.settingStatic(false) } }
        switch decl {
            case .structDecl(let s): return .structDecl(s.withMembers(fields: s.fields, methods: plain(s.methods)))
            case .actorDecl(let a): return .actorDecl(a.withMembers(fields: a.fields, methods: plain(a.methods)))
            case .enumDecl(let e): return .enumDecl(e.withMethods(plain(e.methods)))
            case .extendDecl(let x): return .extendDecl(x.withMethods(plain(x.methods)))
            default: return decl
        }
    }
}

extension FunctionDecl {
    /// The same function with `isStatic` replaced.
    func settingStatic(_ flag: Bool) -> FunctionDecl {
        FunctionDecl(
            visibility: visibility,
            isNative: isNative,
            nativeABI: nativeABI,
            isAsync: isAsync,
            isThrows: isThrows,
            thrownType: thrownType,
            isolation: isolation,
            target: target,
            name: name,
            genericParams: genericParams,
            params: params,
            returnType: returnType,
            spec: spec,
            body: body,
            isStatic: flag
        )
    }
}
