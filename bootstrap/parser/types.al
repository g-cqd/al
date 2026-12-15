mod al.bootstrap.parser.types

/// Parses comma-separated `#fun(T, U) -> R` compile-time function types.
pub fun parseComptimeFunType(_ src: Span<u8>, _ tokens: Span<u64>, mut meta: Span<u64>) {
    let _h: u64 = advanceToken(tokens, mut meta)
    let _f: u64 = advanceToken(tokens, mut meta)
    let _lp: bool = expectKind(tokens, mut meta, expected: 35)
    for tokenKind(currentToken(tokens, meta)) != 36 && tokenKind(currentToken(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        parseType(src, tokens, mut meta)
        if tokenKind(currentToken(tokens, meta)) == 39 { let _c: u64 = advanceToken(tokens, mut meta) }
        else { break }
    }
    let _rp: bool = expectKind(tokens, mut meta, expected: 36)
    let _ar: bool = expectKind(tokens, mut meta, expected: 72)
    parseType(src, tokens, mut meta)
}

/// Parses a `<T, U>` generic type argument list.
pub fun parseTypeArguments(_ src: Span<u8>, _ tokens: Span<u64>, mut meta: Span<u64>) {
    let _lt: u64 = advanceToken(tokens, mut meta)
    for tokenKind(currentToken(tokens, meta)) != 46 && tokenKind(currentToken(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        parseType(src, tokens, mut meta)
        if tokenKind(currentToken(tokens, meta)) == 39 { let _c: u64 = advanceToken(tokens, mut meta) }
        else { break }
    }
    let _gt: bool = expectKind(tokens, mut meta, expected: 46)
}

/// Parses any `al` type expression (`secret T`, `linear T`, `#fun(...) -> T`, `Span<u8>?`).
pub fun parseType(_ src: Span<u8>, _ tokens: Span<u64>, mut meta: Span<u64>) {
    let t: u64 = currentToken(tokens, meta)
    if isWord(src, t, expected: 0x746572636573, expectedLength: 6)
        || isWord(src, t, expected: 0x7261656e696c, expectedLength: 6)
    {
        let _q: u64 = advanceToken(tokens, mut meta)
        parseType(src, tokens, mut meta)
        return
    }
    if tokenKind(t) == 43 && tokenKind(peekToken(tokens, meta, offset: 1)) == 4 {
        parseComptimeFunType(src, tokens, mut meta)
        return
    }
    if tokenKind(t) == 26 {
        let _n: u64 = advanceToken(tokens, mut meta)
        return
    }

    let _id: bool = expectKind(tokens, mut meta, expected: 25)
    for tokenKind(currentToken(tokens, meta)) == 42 && meta[3] == 0 limit tokens.count {
        let _dot: u64 = advanceToken(tokens, mut meta)
        let _seg: bool = expectKind(tokens, mut meta, expected: 25)
    }
    if tokenKind(currentToken(tokens, meta)) == 45 { parseTypeArguments(src, tokens, mut meta) }
    for tokenKind(currentToken(tokens, meta)) == 44 limit tokens.count {
        let _opt: u64 = advanceToken(tokens, mut meta)
    }
}

/// Parses optional `<#N: usize, T: Proto>` generic parameter declarations.
pub fun parseGenericParameters(_ src: Span<u8>, _ tokens: Span<u64>, mut meta: Span<u64>) {
    if tokenKind(currentToken(tokens, meta)) != 45 { return }
    let _lt: u64 = advanceToken(tokens, mut meta)
    for tokenKind(currentToken(tokens, meta)) != 46 && tokenKind(currentToken(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        if tokenKind(currentToken(tokens, meta)) == 43 { let _h: u64 = advanceToken(tokens, mut meta) }
        let _id: bool = expectKind(tokens, mut meta, expected: 25)
        if tokenKind(currentToken(tokens, meta)) == 41 {
            let _col: u64 = advanceToken(tokens, mut meta)
            parseType(src, tokens, mut meta)
        }
        if tokenKind(currentToken(tokens, meta)) == 39 { let _c: u64 = advanceToken(tokens, mut meta) }
        else { break }
    }
    let _gt: bool = expectKind(tokens, mut meta, expected: 46)
}
