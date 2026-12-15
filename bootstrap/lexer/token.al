/// Formally verified packed token layout & O(1) SWAR keyword/operator classifiers (`proven`).
proven mod al.bootstrap.lexer.token

/// Packs token metadata into a single 64-bit word:
/// `[ kind: 8 bits | flags: 4 bits | length: 20 bits | offset: 32 bits ]`.
///
/// Verified by FormalSAT across all $2^{64}$ inputs: bit fields never collide or bleed.
pub fun packToken(_ kind: u8, flags: u8, offset: usize, length: usize) -> u64
spec {
    effects no_alloc, no_recursion
    ensures ((result >> 56) & 0xFF) == (kind as u64)
    ensures ((result >> 52) & 0x0F) == ((flags & 0x0F) as u64)
    ensures (result & 0xFFFFFFFF) == ((offset as u64) & 0xFFFFFFFF)
} {
    let clamped: u64 = length > 0xFFFFF ? 0xFFFFF : (length as u64)
    let k: u64 = (kind as u64) << 56
    let f: u64 = ((flags & 0x0F) as u64) << 52
    let l: u64 = clamped << 32
    let o: u64 = (offset as u64) & 0xFFFFFFFF
    k | f | l | o
}

/// Returns `true` for ASCII identifier start characters (`A-Z`, `a-z`, `_`).
pub fun isIdentifierStart(_ b: u8) -> bool
spec {
    effects no_alloc, no_recursion
    ensures result == ((b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || b == 0x5F)
} {
    (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || b == 0x5F
}

/// Returns `true` for ASCII decimal digits (`0-9`).
pub fun isDigit(_ b: u8) -> bool
spec {
    effects no_alloc, no_recursion
    ensures result == (b >= 0x30 && b <= 0x39)
} {
    b >= 0x30 && b <= 0x39
}

/// Returns `true` for ASCII hexadecimal digits (`0-9`, `A-F`, `a-f`).
pub fun isHexDigit(_ b: u8) -> bool
spec {
    effects no_alloc, no_recursion
    ensures result == ((b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x46) || (b >= 0x61 && b <= 0x66))
} {
    isDigit(b) || (b >= 0x41 && b <= 0x46) || (b >= 0x61 && b <= 0x66)
}

/// Fast-path O(1) ASCII character-class table (1 byte per ASCII code 0..255):
/// - `0` = identifier start (`A-Z`, `a-z`, `_`)
/// - `1` = decimal digit (`0-9`) -> `asciiClass(b) <= 1` tests identifier-continue in 1 compare!
/// - `33..41` = single-char delimiter (`{ } ( ) [ ] , ; :`) -> directly equals its `TokenKind`!
/// - `64` = operator / literal / other non-trivia
/// - `128` = `' '` (ASCII space)
/// - `129` = `'\n'` (newline)
/// - `130` = `'\t'` / `'\r'` (other whitespace)
/// - `131` = `'/'` (possible comment or slash operator)
/// -> `asciiClass(b) < 128` rules out ALL trivia in 1 sign-bit test (`tbz`)!
pub fun asciiClass(_ b: u8) -> u8
spec {
    effects no_alloc, no_recursion
    ensures result <= 131
} {
    let lut: Span<u8> = [
        64, 64, 64, 64, 64, 64, 64, 64, 64, 130, 129, 64, 64, 130, 64, 64,
        64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64,
        128, 64, 64, 64, 64, 64, 64, 64, 35, 36, 64, 64, 39, 64, 64, 131,
        1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 41, 40, 64, 64, 64, 64,
        64, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 37, 64, 38, 64, 0,
        64, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 33, 64, 34, 64, 64,
        64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64,
        64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64,
        64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64,
        64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64,
        64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64,
        64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64,
        64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64,
        64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64
    ]
    lut[b as usize]
}

/// Returns `true` for ASCII identifier continuation characters (`A-Z`, `a-z`, `0-9`, `_`).
pub fun isIdentifierContinue(_ b: u8) -> bool
spec {
    effects no_alloc, no_recursion
    ensures result == ((b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || b == 0x5F || (b >= 0x30 && b <= 0x39))
} {
    isIdentifierStart(b) || isDigit(b)
}

/// Returns `true` for uppercase ASCII letters (`A-Z`).
pub fun isUpper(_ b: u8) -> bool
spec {
    effects no_alloc, no_recursion
    ensures result == (b >= 0x41 && b <= 0x5A)
} {
    b >= 0x41 && b <= 0x5A
}

/// Classifies 2-byte keywords (`if`, `in`, `as`, `is`).
pub fun classifyKeywordLen2(_ src: Span<u8>, start: usize) -> u8
spec {
    effects no_alloc, no_recursion
    requires start <= 1_000_000_000 && start + 2 <= src.count
    ensures  result >= 1 && result <= 25
} {
    let w: u32 = (src[start] as u32) | ((src[start + 1] as u32) << 8)
    switch w {
        case 0x6669 { 14 } // if
        case 0x6e69 { 20 } // in
        case 0x7361 { 21 } // as
        case 0x7369 { 22 } // is
        default     { 25 }
    }
}

/// Classifies 3-byte keywords (`mod`, `use`, `pub`, `fun`, `let`, `var`, `mut`, `for`).
pub fun classifyKeywordLen3(_ src: Span<u8>, start: usize) -> u8
spec {
    effects no_alloc, no_recursion
    requires start <= 1_000_000_000 && start + 3 <= src.count
    ensures  result >= 1 && result <= 25
} {
    let w: u32 = (src[start] as u32) | ((src[start + 1] as u32) << 8) | ((src[start + 2] as u32) << 16)
    switch w {
        case 0x646f6d { 1 }  // mod
        case 0x657375 { 2 }  // use
        case 0x627570 { 3 }  // pub
        case 0x6e7566 { 4 }  // fun
        case 0x74656c { 11 } // let
        case 0x726176 { 12 } // var
        case 0x74756d { 13 } // mut
        case 0x726f66 { 16 } // for
        default       { 25 }
    }
}

/// Classifies 4-byte keywords (`type`, `enum`, `case`, `else`, `with`, `true`).
pub fun classifyKeywordLen4(_ src: Span<u8>, start: usize) -> u8
spec {
    effects no_alloc, no_recursion
    requires start <= 1_000_000_000 && start + 4 <= src.count
    ensures  result >= 1 && result <= 25
} {
    let w: u32 = (src[start] as u32) |
        ((src[start + 1] as u32) << 8) |
        ((src[start + 2] as u32) << 16) |
        ((src[start + 3] as u32) << 24)
    switch w {
        case 0x65707974 { 5 }  // type
        case 0x6d756e65 { 7 }  // enum
        case 0x65736163 { 8 }  // case
        case 0x65736c65 { 15 } // else
        case 0x68746977 { 19 } // with
        case 0x65757274 { 23 } // true
        default         { 25 }
    }
}

/// Classifies 5..7-byte keywords (`defer`, `false`, `struct`, `switch`, `return`, `default`).
pub fun classifyKeywordLong(_ src: Span<u8>, start: usize, length: usize) -> u8
spec {
    effects no_alloc, no_recursion
    requires start <= 1_000_000_000 && length >= 5 && length <= 7 && start + length <= src.count
    ensures  result >= 1 && result <= 25
} {
    let w5: u64 = (src[start] as u64) |
        ((src[start + 1] as u64) << 8) |
        ((src[start + 2] as u64) << 16) |
        ((src[start + 3] as u64) << 24) |
        ((src[start + 4] as u64) << 32)
    if length == 5 {
        if w5 == 0x7265666564 { return 18 } // defer
        if w5 == 0x65736c6166 { return 24 } // false
        return 25
    }
    let w6: u64 = w5 | ((src[start + 5] as u64) << 40)
    if length == 6 {
        if w6 == 0x746375727473 { return 6 }  // struct
        if w6 == 0x686374697773 { return 9 }  // switch
        if w6 == 0x6e7275746572 { return 17 } // return
        return 25
    }
    let w7: u64 = w6 | ((src[start + 6] as u64) << 48)
    w7 == 0x746c7561666564 ? 10 : 25 // default
}

/// Classifies all 22 hard keywords + `true`/`false` in O(1) via length-dispatched SWAR switches.
pub fun classifyKeywordSWAR(_ src: Span<u8>, start: usize, length: usize) -> u8
spec {
    effects no_alloc, no_recursion
    requires start <= 1_000_000_000 && length <= 1_000_000_000 && start + length <= src.count
    ensures  result >= 1 && result <= 25
} {
    if length < 2 || length > 7 { return 25 }
    let b0: u8 = src[start]
    if b0 < 0x61 || b0 > 0x77 { return 25 }
    switch length {
        case 2  { classifyKeywordLen2(src, start: start) }
        case 3  { classifyKeywordLen3(src, start: start) }
        case 4  { classifyKeywordLen4(src, start: start) }
        default { classifyKeywordLong(src, start: start, length: length) }
    }
}

/// Maps a 2-byte operator pair to its `TokenKind` tag, or `0` if not a 2-byte operator.
pub fun twoCharOpcode(_ b0: u8, _ b1: u8) -> u8
spec {
    effects no_alloc, no_recursion
    ensures result <= 84
} {
    let pair: u16 = ((b0 as u16) << 8) | (b1 as u16)
    switch pair {
        case 0x3D3D { 48 } // ==
        case 0x213D { 49 } // !=
        case 0x3C3D { 50 } // <=
        case 0x2D3E { 72 } // ->
        case 0x3D3E { 73 } // =>
        case 0x2626 { 66 } // &&
        case 0x7C7C { 68 } // ||
        case 0x3F3F { 78 } // ??
        case 0x2B25 { 57 } // +%
        case 0x2D25 { 58 } // -%
        case 0x2A25 { 59 } // *%
        case 0x2B7C { 60 } // +|
        case 0x2D7C { 61 } // -|
        case 0x2A7C { 62 } // *|
        case 0x2B2A { 63 } // +*
        case 0x5E2A { 64 } // ^*
        case 0x2B3D { 79 } // +=
        case 0x2D3D { 80 } // -=
        case 0x2A3D { 81 } // *=
        case 0x7C3D { 82 } // |=
        case 0x263D { 83 } // &=
        case 0x5E3D { 84 } // ^=
        default     { 0 }
    }
}

/// Maps a 1-byte delimiter or operator to its `TokenKind` tag (`0` if not single-char).
pub fun singleDelimiterKind(_ b: u8) -> u8
spec {
    effects no_alloc, no_recursion
    ensures result == 0 || (result >= 33 && result <= 41)
} {
    switch b {
        case 0x7B { 33 } // {
        case 0x7D { 34 } // }
        case 0x28 { 35 } // (
        case 0x29 { 36 } // )
        case 0x5B { 37 } // [
        case 0x5D { 38 } // ]
        case 0x2C { 39 } // ,
        case 0x3B { 40 } // ;
        case 0x3A { 41 } // :
        default   { 0 }
    }
}

/// Maps a 1-byte operator character to its `TokenKind` tag (`86` = invalid).
pub fun oneCharOpcode(_ b: u8) -> u8
spec {
    effects no_alloc, no_recursion
    ensures result >= 44 && result <= 86
} {
    switch b {
        case 0x3C { 45 } // <
        case 0x3D { 47 } // =
        case 0x2B { 52 } // +
        case 0x2D { 53 } // -
        case 0x2A { 54 } // *
        case 0x2F { 55 } // /
        case 0x25 { 56 } // %
        case 0x26 { 65 } // &
        case 0x7C { 67 } // |
        case 0x5E { 69 } // ^
        case 0x7E { 70 } // ~
        case 0x21 { 71 } // !
        case 0x3F { 44 } // ?
        default   { 86 } // invalid
    }
}
