/// Formally verified Stage-1 production lexer (`proven`, 0 OOB accesses, strict cursor progress).
proven mod al.bootstrap.lexer.main

use bootstrap.lexer.token
use bootstrap.lexer.scanners

/// Scans `#` or a raw extended-delimiter string `#"..."#` / `#"""..."""#`.
pub fun scanHashOrRaw(_ src: Span<u8>, from start: usize, mut meta: Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000 && meta.count >= 2
    ensures  result > start && result <= src.count
} {
    let hashes: usize = countHashes(src, from: start)
    if start + hashes < src.count && src[start + hashes] == 0x22 {
        meta[0] = 29; meta[1] = 4
        return scanStringEnd(src, start: start, prefixLength: 0, hashes: hashes, mut meta)
    }
    meta[0] = 43
    start + 1
}

/// Scans a backtick-escaped identifier (`` `type` ``, `` `let` ``, etc.).
pub fun scanBacktickIdentifier(_ src: Span<u8>, from start: usize, mut meta: Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000 && meta.count >= 2
    ensures  result > start && result <= src.count
} {
    let n: usize = src.count
    var i: usize = start + 1
    for i < n && src[i] != 0x60 && src[i] != 0x0A invariant i > start && i <= n limit n - i { i += 1 }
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
    ensures  result > start && result <= src.count
} {
    let n: usize = src.count
    var i: usize = start + 1
    for i < n && (isIdentifierContinue(src[i]) || src[i] == 0x2E) invariant i > start && i <= n limit n - i { i += 1 }
    i
}

pub fun scanTagEnd(_ src: Span<u8>, from start: usize) -> usize
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000
    ensures  result > start && result <= src.count
} {
    let n: usize = src.count
    var i: usize = start + 1
    for i < n && isIdentifierContinue(src[i]) invariant i > start && i <= n limit n - i { i += 1 }
    i
}

/// Scans a `\.field` / `\Type.field` keypath or `@tag` directive if present (`0` otherwise).
pub fun scanKeypathOrTag(_ src: Span<u8>, from start: usize, mut meta: Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000 && meta.count >= 2
    ensures  result == 0 || (result > start && result <= src.count)
} {
    if start + 1 >= src.count { return 0 }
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
    0
}

pub fun scanLiteral(_ src: Span<u8>, from start: usize, mut meta: Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000 && meta.count >= 2
    ensures  result == 0 || (result > start && result <= src.count)
} {
    let b: u8 = src[start]
    if b == 0x23 { return scanHashOrRaw(src, from: start, mut meta) }
    if b == 0x22 { meta[0] = 29; return scanStringEnd(src, start: start, prefixLength: 0, hashes: 0, mut meta) }
    if b == 0x27 { meta[0] = 28; return scanCharEnd(src, from: start, mut meta) }
    if b == 0x60 { return scanBacktickIdentifier(src, from: start, mut meta) }
    scanKeypathOrTag(src, from: start, mut meta)
}

/// Scans a single non-trivia token starting at `start`, writing `(kind, extra_flags)` into `meta[0..2]`.
pub fun scanSingleToken(_ src: Span<u8>, from start: usize, mut meta: Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000 && meta.count >= 2
    ensures  result > start && result <= src.count
} {
    meta[1] = 0
    let b: u8 = src[start]
    let delim: u8 = singleDelimiterKind(b)
    if delim != 0 { meta[0] = delim; return start + 1 }
    let specialEnd: usize = scanLiteral(src, from: start, mut meta)
    if specialEnd != 0 { return specialEnd }
    if isIdentifierStart(b) { return scanIdentifierOrByteString(src, from: start, mut meta) }
    if isDigit(b) { return scanNumberEnd(src, from: start, mut meta) }
    scanDotGtOrOpcode(src, from: start, mut meta)
}

/// Scans an identifier, hard keyword, or `b"..."` / `b#"..."#` byte-string literal.
pub fun scanIdentifierOrByteString(_ src: Span<u8>, from start: usize, mut meta: Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000 && meta.count >= 2
    ensures  result > start && result <= src.count
} {
    let n: usize = src.count
    if src[start] == 0x62 && start + 1 < n && (src[start + 1] == 0x22 || src[start + 1] == 0x23) {
        let hashes: usize = countHashes(src, from: start + 1)
        if start + 1 + hashes < n && src[start + 1 + hashes] == 0x22 {
            meta[0] = 30
            meta[1] = hashes > 0 ? 4 : 0
            return scanStringEnd(src, start: start, prefixLength: 1, hashes: hashes, mut meta)
        }
    }
    var i: usize = start + 1
    for i < n && isIdentifierContinue(src[i]) invariant i > start && i <= n limit n - i { i += 1 }
    meta[0] = classifyKeywordSWAR(src, start: start, length: i - start)
    i
}

/// Scans `.`, `..`, `..=`, `>`, `>=`, or any operator sequence.
pub fun scanDotGtOrOpcode(_ src: Span<u8>, from start: usize, mut meta: Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000 && meta.count >= 2
    ensures  result > start && result <= src.count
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
        let isGe: bool = start + 1 < n && src[start + 1] == 0x3D
        meta[0] = isGe ? 51 : 46
        return isGe ? start + 2 : start + 1
    }
    scanOpcodeEnd(src, from: start, mut meta)
}

/// Skips a `//` line comment starting at `start`.
pub fun skipLineComment(_ src: Span<u8>, from start: usize) -> usize
spec {
    effects no_alloc, no_recursion
    requires start <= 1_000_000_000 && start + 2 <= src.count && src.count <= 1_000_000_000
    ensures  result >= start + 2 && result <= src.count
} {
    let n: usize = src.count
    var i: usize = start + 2
    for i < n && src[i] != 0x0A invariant i >= start + 2 && i <= n limit n - i { i += 1 }
    i
}

pub fun stepTrivia(_ src: Span<u8>, at i: usize, mut nl: Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires i < src.count && src.count <= 1_000_000_000 && nl.count >= 2
    ensures  result >= i && result <= src.count
} {
    let n: usize = src.count
    let b: u8 = src[i]
    if b == 0x20 || b == 0x09 || b == 0x0D { return i + 1 }
    if b == 0x0A { nl[0] = 1; return i + 1 }
    if b == 0x2F && i + 1 < n {
        if src[i + 1] == 0x2F { return skipLineComment(src, from: i) }
        if src[i + 1] == 0x2A { return skipBlockComment(src, from: i, mut nl) }
    }
    i
}

/// Skips whitespace and `//` or nested `/* */` comments; sets `nl[0] = 1` on newlines and `nl[1] = 1` on unclosed block comment.
pub fun skipTrivia(_ src: Span<u8>, from start: usize, mut nl: Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires start <= src.count && src.count <= 1_000_000_000 && nl.count >= 2
    ensures  result >= start && result <= src.count
} {
    let n: usize = src.count
    var i: usize = start
    for i < n invariant i >= start && i <= n limit n - i {
        let next: usize = stepTrivia(src, at: i, mut nl)
        if next == i { return i }
        i = next
    }
    i
}

pub fun appendPackedToken(mut out: Span<u64>, count: usize, kind: u8, flags: u8, offset: usize, length: usize) -> usize
spec {
    effects no_alloc, no_recursion
    requires count <= out.count && out.count <= 1_000_000_000
    ensures  result <= out.count
} {
    if count < out.count {
        out[count] = packToken(kind, flags: flags, offset: offset, length: length)
        return count + 1
    }
    count
}

/// Scoped self-hosted lexer facade (`AlLexer.tokenize`).
pub struct AlLexer {
    pub fun tokenize(_ src: Span<u8>, mut out: Span<u64>, mut scratch: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && out.count <= 1_000_000_000 && scratch.count >= 2
        ensures  result <= out.count
    } {
        al_lex_tokenize(src, mut out, mut scratch)
    }
}

/// Entry point: tokenizes UTF-8 `src` into packed 64-bit tokens in `out`, returning count (with EOF).
pub fun al_lex_tokenize(_ src: Span<u8>, mut out: Span<u64>, mut scratch: Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires src.count <= 1_000_000_000 && out.count <= 1_000_000_000 && scratch.count >= 2
    ensures  result <= out.count
} {
    let n: usize = src.count
    var i: usize = 0
    var count: usize = 0
    var firstToken2: bool = true

    for i < n invariant i <= n && count <= out.count limit n - i {
        scratch[0] = 0 // saw_nl
        scratch[1] = 0 // unclosed block comment
        let nextI: usize = skipTrivia(src, from: i, mut scratch)
        let sawGap: bool = firstToken2 || nextI > i
        let sawNl: bool = scratch[0] != 0
        let unclosedComment: bool = scratch[1] != 0
        if unclosedComment {
            count = appendPackedToken(mut out, count: count, kind: 86, flags: sawNl ? 1 : 0, offset: i, length: nextI - i)
            return appendPackedToken(mut out, count: count, kind: 0, flags: 0, offset: n, length: 0)
        }
        i = nextI
        if i >= n {
            return appendPackedToken(mut out, count: count, kind: 0, flags: sawNl ? 1 : 0, offset: n, length: 0)
        }

        let start: usize = i
        i = scanSingleToken(src, from: start, mut scratch)
        let flags: u8 = (sawNl ? 1 : 0) | (sawGap ? 0 : 2) | scratch[1]
        count = appendPackedToken(mut out, count: count, kind: scratch[0], flags: flags, offset: start, length: i - start)
        firstToken2 = false
    }

    appendPackedToken(mut out, count: count, kind: 0, flags: 0, offset: n, length: 0)
}
