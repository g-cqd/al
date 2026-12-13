internal import AlLex

/// `struct` and `enum` declaration parsing helpers.
extension Parser {
    mutating func parseStructDecl(mods: DeclModifiers) throws(ParseError) -> StructDecl {
        let structNode = syntaxBuilder.beginNode(.structDecl, startToken: cursor)
        try expect(.kwStruct, "'struct'")
        let name = try expectIdent("struct name")
        let prevScope = currentTypeScope
        currentTypeScope = name
        defer { currentTypeScope = prevScope }
        let generics = try parseGenericParams()
        let conformances = try parseConformanceList()
        try expect(.lBrace, "'{'")
        var fields: [FieldDecl] = []
        var methods: [FunctionDecl] = []

        while current.kind != .rBrace && current.kind != .eof {
            var memberMods = try parseDeclModifiers()
            switch current.kind {
                case .kwLet, .kwVar:
                    fields.append(try parseFieldDecl(visibility: memberMods.visibility))
                case .kwFun:
                    if memberMods.isolation == .inherited && mods.isolation != .inherited {
                        memberMods.isolation = mods.isolation
                    }
                    methods.append(try parseFunctionDecl(mods: memberMods))
                default:
                    throw ParseError(
                        message: "struct members must start with 'let', 'var', or 'fun'; found '\(text(current))'",
                        offset: current.offset
                    )
            }
            consumeOptionalSemicolons()
        }
        try expect(.rBrace, "'}'")
        syntaxBuilder.endNode(structNode, endTokenExclusive: cursor, qualifiedName: name)
        return StructDecl(
            visibility: mods.visibility,
            isLinear: mods.isLinear,
            isPacked: mods.isPacked,
            isolation: mods.isolation,
            name: name,
            genericParams: generics,
            conformances: conformances,
            fields: fields,
            methods: methods
        )
    }

    private mutating func parseFieldDecl(visibility: Visibility) throws(ParseError) -> FieldDecl {
        let isMut = current.kind == .kwVar
        advance()
        let fieldName = try expectIdent("field name")
        try expect(.colon, "':'")
        let fieldType = try parseType()
        var defVal: Expr?
        if current.kind == .eq {
            advance()
            defVal = try parseExpr()
        }
        return FieldDecl(
            visibility: visibility,
            isMutable: isMut,
            name: fieldName,
            type: fieldType,
            defaultValue: defVal
        )
    }

    mutating func parseEnumDecl(mods: DeclModifiers) throws(ParseError) -> EnumDecl {
        let enumNode = syntaxBuilder.beginNode(.enumDecl, startToken: cursor)
        try expect(.kwEnum, "'enum'")
        let name = try expectIdent("enum name")
        let prevScope = currentTypeScope
        currentTypeScope = name
        defer { currentTypeScope = prevScope }
        let generics = try parseGenericParams()
        var rawType: TypeExpr?
        if current.kind == .colon {
            advance()
            rawType = try parseType()
        }
        try expect(.lBrace, "'{'")
        var cases: [EnumCaseDecl] = []
        var methods: [FunctionDecl] = []

        while current.kind != .rBrace && current.kind != .eof {
            if current.kind == .kwCase {
                cases.append(try parseEnumCase())
            } else {
                let memberMods = try parseDeclModifiers()
                methods.append(try parseFunctionDecl(mods: memberMods))
            }
            consumeOptionalSemicolons()
        }
        try expect(.rBrace, "'}'")
        syntaxBuilder.endNode(enumNode, endTokenExclusive: cursor, qualifiedName: name)
        return EnumDecl(
            isPublic: mods.isPublic,
            isLinear: mods.isLinear,
            isPacked: mods.isPacked,
            name: name,
            genericParams: generics,
            rawType: rawType,
            cases: cases,
            methods: methods
        )
    }

    private mutating func parseEnumCase() throws(ParseError) -> EnumCaseDecl {
        advance()  // 'case'
        let caseName = try expectIdent("case name")
        var payload: [EnumPayloadField] = []
        var rawVal: Expr?
        if current.kind == .lParen {
            advance()
            while current.kind != .rParen && current.kind != .eof {
                if current.kind == .ident, peek().kind == .colon {
                    let lbl = text(advance())
                    advance()
                    payload.append(EnumPayloadField(label: lbl, type: try parseType()))
                } else {
                    payload.append(EnumPayloadField(label: nil, type: try parseType()))
                }
                guard current.kind == .comma else { break }
                advance()
            }
            try expect(.rParen, "')'")
        } else if current.kind == .eq {
            advance()
            rawVal = try parseExpr()
        }
        return EnumCaseDecl(name: caseName, payload: payload, rawValue: rawVal)
    }
}
