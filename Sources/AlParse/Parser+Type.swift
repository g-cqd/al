internal import AlLex

extension Parser {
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
            try rejectSemicolon()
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
            case "no_alloc": return .noAlloc
            case "no_recursion": return .noRecursion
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

    private mutating func parseOptionalSuffixes(_ base: TypeExpr) throws(ParseError) -> TypeExpr {
        var result = base
        var count = 0
        while current.kind == .question || current.kind == .questionQ {
            if current.kind == .questionQ {
                advance()
                count += 2
                result = .optional(.optional(result))
            } else {
                advance()
                count += 1
                result = .optional(result)
            }
            if count > 16 {
                throw ParseError(message: "maximum optional nesting depth (16) exceeded", offset: current.offset)
            }
        }
        return result
    }

    mutating func parseType() throws(ParseError) -> TypeExpr {
        typeDepth += 1
        if typeDepth > 128 {
            throw ParseError(message: "maximum type nesting depth (128) exceeded", offset: current.offset)
        }
        defer { typeDepth -= 1 }
        if let prefixed = try parsePrefixedType() { return prefixed }
        if current.kind == .lParen { return try parseParenTupleOrFnType() }
        if current.kind == .hash, peek().kind == .kwFun { return try parseComptimeFunType() }
        if current.kind == .intLit {
            let val = Int(text(advance()).replacing("_", with: "")) ?? 0
            return .intConstant(val)
        }

        if current.kind == .lBracket {
            advance()  // consume '['
            let first = try parseType()
            var result: TypeExpr
            if current.kind == .colon {
                advance()  // consume ':'
                let valTy = try parseType()
                try expect(.rBracket, "']'")
                result = .named(name: "Dictionary", args: [first, valTy])
            } else {
                try expect(.rBracket, "']'")
                result = .named(name: "Array", args: [first])
            }
            return try parseOptionalSuffixes(result)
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
        return try parseOptionalSuffixes(.named(name: name, args: args))
    }

    private mutating func parsePrefixedType() throws(ParseError) -> TypeExpr? {
        if isIdent("some") {
            advance()
            let proto = try parseType()
            if case .named(let protoName, let args) = proto {
                return .named(name: "__al_some_\(protoName)", args: args)
            }
            return proto
        }
        if isIdent("secret") {
            advance()
            return .secret(try parseType())
        }
        if isIdent("untrusted") {
            advance()
            return .untrusted(try parseType())
        }
        if isIdent("linear") {
            advance()
            return .linear(try parseType())
        }
        if (isIdent("isolated") && peek().kind == .lParen) || isIdent("concurrent") || isIdent("async") {
            return try parseFnType()
        }
        return nil
    }

    private mutating func parseParenTupleOrFnType() throws(ParseError) -> TypeExpr {
        let startOffset = current.offset
        try expect(.lParen, "'('")
        var elems: [TupleTypeElement] = []
        while current.kind != .rParen && current.kind != .eof {
            var label: String?
            if current.kind == .ident, peek().kind == .colon {
                label = text(advance())
                advance()
            }
            let ty = try parseType()
            elems.append(TupleTypeElement(label: label, type: ty))
            guard current.kind == .comma else { break }
            advance()
        }
        try expect(.rParen, "')'")
        // Function type `(T, U) -> R` or `(T) throws -> R`
        if isIdent("throws") || current.kind == .arrow {
            var isThrows = false
            if isIdent("throws") {
                isThrows = true
                advance()
            }
            try expect(.arrow, "'->'")
            return .fnType(
                isolation: .inherited,
                isAsync: false,
                isThrows: isThrows,
                params: elems.map(\.type),
                result: try parseType()
            )
        }
        if elems.isEmpty {
            return try parseOptionalSuffixes(.named(name: "void", args: []))
        }
        if elems.count == 1 {
            if elems[0].label != nil {
                throw ParseError(
                    message: "tuple type requires at least two elements",
                    offset: startOffset
                )
            }
            return try parseOptionalSuffixes(elems[0].type)
        }
        return try parseOptionalSuffixes(.tuple(elems))
    }

    private mutating func parseFnType() throws(ParseError) -> TypeExpr {
        var isolation: ActorIsolation = .inherited
        var isAsync = false
        var isThrows = false
        while true {
            if isIdent("isolated"), peek().kind == .lParen {
                isolation = try parseIsolatedAttr()
            } else if isIdent("concurrent") {
                isolation = .concurrent
                advance()
            } else if isIdent("async") {
                isAsync = true
                advance()
            } else if isIdent("throws") {
                isThrows = true
                advance()
            } else {
                break
            }
        }
        try expect(.lParen, "'('")
        var params: [TypeExpr] = []
        while current.kind != .rParen && current.kind != .eof {
            params.append(try parseType())
            guard current.kind == .comma else { break }
            advance()
        }
        try expect(.rParen, "')'")
        if isIdent("throws") {
            isThrows = true
            advance()
        }
        try expect(.arrow, "'->'")
        return .fnType(
            isolation: isolation,
            isAsync: isAsync,
            isThrows: isThrows,
            params: params,
            result: try parseType()
        )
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

    /// Disambiguates `foo<T>(x)` / `Array<u8>.empty()` from less-than comparisons `a<b` without
    /// relying on whitespace: scans balanced `< Type, ... >` (with balanced `(...)`/`[...]`) and
    /// requires `(`, `.`, or `{` immediately after the closing `>`.
    func looksLikeGenericArgList() -> Bool {
        var offset = 1
        var angleDepth = 1
        var parenDepth = 0
        var bracketDepth = 0
        var prevKind: TokenKind = .lt
        while offset < 64 {
            let tok = peek(offset)
            switch tok.kind {
                case .ident, .comma, .intLit, .hash, .dot:
                    offset += 1
                case .colon:
                    if parenDepth == 0 { return false }
                    offset += 1
                case .lParen:
                    parenDepth += 1
                    offset += 1
                case .rParen:
                    if parenDepth == 0 { return false }
                    parenDepth -= 1
                    offset += 1
                case .lBracket:
                    bracketDepth += 1
                    offset += 1
                case .rBracket:
                    if bracketDepth == 0 { return false }
                    bracketDepth -= 1
                    offset += 1
                case .question:
                    if !tok.adjacentPrev { return false }
                    offset += 1
                case .lt:
                    if prevKind != .ident { return false }
                    angleDepth += 1
                    offset += 1
                case .gt:
                    angleDepth -= 1
                    offset += 1
                    if angleDepth == 0 {
                        guard parenDepth == 0 && bracketDepth == 0 else { return false }
                        let next = peek(offset).kind
                        return next == .lParen || next == .dot || next == .lBrace
                    }
                default:
                    return false
            }
            prevKind = tok.kind
        }
        return false
    }
}
