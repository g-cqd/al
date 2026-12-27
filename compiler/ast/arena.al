/// Flat Structure-of-Arrays (SoA) AST Arena for Stage-1 `al` self-hosting (SH1).
///
/// Zero heap pointers, zero escaping `Span`s: callers pass flat `Span<u32>` buffers:
/// - `ast`: stride-4 words per node `[kind | (aux << 16), tok_idx, a, b]` (node `0` = `NONE`).
/// - `extra`: flat `u32` child/arg/param index pool referenced by `(start, count)` in `(a, b)`.
/// - `st`: 8-word parser state `[0=tok_pos, 1=node_cnt, 2=extra_cnt, 3=err_tok, 4=depth, 5=flags, 6=tmp0, 7=tmp1]`.
proven mod compiler.ast.arena

use compiler.ast.tok_hash
use compiler.parser.cursor

/// Flat AST node kind constants and verified stride-4 arena operations.
pub struct AstKind {
    // Declarations (1..9)
    pub static var none: u32 { 0 }
    pub static var moduleNode: u32 { 1 }
    pub static var useDeclaration: u32 { 2 }
    pub static var structDeclaration: u32 { 3 }
    pub static var funDeclaration: u32 { 4 }
    pub static var parameterDeclaration: u32 { 5 }
    pub static var typeReference: u32 { 6 }
    pub static var fieldDeclaration: u32 { 7 }
    pub static var testDeclaration: u32 { 8 }
    pub static var enumDeclaration: u32 { 9 }

    // Statements (10..29)
    pub static var block: u32 { 10 }
    pub static var letStatement: u32 { 11 }
    pub static var variableStatement: u32 { 12 }
    pub static var assignStatement: u32 { 13 }
    pub static var ifStatement: u32 { 14 }
    pub static var switchStatement: u32 { 15 }
    pub static var caseArm: u32 { 16 }
    pub static var forRange: u32 { 17 }
    pub static var forCondition: u32 { 18 }
    pub static var returnStatement: u32 { 19 }
    pub static var breakStatement: u32 { 20 }
    pub static var continueStatement: u32 { 21 }
    pub static var expressionStatement: u32 { 22 }
    pub static var deferStatement: u32 { 23 }
    pub static var throwStatement: u32 { 24 }
    pub static var doCatchStatement: u32 { 25 }

    // Expressions (30..49)
    pub static var intLiteral: u32 { 30 }
    pub static var boolLiteral: u32 { 31 }
    pub static var stringLiteral: u32 { 32 }
    pub static var charLiteral: u32 { 33 }
    pub static var ident: u32 { 34 }
    pub static var unary: u32 { 35 }
    pub static var binary: u32 { 36 }
    pub static var ternary: u32 { 37 }
    pub static var call: u32 { 38 }
    pub static var index: u32 { 39 }
    pub static var member: u32 { 40 }
    pub static var castExpression: u32 { 41 }
    pub static var structLiteral: u32 { 42 }
    pub static var callArgument: u32 { 43 }
    pub static var tryExpression: u32 { 44 }
    pub static var enumCase: u32 { 45 }
    pub static var sliceExpression: u32 { 46 }
    pub static var forIn: u32 { 47 }
    pub static var decompStatement: u32 { 48 }
    pub static var invariantDeclaration: u32 { 49 }
    pub static var protocolDeclaration: u32 { 50 }
    pub static var axiomDeclaration: u32 { 51 }
    pub static var conformanceDeclaration: u32 { 52 }
    pub static var tupleLiteral: u32 { 53 }
    pub static var closureExpression: u32 { 54 }
    pub static var typeAliasDeclaration: u32 { 55 }
}

/// Verified stride-4 SoA AST arena operations and token text helpers.
pub struct AstArena {
    /// Packs 16-bit `kind` and 16-bit `aux` into one `u32` node header word.
    pub static fun packHeader(_ kind: u32, aux: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires kind < 65_536 && aux < 65_536
        ensures (result & 0xFFFF) == kind
        ensures ((result >> 16) & 0xFFFF) == aux
    } {
        (kind & 0xFFFF) | ((aux & 0xFFFF) << 16)
    }

    pub static fun nodeKind(_ ast: Span<u32>, _ id: u32) -> u32 {
        let base: usize = (id as usize) *% 4
        base < ast.count ? (ast[base] & 0xFFFF) : 0
    }

    pub static fun nodeAux(_ ast: Span<u32>, _ id: u32) -> u32 {
        let base: usize = (id as usize) *% 4
        base < ast.count ? ((ast[base] >> 16) & 0xFFFF) : 0
    }

    pub static fun nodeToken(_ ast: Span<u32>, _ id: u32) -> u32 {
        let base: usize = ((id as usize) *% 4) +% 1
        base < ast.count ? ast[base] : 0
    }

    pub static fun nodeA(_ ast: Span<u32>, _ id: u32) -> u32 {
        let base: usize = ((id as usize) *% 4) +% 2
        base < ast.count ? ast[base] : 0
    }

    pub static fun nodeB(_ ast: Span<u32>, _ id: u32) -> u32 {
        let base: usize = ((id as usize) *% 4) +% 3
        base < ast.count ? ast[base] : 0
    }

    /// Initializes parser state (`node_cnt = 1` so node ID `0` is reserved as `NONE`; `st[8..13]` holds secondary error ring when `st.count >= 13`).
    pub static fun initializeState(st: inout Span<u32>) {
        if st.count < 8 { return }
        for k in 0..8 { st[k] = 0 }
        st[1] = 1
        if st.count >= 13 { for k in 8..13 { st[k] = 0 } }
    }

    /// Allocates one AST node in `ast` and returns its 1-based node ID (`0` if full).
    pub static fun alloc(ast: inout Span<u32>, st: inout Span<u32>, kind: u32, aux: u32, tok: u32, a: u32, b: u32) -> u32 {
        if st.count < 4 {
            return 0
        }
        let id: u32 = st[1]
        let base: usize = (id as usize) *% 4
        if base +% 3 >= ast.count {
            return 0
        }
        ast[base] = (kind & 0xFFFF) | ((aux & 0xFFFF) << 16)
        ast[base +% 1] = tok
        ast[base +% 2] = a
        ast[base +% 3] = b
        st[1] = id +% 1
        id
    }

    /// Overwrites `a` and `b` fields of an existing AST node (used for backpatching lists).
    pub static fun patchAb(ast: inout Span<u32>, _ id: u32, a: u32, b: u32) {
        let base: usize = (id as usize) *% 4
        if base +% 3 < ast.count {
            ast[base +% 2] = a
            ast[base +% 3] = b
        }
    }

    /// Appends one `u32` child ID into `extra` and increments `st[2]`.
    pub static fun pushExtra(extra: inout Span<u32>, st: inout Span<u32>, _ val: u32) {
        if st.count < 4 {
            return
        }
        let idx = st[2] as usize
        if idx < extra.count {
            extra[idx] = val
            st[2] = (idx +% 1) as u32
        }
    }

    /// Copies `tmp[0..len]` contiguously into `extra` and returns the starting offset in `extra`.
    pub static fun commitList(extra: inout Span<u32>, st: inout Span<u32>, _ tmp: Span<u32>, count: usize) -> u32 {
        if st.count < 4 {
            return 0
        }
        let start: u32 = st[2]
        let hi: usize = count <= tmp.count ? count : tmp.count
        for i in 0..hi {
            AstArena.pushExtra(&extra, &st, tmp[i])
        }
        start
    }

    /// Returns current token at `st[0]`, or `0` (EOF).
    pub static fun cur(_ tokens: Span<u64>, _ st: Span<u32>) -> u64 {
        let pos: usize = st.count > 0 ? (st[0] as usize) : 0
        pos < tokens.count ? tokens[pos] : 0
    }

    /// Returns token at `st[0] + off`, or `0` (EOF).
    pub static fun peek(_ tokens: Span<u64>, _ st: Span<u32>, _ off: usize) -> u64 {
        let pos: usize = (st.count > 0 ? (st[0] as usize) : 0) +% off
        pos < tokens.count ? tokens[pos] : 0
    }

    /// Advances cursor by 1 and returns the previous token index.
    pub static fun bump(_ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        if st.count < 4 {
            return 0
        }
        let pos: u32 = st[0]
        if (pos as usize) < tokens.count {
            st[0] = pos +% 1
        }
        pos
    }

    /// Records a parse error position (`tok_idx + 1`): primary in `st[3]`, up to 4 distinct secondary errors in `st[9..12]` (`st[8]` count) when `st.count >= 13`.
    pub static fun fail(st: inout Span<u32>) {
        if st.count < 4 { return }
        let tokPlus1: u32 = st[0] +% 1
        if st[3] == 0 {
            st[3] = tokPlus1
            return
        }
        if st.count < 13 || tokPlus1 == st[3] { return }
        let extraN = st[8] as usize
        if extraN >= 4 { return }
        if extraN > 0 && st[8 +% extraN] == tokPlus1 { return }
        st[9 +% extraN] = tokPlus1
        st[8] = (extraN +% 1) as u32
    }

    /// Returns total recorded parse errors (`0` if clean; `1..5` with multi-error recovery when `st.count >= 13`).
    pub static fun errorCount(_ st: Span<u32>) -> u32
    spec { effects no_alloc, no_recursion } {
        if st.count < 4 || st[3] == 0 { return 0 }
        1 +% (st.count >= 13 ? (st[8] <= 4 ? st[8] : 4) : 0)
    }

    /// Returns the `index`-th (`0`-based) recorded parse error token (`tok_idx + 1`, or `0` if out of range).
    pub static fun errorTokenAt(_ st: Span<u32>, index: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if index == 0 { return st.count >= 4 ? st[3] : 0 }
        (st.count >= 13 && index <= 4 && index <= (st[8] as usize)) ? st[8 +% index] : 0
    }

    private static fun isStmtSyncToken(_ tok: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        let k: u8 = tokenKind(tok)
        if k == 0 || k == 34 || k == 40 { return true }
        tokenNewline(tok) && (k == 11 || k == 12 || k == 14 || k == 16 || k == 17 || k == 18 || k == 9)
    }

    /// Advances monotonically to the next statement boundary (`;`, `}`, EOF, or newline statement keyword) for multi-error recovery.
    pub static fun syncToStmtBoundary(_ tokens: Span<u64>, st: inout Span<u32>) {
        if st.count < 4 { return }
        var steps: usize = 0
        while steps < 128 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 128 {
            let cur: u64 = AstArena.cur(tokens, st)
            if steps > 0 && AstArena.isStmtSyncToken(cur) { break }
            if tokenKind(cur) == 34 { break }
            let _x: u32 = AstArena.bump(tokens, &st)
            steps +%= 1
        }
    }

    private static fun isTopDeclSyncToken(_ src: Span<u8>, _ tok: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        let k: u8 = tokenKind(tok)
        k == 0 || k == 2 || k == 3 || k == 4 || k == 5 || k == 6 || k == 7
            || AstArena.tokenIsWord(src, tok, 0x74736574, len: 4)
            || AstArena.tokenIsWord(src, tok, 0x6574697573, len: 5)
    }

    /// Advances monotonically to the next top-level declaration (`pub`/`fun`/`struct`/`enum`/`test`/`suite`/`use`/EOF) for multi-error recovery.
    pub static fun syncToTopDecl(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) {
        if st.count < 4 { return }
        var steps: usize = 0
        while steps < 256 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 256 {
            let cur: u64 = AstArena.cur(tokens, st)
            if steps > 0 && AstArena.isTopDeclSyncToken(src, cur) { break }
            let _x: u32 = AstArena.bump(tokens, &st)
            steps +%= 1
        }
    }

    /// Compares token slice against a little-endian packed ASCII word (`<= 8` bytes).
    pub static fun tokenIsWord(_ src: Span<u8>, _ tok: u64, _ word: u64, len: usize) -> bool {
        if tokenKind(tok) != 25 || tokenLength(tok) != len {
            return false
        }
        let off: usize = tokenOffset(tok)
        if off +% len > src.count {
            return false
        }
        var acc: u64 = 0
        for i in 0..len {
            acc = acc | ((src[off +% i] as u64) << ((i *% 8) as u64))
        }
        acc == word
    }

    /// Whether identifier token `tok` spells the 9-16 byte word packed little-endian into `low` (bytes 0-7) and
    /// `high` (bytes 8 onward).
    pub static fun tokenIsLongWord(_ src: Span<u8>, _ tok: u64, _ low: u64, _ high: u64, len: usize) -> bool {
        if len <= 8 || len > 16 || tokenKind(tok) != 25 || tokenLength(tok) != len {
            return false
        }
        let off: usize = tokenOffset(tok)
        if off +% len > src.count {
            return false
        }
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

    /// Returns `true` iff token `tok`'s slice in `src` equals `word` byte-for-byte (human-readable alternative to hex `tokenIsWord`).
    pub static fun tokenMatches(_ src: Span<u8>, _ tok: u64, _ word: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && word.count <= 256
    } {
        let len: usize = tokenLength(tok)
        if len != word.count {
            return false
        }
        let off: usize = tokenOffset(tok)
        if off > src.count || len > src.count - off {
            return false
        }
        for i in 0..len {
            if src[off + i] != word[i] {
                return false
            }
        }
        true
    }

    /// Computes a deterministic 64-bit FNV-1a hash of a token's source bytes.
    pub static fun tokenHash(_ src: Span<u8>, _ tok: u64) -> u64 { TokHash.fnv64Token(src, tok) }
}

test "AstArena packs headers, allocates stride-4 nodes & matches ASCII words" {
    var ast = Span<u32>(stack: 64)
    var st = Span<u32>(stack: 8)
    AstArena.initializeState(&st)
    let id1: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 7, tok: 3, a: 10, b: 20)
    let id2: u32 = AstArena.alloc(&ast, &st, kind: AstKind.binary, aux: 52, tok: 4, a: id1, b: 99)
    let ok1: bool = id1 == 1 && AstArena.nodeKind(ast, id1) == 30 && AstArena.nodeAux(ast, id1) == 7
    let ok2: bool = id2 == 2 && AstArena.nodeA(ast, id2) == 1 && AstArena.nodeB(ast, id2) == 99
    expect(ok1)
    expect(ok2)
}

test "AstArena matches long identifiers word by word" {
    let src: Span<u8> = [0x55, 0x6E, 0x73, 0x61, 0x66, 0x65, 0x52, 0x61, 0x77, 0x42, 0x75, 0x66, 0x66, 0x65, 0x72]
    let tok: u64 = (25 << 56) | (15 << 32)
    let short: u64 = (25 << 56) | (14 << 32)
    let exact: bool = AstArena.tokenIsLongWord(src, tok, 0x6152656661736E55, 0x72656666754277, len: 15)
    let wrongHigh: bool = AstArena.tokenIsLongWord(src, tok, 0x6152656661736E55, 0x72656666754278, len: 15)
    let wrongLength: bool = AstArena.tokenIsLongWord(src, short, 0x6152656661736E55, 0x72656666754277, len: 15)
    expect(exact)
    expect(!wrongHigh)
    expect(!wrongLength)
}
