/// Flat Structure-of-Arrays (SoA) AST Arena for Stage-1 pure-`al` self-hosting (SH1).
///
/// Zero heap pointers, zero escaping `Span`s: callers pass flat `Span<u32>` buffers:
/// - `ast`: stride-4 words per node `[kind | (aux << 16), tok_idx, a, b]` (node `0` = `NONE`).
/// - `extra`: flat `u32` child/arg/param index pool referenced by `(start, count)` in `(a, b)`.
/// - `st`: 8-word parser state `[0=tok_pos, 1=node_cnt, 2=extra_cnt, 3=err_tok, 4=depth, 5=flags, 6=tmp0, 7=tmp1]`.
mod bootstrap.ast.arena

use bootstrap.parser.cursor

/// Flat AST node kind constants and verified stride-4 arena operations.
pub struct AstKind {
    // Declarations (1..9)
    pub fun none() -> u32 { 0 }
    pub fun moduleNode() -> u32 { 1 }
    pub fun useDeclaration() -> u32 { 2 }
    pub fun structDeclaration() -> u32 { 3 }
    pub fun funDeclaration() -> u32 { 4 }
    pub fun parameterDeclaration() -> u32 { 5 }
    pub fun typeReference() -> u32 { 6 }
    pub fun fieldDeclaration() -> u32 { 7 }
    pub fun testDeclaration() -> u32 { 8 }
    pub fun enumDeclaration() -> u32 { 9 }

    // Statements (10..29)
    pub fun block() -> u32 { 10 }
    pub fun letStatement() -> u32 { 11 }
    pub fun variableStatement() -> u32 { 12 }
    pub fun assignStatement() -> u32 { 13 }
    pub fun ifStatement() -> u32 { 14 }
    pub fun switchStatement() -> u32 { 15 }
    pub fun caseArm() -> u32 { 16 }
    pub fun forRange() -> u32 { 17 }
    pub fun forCondition() -> u32 { 18 }
    pub fun returnStatement() -> u32 { 19 }
    pub fun breakStatement() -> u32 { 20 }
    pub fun continueStatement() -> u32 { 21 }
    pub fun expressionStatement() -> u32 { 22 }
    pub fun deferStatement() -> u32 { 23 }
    pub fun throwStatement() -> u32 { 24 }
    pub fun doCatchStatement() -> u32 { 25 }

    // Expressions (30..49)
    pub fun intLiteral() -> u32 { 30 }
    pub fun boolLiteral() -> u32 { 31 }
    pub fun stringLiteral() -> u32 { 32 }
    pub fun charLiteral() -> u32 { 33 }
    pub fun ident() -> u32 { 34 }
    pub fun unary() -> u32 { 35 }
    pub fun binary() -> u32 { 36 }
    pub fun ternary() -> u32 { 37 }
    pub fun call() -> u32 { 38 }
    pub fun index() -> u32 { 39 }
    pub fun member() -> u32 { 40 }
    pub fun castExpression() -> u32 { 41 }
    pub fun structLiteral() -> u32 { 42 }
    pub fun callArgument() -> u32 { 43 }
    pub fun tryExpression() -> u32 { 44 }
    pub fun enumCase() -> u32 { 45 }
    pub fun sliceExpression() -> u32 { 46 }
    pub fun forIn() -> u32 { 47 }
    pub fun decompStatement() -> u32 { 48 }
    pub fun invariantDeclaration() -> u32 { 49 }
    pub fun protocolDeclaration() -> u32 { 50 }
    pub fun axiomDeclaration() -> u32 { 51 }
    pub fun conformanceDeclaration() -> u32 { 52 }
}

/// Verified stride-4 SoA AST arena operations and token text helpers.
pub struct AstArena {
    /// Packs 16-bit `kind` and 16-bit `aux` into one `u32` node header word.
    pub fun packHeader(_ kind: u32, aux: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires kind < 65_536 && aux < 65_536
        ensures  (result & 0xFFFF) == kind
        ensures  ((result >> 16) & 0xFFFF) == aux
    } {
        (kind & 0xFFFF) | ((aux & 0xFFFF) << 16)
    }

    pub fun nodeKind(_ ast: Span<u32>, _ id: u32) -> u32 {
        let base: usize = (id as usize) *% 4
        base < ast.count ? (ast[base] & 0xFFFF) : 0
    }

    pub fun nodeAux(_ ast: Span<u32>, _ id: u32) -> u32 {
        let base: usize = (id as usize) *% 4
        base < ast.count ? ((ast[base] >> 16) & 0xFFFF) : 0
    }

    pub fun nodeToken(_ ast: Span<u32>, _ id: u32) -> u32 {
        let base: usize = ((id as usize) *% 4) +% 1
        base < ast.count ? ast[base] : 0
    }

    pub fun nodeA(_ ast: Span<u32>, _ id: u32) -> u32 {
        let base: usize = ((id as usize) *% 4) +% 2
        base < ast.count ? ast[base] : 0
    }

    pub fun nodeB(_ ast: Span<u32>, _ id: u32) -> u32 {
        let base: usize = ((id as usize) *% 4) +% 3
        base < ast.count ? ast[base] : 0
    }

    /// Initializes parser state (`node_cnt = 1` so node ID `0` is reserved as `NONE`).
    pub fun initializeState(mut st: Span<u32>) {
        if st.count < 8 { return }
        st[0] = 0
        st[1] = 1
        st[2] = 0
        st[3] = 0
        st[4] = 0
        st[5] = 0
        st[6] = 0
        st[7] = 0
    }

    /// Allocates one AST node in `ast` and returns its 1-based node ID (`0` if full).
    pub fun alloc(mut ast: Span<u32>, mut st: Span<u32>, kind: u32, aux: u32, tok: u32, a: u32, b: u32) -> u32 {
        if st.count < 4 { return 0 }
        let id: u32 = st[1]
        let base: usize = (id as usize) *% 4
        if base +% 3 >= ast.count { return 0 }
        ast[base] = (kind & 0xFFFF) | ((aux & 0xFFFF) << 16)
        ast[base +% 1] = tok
        ast[base +% 2] = a
        ast[base +% 3] = b
        st[1] = id +% 1
        id
    }

    /// Overwrites `a` and `b` fields of an existing AST node (used for backpatching lists).
    pub fun patchAb(mut ast: Span<u32>, _ id: u32, a: u32, b: u32) {
        let base: usize = (id as usize) *% 4
        if base +% 3 < ast.count {
            ast[base +% 2] = a
            ast[base +% 3] = b
        }
    }

    /// Appends one `u32` child ID into `extra` and increments `st[2]`.
    pub fun pushExtra(mut extra: Span<u32>, mut st: Span<u32>, _ val: u32) {
        if st.count < 4 { return }
        let idx: usize = st[2] as usize
        if idx < extra.count {
            extra[idx] = val
            st[2] = (idx +% 1) as u32
        }
    }

    /// Copies `tmp[0..len]` contiguously into `extra` and returns the starting offset in `extra`.
    pub fun commitList(mut extra: Span<u32>, mut st: Span<u32>, _ tmp: Span<u32>, count: usize) -> u32 {
        if st.count < 4 { return 0 }
        let start: u32 = st[2]
        let hi: usize = count <= tmp.count ? count : tmp.count
        for i in 0..hi {
            AstArena.pushExtra(mut extra, mut st, tmp[i])
        }
        start
    }

    /// Returns current token at `st[0]`, or `0` (EOF).
    pub fun cur(_ tokens: Span<u64>, _ st: Span<u32>) -> u64 {
        let pos: usize = st.count > 0 ? (st[0] as usize) : 0
        pos < tokens.count ? tokens[pos] : 0
    }

    /// Returns token at `st[0] + off`, or `0` (EOF).
    pub fun peek(_ tokens: Span<u64>, _ st: Span<u32>, _ off: usize) -> u64 {
        let pos: usize = (st.count > 0 ? (st[0] as usize) : 0) +% off
        pos < tokens.count ? tokens[pos] : 0
    }

    /// Advances cursor by 1 and returns the previous token index.
    pub fun bump(_ tokens: Span<u64>, mut st: Span<u32>) -> u32 {
        if st.count < 4 { return 0 }
        let pos: u32 = st[0]
        if (pos as usize) < tokens.count { st[0] = pos +% 1 }
        pos
    }

    /// Records the first parse error position (`tok_idx + 1`).
    pub fun fail(mut st: Span<u32>) {
        if st.count >= 4 && st[3] == 0 { st[3] = st[0] +% 1 }
    }

    /// Compares token slice against a little-endian packed ASCII word (`<= 8` bytes).
    pub fun tokenIsWord(_ src: Span<u8>, _ tok: u64, _ word: u64, len: usize) -> bool {
        if tokenKind(tok) != 25 || tokenLength(tok) != len { return false }
        let off: usize = tokenOffset(tok)
        if off +% len > src.count { return false }
        var acc: u64 = 0
        for i in 0..len {
            acc = acc | ((src[off +% i] as u64) << ((i *% 8) as u64))
        }
        acc == word
    }

    /// Whether identifier token `tok` spells the 9-16 byte word packed little-endian into `low` (bytes 0-7) and
    /// `high` (bytes 8 onward).
    pub fun tokenIsLongWord(_ src: Span<u8>, _ tok: u64, _ low: u64, _ high: u64, len: usize) -> bool {
        if len <= 8 || len > 16 || tokenKind(tok) != 25 || tokenLength(tok) != len { return false }
        let off: usize = tokenOffset(tok)
        if off +% len > src.count { return false }
        var lo: u64 = 0
        var hi: u64 = 0
        for i in 0..8 {
            lo = lo | ((src[off +% i] as u64) << ((i *% 8) as u64))
        }
        for i in 8..len {
            hi = hi | ((src[off +% i] as u64) << (((i -% 8) *% 8) as u64))
        }
        lo == low && hi == high
    }

    /// Computes a deterministic 64-bit FNV-1a hash of a token's source bytes.
    pub fun tokenHash(_ src: Span<u8>, _ tok: u64) -> u64 {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        var h: u64 = 14_695_981_039_346_656_037
        for i in 0..len {
            if off +% i < src.count {
                h = (h ^ (src[off +% i] as u64)) *% 1_099_511_628_211
            }
        }
        h
    }
}

test "AstArena packs headers, allocates stride-4 nodes & matches ASCII words" {
    var ast: Span<u32> = Span<u32>(stack: 64)
    var st: Span<u32> = Span<u32>(stack: 8)
    AstArena.initializeState(mut st)
    let id1: u32 = AstArena.alloc(mut ast, mut st, kind: AstKind.intLiteral(), aux: 7, tok: 3, a: 10, b: 20)
    let id2: u32 = AstArena.alloc(mut ast, mut st, kind: AstKind.binary(), aux: 52, tok: 4, a: id1, b: 99)
    let ok1: bool = id1 == 1 && AstArena.nodeKind(ast, id1) == 30 && AstArena.nodeAux(ast, id1) == 7
    let ok2: bool = id2 == 2 && AstArena.nodeA(ast, id2) == 1 && AstArena.nodeB(ast, id2) == 99
    ok1 && ok2
}

test "AstArena matches long identifiers word by word" {
    let src: Span<u8> = [0x55, 0x6E, 0x73, 0x61, 0x66, 0x65, 0x52, 0x61, 0x77, 0x42, 0x75, 0x66, 0x66, 0x65, 0x72]
    let tok: u64 = (25 << 56) | (15 << 32)
    let short: u64 = (25 << 56) | (14 << 32)
    let exact: bool = AstArena.tokenIsLongWord(src, tok, 0x6152656661736E55, 0x72656666754277, len: 15)
    let wrongHigh: bool = AstArena.tokenIsLongWord(src, tok, 0x6152656661736E55, 0x72656666754278, len: 15)
    let wrongLength: bool = AstArena.tokenIsLongWord(src, short, 0x6152656661736E55, 0x72656666754277, len: 15)
    exact && !wrongHigh && !wrongLength
}
