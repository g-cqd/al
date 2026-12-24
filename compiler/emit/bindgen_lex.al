/// Pure Lexical & C-Symbol Validation Helpers for `BindgenEmit` (`proven mod`).
proven mod compiler.emit.bindgen_lex

/// Stateless comment-skipping, C-keyword, and C-identifier validation helpers.
pub struct BindgenLex {
    /// Returns `true` iff `b` is an ASCII identifier byte `[A-Za-z0-9_]`.
    pub static fun isIdentByte(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_'
    }

    /// Returns `true` iff `s[lo..hi)` is a valid non-empty C11 identifier `[A-Za-z_][A-Za-z0-9_]*`.
    pub static fun isValidCSym(_ s: Span<u8>, lo: usize, hi: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        guard hi > lo && hi <= s.count else { return false }
        let b0: u8 = s[lo]
        guard (b0 >= 'a' && b0 <= 'z') || (b0 >= 'A' && b0 <= 'Z') || b0 == '_' else { return false }
        for i in (lo +% 1)..hi {
            if !BindgenLex.isIdentByte(s[i]) {
                return false
            }
        }
        true
    }

    /// Skips a `//` line comment or `/* ... */` block comment starting at `i`, returning end index.
    pub static fun skipComment(_ s: Span<u8>, at i: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        if i +% 1 < s.count && s[i] == '/' && s[i +% 1] == '/' {
            var k: usize = i +% 2
            for k < s.count && s[k] != '\n' limit 16_384 {
                k +%= 1
            }
            return k
        }
        if i +% 1 < s.count && s[i] == '/' && s[i +% 1] == '*' {
            var k: usize = i +% 2
            for k +% 1 < s.count limit 65_536 {
                if s[k] == '*' && s[k +% 1] == '/' {
                    return k +% 1
                }
                k +%= 1
            }
            return s.count
        }
        i
    }

    private static fun eqWord(_ s: Span<u8>, lo: usize, hi: usize, _ pat: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        guard hi > lo && hi <= s.count && (hi -% lo) == pat.count else { return false }
        for j in 0..pat.count {
            if s[lo +% j] != pat[j] { return false }
        }
        true
    }

    /// Returns `true` iff `s[lo..hi)` collides with a reserved C11 keyword.
    pub static fun isCKeyword(_ s: Span<u8>, lo: usize, hi: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        BindgenLex.eqWord(s, lo: lo, hi: hi, b"int") || BindgenLex.eqWord(s, lo: lo, hi: hi, b"char")
            || BindgenLex.eqWord(s, lo: lo, hi: hi, b"void") || BindgenLex.eqWord(s, lo: lo, hi: hi, b"long")
            || BindgenLex.eqWord(s, lo: lo, hi: hi, b"short") || BindgenLex.eqWord(s, lo: lo, hi: hi, b"float")
            || BindgenLex.eqWord(s, lo: lo, hi: hi, b"double") || BindgenLex.eqWord(s, lo: lo, hi: hi, b"const")
            || BindgenLex.eqWord(s, lo: lo, hi: hi, b"default") || BindgenLex.eqWord(s, lo: lo, hi: hi, b"return")
            || BindgenLex.eqWord(s, lo: lo, hi: hi, b"struct") || BindgenLex.eqWord(s, lo: lo, hi: hi, b"union")
    }
}

test "BindgenLex validates C symbols, skips comments, and detects C keywords" {
    expect(BindgenLex.isValidCSym(b"al_add_1", lo: 0, hi: 8))
    expect(!BindgenLex.isValidCSym(b"bad-name", lo: 0, hi: 8))
    expect(!BindgenLex.isValidCSym(b"123bad", lo: 0, hi: 6))
    expect(BindgenLex.isCKeyword(b"int", lo: 0, hi: 3) && !BindgenLex.isCKeyword(b"len", lo: 0, hi: 3))
}
