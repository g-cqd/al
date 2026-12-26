/// Single Source of Truth for Deterministic FNV-1a 64-bit & 32-bit Token/Slice Hashing (`proven mod`, `t809`).
///
/// Consolidates duplicate private FNV-1a token/slice hashers across `compiler/ast/`, `compiler/sema/`,
/// and `compiler/verify/` (`0xCBF2_9CE4_8422_2325` / `0x0000_0100_0000_01B3` for 64-bit,
/// `2166136261` / `16777619` for 32-bit), `no_alloc`, `no_recursion`, C11-seed-safe.
proven mod compiler.ast.tok_hash

use compiler.parser.cursor

/// Pure zero-allocation FNV-1a token, slice, and byte-stream hashing primitives.
pub struct TokHash {
    /// Canonical 64-bit FNV-1a offset basis (`14_695_981_039_346_656_037`).
    pub static var basis64: u64 { 0xCBF2_9CE4_8422_2325 }
    /// Canonical 64-bit FNV-1a prime (`1_099_511_628_211`).
    pub static var prime64: u64 { 0x0000_0100_0000_01B3 }
    /// Canonical 32-bit FNV-1a offset basis (`0x811C_9DC5`).
    pub static var basis32: u32 { 2166136261 }
    /// Canonical 32-bit FNV-1a prime (`0x0100_0193`).
    pub static var prime32: u32 { 16777619 }

    /// Mixes one byte into an in-progress 64-bit FNV-1a accumulator.
    pub static fun fnv64Mix(_ h: u64, _ byte: u8) -> u64
    spec { effects no_alloc, no_recursion } {
        (h ^ (byte as u64)) *% 0x0000_0100_0000_01B3
    }

    /// Continues a 64-bit FNV-1a accumulator `h` over `src[off ..< off + len]` (bounds-safe).
    pub static fun fnv64Continue(_ hIn: u64, _ src: Span<u8>, off: usize, len: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        var h: u64 = hIn
        for i in 0..len {
            if off +% i < src.count {
                h = (h ^ (src[off +% i] as u64)) *% 0x0000_0100_0000_01B3
            }
        }
        h
    }

    /// Computes 64-bit FNV-1a over `src[off ..< off + len]`.
    pub static fun fnv64Slice(_ src: Span<u8>, off: usize, len: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        TokHash.fnv64Continue(0xCBF2_9CE4_8422_2325, src, off: off, len: len)
    }

    /// Computes 64-bit FNV-1a over a packed token's source slice.
    pub static fun fnv64Token(_ src: Span<u8>, _ tok: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        TokHash.fnv64Slice(src, off: tokenOffset(tok), len: tokenLength(tok))
    }

    /// Continues a 64-bit FNV-1a accumulator over `tokens[tokIdx]` (no-op if out of bounds).
    pub static fun fnv64ContinueTokenAt(_ hIn: u64, _ src: Span<u8>, _ tokens: Span<u64>, _ tokIdx: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        let ti = tokIdx as usize
        if ti >= tokens.count { return hIn }
        let t: u64 = tokens[ti]
        TokHash.fnv64Continue(hIn, src, off: tokenOffset(t), len: tokenLength(t))
    }

    /// Computes 64-bit FNV-1a over `tokens[tokIdx]` (`0` if out of bounds).
    pub static fun fnv64TokenAt(_ src: Span<u8>, _ tokens: Span<u64>, _ tokIdx: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        let ti = tokIdx as usize
        ti >= tokens.count ? 0 : TokHash.fnv64Token(src, tokens[ti])
    }

    /// Computes 64-bit FNV-1a over a NUL-terminated C string `s`.
    pub static fun fnv64Cstr(_ s: Str) -> u64
    spec { effects unsafe, no_alloc, no_recursion } {
        var h: u64 = 0xCBF2_9CE4_8422_2325
        let p = s as *u8
        var i: usize = 0
        while i < 65_536 limit 65_536 {
            let b: u8 = unsafe { p[i] }
            if b == 0 { break }
            h = (h ^ (b as u64)) *% 0x0000_0100_0000_01B3
            i +%= 1
        }
        h
    }

    /// Computes 32-bit FNV-1a over `src[off ..< off + len]`.
    pub static fun fnv32Slice(_ src: Span<u8>, off: usize, len: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        var h: u32 = 2166136261
        for i in 0..len {
            if off +% i < src.count {
                h = (h ^ (src[off +% i] as u32)) *% 16777619
            }
        }
        h
    }

    /// Computes 32-bit FNV-1a over a packed token's source slice.
    pub static fun fnv32Token(_ src: Span<u8>, _ tok: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        TokHash.fnv32Slice(src, off: tokenOffset(tok), len: tokenLength(tok))
    }

    /// Computes 32-bit FNV-1a over `tokens[tokIdx]` (`fallback` if out of bounds).
    pub static fun fnv32TokenAt(_ src: Span<u8>, _ tokens: Span<u64>, _ tokIdx: u32, fallback: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let ti = tokIdx as usize
        ti >= tokens.count ? fallback : TokHash.fnv32Token(src, tokens[ti])
    }
}

test "TokHash computes bit-exact FNV-1a 64-bit and 32-bit hashes across slices, tokens, and C strings" {
    let s: Span<u8> = b"hello.world"
    let hSlice: u64 = TokHash.fnv64Slice(s, off: 0, len: 11)
    let hSplit: u64 = TokHash.fnv64Continue(TokHash.fnv64Mix(TokHash.fnv64Slice(s, off: 0, len: 5), '.'), s, off: 6, len: 5)
    let hCstr: u64 = unsafe { TokHash.fnv64Cstr("hello.world") }
    expect(hSlice == hSplit && hSlice == hCstr && hSlice != 0)

    let tok: u64 = ((25 as u64) << 56) | ((5 as u64) << 32) | 6
    expect(TokHash.fnv64Token(s, tok) == TokHash.fnv64Slice(s, off: 6, len: 5))
    expect(TokHash.fnv32Token(s, tok) == TokHash.fnv32Slice(s, off: 6, len: 5))
    expect(TokHash.fnv32Slice(b"result", off: 0, len: 6) == 0x0A37_7624)
}
