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
            let mMods = try parseDeclModifiers()
            reqs.append(try parseProtocolRequirement(mods: mMods))
            consumeOptionalSemicolons()
        }
        try expect(.rBrace, "'}'")
        return ProtocolDecl(
            isPublic: mods.isPublic,
            name: name,
            genericParams: generics,
            inheritedProtocols: inherited,
            associatedTypes: assocTypes,
            requirements: reqs
        )
    }

    private mutating func parseProtocolRequirement(mods: DeclModifiers) throws(ParseError) -> FunctionDecl {
        let rawName = try parseCallableHeaderName()
        let generics = try parseGenericParams()
        try expect(.lParen, "'('")
        var params: [ParamDecl] = []
        while current.kind != .rParen && current.kind != .eof {
            params.append(try parseParam())
            guard current.kind == .comma else { break }
            advance()
        }
        try expect(.rParen, "')'")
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
