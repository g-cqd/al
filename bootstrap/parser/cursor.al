mod al.bootstrap.parser.cursor

/// Unpacks the 8-bit `TokenKind` tag from a packed 64-bit token.
pub fun tok_kind(_ tok: u64) -> u8
spec {
    ensures (result as u64) == ((tok >> 56) & 0xFF)
} {
    ((tok >> 56) & 0xFF) as u8
}

/// Unpacks the 4-bit layout/literal flags from a packed 64-bit token.
pub fun tok_flags(_ tok: u64) -> u8
spec {
    ensures (result as u64) == ((tok >> 52) & 0x0F)
} {
    ((tok >> 52) & 0x0F) as u8
}

/// Unpacks the 20-bit byte length from a packed 64-bit token.
pub fun tok_len(_ tok: u64) -> usize {
    ((tok >> 32) & 0xFFFFF) as usize
}

/// Unpacks the 32-bit UTF-8 byte offset from a packed 64-bit token.
pub fun tok_off(_ tok: u64) -> usize {
    (tok & 0xFFFFFFFF) as usize
}

/// Returns `true` if a newline preceded this token.
pub fun tok_newline(_ tok: u64) -> bool { (tok_flags(tok) & 1) != 0 }

/// Returns `true` if zero whitespace separated this token from the previous token.
pub fun tok_adjacent(_ tok: u64) -> bool { (tok_flags(tok) & 2) != 0 }

/// Returns the current token at `meta[4]`, or `0` (EOF) at end of stream.
pub fun cur_tok(_ tokens: Span<u64>, _ meta: Span<u64>) -> u64 {
    let idx: usize = meta[4] as usize
    idx < tokens.count ? tokens[idx] : 0
}

/// Peeks `offset` tokens ahead of the current cursor.
pub fun peek_tok(_ tokens: Span<u64>, _ meta: Span<u64>, offset: usize) -> u64 {
    let idx: usize = (meta[4] as usize) + offset
    idx < tokens.count ? tokens[idx] : 0
}

/// Advances the parser cursor by one token and returns the consumed token.
pub fun advance_tok(_ tokens: Span<u64>, mut meta: Span<u64>) -> u64 {
    let idx: usize = meta[4] as usize
    let tok: u64 = idx < tokens.count ? tokens[idx] : 0
    if idx + 1 < tokens.count { meta[4] = (idx + 1) as u64 }
    tok
}

/// Records the first parse error index (`cursor + 1`) into `meta[3]`.
pub fun fail_here(mut meta: Span<u64>) {
    if meta[3] == 0 { meta[3] = meta[4] + 1 }
}

/// Consumes a token matching `expected` kind, or records an error at the current cursor.
pub fun expect_kind(_ tokens: Span<u64>, mut meta: Span<u64>, expected: u8) -> bool {
    if tok_kind(cur_tok(tokens, meta)) == expected {
        let _ok: u64 = advance_tok(tokens, mut meta)
        return true
    }
    fail_here(mut meta)
    false
}

/// Skips optional statement-separating semicolons `;`.
pub fun skip_semis(_ tokens: Span<u64>, mut meta: Span<u64>) {
    for tok_kind(cur_tok(tokens, meta)) == 40 limit tokens.count {
        let _s: u64 = advance_tok(tokens, mut meta)
    }
}

/// Packs a flat SoA AST node `[ kind: 8 | aux: 8 | tok_idx: 24 | payload: 24 ]`.
///
/// Verified by FormalSAT: `kind` and `aux` fields never overlap `tok_idx` or `payload`.
pub fun pack_node(_ kind: u8, aux: u8, tok_idx: usize, payload: usize) -> u64
spec {
    ensures ((result >> 56) & 0xFF) == (kind as u64)
    ensures ((result >> 48) & 0xFF) == (aux as u64)
} {
    let k: u64 = (kind as u64) << 56
    let a: u64 = (aux as u64) << 48
    let t: u64 = ((tok_idx as u64) & 0xFFFFFF) << 24
    let p: u64 = (payload as u64) & 0xFFFFFF
    k | a | t | p
}

/// Appends one packed AST node into `nodes` and increments `meta[5]`.
pub fun emit_node(mut nodes: Span<u64>, mut meta: Span<u64>, kind: u8, aux: u8, tok_idx: usize, payload: usize) {
    let n: usize = meta[5] as usize
    if n < nodes.count {
        nodes[n] = pack_node(kind, aux: aux, tok_idx: tok_idx, payload: payload)
        meta[5] = (n + 1) as u64
    }
}

/// O(1) SWAR `u64` equality for contextual identifiers up to 8 ASCII bytes.
pub fun is_word(_ src: Span<u8>, _ tok: u64, expected: u64, expected_len: usize) -> bool {
    if tok_kind(tok) != 25 || tok_len(tok) != expected_len { return false }
    let off: usize = tok_off(tok)
    if off + expected_len > src.count { return false }
    var packed: u64 = 0
    for k in 0..expected_len {
        packed = packed | ((src[off + k] as u64) << ((k as u64) * 8))
    }
    packed == expected
}

/// Exact 9-byte matcher for contextual keyword `invariant`.
pub fun is_word_invariant(_ src: Span<u8>, _ tok: u64) -> bool {
    if tok_kind(tok) != 25 || tok_len(tok) != 9 { return false }
    let off: usize = tok_off(tok)
    if off + 9 > src.count { return false }
    var p8: u64 = 0
    for k in 0..8 {
        p8 = p8 | ((src[off + k] as u64) << ((k as u64) * 8))
    }
    p8 == 0x6e61697261766e69 && src[off + 8] == 0x74
}
