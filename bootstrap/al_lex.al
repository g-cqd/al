mod al.bootstrap.lexer

/// Stage-1 self-hosted `al` lexer written in `al` itself!
///
/// Emits the exact same packed 64-bit `Token` representation as Stage-0 Swift `AlLex`:
///   `[ kind: 8 bits | flags: 4 bits | length: 20 bits | offset: 32 bits ]`
/// and classifies all 22 hard keywords + `true`/`false` via a single SWAR `u64` switch.

pub fun pack_token(_ kind: u8, flags: u8, offset: usize, length: usize) -> u64
spec { effects total } {
    let clamped: u64 = if length > 0xFFFFF { 0xFFFFF } else { length as u64 }
    let k: u64 = (kind as u64) << 56
    let f: u64 = ((flags & 0x0F) as u64) << 52
    let l: u64 = clamped << 32
    let o: u64 = (offset as u64) & 0xFFFFFFFF
    k | f | l | o
}

pub fun is_ident_start(_ b: u8) -> bool
spec { effects total } {
    (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || b == 0x5F
}

pub fun is_digit(_ b: u8) -> bool
spec { effects total } {
    b >= 0x30 && b <= 0x39
}

pub fun is_hex_digit(_ b: u8) -> bool
spec { effects total } {
    is_digit(b) || (b >= 0x41 && b <= 0x46) || (b >= 0x61 && b <= 0x66)
}

pub fun is_ident_continue(_ b: u8) -> bool
spec { effects total } {
    is_ident_start(b) || is_digit(b)
}

pub fun is_upper(_ b: u8) -> bool
spec { effects total } {
    b >= 0x41 && b <= 0x5A
}

pub fun classify_keyword_swar(_ src: Span<u8>, start: usize, length: usize) -> u8
spec { effects total } {
    if length < 2 || length > 7 { return 25 } // ident
    var packed: u64 = 0
    for k in 0..length {
        let byte_val: u64 = src[start + k] as u64
        packed = packed | (byte_val << ((k as u64) * 8))
    }
    switch packed {
        case 0x646f6d         { 1 }  // mod
        case 0x657375         { 2 }  // use
        case 0x627570         { 3 }  // pub
        case 0x6e7566         { 4 }  // fun
        case 0x65707974       { 5 }  // type
        case 0x746375727473   { 6 }  // struct
        case 0x6d756e65       { 7 }  // enum
        case 0x65736163       { 8 }  // case
        case 0x686374697773   { 9 }  // switch
        case 0x746c7561666564 { 10 } // default
        case 0x74656c         { 11 } // let
        case 0x726176         { 12 } // var
        case 0x74756d         { 13 } // mut
        case 0x6669           { 14 } // if
        case 0x65736c65       { 15 } // else
        case 0x726f66         { 16 } // for
        case 0x6e7275746572   { 17 } // return
        case 0x7265666564     { 18 } // defer
        case 0x68746977       { 19 } // with
        case 0x6e69           { 20 } // in
        case 0x7361           { 21 } // as
        case 0x7369           { 22 } // is
        case 0x65757274       { 23 } // true
        case 0x65736c6166     { 24 } // false
        default               { 25 } // ident
    }
}

pub fun two_char_op(_ b0: u8, _ b1: u8) -> u8
spec { effects total } {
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

pub fun one_char_op(_ b: u8) -> u8
spec { effects total } {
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

pub fun scan_string_end(_ src: Span<u8>, start: usize, prefix_len: usize, hashes: usize) -> usize
spec { effects total } {
    let n: usize = src.len
    let q_start: usize = start + prefix_len + hashes
    let is_triple: bool = (q_start + 2 < n) && (src[q_start] == 0x22) && (src[q_start + 1] == 0x22) && (src[q_start + 2] == 0x22)
    let q_count: usize = if is_triple { 3 } else { 1 }
    var i: usize = q_start + q_count

    for i < n limit n - i {
        let ch: u8 = src[i]
        if ch == 0x5C {
            let needed: usize = 1 + hashes + 1
            if (i + needed <= n) && (src[i + 1 + hashes] == 0x28) {
                var all_h: bool = true
                if hashes > 0 {
                    for h in 1..=hashes {
                        if src[i + h] != 0x23 { all_h = false }
                    }
                }
                if all_h {
                    i += needed
                    var depth: usize = 1
                    for i < n && depth > 0 limit n - i {
                        if src[i] == 0x28 { depth += 1 }
                        else if src[i] == 0x29 { depth -= 1 }
                        i += 1
                    }
                    continue
                }
            }
            if hashes == 0 && i + 1 < n {
                i += 2
                continue
            }
        }
        if ch == 0x22 && i + q_count + hashes <= n {
            var matched: bool = true
            for q in 0..q_count {
                if src[i + q] != 0x22 { matched = false }
            }
            if matched && hashes > 0 {
                for h in 0..hashes {
                    if src[i + q_count + h] != 0x23 { matched = false }
                }
            }
            if matched {
                return i + q_count + hashes
            }
        }
        if !is_triple && ch == 0x0A {
            return i
        }
        i += 1
    }
    i
}

/// Tokenizes `src` directly into packed 64-bit tokens in `out`, returning token count (including EOF).
pub fun al_lex_tokenize(_ src: Span<u8>, mut out: Span<u64>) -> usize
spec { effects total } {
    let n: usize = src.len
    let cap: usize = out.len
    var i: usize = 0
    var count: usize = 0
    var saw_nl: bool = false
    var saw_gap: bool = true

    for i < n limit n - i {
        let b: u8 = src[i]

        // Whitespace
        if b == 0x20 || b == 0x09 || b == 0x0D {
            saw_gap = true
            i += 1
            continue
        }
        if b == 0x0A {
            saw_gap = true
            saw_nl = true
            i += 1
            continue
        }

        // Line comment `//`
        if b == 0x2F && i + 1 < n && src[i + 1] == 0x2F {
            saw_gap = true
            i += 2
            for i < n && src[i] != 0x0A limit n - i {
                i += 1
            }
            continue
        }

        // Nested block comment `/* ... */`
        if b == 0x2F && i + 1 < n && src[i + 1] == 0x2A {
            saw_gap = true
            i += 2
            var depth: usize = 1
            for i < n && depth > 0 limit n - i {
                if src[i] == 0x0A { saw_nl = true }
                if src[i] == 0x2F && i + 1 < n && src[i + 1] == 0x2A {
                    depth += 1
                    i += 2
                } else if src[i] == 0x2A && i + 1 < n && src[i + 1] == 0x2F {
                    depth -= 1
                    i += 2
                } else {
                    i += 1
                }
            }
            continue
        }

        var flags: u8 = 0
        if saw_nl { flags |= 1 }
        if !saw_gap { flags |= 2 }
        saw_nl = false
        saw_gap = false

        let start: usize = i
        var kind: u8 = 86

        // `#` or raw string `#"..."#`
        if b == 0x23 {
            var h_end: usize = start
            for h_end < n && src[h_end] == 0x23 limit n - h_end { h_end += 1 }
            let hashes: usize = h_end - start
            if h_end < n && src[h_end] == 0x22 {
                i = scan_string_end(src, start: start, prefix_len: 0, hashes: hashes)
                flags |= 4
                kind = 29
            } else {
                i += 1
                kind = 43
            }
        } else if b == 0x62 && i + 1 < n && (src[i + 1] == 0x22 || src[i + 1] == 0x23) {
            var h_end: usize = start + 1
            for h_end < n && src[h_end] == 0x23 limit n - h_end { h_end += 1 }
            if h_end < n && src[h_end] == 0x22 {
                let hashes: usize = h_end - (start + 1)
                i = scan_string_end(src, start: start, prefix_len: 1, hashes: hashes)
                if hashes > 0 { flags |= 4 }
                kind = 30
            } else {
                i += 1
                for i < n && is_ident_continue(src[i]) limit n - i { i += 1 }
                kind = classify_keyword_swar(src, start: start, length: i - start)
            }
        } else if b == 0x22 {
            i = scan_string_end(src, start: start, prefix_len: 0, hashes: 0)
            kind = 29
        } else if b == 0x27 {
            i += 1
            for i < n limit n - i {
                if src[i] == 0x5C && i + 1 < n {
                    flags |= 8
                    i += 2
                } else if src[i] == 0x27 {
                    i += 1
                    break
                } else if src[i] == 0x0A {
                    break
                } else {
                    i += 1
                }
            }
            kind = 28
        } else if b == 0x5C && i + 1 < n && (src[i + 1] == 0x2E || is_upper(src[i + 1])) {
            i += 1
            for i < n && (is_ident_continue(src[i]) || src[i] == 0x2E) limit n - i { i += 1 }
            kind = 31
        } else if b == 0x40 && i + 1 < n && is_ident_start(src[i + 1]) {
            i += 1
            for i < n && is_ident_continue(src[i]) limit n - i { i += 1 }
            kind = 32
        } else if is_ident_start(b) {
            i += 1
            for i < n && is_ident_continue(src[i]) limit n - i { i += 1 }
            kind = classify_keyword_swar(src, start: start, length: i - start)
        } else if is_digit(b) {
            kind = 26
            if b == 0x30 && i + 1 < n && (src[i + 1] == 0x78 || src[i + 1] == 0x58) {
                i += 2
                for i < n && (is_hex_digit(src[i]) || src[i] == 0x5F) limit n - i { i += 1 }
            } else if b == 0x30 && i + 1 < n && (src[i + 1] == 0x62 || src[i + 1] == 0x42) {
                i += 2
                for i < n && (src[i] == 0x30 || src[i] == 0x31 || src[i] == 0x5F) limit n - i { i += 1 }
            } else {
                i += 1
                for i < n && (is_digit(src[i]) || src[i] == 0x5F) limit n - i { i += 1 }
                if i + 1 < n && src[i] == 0x2E && is_digit(src[i + 1]) {
                    kind = 27
                    i += 2
                    for i < n && (is_digit(src[i]) || src[i] == 0x5F) limit n - i { i += 1 }
                }
            }
        } else if b == 0x7B { i += 1; kind = 33
        } else if b == 0x7D { i += 1; kind = 34
        } else if b == 0x28 { i += 1; kind = 35
        } else if b == 0x29 { i += 1; kind = 36
        } else if b == 0x5B { i += 1; kind = 37
        } else if b == 0x5D { i += 1; kind = 38
        } else if b == 0x2C { i += 1; kind = 39
        } else if b == 0x3B { i += 1; kind = 40
        } else if b == 0x3A { i += 1; kind = 41
        } else if b == 0x2E {
            if i + 1 < n && src[i + 1] == 0x2E {
                if i + 2 < n && src[i + 2] == 0x3D { i += 3; kind = 77 }
                else { i += 2; kind = 76 }
            } else {
                i += 1
                kind = 42
            }
        } else if b == 0x3E {
            if i + 1 < n && src[i + 1] == 0x3D { i += 2; kind = 51 }
            else { i += 1; kind = 46 }
        } else {
            // 4-char `<==>`, 3-char `==>`, 2-char, or 1-char operator
            let b1: u8 = if i + 1 < n { src[i + 1] } else { 0 }
            let b2: u8 = if i + 2 < n { src[i + 2] } else { 0 }
            let b3: u8 = if i + 3 < n { src[i + 3] } else { 0 }
            if b == 0x3C && b1 == 0x3D && b2 == 0x3D && b3 == 0x3E {
                i += 4
                kind = 75
            } else if b == 0x3D && b1 == 0x3D && b2 == 0x3E {
                i += 3
                kind = 74
            } else if b == 0x3C && (b1 == 0x40 || b1 == 0x2B) && b2 == 0x3E {
                i += 3
                kind = 85
            } else {
                let two: u8 = two_char_op(b, b1)
                if two != 0 {
                    i += 2
                    kind = two
                } else {
                    i += 1
                    kind = one_char_op(b)
                }
            }
        }

        if count < cap {
            out[count] = pack_token(kind, flags: flags, offset: start, length: i - start)
            count += 1
        }
    }

    // Emit EOF token
    var eof_flags: u8 = 0
    if saw_nl { eof_flags |= 1 }
    if count < cap {
        out[count] = pack_token(0, flags: eof_flags, offset: n, length: 0)
        count += 1
    }
    count
}
