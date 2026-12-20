internal import AlParse

/// Phase 4: Tier-0 built-in attached synthesis macros (`@Equatable`, `@Hashable`, `@CaseIterable`, `@OptionSet`, `@Codable`)
/// and Tier-1 procedural pure-`al` macro functions (`macro fun name(...) -> T { ... }`) evaluated inside `MacroSandboxVM`
/// with in-memory memoization (Salsa early-cutoff key on macro body + arguments).
extension Checker {
    /// Maps `@Observable` struct names to their tracked field name -> bitmask (`1 << idx`) map.
    static func collectObservableTrackedFieldBits(in decls: [Decl]) -> [String: [String: Int64]] {
        var out: [String: [String: Int64]] = [:]
        for case .structDecl(let s) in decls where s.attributes.contains(where: { $0.name == "Observable" }) {
            var bit = 0
            var map: [String: Int64] = [:]
            for f in s.fields where f.name.hasPrefix("__obs_backing_") {
                let logical = String(f.name.dropFirst("__obs_backing_".count))
                if bit < 64 {
                    map[logical] = Int64(1) << bit
                    bit += 1
                }
            }
            if !map.isEmpty { out[s.name] = map }
        }
        return out
    }

    /// Rewrites `m.inner.x = v` where `m` is an `@Observable` struct and `inner` is a tracked field
    /// into mutating `m.__obs_backing_inner.x = v` followed by bumping `m.__obs_version` and `m.__obs_dirty_mask`.
    static func rewriteObservableNestedWrites(
        in decls: [Decl],
        trackedBits: [String: [String: Int64]]
    ) -> [Decl] {
        decls.map { decl in
            switch decl {
                case .function(let fn):
                    var env: [String: String] = [:]
                    for p in fn.params {
                        if case .named(let tn, _) = p.type { env[p.name] = tn }
                    }
                    return .function(
                        fn.with(
                            genericParams: fn.genericParams,
                            params: fn.params,
                            body: rewriteObsNestedBlock(fn.body, env: env, trackedBits: trackedBits)
                        )
                    )
                default:
                    return decl
            }
        }
    }

    private static func rewriteObsNestedBlock(
        _ block: BlockExpr,
        env initialEnv: [String: String],
        trackedBits: [String: [String: Int64]]
    ) -> BlockExpr {
        var env = initialEnv
        var out: [Stmt] = []
        for stmt in block.statements {
            switch stmt {
                case .letBind(let name, let ty, let val), .varBind(let name, let ty, let val):
                    if let ty, case .named(let tn, _) = ty {
                        env[name] = tn
                    } else if case .call(.ident(let c), _, _) = val, c.first?.isUppercase == true {
                        env[name] = c
                    }
                    out.append(stmt)
                case .memberAssign(let target, let field, let op, let val) where field.contains("."):
                    let segs = field.split(separator: ".").map(String.init)
                    if let first = segs.first, let owner = env[target], let bit = trackedBits[owner]?[first] {
                        let newPath = (["__obs_backing_\(first)"] + segs.dropFirst()).joined(separator: ".")
                        out.append(.memberAssign(target: target, field: newPath, op: op, value: val))
                        out.append(
                            .memberAssign(
                                target: target,
                                field: "__obs_version",
                                op: .set,
                                value: .binary(
                                    .addWrap,
                                    .member(base: .ident(target), name: "__obs_version"),
                                    .intLit(1)
                                )
                            )
                        )
                        out.append(
                            .memberAssign(
                                target: target,
                                field: "__obs_dirty_mask",
                                op: .set,
                                value: .binary(
                                    .bitOr,
                                    .member(base: .ident(target), name: "__obs_dirty_mask"),
                                    .intLit(bit)
                                )
                            )
                        )
                    } else {
                        out.append(stmt)
                    }
                default:
                    out.append(stmt)
            }
        }
        return BlockExpr(statements: out, trailingExpr: block.trailingExpr, isUnsafe: block.isUnsafe)
    }

    private struct SynthContext {
        let structName: String
        let visibility: Visibility
        let selfTy: TypeExpr
        let boolTy: TypeExpr
        let spec: SpecBlock
    }

    /// Expands `@Equatable`, `@Hashable`, `@OptionSet`, and `@Codable` on structs.
    static func expandSynthesizedProtocolMacros(
        _ s: StructDecl,
        fields: [FieldDecl],
        methods: [FunctionDecl],
        conformances: [TypeExpr]
    ) -> ([FieldDecl], [FunctionDecl], [TypeExpr]) {
        var outFields = fields
        var outMethods = methods
        var outConfs = conformances
        let existingConfs = Set(
            conformances.compactMap { expr -> String? in
                if case .named(let n, _) = expr { return n }
                return nil
            }
        )
        let ctx = SynthContext(
            structName: s.name,
            visibility: s.visibility,
            selfTy: .named(name: s.name, args: []),
            boolTy: .named(name: "bool", args: []),
            spec: SpecBlock(
                effects: [.noAlloc, .noRecursion],
                requires: [],
                ensures: [],
                invariants: [],
                limits: [],
                proves: []
            )
        )
        func addConf(_ proto: String) {
            if !existingConfs.contains(proto)
                && !outConfs.contains(where: {
                    if case .named(let n, _) = $0 { return n == proto }
                    return false
                })
            {
                outConfs.append(.named(name: proto, args: []))
            }
        }
        let hasAttr = { (name: String) in s.attributes.contains { $0.name == name } }
        if hasAttr("Equatable") || hasAttr("Hashable") {
            addConf("Equatable")
            if !outMethods.contains(where: { $0.name == "op_eq" }) {
                outMethods.append(buildSynthesizedEq(ctx: ctx, fields: outFields))
            }
        }
        if hasAttr("Hashable") {
            addConf("Hashable")
            if !outMethods.contains(where: { $0.name == "hash" }) {
                outMethods.append(buildSynthesizedHash(ctx: ctx, fields: outFields))
            }
        }
        if hasAttr("OptionSet") {
            addConf("OptionSet")
            addConf("Equatable")
            let rawField = outFields.first?.name ?? "rawValue"
            if outFields.isEmpty {
                outFields.append(
                    FieldDecl(
                        visibility: s.visibility,
                        isMutable: false,
                        name: "rawValue",
                        type: .named(name: "u64", args: []),
                        defaultValue: nil
                    )
                )
            }
            outMethods.append(
                contentsOf: buildOptionSetMethods(ctx: ctx, rawField: rawField, existing: Set(outMethods.map(\.name)))
            )
        }
        if hasAttr("Codable") {
            addConf("Codable")
            outMethods.append(
                contentsOf: buildCodableMethods(ctx: ctx, fields: outFields, existing: Set(outMethods.map(\.name)))
            )
        }
        return (outFields, outMethods, outConfs)
    }

    /// Expands `@CaseIterable` on enums (synthesizing `static fun allCasesCount() -> usize`).
    static func expandEnumMacros(_ e: EnumDecl) -> EnumDecl {
        guard e.attributes.contains(where: { $0.name == "CaseIterable" }) else { return e }
        var methods = e.methods
        var confs = e.conformances
        if !confs.contains(where: {
            if case .named(let n, _) = $0 { return n == "CaseIterable" }
            return false
        }) {
            confs.append(.named(name: "CaseIterable", args: []))
        }
        if !methods.contains(where: { $0.name == "allCasesCount" }) {
            let spec = SpecBlock(
                effects: [.noAlloc, .noRecursion],
                requires: [],
                ensures: [],
                invariants: [],
                limits: [],
                proves: []
            )
            methods.append(
                FunctionDecl(
                    visibility: e.isPublic ? .public : .internal,
                    target: nil,
                    name: "allCasesCount",
                    genericParams: [],
                    params: [],
                    returnType: .named(name: "usize", args: []),
                    spec: spec,
                    body: BlockExpr(statements: [], trailingExpr: .intLit(Int64(e.cases.count))),
                    isStatic: true
                )
            )
        }
        return EnumDecl(
            isPublic: e.isPublic,
            isLinear: e.isLinear,
            isPacked: e.isPacked,
            name: e.name,
            genericParams: e.genericParams,
            rawType: e.rawType,
            conformances: confs,
            cases: e.cases,
            methods: methods,
            attributes: e.attributes
        )
    }

    private static func buildSynthesizedEq(ctx: SynthContext, fields: [FieldDecl]) -> FunctionDecl {
        let tracked = fields.filter { !$0.name.hasPrefix("__obs_") }
        let condExpr: Expr
        if tracked.isEmpty {
            condExpr = .boolLit(true)
        } else {
            var acc: Expr?
            for f in tracked {
                let cmp = Expr.binary(
                    .eq,
                    .member(base: .ident("self"), name: f.name),
                    .member(base: .ident("other"), name: f.name)
                )
                acc = acc.map { Expr.binary(.and, $0, cmp) } ?? cmp
            }
            condExpr = acc ?? .boolLit(true)
        }
        return FunctionDecl(
            visibility: ctx.visibility,
            target: nil,
            name: "op_eq",
            genericParams: [],
            params: [
                ParamDecl(externalLabel: nil, name: "self", mode: .borrow, type: ctx.selfTy, defaultValue: nil),
                ParamDecl(externalLabel: "_", name: "other", mode: .borrow, type: ctx.selfTy, defaultValue: nil)
            ],
            returnType: ctx.boolTy,
            spec: ctx.spec,
            body: BlockExpr(statements: [], trailingExpr: condExpr)
        )
    }

    private static func buildSynthesizedHash(ctx: SynthContext, fields: [FieldDecl]) -> FunctionDecl {
        let tracked = fields.filter { !$0.name.hasPrefix("__obs_") }
        let stmts: [Stmt] = tracked.map { f in
            .expr(
                .call(
                    callee: .member(base: .ident("hasher"), name: "combineU64"),
                    genericArgs: [],
                    args: [
                        CallArg(
                            label: nil,
                            mode: .borrow,
                            value: .cast(.member(base: .ident("self"), name: f.name), .named(name: "u64", args: []))
                        )
                    ]
                )
            )
        }
        return FunctionDecl(
            visibility: ctx.visibility,
            target: nil,
            name: "hash",
            genericParams: [],
            params: [
                ParamDecl(externalLabel: nil, name: "self", mode: .borrow, type: ctx.selfTy, defaultValue: nil),
                ParamDecl(
                    externalLabel: "into",
                    name: "hasher",
                    mode: .mut,
                    type: .named(name: "Hasher", args: []),
                    defaultValue: nil
                )
            ],
            returnType: nil,
            spec: ctx.spec,
            body: BlockExpr(statements: stmts, trailingExpr: nil)
        )
    }

    private static func buildOptionSetMethods(
        ctx: SynthContext,
        rawField: String,
        existing: Set<String>
    ) -> [FunctionDecl] {
        let selfP = ParamDecl(externalLabel: nil, name: "self", mode: .borrow, type: ctx.selfTy, defaultValue: nil)
        let otherP = ParamDecl(externalLabel: "_", name: "other", mode: .borrow, type: ctx.selfTy, defaultValue: nil)
        let selfRaw = Expr.member(base: .ident("self"), name: rawField)
        let otherRaw = Expr.member(base: .ident("other"), name: rawField)
        func wrap(_ expr: Expr) -> Expr {
            .call(
                callee: .ident(ctx.structName),
                genericArgs: [],
                args: [CallArg(label: rawField, mode: .borrow, value: expr)]
            )
        }
        var out: [FunctionDecl] = []
        if !existing.contains("op_eq") {
            out.append(
                FunctionDecl(
                    visibility: ctx.visibility,
                    target: nil,
                    name: "op_eq",
                    genericParams: [],
                    params: [selfP, otherP],
                    returnType: ctx.boolTy,
                    spec: ctx.spec,
                    body: BlockExpr(statements: [], trailingExpr: .binary(.eq, selfRaw, otherRaw))
                )
            )
        }
        if !existing.contains("contains") {
            out.append(
                FunctionDecl(
                    visibility: ctx.visibility,
                    target: nil,
                    name: "contains",
                    genericParams: [],
                    params: [selfP, otherP],
                    returnType: ctx.boolTy,
                    spec: ctx.spec,
                    body: BlockExpr(
                        statements: [],
                        trailingExpr: .binary(.eq, .binary(.bitAnd, selfRaw, otherRaw), otherRaw)
                    )
                )
            )
        }
        let bitOps: [(String, Expr)] = [
            ("union", wrap(.binary(.bitOr, selfRaw, otherRaw))),
            ("intersection", wrap(.binary(.bitAnd, selfRaw, otherRaw))),
            ("subtracting", wrap(.binary(.bitAnd, selfRaw, .unary(.bitNot, otherRaw)))),
            ("symmetricDifference", wrap(.binary(.bitXor, selfRaw, otherRaw)))
        ]
        for (name, expr) in bitOps where !existing.contains(name) {
            out.append(
                FunctionDecl(
                    visibility: ctx.visibility,
                    target: nil,
                    name: name,
                    genericParams: [],
                    params: [selfP, otherP],
                    returnType: ctx.selfTy,
                    spec: ctx.spec,
                    body: BlockExpr(statements: [], trailingExpr: expr)
                )
            )
        }
        return out
    }

    private static func buildCodableMethods(
        ctx: SynthContext,
        fields: [FieldDecl],
        existing: Set<String>
    ) -> [FunctionDecl] {
        let tracked = fields.filter { !$0.name.hasPrefix("__obs_") }
        let usizeTy = TypeExpr.named(name: "usize", args: [])
        let selfP = ParamDecl(externalLabel: nil, name: "self", mode: .borrow, type: ctx.selfTy, defaultValue: nil)
        var out: [FunctionDecl] = []
        if !existing.contains("encodedFieldCount") {
            out.append(
                FunctionDecl(
                    visibility: ctx.visibility,
                    target: nil,
                    name: "encodedFieldCount",
                    genericParams: [],
                    params: [],
                    returnType: usizeTy,
                    spec: ctx.spec,
                    body: BlockExpr(statements: [], trailingExpr: .intLit(Int64(tracked.count))),
                    isStatic: true
                )
            )
        }
        if !existing.contains("encodedByteCount") {
            out.append(
                FunctionDecl(
                    visibility: ctx.visibility,
                    target: nil,
                    name: "encodedByteCount",
                    genericParams: [],
                    params: [selfP],
                    returnType: usizeTy,
                    spec: ctx.spec,
                    body: BlockExpr(statements: [], trailingExpr: .intLit(Int64(tracked.count * 8)))
                )
            )
        }
        return out
    }
}
