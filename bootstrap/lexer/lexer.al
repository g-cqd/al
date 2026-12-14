mod al.bootstrap.lexer.main

use bootstrap.lexer.token
use bootstrap.lexer.scanners

/// Scans `#` or a raw extended-delimiter string `#"..."#` / `#"""..."""#`.
pub fun scanHashOrRaw(_ src: Span<u8>, from start: usize, mut meta: Span<u8>) -> usize {
    let hashes: usize = countHashes(src, from: start)
    if start + hashes < src.count && src[start + hashes] == 0x22 {
        meta[0] = 29; meta[1] = 4
        return scanStringEnd(src, start: start, prefixLength: 0, hashes: hashes, mut meta)
    }
    meta[0] = 43
    start + 1
}

/// Scans a backtick-escaped identifier (`` `type` ``, `` `let` ``, etc.).
pub fun scanBacktickIdentifier(_ src: Span<u8>, from start: usize, mut meta: Span<u8>) -> usize {
    let n: usize = src.count
    var i: usize = start + 1
    for i < n && src[i] != 0x60 && src[i] != 0x0A limit n - i { i += 1 }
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

/// Scans a `\.field` / `\Type.field` keypath or `@tag` directive if present (`0` otherwise).
pub fun scanKeypathOrTag(_ src: Span<u8>, from start: usize, mut meta: Span<u8>) -> usize {
    let n: usize = src.count
    if start + 1 >= n { return 0 }
    let b: u8 = src[start]
    let next: u8 = src[start + 1]
    if b == 0x5C && (next == 0x2E || isUpper(next)) {
        var i: usize = start + 1
        for i < n && (isIdentifierContinue(src[i]) || src[i] == 0x2E) limit n - i { i += 1 }
        meta[0] = 31
        return i
    }
    if b == 0x40 && isIdentifierStart(next) {
        var i: usize = start + 1
        for i < n && isIdentifierContinue(src[i]) limit n - i { i += 1 }
        meta[0] = 32
        return i
    }
    0
}

/// Scans a single non-trivia token starting at `start`, writing `(kind, extra_flags)` into `meta[0..2]`.
pub fun scanSingleToken(_ src: Span<u8>, from start: usize, mut meta: Span<u8>) -> usize {
    let b: u8 = src[start]
    meta[1] = 0
    let delim: u8 = singleDelimiterKind(b)
    if delim != 0 { meta[0] = delim; return start + 1 }
    if b == 0x23 { return scanHashOrRaw(src, from: start, mut meta) }
    if b == 0x22 { meta[0] = 29; return scanStringEnd(src, start: start, prefixLength: 0, hashes: 0, mut meta) }
    if b == 0x27 { meta[0] = 28; return scanCharEnd(src, from: start, mut meta) }
    if b == 0x60 { return scanBacktickIdentifier(src, from: start, mut meta) }
    let kpEnd: usize = scanKeypathOrTag(src, from: start, mut meta)
    if kpEnd != 0 { return kpEnd }
    if isIdentifierStart(b) { return scanIdentifierOrByteString(src, from: start, mut meta) }
    if isDigit(b) { return scanNumberEnd(src, from: start, mut meta) }
    scanDotGtOrOpcode(src, from: start, mut meta)
}

/// Scans an identifier, hard keyword, or `b"..."` / `b#"..."#` byte-string literal.
pub fun scanIdentifierOrByteString(_ src: Span<u8>, from start: usize, mut meta: Span<u8>) -> usize {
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
    for i < n && isIdentifierContinue(src[i]) limit n - i { i += 1 }
    meta[0] = classifyKeywordSWAR(src, start: start, length: i - start)
    i
}

/// Scans `.`, `..`, `..=`, `>`, `>=`, or any operator sequence.
pub fun scanDotGtOrOpcode(_ src: Span<u8>, from start: usize, mut meta: Span<u8>) -> usize {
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
pub fun skipLineComment(_ src: Span<u8>, from start: usize) -> usize {
    let n: usize = src.count
    var i: usize = start + 2
    for i < n && src[i] != 0x0A limit n - i { i += 1 }
    i
}

/// Skips whitespace and `//` or nested `/* */` comments; sets `nl[0] = 1` on newlines.
pub fun skipTrivia(_ src: Span<u8>, from start: usize, mut nl: Span<u8>) -> usize {
    let n: usize = src.count
    var i: usize = start
    for i < n limit n - i {
        let b: u8 = src[i]
        if b == 0x20 || b == 0x09 || b == 0x0D { i += 1; continue }
        if b == 0x0A { nl[0] = 1; i += 1; continue }
        if b == 0x2F && i + 1 < n {
            if src[i + 1] == 0x2F { i = skipLineComment(src, from: i); continue }
            if src[i + 1] == 0x2A { i = skipBlockComment(src, from: i, mut nl); continue }
        }
        break
    }
    i
}

/// Scoped self-hosted lexer facade (`AlLexer.tokenize`).
pub struct AlLexer {
    pub fun tokenize(_ src: Span<u8>, mut out: Span<u64>, mut scratch: Span<u8>) -> usize {
        al_lex_tokenize(src, mut out, mut scratch)
    }
}

/// Entry point: tokenizes UTF-8 `src` into packed 64-bit tokens in `out`, returning count (with EOF).
pub fun al_lex_tokenize(_ src: Span<u8>, mut out: Span<u64>, mut scratch: Span<u8>) -> usize {
    let n: usize = src.count
    let cap: usize = out.count
    var i: usize = 0
    var count: usize = 0
    var firstToken2: bool = true

    for i < n limit n - i {
        scratch[0] = 0 // saw_nl
        let nextI: usize = skipTrivia(src, from: i, mut scratch)
        let sawGap: bool = firstToken2 || nextI > i
        let sawNl: bool = scratch[0] != 0
        i = nextI
        if i >= n {
            if count < cap {
                out[count] = packToken(0, flags: sawNl ? 1 : 0, offset: n, length: 0)
                count += 1
            }
            return count
        }

        let start: usize = i
        i = scanSingleToken(src, from: start, mut scratch)
        let flags: u8 = (sawNl ? 1 : 0) | (sawGap ? 0 : 2) | scratch[1]
        if count < cap {
            out[count] = packToken(scratch[0], flags: flags, offset: start, length: i - start)
            count += 1
        }
        firstToken2 = false
    }

    if count < cap {
        out[count] = packToken(0, flags: 0, offset: n, length: 0)
        count += 1
    }
    count
}
