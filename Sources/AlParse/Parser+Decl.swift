internal import AlLex

extension Parser {
    struct DeclModifiers {
        var isPublic: Bool = false
        var isExtern: Bool = false
        var target: TargetArch?
        var isLinear: Bool = false
        var isPacked: Bool = false
    }

    mutating func parseTopDecl() throws(ParseError) -> Decl {
        if current.kind == .hash, peek().kind == .lBrace {
            advance()
            return .comptimeBlock(try parseBlock())
        }
        if isIdent("test"), peek().kind == .stringLit {
            advance()
            let rawName = text(advance())
            let cleanName = String(rawName.dropFirst().dropLast())
            return .testDecl(TestDecl(name: cleanName, body: try parseBlock()))
        }

        let mods = try parseDeclModifiers()
        switch current.kind {
            case .kwFun:
                return .function(
                    try parseFunctionDecl(isPublic: mods.isPublic, isExtern: mods.isExtern, target: mods.target)
                )
            case .kwStruct:
                return .structDecl(try parseStructDecl(mods: mods))
            case .kwEnum:
                return .enumDecl(try parseEnumDecl(mods: mods))
            default:
                throw ParseError(message: "expected declaration, found '\(text(current))'", offset: current.offset)
        }
    }

    private mutating func parseDeclModifiers() throws(ParseError) -> DeclModifiers {
        var mods = DeclModifiers()
        while true {
            if isIdent("target") {
                mods.target = try parseTargetAttr()
            } else if current.kind == .kwPub {
                mods.isPublic = true
                advance()
            } else if isIdent("extern") {
                mods.isExtern = true
                advance()
            } else if isIdent("linear") {
                mods.isLinear = true
                advance()
            } else if isIdent("packed") {
                mods.isPacked = true
                advance()
            } else {
                break
            }
        }
        return mods
    }

    private mutating func parseTargetAttr() throws(ParseError) -> TargetArch {
        advance()
        try expect(.lParen, "'('")
        let name = try expectIdent("target architecture")
        guard let arch = TargetArch(rawValue: name) else {
            throw ParseError(message: "unknown target '\(name)'", offset: current.offset)
        }
        try expect(.rParen, "')'")
        return arch
    }

    mutating func parseGenericParams() throws(ParseError) -> [GenericParam] {
        guard current.kind == .lt else { return [] }
        advance()
        var params: [GenericParam] = []
        while current.kind != .gt && current.kind != .eof {
            let isCt = current.kind == .hash
            if isCt { advance() }
            let name = try expectIdent("generic parameter name")
            var constraint: TypeExpr?
            if current.kind == .colon {
                advance()
                constraint = try parseType()
            }
            params.append(GenericParam(isComptime: isCt, name: name, constraint: constraint))
            guard current.kind == .comma else { break }
            advance()
        }
        try expect(.gt, "'>'")
        return params
    }

    mutating func parseFunctionDecl(
        isPublic: Bool,
        isExtern: Bool = false,
        target: TargetArch?
    ) throws(ParseError) -> FunctionDecl {
        try expect(.kwFun, "'fun'")
        let name = try expectIdent("function name")
        let generics = try parseGenericParams()
        try expect(.lParen, "'('")
        var params: [ParamDecl] = []
        while current.kind != .rParen && current.kind != .eof {
            params.append(try parseParam())
            guard current.kind == .comma else { break }
            advance()
        }
        try expect(.rParen, "')'")

        var retType: TypeExpr?
        if current.kind == .arrow {
            advance()
            retType = try parseType()
        }
        let spec: SpecBlock? = isIdent("spec") ? try parseSpecBlock() : nil
        let body: BlockExpr = isExtern ? BlockExpr(statements: [], trailingExpr: nil) : try parseBlock()
        return FunctionDecl(
            isPublic: isPublic,
            isExtern: isExtern,
            target: target,
            name: name,
            genericParams: generics,
            params: params,
            returnType: retType,
            spec: spec,
            body: body
        )
    }

    private mutating func parseParam() throws(ParseError) -> ParamDecl {
        var mode = parseParamMode()
        if isIdent("self") {
            advance()
            return ParamDecl(
                externalLabel: "_",
                name: "self",
                mode: mode,
                type: .named(name: "Self", args: []),
                defaultValue: nil
            )
        }

        let first = try expectIdent("parameter name or label")
        let label: String?
        let name: String
        if current.kind == .ident {
            label = first
            name = text(advance())
        } else {
            label = nil
            name = first
        }

        try expect(.colon, "':'")
        let postMode = parseParamMode()
        if postMode != .borrow { mode = postMode }
        if current.kind == .hash { mode = .comptime }

        let type = try parseType()
        var defVal: Expr?
        if current.kind == .eq {
            advance()
            defVal = try parseExpr()
        }
        return ParamDecl(externalLabel: label, name: name, mode: mode, type: type, defaultValue: defVal)
    }

    private mutating func parseParamMode() -> ParamMode {
        if current.kind == .kwMut {
            advance()
            return .mut
        }
        if isIdent("move") {
            advance()
            return .move
        }
        if isIdent("out") {
            advance()
            return .out
        }
        return .borrow
    }

    private mutating func parseStructDecl(mods: DeclModifiers) throws(ParseError) -> StructDecl {
        try expect(.kwStruct, "'struct'")
        let name = try expectIdent("struct name")
        let generics = try parseGenericParams()
        try expect(.lBrace, "'{'")
        var fields: [FieldDecl] = []
        var methods: [FunctionDecl] = []

        while current.kind != .rBrace && current.kind != .eof {
            let memberPub = current.kind == .kwPub
            if memberPub { advance() }

            switch current.kind {
                case .kwLet, .kwVar:
                    fields.append(try parseFieldDecl(isPublic: memberPub))
                case .kwFun:
                    methods.append(try parseFunctionDecl(isPublic: memberPub, target: nil))
                default:
                    throw ParseError(
                        message: "struct members must start with 'let', 'var', or 'fun'; found '\(text(current))'",
                        offset: current.offset
                    )
            }
            consumeOptionalSemicolons()
        }
        try expect(.rBrace, "'}'")
        return StructDecl(
            isPublic: mods.isPublic,
            isLinear: mods.isLinear,
            isPacked: mods.isPacked,
            name: name,
            genericParams: generics,
            fields: fields,
            methods: methods
        )
    }

    private mutating func parseFieldDecl(isPublic: Bool) throws(ParseError) -> FieldDecl {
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
        return FieldDecl(isPublic: isPublic, isMutable: isMut, name: fieldName, type: fieldType, defaultValue: defVal)
    }

    private mutating func parseEnumDecl(mods: DeclModifiers) throws(ParseError) -> EnumDecl {
        try expect(.kwEnum, "'enum'")
        let name = try expectIdent("enum name")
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
                let memberPub = current.kind == .kwPub
                if memberPub { advance() }
                methods.append(try parseFunctionDecl(isPublic: memberPub, target: nil))
            }
            consumeOptionalSemicolons()
        }
        try expect(.rBrace, "'}'")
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

    mutating func parseSpecBlock() throws(ParseError) -> SpecBlock {
        advance()
        try expect(.lBrace, "'{'")
        var effects: [EffectName] = []
        var requires: [Expr] = []
        var ensures: [Expr] = []
        var invariants: [Expr] = []
        var limits: [Expr] = []
        var proves: [Expr] = []

        while current.kind != .rBrace && current.kind != .eof {
            if isIdent("effects") {
                advance()
                while current.kind != .rBrace && current.kind != .eof {
                    effects.append(try parseEffect())
                    guard current.kind == .comma else { break }
                    advance()
                }
            } else if isIdent("requires") {
                advance()
                requires.append(try parseExpr())
            } else if isIdent("ensures") {
                advance()
                ensures.append(try parseExpr())
            } else if isIdent("invariant") {
                advance()
                invariants.append(try parseExpr())
            } else if isIdent("limit") {
                advance()
                limits.append(try parseExpr())
            } else if isIdent("proves") {
                advance()
                proves.append(try parseExpr())
            } else {
                throw ParseError(message: "unexpected spec clause '\(text(current))'", offset: current.offset)
            }
            consumeOptionalSemicolons()
        }
        try expect(.rBrace, "'}'")
        return SpecBlock(
            effects: effects,
            requires: requires,
            ensures: ensures,
            invariants: invariants,
            limits: limits,
            proves: proves
        )
    }

    private mutating func parseEffect() throws(ParseError) -> EffectName {
        let name = try expectIdent("effect name")
        switch name {
            case "total": return .total
            case "constant_time": return .constantTime
            case "alloc": return .alloc
            case "div": return .div
            case "trap": return .trap
            case "async": return .async
            case "unsafe": return .unsafe
            case "throws":
                try expect(.lParen, "'('")
                let errName = try expectIdent("error type")
                try expect(.rParen, "')'")
                return .throwsError(errName)
            case "io":
                try expect(.lt, "'<'")
                let capName = try expectIdent("capability type")
                try expect(.gt, "'>'")
                return .io(capName)
            default:
                throw ParseError(message: "unknown effect '\(name)'", offset: current.offset)
        }
    }

    mutating func parseType() throws(ParseError) -> TypeExpr {
        if isIdent("secret") {
            advance()
            return .secret(try parseType())
        }
        if isIdent("linear") {
            advance()
            return .linear(try parseType())
        }
        if current.kind == .hash, peek().kind == .kwFun { return try parseComptimeFunType() }
        if current.kind == .intLit {
            let val = Int(text(advance()).replacing("_", with: "")) ?? 0
            return .intConstant(val)
        }

        var name = try expectIdent("type name")
        while current.kind == .dot {
            advance()
            name.append(".")
            name.append(try expectIdent("nested type name"))
        }
        var args: [TypeExpr] = []
        if current.kind == .lt {
            advance()
            while current.kind != .gt && current.kind != .eof {
                args.append(try parseType())
                guard current.kind == .comma else { break }
                advance()
            }
            try expect(.gt, "'>'")
        }
        var result: TypeExpr = .named(name: name, args: args)
        while current.kind == .question {
            advance()
            result = .optional(result)
        }
        return result
    }

    private mutating func parseComptimeFunType() throws(ParseError) -> TypeExpr {
        advance()
        advance()
        try expect(.lParen, "'('")
        var params: [TypeExpr] = []
        while current.kind != .rParen && current.kind != .eof {
            params.append(try parseType())
            guard current.kind == .comma else { break }
            advance()
        }
        try expect(.rParen, "')'")
        try expect(.arrow, "'->'")
        return .comptimeFun(params: params, result: try parseType())
    }
}
