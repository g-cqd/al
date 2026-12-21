internal import AlLex

extension Parser {
    mutating func parseActorDecl(mods: DeclModifiers) throws(ParseError) -> ActorDecl {
        advance()
        let name = try expectIdent("actor name")
        let prevScope = currentTypeScope
        currentTypeScope = name
        defer { currentTypeScope = prevScope }
        let generics = try parseGenericParams()
        let conformances = try parseConformanceList()
        try expect(.lBrace, "'{'")
        var fields: [FieldDecl] = []
        var methods: [FunctionDecl] = []
        var invariants: [Expr] = []
        while current.kind != .rBrace && current.kind != .eof {
            if isInvariantBlockStart() {
                invariants.append(contentsOf: try parseInvariantBlock())
                try rejectSemicolon()
                continue
            }
            var mMods = try parseDeclModifiers()
            if let constant = try parseStaticConstant(mods: mMods) {
                methods.append(constant)
            } else if let staticProp = try parseStaticComputedProperty(mods: mMods, ownerName: name) {
                methods.append(staticProp)
            } else if current.kind == .kwFun || isCallableIntroducer() {
                if mMods.isolation == .inherited { mMods.isolation = mMods.isStatic ? .nonisolated : .actor(name) }
                methods.append(try parseFunctionDecl(mods: mMods))
            } else if current.kind == .kwLet || current.kind == .kwVar {
                let effIso = mMods.isolation == .inherited ? .actor(name) : mMods.isolation
                let member = try parseStructFieldOrProperty(
                    visibility: mMods.visibility,
                    isolation: effIso,
                    structName: name
                )
                if let field = member.field { fields.append(field) }
                methods.append(contentsOf: member.accessors)
            } else {
                throw ParseError(
                    message: "expected 'let', 'var', 'fun', or 'invariant' inside actor",
                    offset: current.offset
                )
            }
            try rejectSemicolon()
        }
        try expect(.rBrace, "'}'")
        // Every non-global actor embeds a private per-instance lock word + owner/depth state.
        if !mods.isGlobalActor {
            fields.append(contentsOf: Self.makeActorLockFields())
        }
        return ActorDecl(
            isPublic: mods.isPublic,
            isGlobal: mods.isGlobalActor,
            name: name,
            genericParams: generics,
            conformances: conformances,
            fields: fields,
            methods: methods,
            invariants: invariants
        )
    }

    mutating func parseTargetAttr() throws(ParseError) -> TargetArch {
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

    /// Maps an operator token (`==`, `!=`, `<`, `<=`, `>`, `>=`, `+`, `-`, `*`, `/`, `%`, `&`, `|`, `^`)
    /// to its canonical protocol/method name (`op_eq`, `op_lt`, `op_add`, ...).
    mutating func parseOperatorMethodName() throws(ParseError) -> String {
        switch current.kind {
            case .eqEq:
                advance()
                return "op_eq"
            case .bangEq:
                advance()
                return "op_ne"
            case .lt:
                advance()
                return "op_lt"
            case .ltEq:
                advance()
                return "op_le"
            case .gt:
                advance()
                return "op_gt"
            case .gtEq:
                advance()
                return "op_ge"
            case .plus:
                advance()
                return "op_add"
            case .minus:
                advance()
                return "op_sub"
            case .star:
                advance()
                return "op_mul"
            case .slash:
                advance()
                return "op_div"
            case .percent:
                advance()
                return "op_rem"
            case .amp:
                advance()
                return "op_bitand"
            case .pipe:
                advance()
                return "op_bitor"
            case .caret:
                advance()
                return "op_bitxor"
            case .bang:
                advance()
                return "op_not"
            case .tilde:
                advance()
                return "op_bitnot"
            case .lBracket:
                advance()
                try expect(.rBracket, "']'")
                return "op_subscript"
            default:
                throw ParseError(
                    message:
                        "expected operator symbol (==, !=, <, <=, >, >=, +, -, *, /, %, &, |, ^, !, ~, []), found '\(text(current))'",
                    offset: current.offset
                )
        }
    }
}
