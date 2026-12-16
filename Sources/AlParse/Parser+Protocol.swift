internal import AlLex

extension Parser {
    /// Parses `pub protocol Instant[: Parent] { fun advance(...) -> u64 spec { ... } }`.
    mutating func parseProtocolDecl(mods: DeclModifiers) throws(ParseError) -> ProtocolDecl {
        advance()  // consume 'protocol'
        let name = try expectIdent("protocol name")
        let prevScope = currentTypeScope
        currentTypeScope = name  // `init(...)` requirements
        defer { currentTypeScope = prevScope }
        let generics = try parseGenericParams()
        let inherited = try parseConformanceList()
        try expect(.lBrace, "'{'")
        var assocTypes: [AssociatedTypeDecl] = []
        var reqs: [FunctionDecl] = []
        var axioms: [ProtocolAxiomDecl] = []
        while current.kind != .rBrace && current.kind != .eof {
            if current.kind == .kwType || isIdent("associatedtype") || isIdent("type") {
                advance()
                let aName = try expectIdent("associated type name")
                var constraint: TypeExpr?
                if current.kind == .colon {
                    advance()
                    constraint = try parseType()
                }
                assocTypes.append(AssociatedTypeDecl(name: aName, constraint: constraint))
                consumeOptionalSemicolons()
                continue
            }
            if isIdent("axiom") {
                axioms.append(try parseProtocolAxiomDecl())
                consumeOptionalSemicolons()
                continue
            }
            let mMods = try parseDeclModifiers()
            if current.kind == .kwVar {
                reqs.append(contentsOf: try parseProtocolPropertyRequirement(mods: mMods, protoName: name))
            } else {
                reqs.append(try parseProtocolRequirement(mods: mMods))
            }
            consumeOptionalSemicolons()
        }
        try expect(.rBrace, "'}'")
        return ProtocolDecl(
            isPublic: mods.isPublic,
            name: name,
            genericParams: generics,
            inheritedProtocols: inherited,
            associatedTypes: assocTypes,
            requirements: reqs,
            axioms: axioms
        )
    }

    /// Parses `axiom name(a: Self, b: Self) [where precondition] { pred1; pred2 ... }` inside a `protocol`.
    private mutating func parseProtocolAxiomDecl() throws(ParseError) -> ProtocolAxiomDecl {
        advance()  // consume 'axiom'
        let name = try expectIdent("axiom name")
        try expect(.lParen, "'('")
        var params: [ParamDecl] = []
        while current.kind != .rParen && current.kind != .eof {
            params.append(try parseParam())
            guard current.kind == .comma else { break }
            advance()
        }
        try expect(.rParen, "')'")
        var precondition: Expr?
        if current.kind == .ident && text(current) == "where" {
            advance()
            let savedNoBlock = disallowTrailingBlock
            disallowTrailingBlock = true
            defer { disallowTrailingBlock = savedNoBlock }
            precondition = try parseExpr()
        }
        try expect(.lBrace, "'{'")
        var preds: [Expr] = []
        while current.kind != .rBrace && current.kind != .eof {
            if current.kind == .semicolon {
                advance()
                continue
            }
            preds.append(try parseExpr())
            consumeOptionalSemicolons()
        }
        try expect(.rBrace, "'}'")
        return ProtocolAxiomDecl(name: name, params: params, precondition: precondition, predicates: preds)
    }

    private mutating func parseProtocolPropertyRequirement(
        mods: DeclModifiers,
        protoName: String
    ) throws(ParseError) -> [FunctionDecl] {
        advance()  // consume 'var'
        let propName = try expectIdent("property requirement name")
        try expect(.colon, "':'")
        let propType = try parseType()
        let (hasGet, hasSet) = try parseProtocolPropertyAccessors(protoName: protoName, propName: propName)
        guard hasGet else {
            throw ParseError(
                message: "protocol property '\(protoName).\(propName)' must require at least 'get'",
                offset: current.offset
            )
        }
        return try buildProtocolPropertyReqs(
            mods: mods,
            protoName: protoName,
            propName: propName,
            propType: propType,
            hasSet: hasSet
        )
    }

    private mutating func parseProtocolPropertyAccessors(
        protoName: String,
        propName: String
    ) throws(ParseError) -> (hasGet: Bool, hasSet: Bool) {
        try expect(.lBrace, "'{'")
        var hasGet = false
        var hasSet = false
        while current.kind != .rBrace && current.kind != .eof {
            let kw = try expectIdent("'get' or 'set'")
            if kw == "get" {
                hasGet = true
            } else if kw == "set" {
                hasSet = true
            } else {
                throw ParseError(
                    message: "expected 'get' or 'set' in protocol property '\(protoName).\(propName)', found '\(kw)'",
                    offset: current.offset
                )
            }
            consumeOptionalSemicolons()
        }
        try expect(.rBrace, "'}'")
        return (hasGet, hasSet)
    }

    private func buildProtocolPropertyReqs(
        mods: DeclModifiers,
        protoName: String,
        propName: String,
        propType: TypeExpr,
        hasSet: Bool
    ) throws(ParseError) -> [FunctionDecl] {
        let selfTy: TypeExpr = .named(name: "Self", args: [])
        let emptyBody = BlockExpr(statements: [], trailingExpr: nil)
        let getParams: [ParamDecl] =
            mods.isStatic
            ? []
            : [ParamDecl(externalLabel: nil, name: "self", mode: .borrow, type: selfTy, defaultValue: nil)]
        var out: [FunctionDecl] = [
            FunctionDecl(
                isPublic: true,
                isolation: mods.isolation,
                target: mods.target,
                name: "__get_\(propName)",
                genericParams: [],
                params: getParams,
                returnType: propType,
                spec: nil,
                body: emptyBody
            )
        ]
        if hasSet {
            guard !mods.isStatic else {
                throw ParseError(
                    message: "static protocol property '\(protoName).\(propName)' cannot require 'set'",
                    offset: current.offset
                )
            }
            let setParams = [
                ParamDecl(externalLabel: nil, name: "self", mode: .mut, type: selfTy, defaultValue: nil),
                ParamDecl(externalLabel: "_", name: "newValue", mode: .borrow, type: propType, defaultValue: nil)
            ]
            out.append(
                FunctionDecl(
                    isPublic: true,
                    isolation: mods.isolation,
                    target: mods.target,
                    name: "__set_\(propName)",
                    genericParams: [],
                    params: setParams,
                    returnType: nil,
                    spec: nil,
                    body: emptyBody
                )
            )
        }
        return out
    }

    private mutating func parseProtocolRequirement(mods: DeclModifiers) throws(ParseError) -> FunctionDecl {
        let startTok = cursor
        let rawName = try parseCallableHeaderName()
        let generics = try parseGenericParams()
        try expect(.lParen, "'('")
        let (parsed, firstParam) = try parseParamList(explicitSelfAllowed: isOperatorOrSubscript(at: startTok))
        var params = parsed
        noteReceiver(
            of: rawName,
            mods,
            introducer: startTok,
            params,
            firstParam,
            (BlockExpr(statements: [], trailingExpr: nil), nil),
            isRequirement: true
        )
        try synthesizeImplicitSelfIfNeeded(rawName: rawName, mods: mods, params: &params, offset: startTok)
        // Family 1: a non-`static` requirement is an instance requirement with an implicit borrowing receiver, exactly
        // like the member `fun` that satisfies it; type-level requirements must be written `static fun`.
        if !mods.isStatic, rawName != "init", !rawName.hasPrefix("op_"), params.first?.name != "self" {
            let receiver = ParamDecl(
                externalLabel: "_",
                name: "self",
                mode: .borrow,
                type: .named(name: "Self", args: []),
                defaultValue: nil
            )
            params.insert(receiver, at: 0)
        }
        let name: String =
            if rawName == "op_subscript",
                params.first?.name == "self",
                params.first?.mode == .mut,
                params.count == 3
            {
                "op_subscript_set"
            } else {
                rawName
            }
        var isThrows = mods.isThrows
        if isIdent("throws") {
            isThrows = true
            advance()
        }
        var retType: TypeExpr?
        if current.kind == .arrow {
            advance()
            retType = try parseType()
        }
        if rawName == "init", retType == nil { retType = .named(name: "Self", args: []) }  // an initializer requirement
        let spec: SpecBlock? = isIdent("spec") ? try parseSpecBlock() : nil
        let body: BlockExpr = current.kind == .lBrace ? try parseBlock() : BlockExpr(statements: [], trailingExpr: nil)
        return FunctionDecl(
            isPublic: true,
            isNative: false,
            nativeABI: nil,
            isAsync: mods.isAsync,
            isThrows: isThrows,
            isolation: mods.isolation,
            target: mods.target,
            name: name,
            genericParams: generics,
            params: params,
            returnType: retType,
            spec: spec,
            body: body
        )
    }

    /// Parses `[isolated(main)] extend TypeName[<T>][: Proto1, Proto2] [where T: P, ...] { fun ... }`.
    mutating func parseExtendDecl(mods: DeclModifiers) throws(ParseError) -> ExtendDecl {
        advance()  // consume 'extend'
        let targetName = try expectIdent("extended type name")
        let prevScope = currentTypeScope
        currentTypeScope = targetName
        defer { currentTypeScope = prevScope }
        let generics = try parseGenericParams()
        let conformances = try parseConformanceList()
        var whereClauses: [WhereConstraint] = []
        if isIdent("where") {
            advance()
            while current.kind != .lBrace && current.kind != .eof {
                let paramName = try expectIdent("constrained type parameter")
                try expect(.colon, "':'")
                let protoName = try expectIdent("protocol constraint name")
                whereClauses.append(WhereConstraint(typeParam: paramName, protocolName: protoName))
                guard current.kind == .comma else {
                    break
                }
                advance()
            }
        }
        try expect(.lBrace, "'{'")
        var methods: [FunctionDecl] = []
        while current.kind != .rBrace && current.kind != .eof {
            var mMods = try parseDeclModifiers()
            if let constant = try parseStaticConstant(mods: mMods) {
                methods.append(constant)
                consumeOptionalSemicolons()
                continue
            }
            if let staticProp = try parseStaticComputedProperty(mods: mMods, ownerName: targetName) {
                methods.append(staticProp)
                consumeOptionalSemicolons()
                continue
            }
            if current.kind == .kwVar {
                advance()
                let propName = try expectIdent("computed property name")
                try expect(.colon, "':'")
                let propType = try parseType()
                let effIso = mMods.isolation == .inherited ? mods.isolation : mMods.isolation
                let accessors = try parseComputedPropertyAccessors(
                    meta: ComputedPropertyMeta(
                        visibility: mMods.visibility,
                        isolation: effIso,
                        structName: targetName,
                        propName: propName,
                        propType: propType
                    )
                )
                methods.append(contentsOf: accessors)
                consumeOptionalSemicolons()
                continue
            }
            if mMods.isolation == .inherited && mods.isolation != .inherited {
                mMods.isolation = mods.isolation
            }
            methods.append(try parseFunctionDecl(mods: mMods))
            consumeOptionalSemicolons()
        }
        try expect(.rBrace, "'}'")
        return ExtendDecl(
            targetTypeName: targetName,
            genericParams: generics,
            isolation: mods.isolation,
            conformances: conformances,
            whereConstraints: whereClauses,
            methods: methods
        )
    }

    /// Parses `pub session Name { state idle -> open | closed; state closed; forbid bad }`.
    mutating func parseSessionDecl(mods: DeclModifiers) throws(ParseError) -> SessionDecl {
        advance()  // consume 'session'
        let name = try expectIdent("session name")
        try expect(.lBrace, "'{'")
        var states: [String] = []
        var stateSet: Set<String> = []
        var transitions: [SessionTransition] = []
        var forbidden: [String] = []

        func recordState(_ s: String) {
            if stateSet.insert(s).inserted { states.append(s) }
        }

        while current.kind != .rBrace && current.kind != .eof {
            if isIdent("state") {
                advance()
                let from = try expectIdent("state name")
                recordState(from)
                var targets: [String] = []
                if current.kind == .arrow {
                    advance()
                    while true {
                        let dst = try expectIdent("target state name")
                        recordState(dst)
                        targets.append(dst)
                        guard current.kind == .pipe else { break }
                        advance()
                    }
                }
                transitions.append(SessionTransition(from: from, targets: targets))
            } else if isIdent("forbid") {
                advance()
                let bad = try expectIdent("forbidden state name")
                recordState(bad)
                forbidden.append(bad)
            } else {
                throw ParseError(
                    message: "expected 'state' or 'forbid' inside session, found '\(text(current))'",
                    offset: current.offset
                )
            }
            consumeOptionalSemicolons()
        }
        try expect(.rBrace, "'}'")
        return SessionDecl(
            isPublic: mods.isPublic,
            name: name,
            states: states,
            transitions: transitions,
            forbiddenStates: forbidden
        )
    }

    mutating func parseConformanceList() throws(ParseError) -> [TypeExpr] {
        guard current.kind == .colon else { return [] }
        advance()
        var list: [TypeExpr] = []
        while current.kind != .lBrace && !isIdent("where") && current.kind != .eof {
            // `unsafe Sendable`: the author's assertion that the type synchronises itself.
            if isIdent("unsafe"), isIdent("Sendable", at: 1) {
                advance()
                advance()
                list.append(.named(name: "unsafe Sendable", args: []))
            } else {
                list.append(try parseType())
            }
            guard current.kind == .comma else { break }
            advance()
        }
        return list
    }
}
