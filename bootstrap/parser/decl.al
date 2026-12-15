mod al.bootstrap.parser.decl

/// Parses one effect entry inside `spec { effects ... }`.
pub fun parseEffectItem(_ src: Span<u8>, _ tokens: Span<u64>, mut meta: Span<u64>) {
    let eff: u64 = currentToken(tokens, meta)
    let _en: bool = expectKind(tokens, mut meta, expected: 25)
    if isWord(src, eff, expected: 0x73776f726874, expectedLength: 6) {
        let _lp: bool = expectKind(tokens, mut meta, expected: 35)
        let _er: bool = expectKind(tokens, mut meta, expected: 25)
        let _rp: bool = expectKind(tokens, mut meta, expected: 36)
    } else if isWord(src, eff, expected: 0x6f69, expectedLength: 2) {
        let _lt: bool = expectKind(tokens, mut meta, expected: 45)
        let _cp: bool = expectKind(tokens, mut meta, expected: 25)
        let _gt: bool = expectKind(tokens, mut meta, expected: 46)
    }
}

/// Returns `true` if `tok` begins a formula clause (`requires`, `ensures`, `invariant`, `limit`, `proves`).
pub fun isSpecFormulaKeyword(_ src: Span<u8>, _ tok: u64) -> bool {
    isWord(src, tok, expected: 0x7365726975716572, expectedLength: 8)
    || isWord(src, tok, expected: 0x73657275736e65, expectedLength: 7)
    || isWordInvariant(src, tok)
    || isWord(src, tok, expected: 0x74696d696c, expectedLength: 5)
    || isWord(src, tok, expected: 0x7365766f7270, expectedLength: 6)
}

/// Parses a `spec { effects ... / requires ... / ensures ... }` block.
pub fun parseSpecBlock(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    let specIndex: usize = meta[4] as usize
    let _s: u64 = advanceToken(tokens, mut meta)
    let _lb: bool = expectKind(tokens, mut meta, expected: 33)
    var clauses: usize = 0
    for tokenKind(currentToken(tokens, meta)) != 34 && tokenKind(currentToken(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        let t: u64 = currentToken(tokens, meta)
        if isWord(src, t, expected: 0x73746365666665, expectedLength: 7) {
            let _e: u64 = advanceToken(tokens, mut meta)
            for tokenKind(currentToken(tokens, meta)) != 34 && meta[3] == 0 limit tokens.count {
                parseEffectItem(src, tokens, mut meta)
                if tokenKind(currentToken(tokens, meta)) == 39 { let _cm: u64 = advanceToken(tokens, mut meta) }
                else { break }
            }
            clauses += 1
        } else if isSpecFormulaKeyword(src, t) {
            let _cl: u64 = advanceToken(tokens, mut meta)
            parseExpression(src, tokens, mut nodes, mut meta, minimumPrec: 1)
            clauses += 1
        } else {
            failHere(mut meta)
            return
        }
        skipSemis(tokens, mut meta)
    }
    let _rb: bool = expectKind(tokens, mut meta, expected: 34)
    emitNode(mut nodes, mut meta, kind: 5, aux: clauses as u8, tokenIndex: specIndex, payload: 0)
}

/// Skips an optional parameter mode (`mut`, `move`, `out`).
pub fun skipParameterMode(_ src: Span<u8>, _ tokens: Span<u64>, mut meta: Span<u64>) {
    let pm: u64 = currentToken(tokens, meta)
    if tokenKind(pm) == 13
        || isWord(src, pm, expected: 0x65766f6d, expectedLength: 4)
        || isWord(src, pm, expected: 0x74756f, expectedLength: 3)
    {
        let _m: u64 = advanceToken(tokens, mut meta)
    }
}

/// Parses one parameter (`self` or `[label] name: [mode] Type [= default]`).
pub fun parseOneParameter(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    skipParameterMode(src, tokens, mut meta)
    if isWord(src, currentToken(tokens, meta), expected: 0x666c6573, expectedLength: 4) {
        let _sf: u64 = advanceToken(tokens, mut meta)
        return
    }
    let _p1: bool = expectKind(tokens, mut meta, expected: 25)
    if tokenKind(currentToken(tokens, meta)) == 25 { let _p2: u64 = advanceToken(tokens, mut meta) }
    let _col: bool = expectKind(tokens, mut meta, expected: 41)
    skipParameterMode(src, tokens, mut meta)
    parseType(src, tokens, mut meta)
    if tokenKind(currentToken(tokens, meta)) == 47 {
        let _eq: u64 = advanceToken(tokens, mut meta)
        parseExpression(src, tokens, mut nodes, mut meta, minimumPrec: 1)
    }
}

/// Parses a `fun` declaration and emits a `kind = 1` AST node.
pub fun parseFunDeclaration(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>, isPublic: u8) {
    let _f: bool = expectKind(tokens, mut meta, expected: 4)
    let nameIndex: usize = meta[4] as usize
    let _nm: bool = expectKind(tokens, mut meta, expected: 25)
    parseGenericParameters(src, tokens, mut meta)
    let _lp: bool = expectKind(tokens, mut meta, expected: 35)
    var paramCount: usize = 0
    for tokenKind(currentToken(tokens, meta)) != 36 && tokenKind(currentToken(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        parseOneParameter(src, tokens, mut nodes, mut meta)
        paramCount += 1
        if tokenKind(currentToken(tokens, meta)) == 39 { let _cm: u64 = advanceToken(tokens, mut meta) }
        else { break }
    }
    let _rp: bool = expectKind(tokens, mut meta, expected: 36)
    if tokenKind(currentToken(tokens, meta)) == 72 {
        let _ar: u64 = advanceToken(tokens, mut meta)
        parseType(src, tokens, mut meta)
    }
    emitNode(mut nodes, mut meta, kind: 1, aux: isPublic, tokenIndex: nameIndex, payload: paramCount)
    meta[7] = meta[7] + 1
    if isWord(src, currentToken(tokens, meta), expected: 0x63657073, expectedLength: 4) {
        parseSpecBlock(src, tokens, mut nodes, mut meta)
    }
    if tokenKind(currentToken(tokens, meta)) == 33 {
        parseBlock(src, tokens, mut nodes, mut meta)
    }
}

/// Parses a `struct` declaration requiring explicit `let`, `var`, or `fun` on every member.
pub fun parseStructDeclaration(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>, isPublic: u8) {
    let _s: bool = expectKind(tokens, mut meta, expected: 6)
    let nameIndex: usize = meta[4] as usize
    let _nm: bool = expectKind(tokens, mut meta, expected: 25)
    parseGenericParameters(src, tokens, mut meta)
    let _lb: bool = expectKind(tokens, mut meta, expected: 33)
    var fieldCount: usize = 0
    for tokenKind(currentToken(tokens, meta)) != 34 && tokenKind(currentToken(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        var mpub: u8 = 0
        let mt: u64 = currentToken(tokens, meta)
        if tokenKind(mt) == 3 {
            mpub = 1
            let _p: u64 = advanceToken(tokens, mut meta)
        } else if isWord(src, mt, expected: 0x65746176697270, expectedLength: 7)
            || isWord(src, mt, expected: 0x6567616b636170, expectedLength: 7)
        {
            let _pv: u64 = advanceToken(tokens, mut meta)
        }
        let mk: u8 = tokenKind(currentToken(tokens, meta))
        if mk == 11 || mk == 12 {
            let _lv: u64 = advanceToken(tokens, mut meta)
            let _fn: bool = expectKind(tokens, mut meta, expected: 25)
            let _col: bool = expectKind(tokens, mut meta, expected: 41)
            parseType(src, tokens, mut meta)
            if tokenKind(currentToken(tokens, meta)) == 47 {
                let _eq: u64 = advanceToken(tokens, mut meta)
                parseExpression(src, tokens, mut nodes, mut meta, minimumPrec: 1)
            }
            fieldCount += 1
        } else if mk == 4 {
            parseFunDeclaration(src, tokens, mut nodes, mut meta, isPublic: mpub)
        } else {
            failHere(mut meta)
            return
        }
        skipSemis(tokens, mut meta)
    }
    let _rb: bool = expectKind(tokens, mut meta, expected: 34)
    emitNode(mut nodes, mut meta, kind: 2, aux: isPublic, tokenIndex: nameIndex, payload: fieldCount)
}

/// Parses one `case name[(fields)] [= raw]` enum entry.
pub fun parseEnumCase(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    let _c: u64 = advanceToken(tokens, mut meta)
    let _cn: bool = expectKind(tokens, mut meta, expected: 25)
    if tokenKind(currentToken(tokens, meta)) == 35 {
        let _lp: u64 = advanceToken(tokens, mut meta)
        for tokenKind(currentToken(tokens, meta)) != 36 && tokenKind(currentToken(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
            if tokenKind(currentToken(tokens, meta)) == 25 && tokenKind(peekToken(tokens, meta, offset: 1)) == 41 {
                let _l: u64 = advanceToken(tokens, mut meta)
                let _cl: u64 = advanceToken(tokens, mut meta)
            }
            parseType(src, tokens, mut meta)
            if tokenKind(currentToken(tokens, meta)) == 39 { let _cm: u64 = advanceToken(tokens, mut meta) }
            else { break }
        }
        let _rp: bool = expectKind(tokens, mut meta, expected: 36)
    } else if tokenKind(currentToken(tokens, meta)) == 47 {
        let _eq: u64 = advanceToken(tokens, mut meta)
        parseExpression(src, tokens, mut nodes, mut meta, minimumPrec: 1)
    }
}

/// Parses an `enum` declaration with comma-free `case` lines and optional methods.
pub fun parseEnumDeclaration(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>, isPublic: u8) {
    let _e: bool = expectKind(tokens, mut meta, expected: 7)
    let nameIndex: usize = meta[4] as usize
    let _nm: bool = expectKind(tokens, mut meta, expected: 25)
    parseGenericParameters(src, tokens, mut meta)
    if tokenKind(currentToken(tokens, meta)) == 41 {
        let _col: u64 = advanceToken(tokens, mut meta)
        parseType(src, tokens, mut meta)
    }
    let _lb: bool = expectKind(tokens, mut meta, expected: 33)
    var caseCount: usize = 0
    for tokenKind(currentToken(tokens, meta)) != 34 && tokenKind(currentToken(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        if tokenKind(currentToken(tokens, meta)) == 8 {
            parseEnumCase(src, tokens, mut nodes, mut meta)
            caseCount += 1
        } else {
            let mpub: u8 = tokenKind(currentToken(tokens, meta)) == 3 ? 1 : 0
            if mpub == 1 { let _p: u64 = advanceToken(tokens, mut meta) }
            parseFunDeclaration(src, tokens, mut nodes, mut meta, isPublic: mpub)
        }
        skipSemis(tokens, mut meta)
    }
    let _rb: bool = expectKind(tokens, mut meta, expected: 34)
    emitNode(mut nodes, mut meta, kind: 3, aux: isPublic, tokenIndex: nameIndex, payload: caseCount)
}

/// Returns `true` for contextual declaration modifiers (`linear`, `packed`, `native`, `private`, `package`).
pub fun isDeclarationModifier(_ src: Span<u8>, _ t: u64) -> bool {
    isWord(src, t, expected: 0x7261656e696c, expectedLength: 6)
        || isWord(src, t, expected: 0x64656b636170, expectedLength: 6)
        || isWord(src, t, expected: 0x65766974616e, expectedLength: 6)
        || isWord(src, t, expected: 0x65746176697270, expectedLength: 7)
        || isWord(src, t, expected: 0x6567616b636170, expectedLength: 7)
}

/// Parses one top-level declaration (`fun`, `struct`, `enum`, `#{ ... }`, or `test "..." { ... }`).
pub fun parseTopDeclaration(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    if tokenKind(currentToken(tokens, meta)) == 43 && tokenKind(peekToken(tokens, meta, offset: 1)) == 33 {
        let idx: usize = meta[4] as usize
        let _h: u64 = advanceToken(tokens, mut meta)
        parseBlock(src, tokens, mut nodes, mut meta)
        emitNode(mut nodes, mut meta, kind: 4, aux: 0, tokenIndex: idx, payload: 0)
        return
    }
    if isWord(src, currentToken(tokens, meta), expected: 0x74736574, expectedLength: 4)
        && tokenKind(peekToken(tokens, meta, offset: 1)) == 29
    {
        let idx: usize = meta[4] as usize
        let _t: u64 = advanceToken(tokens, mut meta)
        let _nm: u64 = advanceToken(tokens, mut meta)
        parseBlock(src, tokens, mut nodes, mut meta)
        emitNode(mut nodes, mut meta, kind: 6, aux: 0, tokenIndex: idx, payload: 0)
        return
    }
    var isPublic: u8 = 0
    for meta[3] == 0 limit tokens.count {
        let t: u64 = currentToken(tokens, meta)
        if isWord(src, t, expected: 0x746567726174, expectedLength: 6) {
            let _tg: u64 = advanceToken(tokens, mut meta)
            let _lp: bool = expectKind(tokens, mut meta, expected: 35)
            let _ar: bool = expectKind(tokens, mut meta, expected: 25)
            let _rp: bool = expectKind(tokens, mut meta, expected: 36)
        } else if tokenKind(t) == 3 {
            isPublic = 1
            let _p: u64 = advanceToken(tokens, mut meta)
        } else if isDeclarationModifier(src, t) {
            let _m: u64 = advanceToken(tokens, mut meta)
        } else {
            break
        }
    }
    switch tokenKind(currentToken(tokens, meta)) {
        case 4 { parseFunDeclaration(src, tokens, mut nodes, mut meta, isPublic: isPublic) }
        case 6 { parseStructDeclaration(src, tokens, mut nodes, mut meta, isPublic: isPublic) }
        case 7 { parseEnumDeclaration(src, tokens, mut nodes, mut meta, isPublic: isPublic) }
        default { failHere(mut meta) }
    }
}

/// Parses zero or more `use a.b.c` import declarations following `mod`.
pub fun parseUseDeclarations(_ tokens: Span<u64>, mut meta: Span<u64>) {
    for tokenKind(currentToken(tokens, meta)) == 2 && meta[3] == 0 limit tokens.count {
        let _u: u64 = advanceToken(tokens, mut meta)
        let _u1: bool = expectKind(tokens, mut meta, expected: 25)
        for tokenKind(currentToken(tokens, meta)) == 42 && meta[3] == 0 limit tokens.count {
            let _dt: u64 = advanceToken(tokens, mut meta)
            let _us: bool = expectKind(tokens, mut meta, expected: 25)
        }
        skipSemis(tokens, mut meta)
    }
}

/// Scoped self-hosted parser facade (`AlParser.parse_file`).
pub struct AlParser {
    pub fun parseFile(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) -> u64 {
        al_parse_file(src, tokens, mut nodes, mut meta)
    }
}

/// Entry point: parses a tokenized `al` file into flat SoA `nodes` & `meta` (returns `0` on success).
pub fun al_parse_file(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) -> u64 {
    meta[0] = 1
    meta[1] = 0
    meta[2] = 0
    meta[3] = 0
    meta[4] = 0
    meta[5] = 0
    meta[6] = 0
    meta[7] = 0

    let ptok: u64 = currentToken(tokens, meta)
    if isWord(src, ptok, expected: 0x7466617264, expectedLength: 5) {
        meta[0] = 0
        let _x: u64 = advanceToken(tokens, mut meta)
    }
    else if isWord(src, ptok, expected: 0x65666173, expectedLength: 4) {
        meta[0] = 1
        let _x: u64 = advanceToken(tokens, mut meta)
    }
    else if isWord(src, ptok, expected: 0x6e65766f7270, expectedLength: 6) {
        meta[0] = 2
        let _x: u64 = advanceToken(tokens, mut meta)
    }
    else if isWord(src, ptok, expected: 0x64656c616573, expectedLength: 6) {
        meta[0] = 3
        let _x: u64 = advanceToken(tokens, mut meta)
    }

    if isWord(src, currentToken(tokens, meta), expected: 0x6d616573, expectedLength: 4) {
        meta[1] = 1
        let _sm: u64 = advanceToken(tokens, mut meta)
    }

    let _m: bool = expectKind(tokens, mut meta, expected: 1)
    let _m1: bool = expectKind(tokens, mut meta, expected: 25)
    for tokenKind(currentToken(tokens, meta)) == 42 && meta[3] == 0 limit tokens.count {
        let _dt: u64 = advanceToken(tokens, mut meta)
        let _ms: bool = expectKind(tokens, mut meta, expected: 25)
    }
    skipSemis(tokens, mut meta)
    parseUseDeclarations(tokens, mut meta)

    var decls: u64 = 0
    for tokenKind(currentToken(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        parseTopDeclaration(src, tokens, mut nodes, mut meta)
        if meta[3] != 0 { break }
        decls += 1
        skipSemis(tokens, mut meta)
    }
    meta[2] = decls
    meta[3]
}
