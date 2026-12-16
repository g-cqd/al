internal import AlLex

extension Parser {
    func isBracketTypeFollowedByCallOrDot() -> Bool {
        (current.kind == .lParen && !current.newlineBefore) || current.kind == .dot
    }

    mutating func parseBracketTypeExpr() throws(ParseError) -> Expr? {
        guard current.kind == .lBracket else { return nil }
        advance()
        let first = try parseType()
        if current.kind == .colon {
            advance()
            let valTy = try parseType()
            try expect(.rBracket, "']'")
            return .genericType(name: "Dictionary", args: [first, valTy])
        }
        try expect(.rBracket, "']'")
        return .genericType(name: "Array", args: [first])
    }

    private mutating func parseArrayElem() throws(ParseError) -> Expr {
        if current.kind == .dotDot, peek().kind == .dot {
            advance()
            advance()
            return .spread(try parseExpr())
        }
        return try parseExpr()
    }

    mutating func parseBracketPrimary() throws(ParseError) -> Expr {
        if peek().kind == .rBracket {
            advance()
            advance()
            return .arrayLit([])
        }
        if peek().kind == .colon, peek(2).kind == .rBracket {
            advance()
            advance()
            advance()
            return .dictLit([])
        }
        // Swift-style typed constructor or static access: `[u8]()`, `[u8](capacity: 16)`, `[u64: u64]()`, `[u8].empty`
        let saved = cursor
        if let tyExpr = try? parseBracketTypeExpr(), isBracketTypeFollowedByCallOrDot() {
            if current.kind == .lParen {
                let args = try parseArgList()
                // `[u8](…)` is `Array<u8>(…)`: an ordinary construction, resolved like any other.
                if case .genericType(let name, let typeArgs) = tyExpr {
                    return .call(callee: .ident(name), genericArgs: typeArgs, args: args)
                }
                let method = args.isEmpty ? "empty" : "create"
                return .call(callee: .member(base: tyExpr, name: method), genericArgs: [], args: args)
            }
            return tyExpr
        }
        cursor = saved
        advance()  // consume '['
        let first = try parseArrayElem()
        if current.kind == .colon {
            advance()
            var entries = [DictEntry(key: first, value: try parseExpr())]
            while current.kind == .comma {
                advance()
                if current.kind == .rBracket { break }
                let k = try parseExpr()
                try expect(.colon, "':' in dictionary literal")
                entries.append(DictEntry(key: k, value: try parseExpr()))
            }
            try expect(.rBracket, "']'")
            return .dictLit(entries)
        }
        var elems = [first]
        while current.kind == .comma {
            advance()
            if current.kind == .rBracket { break }
            elems.append(try parseArrayElem())
        }
        try expect(.rBracket, "']'")
        return .arrayLit(elems)
    }
}
