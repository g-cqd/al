/// Formally verified bounded lexer scanners (`proven`, 0 OOB accesses, 0 overflows, guaranteed progress).
proven mod al.compiler.lexer.scanners

use compiler.lexer.token

/// Counts consecutive `#` delimiter bytes starting at `start`.
pub fun countHashes(_ src: Span<u8>, from start: usize) -> usize
spec {
    effects no_alloc, no_recursion
    requires start <= src.count && src.count <= 1_000_000_000
    ensures result <= src.count - start && start + result <= src.count
} {
    let n: usize = src.count
    var i: usize = start
    while i < n && src[i] == 0x23 invariant i >= start && i <= n limit n - i {
        i += 1
    }
    i - start
}

/// Skips nested `/* ... */` block comment starting at `start`; sets `nl[0] = 1` if newline seen.
pub fun skipBlockComment(_ src: Span<u8>, from start: usize, nl: inout Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires start <= 1_000_000_000 && start + 2 <= src.count && src.count <= 1_000_000_000 && nl.count >= 2
    ensures result >= start + 2 && result <= src.count
} {
    let n: usize = src.count
    var i: usize = start + 2
    var depth: usize = 1
    while i < n && depth > 0 invariant i >= start + 2 && i <= n limit n - i {
        if src[i] == 0x0A {
            nl[0] = 1
        }
        if i + 1 < n && src[i] == 0x2F && src[i + 1] == 0x2A {
            depth +%= 1
            i += 2
        } else if i + 1 < n && src[i] == 0x2A && src[i + 1] == 0x2F {
            depth -%= 1
            i += 2
        } else {
            i += 1
        }
    }
    if depth > 0 {
        nl[1] = 1
    }
    i
}

/// Returns `true` if `src[at..]` begins a string interpolation matching `hashes` `#`s.
pub fun matchesInterp(_ src: Span<u8>, at pos: usize, hashes: usize) -> bool
spec {
    effects no_alloc, no_recursion
    requires pos <= src.count && hashes <= src.count && src.count <= 1_000_000_000
} {
    let needed: usize = 2 + hashes
    if pos + needed > src.count || src[pos + 1 + hashes] != 0x28 {
        return false
    }
    if hashes == 0 {
        return true
    }
    for h in 1..=hashes {
        if src[pos + h] != 0x23 {
            return false
        }
    }
    true
}

/// Skips balanced `(...)` inside a string interpolation starting just after `(`, honoring nested `"..."` string literals.
pub fun skipInterpParens(_ src: Span<u8>, from start: usize) -> usize
spec {
    effects no_alloc, no_recursion
    requires start <= src.count && src.count <= 1_000_000_000
    ensures result >= start && result <= src.count
} {
    let n: usize = src.count
    var i: usize = start
    var depth: usize = 1
    var inStr = false
    while i < n && depth > 0 invariant i >= start && i <= n limit n - i {
        let ch: u8 = src[i]
        if inStr {
            if ch == 0x5C && i + 1 < n {
                i += 2
                continue
            }
            if ch == 0x22 {
                inStr = false
            }
        } else if ch == 0x22 {
            inStr = true
        } else if ch == 0x28 {
            depth +%= 1
        } else if ch == 0x29 {
            depth -%= 1
        }
        i += 1
    }
    i
}

/// Returns `true` if `src[at..]` matches `qCount` quotes followed by `hashes` `#` bytes.
pub fun matchesCloseDelimiter(_ src: Span<u8>, at pos: usize, qCount: usize, hashes: usize) -> bool
spec {
    effects no_alloc, no_recursion
    requires pos <= src.count && qCount <= 3 && hashes <= src.count && src.count <= 1_000_000_000
} {
    if pos + qCount + hashes > src.count {
        return false
    }
    for q in 0..qCount {
        if src[pos + q] != 0x22 {
            return false
        }
    }
    for h in 0..hashes {
        if src[pos + qCount + h] != 0x23 {
            return false
        }
    }
    true
}

/// Returns `true` if `src[q..]` begins a triple-quoted multiline string `"""`.
pub fun isTripleQuote(_ src: Span<u8>, at q: usize) -> bool
spec {
    effects no_alloc, no_recursion
    requires q <= src.count && src.count <= 1_000_000_000
} {
    q + 2 < src.count && src[q] == 0x22 && src[q + 1] == 0x22 && src[q + 2] == 0x22
}

pub fun stepStringEscape(
    _ src: Span<u8>, at i: usize, hashes: usize, meta: inout Span<u8>
) -> usize
spec {
    effects no_alloc, no_recursion
    requires i < src.count && hashes <= src.count && src.count <= 1_000_000_000 && meta.count >= 2
    ensures result > i && result <= src.count
} {
    let n: usize = src.count
    if matchesInterp(src, at: i, hashes: hashes) {
        meta[1] |= 8
        let nextPos: usize = i + 2 + hashes
        return nextPos <= n ? skipInterpParens(src, from: nextPos) : n
    }
    if hashes == 0 && i + 1 < n {
        meta[1] |= 8
        return i + 2
    }
    i + 1
}

/// Scans a normal, raw (`#"..."#`), multiline (`"""`), or byte (`b"..."`) string literal.
pub fun scanStringEnd(
    _ src: Span<u8>, start: usize, prefixLength: usize, hashes: usize, meta: inout Span<u8>
) -> usize
spec {
    effects no_alloc, no_recursion
    requires start <= src.count && prefixLength <= 1 && hashes <= src.count && start + prefixLength + hashes < src.count
    requires src.count <= 1_000_000_000 && meta.count >= 2
    ensures result > start && result <= src.count
} {
    let n: usize = src.count
    let q: usize = start + prefixLength + hashes
    let isTriple: bool = isTripleQuote(src, at: q)
    let qCount: usize = isTriple ? 3 : 1
    var i: usize = q + qCount
    if i > n {
        return n
    }

    while i < n invariant i > start && i <= n limit n - i {
        let ch: u8 = src[i]
        if ch == 0x5C {
            i = stepStringEscape(src, at: i, hashes: hashes, &meta)
            continue
        }
        if ch == 0x22 && matchesCloseDelimiter(src, at: i, qCount: qCount, hashes: hashes) {
            let closeEnd: usize = i + qCount + hashes
            return closeEnd <= n ? closeEnd : n
        }
        if !isTriple && ch == 0x0A {
            return i
        }
        i += 1
    }
    i
}

/// Scans a single character literal `'x'` or `'\n'`.
pub fun scanCharEnd(_ src: Span<u8>, from start: usize, meta: inout Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000 && meta.count >= 2
    ensures result > start && result <= src.count
} {
    let n: usize = src.count
    var i: usize = start + 1
    while i < n invariant i > start && i <= n limit n - i {
        if src[i] == 0x5C && i + 1 < n {
            meta[1] |= 8
            i += 2
        } else if src[i] == 0x27 {
            return i + 1
        } else if src[i] == 0x0A {
            return i
        } else {
            i += 1
        }
    }
    i
}

/// Scans hexadecimal digits (`0-9`, `A-F`, `a-f`, `_`) starting at `start`.
pub fun scanHexDigits(_ src: Span<u8>, from start: usize) -> usize
spec {
    effects no_alloc, no_recursion
    requires start <= src.count && src.count <= 1_000_000_000
    ensures result >= start && result <= src.count
} {
    let n: usize = src.count
    var i: usize = start
    while i < n && (isHexDigit(src[i]) || src[i] == 0x5F) invariant i >= start && i <= n limit n - i {
        i += 1
    }
    i
}

/// Scans binary digits (`0`, `1`, `_`) starting at `start`.
pub fun scanBinaryDigits(_ src: Span<u8>, from start: usize) -> usize
spec {
    effects no_alloc, no_recursion
    requires start <= src.count && src.count <= 1_000_000_000
    ensures result >= start && result <= src.count
} {
    let n: usize = src.count
    var i: usize = start
    while i < n && (src[i] == 0x30 || src[i] == 0x31 || src[i] == 0x5F) invariant i >= start && i <= n limit n - i {
        i += 1
    }
    i
}

/// Scans decimal digits (`0-9`, `_`) starting at `start`.
pub fun scanDecisionDigits(_ src: Span<u8>, from start: usize) -> usize
spec {
    effects no_alloc, no_recursion
    requires start <= src.count && src.count <= 1_000_000_000
    ensures result >= start && result <= src.count
} {
    let n: usize = src.count
    var i: usize = start
    while i < n && (isDigit(src[i]) || src[i] == 0x5F) invariant i >= start && i <= n limit n - i {
        i += 1
    }
    i
}

pub fun scanOctalDigits(_ src: Span<u8>, from start: usize) -> usize
spec {
    effects no_alloc, no_recursion
    requires start <= src.count && src.count <= 1_000_000_000
    ensures result >= start && result <= src.count
} {
    let n: usize = src.count
    var i: usize = start
    while i < n && ((src[i] >= 0x30 && src[i] <= 0x37) || src[i] == 0x5F) invariant i >= start && i <= n limit n - i {
        i += 1
    }
    i
}

pub fun scanRadixPrefix(_ src: Span<u8>, from start: usize) -> usize
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000
    ensures result == 0 || (result > start && result <= src.count)
} {
    let n: usize = src.count
    if src[start] != 0x30 || start + 2 > n {
        return 0
    }
    let next: u8 = src[start + 1]
    if next == 0x78 || next == 0x58 {
        return scanHexDigits(src, from: start + 2)
    }
    if next == 0x62 || next == 0x42 {
        return scanBinaryDigits(src, from: start + 2)
    }
    if next == 0x6F || next == 0x4F {
        return scanOctalDigits(src, from: start + 2)
    }
    0
}

/// Scans an optional scientific exponent `[eE][+-]?[0-9][0-9_]*`; returns `0` when absent/invalid.
pub fun scanExponentEnd(_ src: Span<u8>, from i: usize) -> usize
spec {
    effects no_alloc, no_recursion
    requires i <= src.count && src.count <= 1_000_000_000
    ensures result == 0 || (result > i && result <= src.count)
} {
    let n: usize = src.count
    if i >= n || (src[i] != 0x65 && src[i] != 0x45) {
        return 0
    }
    var j: usize = i + 1
    if j < n && (src[j] == 0x2B || src[j] == 0x2D) {
        j += 1
    }
    if j >= n || !isDigit(src[j]) {
        return 0
    }
    scanDecisionDigits(src, from: j + 1)
}

/// Scans an integer (`0x`, `0b`, decimal) or float literal (incl. `1e-8`, `1.5e+3`); writes `26` or `27` to `kindOutput[0]`.
pub fun scanNumberEnd(_ src: Span<u8>, from start: usize, kindOutput: inout Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000 && kindOutput.count >= 1
    ensures result > start && result <= src.count
} {
    let n: usize = src.count
    kindOutput[0] = 26
    let radixEnd: usize = scanRadixPrefix(src, from: start)
    if radixEnd != 0 {
        return radixEnd
    }
    var i: usize = scanDecisionDigits(src, from: start + 1)
    if i + 1 < n && src[i] == 0x2E && isDigit(src[i + 1]) {
        kindOutput[0] = 27
        i = scanDecisionDigits(src, from: i + 2)
    }
    let expEnd: usize = scanExponentEnd(src, from: i)
    if expEnd != 0 {
        kindOutput[0] = 27
        return expEnd
    }
    i
}

/// Returns the kind (`75`/`74`/`85`) and byte length of a 3- or 4-byte operator, or `0`.
pub fun multiCharOpcodeLength(_ b0: u8, _ b1: u8, _ b2: u8, _ b3: u8, kindOutput: inout Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires kindOutput.count >= 1
    ensures result <= 4
} {
    let pack4: u32 = ((b0 as u32) << 24) | ((b1 as u32) << 16) | ((b2 as u32) << 8) | (b3 as u32)
    if pack4 == 0x3C3D3D3E {
        kindOutput[0] = 75
        return 4
    } // <==>
    let pack3: u32 = pack4 >> 8
    switch pack3 {
        case 0x3D3D3E {
            kindOutput[0] = 74
            3
        } // ==>
        case 0x3C403E, 0x3C2B3E {
            kindOutput[0] = 85
            3
        } // <@>, <+>
        case 0x2B253D {
            kindOutput[0] = 92
            3
        } // +%=
        case 0x2D253D {
            kindOutput[0] = 93
            3
        } // -%=
        case 0x2A253D {
            kindOutput[0] = 94
            3
        } // *%=
        case 0x3C3C3D {
            kindOutput[0] = 95
            3
        } // <<=
        case 0x3E3E3D {
            kindOutput[0] = 96
            3
        } // >>=
        default { 0 }
    }
}

/// Scans an operator token (`<==>`, `==>`, `<@>`, 2-char, or 1-char) and writes its kind to `kindOutput[0]`.
pub fun scanOpcodeEnd(_ src: Span<u8>, from start: usize, kindOutput: inout Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires start < src.count && src.count <= 1_000_000_000 && kindOutput.count >= 1
    ensures result > start && result <= src.count
} {
    let n: usize = src.count
    let b0: u8 = src[start]
    let b1: u8 = start + 1 < n ? src[start + 1] : 0
    let b2: u8 = start + 2 < n ? src[start + 2] : 0
    let b3: u8 = start + 3 < n ? src[start + 3] : 0
    let multi: usize = multiCharOpcodeLength(b0, b1, b2, b3, &kindOutput)
    if multi != 0 && start + multi <= n {
        return start + multi
    }
    let two: u8 = twoCharOpcode(b0, b1)
    if two != 0 && start + 2 <= n {
        kindOutput[0] = two
        return start + 2
    }
    kindOutput[0] = oneCharOpcode(b0)
    start + 1
}

test "scanOpcodeEnd recognizes 4-char <=>, 3-char ==>, 2-char +%, and 1-char operators" {
    var k = Span<u8>(stack: 1)
    let s1: Span<u8> = "<==> x"
    expect(scanOpcodeEnd(s1, from: 0, &k) == 4 && k[0] == 75)
    let s2: Span<u8> = "==> y"
    expect(scanOpcodeEnd(s2, from: 0, &k) == 3 && k[0] == 74)
    let s3: Span<u8> = "+% z"
    expect(scanOpcodeEnd(s3, from: 0, &k) == 2 && k[0] == 57)
    let s4: Span<u8> = "+ w"
    expect(scanOpcodeEnd(s4, from: 0, &k) == 1 && k[0] == 52)
    let f1: Span<u8> = "1e-8"
    expect(scanNumberEnd(f1, from: 0, &k) == 4 && k[0] == 27)
    let f2: Span<u8> = "2.5E+10"
    expect(scanNumberEnd(f2, from: 0, &k) == 7 && k[0] == 27)
    let i1: Span<u8> = "1e_bad"
    expect(scanNumberEnd(i1, from: 0, &k) == 1 && k[0] == 26)
}
