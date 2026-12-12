internal import AlLex

extension Parser {
    /// Parses `pub protocol Instant[: Parent] { fun advance(...) -> u64 spec { ... } }`.
    mutating func parseProtocolDecl(mods: DeclModifiers) throws(ParseError) -> ProtocolDecl {
        advance()  // consume 'protocol'
        let name = try expectIdent("protocol name")
        let generics = try parseGenericParams()
        let inherited = try parseConformanceList()
        try expect(.lBrace, "'{'")
        var reqs: [FunctionDecl] = []
        while current.kind != .rBrace && current.kind != .eof {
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
            requirements: reqs
        )
    }

    private mutating func parseProtocolRequirement(mods: DeclModifiers) throws(ParseError) -> FunctionDecl {
        try expect(.kwFun, "'fun'")
        let name = try expectIdent("protocol requirement name")
        let generics = try parseGenericParams()
        try expect(.lParen, "'('")
        var params: [ParamDecl] = []
        while current.kind != .rParen && current.kind != .eof {
            params.append(try parseParam())
            guard current.kind == .comma else { break }
            advance()
        }
        try expect(.rParen, "')'")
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

    /// Parses `[isolated(main)] extend TypeName[<T>][: Proto1, Proto2] [where ...] { fun ... }`.
    mutating func parseExtendDecl(mods: DeclModifiers) throws(ParseError) -> ExtendDecl {
        advance()  // consume 'extend'
        let targetName = try expectIdent("extended type name")
        _ = try parseGenericParams()
        let conformances = try parseConformanceList()
        if isIdent("where") {
            advance()
            while current.kind != .lBrace && current.kind != .eof { advance() }
        }
        try expect(.lBrace, "'{'")
        var methods: [FunctionDecl] = []
        while current.kind != .rBrace && current.kind != .eof {
            var mMods = try parseDeclModifiers()
            if mMods.isolation == .inherited && mods.isolation != .inherited {
                mMods.isolation = mods.isolation
            }
            methods.append(try parseFunctionDecl(mods: mMods))
            consumeOptionalSemicolons()
        }
        try expect(.rBrace, "'}'")
        return ExtendDecl(
            targetTypeName: targetName,
            isolation: mods.isolation,
            conformances: conformances,
            methods: methods
        )
    }

    mutating func parseConformanceList() throws(ParseError) -> [TypeExpr] {
        guard current.kind == .colon else { return [] }
        advance()
        var list: [TypeExpr] = []
        while current.kind != .lBrace && !isIdent("where") && current.kind != .eof {
            list.append(try parseType())
            guard current.kind == .comma else { break }
            advance()
        }
        return list
    }
}
