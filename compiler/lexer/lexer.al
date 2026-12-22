/// Formally verified Stage-1 production lexer (`proven`, 0 OOB accesses, strict cursor progress).
proven mod al.compiler.lexer.main

use compiler.lexer.scanners
use compiler.lexer.token

/// Scans `#` or a raw extended-delimiter string `#"..."#` / `#"""..."""#`.
pub fun scanHashOrRaw(_ src: Span<u8>, from start: usize, meta: inout Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000 && meta.count >= 2
    ensures result > start && result <= src.count
} {
    let hashes: usize = countHashes(src, from: start)
    if start + hashes < src.count && src[start + hashes] == 0x22 {
        meta[0] = 29
        meta[1] = 4
        return scanStringEnd(src, start: start, prefixLength: 0, hashes: hashes, &meta)
    }
    meta[0] = 43
    start + 1
}

/// Scans a backtick-escaped identifier (`` `type` ``, `` `let` ``, etc.).
pub fun scanBacktickIdentifier(_ src: Span<u8>, from start: usize, meta: inout Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000 && meta.count >= 2
    ensures result > start && result <= src.count
} {
    let n: usize = src.count
    var i: usize = start + 1
    for i < n && src[i] != 0x60 && src[i] != 0x0A invariant i > start && i <= n limit n - i {
        i += 1
    }
    if i >= n || src[i] != 0x60 {
        meta[0] = 86
        return i
    }
    if i == start + 1 {
        meta[0] = 86
        return i + 1
    }
    meta[0] = 25
    i + 1
}

pub fun scanKeypathEnd(_ src: Span<u8>, from start: usize) -> usize
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000
    ensures result > start && result <= src.count
} {
    let n: usize = src.count
    var i: usize = start + 1
    for i < n && (isIdentifierContinue(src[i]) || src[i] == 0x2E) invariant i > start && i <= n limit n - i {
        i += 1
    }
    i
}

pub fun scanTagEnd(_ src: Span<u8>, from start: usize) -> usize
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000
    ensures result > start && result <= src.count
} {
    let n: usize = src.count
    var i: usize = start + 1
    for i < n && isIdentifierContinue(src[i]) invariant i > start && i <= n limit n - i {
        i += 1
    }
    i
}

/// Scans a `\.field` / `\Type.field` keypath, `@tag` directive, or `$prop` projected-value identifier (`0` otherwise).
pub fun scanKeypathOrTag(_ src: Span<u8>, from start: usize, meta: inout Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000 && meta.count >= 2
    ensures result == 0 || (result > start && result <= src.count)
} {
    if start + 1 >= src.count {
        return 0
    }
    let b: u8 = src[start]
    let next: u8 = src[start + 1]
    if b == 0x5C && (next == 0x2E || isUpper(next)) {
        meta[0] = 31
        return scanKeypathEnd(src, from: start)
    }
    if b == 0x40 && isIdentifierStart(next) {
        meta[0] = 32
        return scanTagEnd(src, from: start)
    }
    if b == 0x24 && isIdentifierStart(next) {
        meta[0] = 25
        return scanTagEnd(src, from: start)
    }
    0
}

pub fun scanLiteral(_ src: Span<u8>, from start: usize, meta: inout Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000 && meta.count >= 2
    ensures result == 0 || (result > start && result <= src.count)
} {
    let b: u8 = src[start]
    if b == 0x23 {
        return scanHashOrRaw(src, from: start, &meta)
    }
    if b == 0x22 {
        meta[0] = 29
        return scanStringEnd(src, start: start, prefixLength: 0, hashes: 0, &meta)
    }
    if b == 0x27 {
        meta[0] = 28
        return scanCharEnd(src, from: start, &meta)
    }
    if b == 0x60 {
        return scanBacktickIdentifier(src, from: start, &meta)
    }
    scanKeypathOrTag(src, from: start, &meta)
}

/// Scans an identifier starting at `start`, returning its end offset via 1-load `asciiClass` LUT loop.
pub fun scanIdentEnd(_ src: Span<u8>, from start: usize) -> usize
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000
    ensures result > start && result <= src.count
} {
    let n: usize = src.count
    var i: usize = start + 1
    for i < n && asciiClass(src[i]) <= 1 invariant i > start && i <= n limit n - i {
        i += 1
    }
    i
}

/// Scans an identifier, hard keyword, or `b"..."` / `b#"..."#` byte-string literal.
pub fun scanIdentifierOrByteString(_ src: Span<u8>, from start: usize, meta: inout Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000 && meta.count >= 2
    ensures result > start && result <= src.count
} {
    let n: usize = src.count
    if src[start] == 0x62 && start + 1 < n && (src[start + 1] == 0x22 || src[start + 1] == 0x23) {
        let hashes: usize = countHashes(src, from: start + 1)
        if start + 1 + hashes < n && src[start + 1 + hashes] == 0x22 {
            meta[0] = 30
            meta[1] = hashes > 0 ? 4 : 0
            return scanStringEnd(src, start: start, prefixLength: 1, hashes: hashes, &meta)
        }
    }
    let end: usize = scanIdentEnd(src, from: start)
    meta[0] = classifyKeywordSWAR(src, start: start, length: end - start)
    end
}

/// Scans `>>=`, `>=`, or `>` starting at `start` (keeping `>>` split for nested generic closers).
pub fun scanGtOp(_ src: Span<u8>, from start: usize, meta: inout Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000 && meta.count >= 1
    ensures result > start && result <= src.count
} {
    let n: usize = src.count
    if start + 2 < n && src[start + 1] == 0x3E && src[start + 2] == 0x3D {
        meta[0] = 96
        return start + 3
    }
    let isGe: bool = start + 1 < n && src[start + 1] == 0x3D
    meta[0] = isGe ? 51 : 46
    isGe ? start + 2 : start + 1
}

/// Scans `.`, `..`, `..=`, `>`, `>=`, `>>=`, or any operator sequence.
pub fun scanDotGtOrOpcode(_ src: Span<u8>, from start: usize, meta: inout Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000 && meta.count >= 2
    ensures result > start && result <= src.count
} {
    let n: usize = src.count
    let b: u8 = src[start]
    if b == 0x2E {
        if start + 1 < n && src[start + 1] == 0x2E {
            let isEquals: bool = start + 2 < n && src[start + 2] == 0x3D
            meta[0] = isEquals ? 77 : 76
            return isEquals ? start + 3 : start + 2
        }
        meta[0] = 42
        return start + 1
    }
    if b == 0x3E {
        return scanGtOp(src, from: start, &meta)
    }
    scanOpcodeEnd(src, from: start, &meta)
}

/// Skips a `//` line comment starting at `start`.
pub fun skipLineComment(_ src: Span<u8>, from start: usize) -> usize
spec {
    effects no_alloc, no_recursion
    requires start <= 1_000_000_000 && start + 2 <= src.count && src.count <= 1_000_000_000
    ensures result >= start + 2 && result <= src.count
} {
    let n: usize = src.count
    var i: usize = start + 2
    for i < n && src[i] != 0x0A invariant i >= start + 2 && i <= n limit n - i {
        i += 1
    }
    i
}

pub fun stepTrivia(_ src: Span<u8>, at i: usize, nl: inout Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires i < src.count && src.count <= 1_000_000_000 && nl.count >= 2
    ensures result >= i && result <= src.count
} {
    let n: usize = src.count
    let b: u8 = src[i]
    if b == 0x20 || b == 0x09 || b == 0x0D {
        return i + 1
    }
    if b == 0x0A {
        nl[0] = 1
        return i + 1
    }
    if b == 0x2F && i + 1 < n {
        if src[i + 1] == 0x2F {
            return skipLineComment(src, from: i)
        }
        if src[i + 1] == 0x2A {
            return skipBlockComment(src, from: i, &nl)
        }
    }
    i
}

/// Skips whitespace and `//` or nested `/* */` comments; sets `nl[0] = 1` on newlines and `nl[1] = 1` on unclosed block comment.
pub fun skipTrivia(_ src: Span<u8>, from start: usize, nl: inout Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires start <= src.count && src.count <= 1_000_000_000 && nl.count >= 2
    ensures result >= start && result <= src.count
} {
    let n: usize = src.count
    var i: usize = start
    for i < n invariant i >= start && i <= n limit n - i {
        if i + 4 <= n && ((src[i] ^ 0x20) | (src[i + 1] ^ 0x20) | (src[i + 2] ^ 0x20) | (src[i + 3] ^ 0x20)) == 0 {
            i = i + 4
            continue
        }
        let next: usize = stepTrivia(src, at: i, &nl)
        if next == i {
            return i
        }
        i = next
    }
    i
}

pub fun appendPackedToken(out: inout Span<u64>, count: usize, kind: u8, flags: u8, offset: usize, length: usize) -> usize
spec {
    effects no_alloc, no_recursion
    requires count <= out.count && out.count <= 1_000_000_000
    ensures result <= out.count
} {
    if count < out.count {
        out[count] = packToken(kind, flags: flags, offset: offset, length: length)
        return count + 1
    }
    count
}

/// Scoped self-hosted lexer facade (`AlLexer.tokenize`).
pub struct AlLexer {
    pub static fun tokenize(_ src: Span<u8>, out: inout Span<u64>, scratch: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && out.count <= 1_000_000_000 && scratch.count >= 2
        ensures result <= out.count
    } {
        al_lex_tokenize(src, &out, &scratch)
    }
}

/// Scans a cold token (digit, literal, `b"..."`, or operator) into `(kind << 56) | (extraFlags << 52) | endOffset`.
pub fun scanSlowTokenPacked(_ src: Span<u8>, from start: usize, cls: u8) -> u64
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000
    ensures (result & 0xFFFFFFFF) > (start as u64) && (result & 0xFFFFFFFF) <= (src.count as u64)
} {
    var meta = Span<u8>(stack: 2)
    var end: usize = start + 1
    if cls == 0 {
        end = scanIdentifierOrByteString(src, from: start, &meta)
    }
    else if cls == 1 {
        end = scanNumberEnd(src, from: start, &meta)
    }
    else {
        let specialEnd: usize = scanLiteral(src, from: start, &meta)
        end = specialEnd != 0 ? specialEnd : scanDotGtOrOpcode(src, from: start, &meta)
    }
    ((meta[0] as u64) << 56) | (((meta[1] & 0x0F) as u64) << 52) | ((end as u64) & 0xFFFFFFFF)
}

/// Fast-path token scanner returning `(kind << 56) | (extraFlags << 52) | endOffset` in 1 register.
pub fun scanAnyTokenPacked(_ src: Span<u8>, from start: usize, byte b: u8, cls: u8) -> u64
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000
    ensures (result & 0xFFFFFFFF) > (start as u64) && (result & 0xFFFFFFFF) <= (src.count as u64)
} {
    if cls == 0 && b != 0x62 {
        let end: usize = scanIdentEnd(src, from: start)
        let len: usize = end - start
        let kind: u8 = (len >= 2 && len <= 7 && b >= 0x61 && b <= 0x77)
        ? classifyKeywordSWAR(src, start: start, length: len)
        : 25
        return ((kind as u64) << 56) | ((end as u64) & 0xFFFFFFFF)
    }
    if cls >= 33 && cls <= 41 {
        return ((cls as u64) << 56) | (((start + 1) as u64) & 0xFFFFFFFF)
    }
    scanSlowTokenPacked(src, from: start, cls: cls)
}

/// Trivia skipper returning packed `(sawNl << 56) | (unclosed << 52) | nextI` in 1 register.
/// Fast-paths a single ASCII space (`cls == 128` followed by non-trivia) with zero stack writes.
pub fun skipTriviaPacked(_ src: Span<u8>, from start: usize, cls: u8) -> u64
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000
    ensures (result & 0xFFFFFFFF) >= (start as u64) && (result & 0xFFFFFFFF) <= (src.count as u64)
} {
    if cls == 128 {
        let s1: usize = start + 1
        if s1 >= src.count || asciiClass(src[s1]) < 128 {
            return (s1 as u64) & 0xFFFFFFFF
        }
    }
    var nl = Span<u8>(stack: 2)
    let nextI: usize = skipTrivia(src, from: start, &nl)
    let nlBit: u64 = nl[0] != 0 ? (1 as u64) << 56 : 0
    let unclosedBit: u64 = nl[1] != 0 ? (1 as u64) << 52 : 0
    nlBit | unclosedBit | ((nextI as u64) & 0xFFFFFFFF)
}

/// Emits an invalid unclosed-comment token followed by EOF.
pub fun emitUnclosedComment(out: inout Span<u64>, count: usize, sawNl: bool, start: usize, end: usize, total: usize) -> usize
spec {
    effects no_alloc, no_recursion
    requires count <= out.count && out.count <= 1_000_000_000 && start <= end && end <= total
    ensures result <= out.count
} {
    let c1: usize = appendPackedToken(&out, count: count, kind: 86, flags: sawNl ? 1 : 0, offset: start, length: end - start)
    appendPackedToken(&out, count: c1, kind: 0, flags: 0, offset: total, length: 0)
}

/// Skips a `#!...` shebang line at byte 0 (`proven`, `no_alloc`).
pub fun skipShebang(_ src: Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires src.count <= 1_000_000_000
    ensures result <= src.count
} {
    let n: usize = src.count
    if n < 2 || src[0] != 0x23 || src[1] != 0x21 {
        return 0
    }
    var i: usize = 2
    for i < n && src[i] != 0x0A invariant i <= n limit n - i {
        i += 1
    }
    i
}

/// Entry point: tokenizes UTF-8 `src` into packed 64-bit tokens in `out`, returning count (with EOF).
pub fun al_lex_tokenize(_ src: Span<u8>, out: inout Span<u64>, scratch: inout Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires src.count <= 1_000_000_000 && out.count <= 1_000_000_000 && scratch.count >= 2
    ensures result <= out.count
} {
    let n: usize = src.count
    let _unusedScratch: usize = scratch.count
    var i: usize = skipShebang(src)
    var count: usize = 0
    var firstToken2 = true

    for i < n invariant i <= n && count <= out.count limit n - i {
        let triviaStart: usize = i
        var b: u8 = src[i]
        var cls: u8 = asciiClass(b)
        var sawNl = false
        if cls >= 128 {
            let tr: u64 = skipTriviaPacked(src, from: i, cls: cls)
            let nextI = (tr & 0xFFFFFFFF) as usize
            sawNl = ((tr >> 56) & 1) != 0
            if ((tr >> 52) & 1) != 0 {
                return emitUnclosedComment(&out, count: count, sawNl: sawNl, start: triviaStart, end: nextI, total: n)
            }
            i = nextI
            if i >= n {
                return appendPackedToken(&out, count: count, kind: 0, flags: sawNl ? 1 : 0, offset: n, length: 0)
            }
            b = src[i]
            cls = asciiClass(b)
        }
        let tok: u64 = scanAnyTokenPacked(src, from: i, byte: b, cls: cls)
        let end = (tok & 0xFFFFFFFF) as usize
        let flags: u8 = (sawNl ? 1 : 0) | ((firstToken2 || i > triviaStart) ? 0 : 2) | (((tok >> 52) & 0x0F) as u8)
        count = appendPackedToken(&out, count: count, kind: ((tok >> 56) & 0xFF) as u8, flags: flags, offset: i, length: end - i)
        i = end
        firstToken2 = false
    }

    appendPackedToken(&out, count: count, kind: 0, flags: 0, offset: n, length: 0)
}

test "al_lex_tokenize lexes function declaration, comments, and flags unclosed block comments" {
    let src: Span<u8> = "pub fun add(_ x: u64) -> u64 { x + 1 }\n"
    var out = Span<u64>(stack: 64)
    var scratch = Span<u8>(stack: 4)
    let cnt: usize = al_lex_tokenize(src, &out, &scratch)
    expect(cnt > 10 && ((out[cnt - 1] >> 56) & 0xFF) == 0)
    let bad: Span<u8> = "let x = /* unclosed"
    let badCnt: usize = al_lex_tokenize(bad, &out, &scratch)
    expect(badCnt >= 2 && ((out[badCnt - 2] >> 56) & 0xFF) == 86)
}
