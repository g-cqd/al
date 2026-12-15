mod al.bootstrap.parser.expr

/// Returns `true` if `kind` can legally continue a multiline expression.
pub fun isContToken(_ kind: u8) -> bool {
    switch kind {
        case 42, 44, 66, 68, 74, 75, 78 { true }
        default { false }
    }
}

/// Returns the Pratt binding power (`1..10`) for the operator at the cursor, or `0`.
pub fun binaryPrec(_ tokens: Span<u64>, _ meta: Span<u64>) -> u8 {
    let t0: u64 = currentToken(tokens, meta)
    let t1: u64 = peekToken(tokens, meta, offset: 1)
    let k0: u8 = tokenKind(t0)
    let k1: u8 = tokenKind(t1)
    if (k0 == 45 && k1 == 45 && tokenAdjacent(t1)) || (k0 == 46 && k1 == 46 && tokenAdjacent(t1)) { return 8 }
    switch k0 {
        case 75 { 1 }
        case 74 { 2 }
        case 68 { 3 }
        case 66 { 4 }
        case 78 { 5 }
        case 48, 49, 45, 50, 46, 51 { 6 }
        case 67, 69, 65 { 7 }
        case 52, 53, 57, 58, 60, 61 { 9 }
        case 54, 55, 56, 59, 62 { 10 }
        default { 0 }
    }
}

/// Returns `2` when an adjacent `<<` or `>>` shift spans two tokens, else `1`.
pub fun binaryTokenCount(_ tokens: Span<u64>, _ meta: Span<u64>) -> usize {
    let t0: u64 = currentToken(tokens, meta)
    let t1: u64 = peekToken(tokens, meta, offset: 1)
    let k0: u8 = tokenKind(t0)
    let k1: u8 = tokenKind(t1)
    ((k0 == 45 && k1 == 45 && tokenAdjacent(t1)) || (k0 == 46 && k1 == 46 && tokenAdjacent(t1))) ? 2 : 1
}

/// Parses a comma-separated `(label: expr, ...)` call argument list.
pub fun parseArgumentList(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    let _lp: bool = expectKind(tokens, mut meta, expected: 35)
    for tokenKind(currentToken(tokens, meta)) != 36 && tokenKind(currentToken(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        if tokenKind(currentToken(tokens, meta)) == 25 && tokenKind(peekToken(tokens, meta, offset: 1)) == 41 {
            let _lbl: u64 = advanceToken(tokens, mut meta)
            let _col: u64 = advanceToken(tokens, mut meta)
        }
        if tokenKind(currentToken(tokens, meta)) == 13
            || isWord(src, currentToken(tokens, meta), expected: 0x65766f6d, expectedLength: 4)
        {
            let _m: u64 = advanceToken(tokens, mut meta)
        }
        parseExpression(src, tokens, mut nodes, mut meta, minimumPrec: 1)
        if tokenKind(currentToken(tokens, meta)) == 39 { let _c: u64 = advanceToken(tokens, mut meta) }
        else { break }
    }
    let _rp: bool = expectKind(tokens, mut meta, expected: 36)
}

/// Parses contextual `.()` construction or `.member(...)` shorthand.
pub fun parseDotPrimary(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    let _d: u64 = advanceToken(tokens, mut meta)
    if tokenKind(currentToken(tokens, meta)) == 35 {
        parseArgumentList(src, tokens, mut nodes, mut meta)
        return
    }
    let _m: bool = expectKind(tokens, mut meta, expected: 25)
    if tokenKind(currentToken(tokens, meta)) == 35 && !tokenNewline(currentToken(tokens, meta)) {
        parseArgumentList(src, tokens, mut nodes, mut meta)
    }
}

/// Parses any primary expression (literals, identifiers, `.()`, `if`, `switch`, blocks).
pub fun parsePrimary(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    let k: u8 = tokenKind(currentToken(tokens, meta))
    switch k {
        case 23, 24, 25, 26, 27, 28, 29, 30, 31 { let _v: u64 = advanceToken(tokens, mut meta) }
        case 42 { parseDotPrimary(src, tokens, mut nodes, mut meta) }
        case 35 {
            let _lp: u64 = advanceToken(tokens, mut meta)
            parseExpression(src, tokens, mut nodes, mut meta, minimumPrec: 1)
            let _rp: bool = expectKind(tokens, mut meta, expected: 36)
        }
        case 14 { parseIfExpression(src, tokens, mut nodes, mut meta) }
        case 9  { parseSwitchExpression(src, tokens, mut nodes, mut meta) }
        case 33 {
            if meta[6] != 0 {
                failHere(mut meta)
                return
            }
            parseBlock(src, tokens, mut nodes, mut meta)
        }
        default { failHere(mut meta) }
    }
}

/// Parses postfix `.member`, `[index]`, adjacent `foo<T>(args)`, `(args)`, and `expr?`.
pub fun parsePostfix(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    parsePrimary(src, tokens, mut nodes, mut meta)
    for meta[3] == 0 limit tokens.count {
        let t: u64 = currentToken(tokens, meta)
        let k: u8 = tokenKind(t)
        if k == 42 {
            let _d: u64 = advanceToken(tokens, mut meta)
            let _id: bool = expectKind(tokens, mut meta, expected: 25)
            continue
        }
        if k == 37 && !tokenNewline(t) {
            let _lb: u64 = advanceToken(tokens, mut meta)
            parseExpression(src, tokens, mut nodes, mut meta, minimumPrec: 1)
            let _rb: bool = expectKind(tokens, mut meta, expected: 38)
            continue
        }
        if k == 45 && tokenAdjacent(t) {
            parseTypeArguments(src, tokens, mut meta)
            parseArgumentList(src, tokens, mut nodes, mut meta)
            continue
        }
        if k == 35 && !tokenNewline(t) {
            parseArgumentList(src, tokens, mut nodes, mut meta)
            continue
        }
        if k == 44 && tokenAdjacent(t) {
            let _q: u64 = advanceToken(tokens, mut meta)
            continue
        }
        break
    }
}

/// Parses unary `-`, `!`, `~`, `mut`, and `move` prefix expressions.
pub fun parseUnary(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    let t: u64 = currentToken(tokens, meta)
    let k: u8 = tokenKind(t)
    if k == 53 || k == 71 || k == 70 || k == 13 || isWord(src, t, expected: 0x65766f6d, expectedLength: 4) {
        let _u: u64 = advanceToken(tokens, mut meta)
        parseUnary(src, tokens, mut nodes, mut meta)
        return
    }
    parsePostfix(src, tokens, mut nodes, mut meta)
}

/// Pratt precedence-climbing expression parser supporting `as Type` and ternary `cond ? a : b`.
pub fun parseExpression(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>, minimumPrec: u8) {
    parseUnary(src, tokens, mut nodes, mut meta)
    for meta[3] == 0 limit tokens.count {
        let t: u64 = currentToken(tokens, meta)
        let k: u8 = tokenKind(t)
        if tokenNewline(t) && !isContToken(k) { break }
        if k == 21 {
            if 11 < minimumPrec { break }
            let _a: u64 = advanceToken(tokens, mut meta)
            parseType(src, tokens, mut meta)
            continue
        }
        if k == 44 && !tokenAdjacent(t) {
            if 2 < minimumPrec { break }
            let _q: u64 = advanceToken(tokens, mut meta)
            parseExpression(src, tokens, mut nodes, mut meta, minimumPrec: 1)
            let _col: bool = expectKind(tokens, mut meta, expected: 41)
            parseExpression(src, tokens, mut nodes, mut meta, minimumPrec: 2)
            continue
        }
        let prec: u8 = binaryPrec(tokens, meta)
        if prec == 0 || prec < minimumPrec { break }
        let cnt: usize = binaryTokenCount(tokens, meta)
        for _step in 0..cnt { let _op: u64 = advanceToken(tokens, mut meta) }
        parseExpression(src, tokens, mut nodes, mut meta, minimumPrec: prec + 1)
    }
}
