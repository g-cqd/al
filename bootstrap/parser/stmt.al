mod al.bootstrap.parser.stmt

/// Returns `true` for simple or compound assignment operators (`=`, `+=`, `|=`, etc.).
pub fun isAssignOpcode(_ kind: u8) -> bool {
    kind == 47 || (kind >= 79 && kind <= 84)
}

/// Parses an enum case, integer, char, or `_` switch pattern.
pub fun parsePattern(_ src: Span<u8>, _ tokens: Span<u64>, mut meta: Span<u64>) {
    let k: u8 = tokenKind(currentToken(tokens, meta))
    if k == 42 {
        let _d: u64 = advanceToken(tokens, mut meta)
        let _id: bool = expectKind(tokens, mut meta, expected: 25)
        if tokenKind(currentToken(tokens, meta)) == 35 { parsePatternBindings(src, tokens, mut meta) }
        return
    }
    if k == 26 || k == 28 || isWord(src, currentToken(tokens, meta), expected: 0x5f, expectedLength: 1) {
        let _lit: u64 = advanceToken(tokens, mut meta)
        return
    }
    failHere(mut meta)
}

/// Parses `(let a, move b)` payload bindings inside a `.case(...)` pattern.
pub fun parsePatternBindings(_ src: Span<u8>, _ tokens: Span<u64>, mut meta: Span<u64>) {
    let _lp: u64 = advanceToken(tokens, mut meta)
    for tokenKind(currentToken(tokens, meta)) != 36 && tokenKind(currentToken(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        if tokenKind(currentToken(tokens, meta)) == 11
            || isWord(src, currentToken(tokens, meta), expected: 0x65766f6d, expectedLength: 4)
        {
            let _m: u64 = advanceToken(tokens, mut meta)
        }
        let _b: bool = expectKind(tokens, mut meta, expected: 25)
        if tokenKind(currentToken(tokens, meta)) == 39 { let _c: u64 = advanceToken(tokens, mut meta) }
        else { break }
    }
    let _rp: bool = expectKind(tokens, mut meta, expected: 36)
}

/// Parses `if cond { ... } [else { ... }]` expressions and statements.
pub fun parseIfExpression(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    let _kw: bool = expectKind(tokens, mut meta, expected: 14)
    let saved: u64 = meta[6]
    meta[6] = 1
    parseExpression(src, tokens, mut nodes, mut meta, minimumPrec: 1)
    meta[6] = saved
    parseBlock(src, tokens, mut nodes, mut meta)
    if tokenKind(currentToken(tokens, meta)) == 15 {
        let _el: u64 = advanceToken(tokens, mut meta)
        if tokenKind(currentToken(tokens, meta)) == 14 { parseIfExpression(src, tokens, mut nodes, mut meta) }
        else { parseBlock(src, tokens, mut nodes, mut meta) }
    }
}

/// Parses one `case pat1, pat2 [if guard] { ... }` or `default { ... }` switch arm.
pub fun parseSwitchArm(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>, saved: u64) {
    if tokenKind(currentToken(tokens, meta)) == 10 {
        let _d: u64 = advanceToken(tokens, mut meta)
        parseBlock(src, tokens, mut nodes, mut meta)
        return
    }
    let _c: bool = expectKind(tokens, mut meta, expected: 8)
    for meta[3] == 0 limit tokens.count {
        parsePattern(src, tokens, mut meta)
        if tokenKind(currentToken(tokens, meta)) == 39 { let _cm: u64 = advanceToken(tokens, mut meta) }
        else { break }
    }
    if tokenKind(currentToken(tokens, meta)) == 14 {
        let _g: u64 = advanceToken(tokens, mut meta)
        meta[6] = 1
        parseExpression(src, tokens, mut nodes, mut meta, minimumPrec: 1)
        meta[6] = saved
    }
    parseBlock(src, tokens, mut nodes, mut meta)
}

/// Parses `switch subject { case ... { ... } default { ... } }`.
pub fun parseSwitchExpression(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    let _kw: bool = expectKind(tokens, mut meta, expected: 9)
    let saved: u64 = meta[6]
    meta[6] = 1
    parseExpression(src, tokens, mut nodes, mut meta, minimumPrec: 1)
    meta[6] = saved
    let _lb: bool = expectKind(tokens, mut meta, expected: 33)
    for tokenKind(currentToken(tokens, meta)) != 34 && tokenKind(currentToken(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        parseSwitchArm(src, tokens, mut nodes, mut meta, saved: saved)
        skipSemis(tokens, mut meta)
    }
    let _rb: bool = expectKind(tokens, mut meta, expected: 34)
}

/// Parses optional `invariant <expr>` and `limit <expr>` clauses on a `for` loop.
pub fun parseLoopClauses(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    for meta[3] == 0 limit tokens.count {
        let t: u64 = currentToken(tokens, meta)
        if isWordInvariant(src, t) || isWord(src, t, expected: 0x74696d696c, expectedLength: 5) {
            let _kw: u64 = advanceToken(tokens, mut meta)
            parseExpression(src, tokens, mut nodes, mut meta, minimumPrec: 1)
        } else {
            break
        }
    }
}

/// Parses range `for i in a..b { ... }` and conditional `for cond limit n { ... }` loops.
pub fun parseForStatement(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    let _f: u64 = advanceToken(tokens, mut meta)
    let saved: u64 = meta[6]
    meta[6] = 1
    if tokenKind(currentToken(tokens, meta)) == 25 && tokenKind(peekToken(tokens, meta, offset: 1)) == 20 {
        let _b: u64 = advanceToken(tokens, mut meta)
        let _in: u64 = advanceToken(tokens, mut meta)
        parseExpression(src, tokens, mut nodes, mut meta, minimumPrec: 1)
        let rk: u8 = tokenKind(currentToken(tokens, meta))
        if rk != 76 && rk != 77 {
            meta[6] = saved
            failHere(mut meta)
            return
        }
        let _dd: u64 = advanceToken(tokens, mut meta)
    }
    parseExpression(src, tokens, mut nodes, mut meta, minimumPrec: 1)
    parseLoopClauses(src, tokens, mut nodes, mut meta)
    meta[6] = saved
    parseBlock(src, tokens, mut nodes, mut meta)
}

/// Parses a `let` or `var` local binding statement.
pub fun parseBindingStatement(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    let _kw: u64 = advanceToken(tokens, mut meta)
    let _nm: bool = expectKind(tokens, mut meta, expected: 25)
    if tokenKind(currentToken(tokens, meta)) == 41 {
        let _col: u64 = advanceToken(tokens, mut meta)
        parseType(src, tokens, mut meta)
    }
    let _eq: bool = expectKind(tokens, mut meta, expected: 47)
    parseExpression(src, tokens, mut nodes, mut meta, minimumPrec: 1)
}

/// Parses an assignment, `break`/`continue`, or expression statement.
pub fun parseOtherStatement(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    let t: u64 = currentToken(tokens, meta)
    if isWord(src, t, expected: 0x6b61657262, expectedLength: 5)
        || isWord(src, t, expected: 0x65756e69746e6f63, expectedLength: 8)
    {
        let _bc: u64 = advanceToken(tokens, mut meta)
        return
    }
    if tokenKind(t) == 25 && isAssignOpcode(tokenKind(peekToken(tokens, meta, offset: 1))) {
        let _lhs: u64 = advanceToken(tokens, mut meta)
        let _op: u64 = advanceToken(tokens, mut meta)
        parseExpression(src, tokens, mut nodes, mut meta, minimumPrec: 1)
        return
    }
    parseExpression(src, tokens, mut nodes, mut meta, minimumPrec: 1)
    if tokenKind(currentToken(tokens, meta)) == 47 {
        let _eq: u64 = advanceToken(tokens, mut meta)
        parseExpression(src, tokens, mut nodes, mut meta, minimumPrec: 1)
    }
}

/// Parses a single statement inside a `{ ... }` block.
pub fun parseStatement(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    switch tokenKind(currentToken(tokens, meta)) {
        case 11, 12 { parseBindingStatement(src, tokens, mut nodes, mut meta) }
        case 17 {
            let _r: u64 = advanceToken(tokens, mut meta)
            let nt: u64 = currentToken(tokens, meta)
            let nk: u8 = tokenKind(nt)
            if nk != 34 && nk != 40 && !tokenNewline(nt) && nk != 0 {
                parseExpression(src, tokens, mut nodes, mut meta, minimumPrec: 1)
            }
        }
        case 18 {
            let _d: u64 = advanceToken(tokens, mut meta)
            if isWord(src, currentToken(tokens, meta), expected: 0x7272655f6e6f, expectedLength: 6) {
                let _oe: u64 = advanceToken(tokens, mut meta)
            }
            parseBlock(src, tokens, mut nodes, mut meta)
        }
        case 16 { parseForStatement(src, tokens, mut nodes, mut meta) }
        default { parseOtherStatement(src, tokens, mut nodes, mut meta) }
    }
}

/// Parses a brace-delimited `{ stmt* }` block.
pub fun parseBlock(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    let _lb: bool = expectKind(tokens, mut meta, expected: 33)
    for tokenKind(currentToken(tokens, meta)) != 34 && tokenKind(currentToken(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        parseStatement(src, tokens, mut nodes, mut meta)
        skipSemis(tokens, mut meta)
    }
    let _rb: bool = expectKind(tokens, mut meta, expected: 34)
}
