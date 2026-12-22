/// Formally verified parser token cursor & flat SoA AST node encoder (`proven`).
proven mod al.compiler.parser.cursor

/// Unpacks the 8-bit `TokenKind` tag from a packed 64-bit token.
pub fun tokenKind(_ tok: u64) -> u8
spec {
    effects no_alloc, no_recursion
    ensures (result as u64) == ((tok >> 56) & 0xFF)
} {
    ((tok >> 56) & 0xFF) as u8
}

/// Unpacks the 4-bit layout/literal flags from a packed 64-bit token.
pub fun tokenFlags(_ tok: u64) -> u8
spec {
    effects no_alloc, no_recursion
    ensures (result as u64) == ((tok >> 52) & 0x0F)
} {
    ((tok >> 52) & 0x0F) as u8
}

/// Unpacks the 20-bit byte length from a packed 64-bit token.
pub fun tokenLength(_ tok: u64) -> usize
spec {
    effects no_alloc, no_recursion
    ensures result <= 0xFFFFF
} {
    ((tok >> 32) & 0xFFFFF) as usize
}

/// Unpacks the 32-bit UTF-8 byte offset from a packed 64-bit token.
pub fun tokenOffset(_ tok: u64) -> usize
spec {
    effects no_alloc, no_recursion
    ensures result <= 0xFFFFFFFF
} {
    (tok & 0xFFFFFFFF) as usize
}

/// Returns `true` if a newline preceded this token.
pub fun tokenNewline(_ tok: u64) -> bool
spec {
    effects no_alloc, no_recursion
} {
    (tokenFlags(tok) & 1) != 0
}

/// Returns `true` if zero whitespace separated this token from the previous token.
pub fun tokenAdjacent(_ tok: u64) -> bool
spec {
    effects no_alloc, no_recursion
} {
    (tokenFlags(tok) & 2) != 0
}

/// Returns the current token at `meta[4]`, or `0` (EOF) at end of stream.
pub fun currentToken(_ tokens: Span<u64>, _ meta: Span<u64>) -> u64
spec {
    effects no_alloc, no_recursion
    requires meta.count >= 6
} {
    let idx = meta[4] as usize
    idx < tokens.count ? tokens[idx] : 0
}

/// Peeks `offset` tokens ahead of the current cursor.
pub fun peekToken(_ tokens: Span<u64>, _ meta: Span<u64>, offset: usize) -> u64
spec {
    effects no_alloc, no_recursion
    requires meta.count >= 6 && offset <= 1_000_000_000
} {
    let base = meta[4] as usize
    if base >= tokens.count || offset >= tokens.count - base {
        return 0
    }
    tokens[base + offset]
}

/// Advances the parser cursor by one token and returns the consumed token.
pub fun advanceToken(_ tokens: Span<u64>, meta: inout Span<u64>) -> u64
spec {
    effects no_alloc, no_recursion
    requires meta.count >= 6 && tokens.count <= 1_000_000_000
} {
    let idx = meta[4] as usize
    let tok: u64 = idx < tokens.count ? tokens[idx] : 0
    if idx < tokens.count && idx + 1 < tokens.count {
        meta[4] = (idx + 1) as u64
    }
    tok
}

/// Records the first parse error index (`cursor + 1`) into `meta[3]`.
pub fun failHere(meta: inout Span<u64>)
spec {
    effects no_alloc, no_recursion
    requires meta.count >= 6
} {
    if meta[3] == 0 {
        meta[3] = meta[4] +% 1
    }
}

/// Consumes a token matching `expected` kind, or records an error at the current cursor.
pub fun expectKind(_ tokens: Span<u64>, meta: inout Span<u64>, expected: u8) -> bool
spec {
    effects no_alloc, no_recursion
    requires meta.count >= 6 && tokens.count <= 1_000_000_000
} {
    if tokenKind(currentToken(tokens, meta)) == expected {
        let _ok: u64 = advanceToken(tokens, &meta)
        return true
    }
    failHere(&meta)
    false
}

/// Skips optional statement-separating semicolons `;`.
pub fun skipSemis(_ tokens: Span<u64>, meta: inout Span<u64>)
spec {
    effects no_alloc, no_recursion
    requires meta.count >= 6 && tokens.count <= 1_000_000_000
} {
    for _step in 0..tokens.count {
        if tokenKind(currentToken(tokens, meta)) != 40 {
            break
        }
        let _s: u64 = advanceToken(tokens, &meta)
    }
}

/// Packs a flat SoA AST node `[ kind: 8 | aux: 8 | tok_idx: 24 | payload: 24 ]`.
///
/// Verified by FormalSAT: `kind` and `aux` fields never overlap `tok_idx` or `payload`.
pub fun packNode(_ kind: u8, aux: u8, tokenIndex: usize, payload: usize) -> u64
spec {
    effects no_alloc, no_recursion
    ensures ((result >> 56) & 0xFF) == (kind as u64)
    ensures ((result >> 48) & 0xFF) == (aux as u64)
} {
    let k: u64 = (kind as u64) << 56
    let a: u64 = (aux as u64) << 48
    let t: u64 = ((tokenIndex as u64) & 0xFFFFFF) << 24
    let p: u64 = (payload as u64) & 0xFFFFFF
    k | a | t | p
}

/// Appends one packed AST node into `nodes` and increments `meta[5]`.
pub fun emitNode(nodes: inout Span<u64>, meta: inout Span<u64>, kind: u8, aux: u8, tokenIndex: usize, payload: usize)
spec {
    effects no_alloc, no_recursion
    requires meta.count >= 6 && nodes.count <= 1_000_000_000
} {
    let n = meta[5] as usize
    if n < nodes.count {
        nodes[n] = packNode(kind, aux: aux, tokenIndex: tokenIndex, payload: payload)
        meta[5] = (n + 1) as u64
    }
}

/// O(1) SWAR `u64` equality for contextual identifiers up to 8 ASCII bytes.
pub fun isWord(_ src: Span<u8>, _ tok: u64, expected: u64, expectedLength: usize) -> bool
spec {
    effects no_alloc, no_recursion
    requires expectedLength <= 8 && src.count <= 1_000_000_000
} {
    if tokenKind(tok) != 25 || tokenLength(tok) != expectedLength {
        return false
    }
    let off: usize = tokenOffset(tok)
    if off > src.count || expectedLength > src.count - off {
        return false
    }
    var packed: u64 = 0
    for k in 0..expectedLength {
        packed = packed | ((src[off + k] as u64) << ((k as u64) * 8))
    }
    packed == expected
}

/// Exact 9-byte matcher for contextual keyword `invariant`.
pub fun isWordInvariant(_ src: Span<u8>, _ tok: u64) -> bool
spec {
    effects no_alloc, no_recursion
    requires src.count <= 1_000_000_000
} {
    if tokenKind(tok) != 25 || tokenLength(tok) != 9 {
        return false
    }
    let off: usize = tokenOffset(tok)
    if off > src.count || 9 > src.count - off {
        return false
    }
    var p8: u64 = 0
    for k in 0..8 {
        p8 = p8 | ((src[off + k] as u64) << ((k as u64) * 8))
    }
    p8 == 0x6e61697261766e69 && src[off + 8] == 0x74
}

test "Cursor token unpackers and word matchers round-trip packed 64-bit tokens" {
    let src: Span<u8> = "invariant foo"
    let tok0: u64 = ((25 as u64) << 56) | ((3 as u64) << 52) | ((9 as u64) << 32) | 0
    let tok1: u64 = ((25 as u64) << 56) | ((0 as u64) << 52) | ((3 as u64) << 32) | 10
    expect(tokenKind(tok0) == 25 && tokenFlags(tok0) == 3 && tokenLength(tok0) == 9 && tokenOffset(tok0) == 0)
    expect(tokenNewline(tok0) && tokenAdjacent(tok0))
    expect(isWordInvariant(src, tok0) && !isWordInvariant(src, tok1))
    expect(isWord(src, tok1, expected: 0x6F6F66, expectedLength: 3))
    var toks = Span<u64>(stack: 2)
    toks[0] = tok0
    toks[1] = tok1
    var meta = Span<u64>(stack: 6)
    meta[4] = 0
    expect(currentToken(toks, meta) == tok0 && peekToken(toks, meta, offset: 1) == tok1)
    expect(peekToken(toks, meta, offset: 2) == 0)
}
