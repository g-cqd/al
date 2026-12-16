internal import AlLex

/// Computed property parsing helpers for `struct`, `enum`, `actor`, `extend`, and `static var`.
extension Parser {
    struct ComputedPropertyMeta {
        let visibility: Visibility
        let isolation: ActorIsolation
        let structName: String
        let propName: String
        let propType: TypeExpr
    }

    mutating func parseComputedPropertyAccessors(meta: ComputedPropertyMeta) throws(ParseError) -> [FunctionDecl] {
        if isIdent("spec") || !isAccessorBlockAhead() {
            let userSpec = isIdent("spec") ? try parseSpecBlock() : nil
            let body = try parseBlock()
            return [makeComputedGetter(meta: meta, userSpec: userSpec, body: body)]
        }
        try expect(.lBrace, "'{'")
        var getter: FunctionDecl?
        var setter: FunctionDecl?
        while current.kind != .rBrace && current.kind != .eof {
            let kw = try expectIdent("'get' or 'set'")
            if kw == "get" {
                let userSpec = isIdent("spec") ? try parseSpecBlock() : nil
                let body = try parseBlock()
                getter = makeComputedGetter(meta: meta, userSpec: userSpec, body: body)
            } else if kw == "set" {
                var paramName = "newValue"
                if current.kind == .lParen {
                    advance()
                    paramName = try expectIdent("setter parameter name")
                    try expect(.rParen, "')'")
                }
                let userSpec = isIdent("spec") ? try parseSpecBlock() : nil
                let body = try parseBlock()
                setter = makeComputedSetter(meta: meta, paramName: paramName, userSpec: userSpec, body: body)
            } else {
                throw ParseError(
                    message: "expected 'get' or 'set' in computed property '\(meta.propName)', found '\(kw)'",
                    offset: current.offset
                )
            }
            consumeOptionalSemicolons()
        }
        try expect(.rBrace, "'}'")
        guard let g = getter else {
            throw ParseError(
                message: "computed property '\(meta.propName)' must define a 'get' accessor",
                offset: current.offset
            )
        }
        return setter.map { [g, $0] } ?? [g]
    }

    func isAccessorBlockAhead() -> Bool {
        guard current.kind == .lBrace else { return false }
        let next = peek(1)
        guard next.kind == .ident else { return false }
        let w = text(next)
        if w != "get" && w != "set" { return false }
        let after = peek(2)
        let afterIsSpec = after.kind == .ident && text(after) == "spec"
        return after.kind == .lBrace || afterIsSpec || (w == "set" && after.kind == .lParen)
    }

    func withPurePropertyEffects(_ spec: SpecBlock?) -> SpecBlock {
        var effects = spec?.effects ?? []
        if !effects.contains(.noAlloc) { effects.append(.noAlloc) }
        if !effects.contains(.noRecursion) { effects.append(.noRecursion) }
        return SpecBlock(
            effects: effects,
            requires: spec?.requires ?? [],
            ensures: spec?.ensures ?? [],
            invariants: spec?.invariants ?? [],
            limits: spec?.limits ?? [],
            proves: spec?.proves ?? []
        )
    }

    private func makeComputedGetter(
        meta: ComputedPropertyMeta,
        userSpec: SpecBlock?,
        body: BlockExpr
    ) -> FunctionDecl {
        FunctionDecl(
            visibility: meta.visibility,
            isolation: meta.isolation,
            target: nil,
            name: "__get_\(meta.propName)",
            genericParams: [],
            params: [
                ParamDecl(
                    externalLabel: nil,
                    name: "self",
                    mode: .borrow,
                    type: .named(name: meta.structName, args: []),
                    defaultValue: nil
                )
            ],
            returnType: meta.propType,
            spec: withPurePropertyEffects(userSpec),
            body: body
        )
    }

    private func makeComputedSetter(
        meta: ComputedPropertyMeta,
        paramName: String,
        userSpec: SpecBlock?,
        body: BlockExpr
    ) -> FunctionDecl {
        FunctionDecl(
            visibility: meta.visibility,
            isolation: meta.isolation,
            target: nil,
            name: "__set_\(meta.propName)",
            genericParams: [],
            params: [
                ParamDecl(
                    externalLabel: nil,
                    name: "self",
                    mode: .mut,
                    type: .named(name: meta.structName, args: []),
                    defaultValue: nil
                ),
                ParamDecl(
                    externalLabel: "_",
                    name: paramName,
                    mode: .borrow,
                    type: meta.propType,
                    defaultValue: nil
                )
            ],
            returnType: nil,
            spec: withPurePropertyEffects(userSpec),
            body: body
        )
    }

    func synthesizeImplicitBorrowSelfIfNeeded(
        rawName: String,
        mods: DeclModifiers,
        body: BlockExpr,
        spec: SpecBlock?,
        params: inout [ParamDecl]
    ) {
        guard currentTypeScope != nil,
            !mods.isStatic, !mods.isMutating, !mods.isConsuming,
            rawName != "init", params.first?.name != "self",
            strictFamily1 || Self.functionReferencesSelf(body: body, spec: spec)
        else { return }
        params.insert(
            ParamDecl(
                externalLabel: "_",
                name: "self",
                mode: .borrow,
                type: .named(name: "Self", args: []),
                defaultValue: nil
            ),
            at: 0
        )
    }

    static func functionReferencesSelf(body: BlockExpr, spec: SpecBlock?) -> Bool {
        if blockReferencesSelf(body) { return true }
        guard let spec else { return false }
        return spec.requires.contains(where: exprReferencesSelf)
            || spec.ensures.contains(where: exprReferencesSelf)
            || spec.invariants.contains(where: exprReferencesSelf)
            || spec.proves.contains(where: exprReferencesSelf)
    }

    private static func blockReferencesSelf(_ block: BlockExpr) -> Bool {
        block.statements.contains(where: stmtReferencesSelf)
            || (block.trailingExpr.map(exprReferencesSelf) ?? false)
    }

    private static func stmtReferencesSelf(_ stmt: Stmt) -> Bool {
        switch stmt {
            case .letBind(_, _, let v), .varBind(_, _, let v), .asyncLetBind(_, _, let v),
                .ghostBind(_, _, let v), .expr(let v):
                return exprReferencesSelf(v)
            case .assign(let target, _, let v):
                return target == "self" || exprReferencesSelf(v)
            case .memberAssign(let target, _, _, let v):
                return target == "self" || exprReferencesSelf(v)
            case .indexAssign(let target, let idx, let v):
                return target == "self" || target.hasPrefix("self.")
                    || exprReferencesSelf(idx) || exprReferencesSelf(v)
            case .returnStmt(let v):
                return v.map(exprReferencesSelf) ?? false
            case .throwStmt(let v):
                return exprReferencesSelf(v)
            case .forRange(let l):
                return exprReferencesSelf(l.start) || exprReferencesSelf(l.end) || blockReferencesSelf(l.body)
            case .forIn(let l):
                return exprReferencesSelf(l.collection) || blockReferencesSelf(l.body)
            case .forCond(let l):
                return exprReferencesSelf(l.cond) || blockReferencesSelf(l.body)
            case .deferStmt(_, _, let b):
                return blockReferencesSelf(b)
            case .breakStmt, .continueStmt:
                return false
        }
    }

    private static func exprReferencesSelf(_ expr: Expr) -> Bool {
        switch expr {
            case .ident(let n): return n == "self"
            case .unary(_, let inner), .cast(let inner, _), .awaitExpr(let inner),
                .tryExpr(let inner), .tryPropagate(let inner), .moveExpr(let inner),
                .mutExpr(let inner), .member(let inner, _), .spread(let inner):
                return exprReferencesSelf(inner)
            case .binary(_, let l, let r), .index(let l, let r), .range(let l, let r, _):
                return exprReferencesSelf(l) || exprReferencesSelf(r)
            case .call(let callee, _, let args):
                return exprReferencesSelf(callee) || args.contains { exprReferencesSelf($0.value) }
            case .slice(let base, let lo, let hi, _):
                return exprReferencesSelf(base)
                    || (lo.map(exprReferencesSelf) ?? false) || (hi.map(exprReferencesSelf) ?? false)
            case .ifExpr(let cond, let thenB, let elseB):
                return exprReferencesSelf(cond) || blockReferencesSelf(thenB)
                    || (elseB.map(blockReferencesSelf) ?? false)
            case .switchExpr(let scrut, let arms):
                return exprReferencesSelf(scrut)
                    || arms.contains {
                        ($0.guardExpr.map(exprReferencesSelf) ?? false) || blockReferencesSelf($0.body)
                    }
            case .doCatch(let body, _, let catchB):
                return blockReferencesSelf(body) || blockReferencesSelf(catchB)
            case .block(let b), .closure(_, let b):
                return blockReferencesSelf(b)
            case .arrayLit(let xs):
                return xs.contains(where: exprReferencesSelf)
            case .dictLit(let pairs):
                return pairs.contains { exprReferencesSelf($0.key) || exprReferencesSelf($0.value) }
            case .contextualInit(let args):
                return args.contains { exprReferencesSelf($0.value) }
            case .contextualMember(_, let args):
                return args?.contains { exprReferencesSelf($0.value) } ?? false
            case .intLit, .bigIntLit, .floatLit, .boolLit, .charLit, .stringLit, .genericType, .keyPath:
                return false
        }
    }
}
