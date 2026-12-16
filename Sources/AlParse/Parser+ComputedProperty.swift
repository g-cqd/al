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

    func synthesizeImplicitBorrowSelfIfNeeded(rawName: String, mods: DeclModifiers, params: inout [ParamDecl]) {
        guard currentTypeScope != nil,
            !mods.isStatic, !mods.isMutating, !mods.isConsuming,
            rawName != "init", params.first?.name != "self"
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
}
