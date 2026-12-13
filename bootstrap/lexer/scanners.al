mod al.bootstrap.lexer.scanners

/// Counts consecutive `#` delimiter bytes starting at `start`.
pub fun count_hashes(_ src: Span<u8>, from start: usize) -> usize {
    let n: usize = src.count
    var i: usize = start
    for i < n && src[i] == 0x23 limit n - i { i += 1 }
    i - start
}

/// Skips nested `/* ... */` block comment starting at `start`; sets `nl[0] = 1` if newline seen.
pub fun skip_block_comment(_ src: Span<u8>, from start: usize, mut nl: Span<u8>) -> usize {
    let n: usize = src.count
    var i: usize = start + 2
    var depth: usize = 1
    for i < n && depth > 0 limit n - i {
        if src[i] == 0x0A { nl[0] = 1 }
        if i + 1 < n && src[i] == 0x2F && src[i + 1] == 0x2A {
            depth += 1
            i += 2
        } else if i + 1 < n && src[i] == 0x2A && src[i + 1] == 0x2F {
            depth -= 1
            i += 2
        } else {
            i += 1
        }
    }
    i
}

/// Returns `true` if `src[at..]` begins a string interpolation matching `hashes` `#`s.
pub fun matches_interp(_ src: Span<u8>, at pos: usize, hashes: usize) -> bool {
    let needed: usize = 2 + hashes
    if pos + needed > src.count || src[pos + 1 + hashes] != 0x28 { return false }
    if hashes == 0 { return true }
    for h in 1..=hashes {
        if src[pos + h] != 0x23 { return false }
    }
    true
}

/// Skips balanced `(...)` inside a string interpolation starting just after `(`.
pub fun skip_interp_parens(_ src: Span<u8>, from start: usize) -> usize {
    let n: usize = src.count
    var i: usize = start
    var depth: usize = 1
    for i < n && depth > 0 limit n - i {
        if src[i] == 0x28 { depth += 1 }
        else if src[i] == 0x29 { depth -= 1 }
        i += 1
    }
    i
}

/// Returns `true` if `src[at..]` matches `q_count` quotes followed by `hashes` `#` bytes.
pub fun matches_close_delim(_ src: Span<u8>, at pos: usize, q_count: usize, hashes: usize) -> bool {
    if pos + q_count + hashes > src.count { return false }
    for q in 0..q_count {
        if src[pos + q] != 0x22 { return false }
    }
    for h in 0..hashes {
        if src[pos + q_count + h] != 0x23 { return false }
    }
    true
}

/// Returns `true` if `src[q..]` begins a triple-quoted multiline string `"""`.
pub fun is_triple_quote(_ src: Span<u8>, at q: usize) -> bool {
    q + 2 < src.count && src[q] == 0x22 && src[q + 1] == 0x22 && src[q + 2] == 0x22
}

/// Scans a normal, raw (`#"..."#`), multiline (`"""`), or byte (`b"..."`) string literal.
pub fun scan_string_end(
    _ src: Span<u8>, start: usize, prefix_len: usize, hashes: usize, mut meta: Span<u8>
) -> usize {
    let n: usize = src.count
    let q: usize = start + prefix_len + hashes
    let is_triple: bool = is_triple_quote(src, at: q)
    let q_count: usize = is_triple ? 3 : 1
    var i: usize = q + q_count

    for i < n limit n - i {
        let ch: u8 = src[i]
        if ch == 0x5C {
            if matches_interp(src, at: i, hashes: hashes) {
                meta[1] = meta[1] | 8
                i = skip_interp_parens(src, from: i + 2 + hashes)
                continue
            }
            if hashes == 0 && i + 1 < n {
                meta[1] = meta[1] | 8
                i += 2
                continue
            }
        }
        if ch == 0x22 && matches_close_delim(src, at: i, q_count: q_count, hashes: hashes) {
            return i + q_count + hashes
        }
        if !is_triple && ch == 0x0A { return i }
        i += 1
    }
    i
}

/// Scans a single character literal `'x'` or `'\n'`.
pub fun scan_char_end(_ src: Span<u8>, from start: usize, mut meta: Span<u8>) -> usize {
    let n: usize = src.count
    var i: usize = start + 1
    for i < n limit n - i {
        if src[i] == 0x5C && i + 1 < n {
            meta[1] = meta[1] | 8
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
pub fun scan_hex_digits(_ src: Span<u8>, from start: usize) -> usize {
    let n: usize = src.count
    var i: usize = start
    for i < n && (is_hex_digit(src[i]) || src[i] == 0x5F) limit n - i { i += 1 }
    i
}

/// Scans binary digits (`0`, `1`, `_`) starting at `start`.
pub fun scan_bin_digits(_ src: Span<u8>, from start: usize) -> usize {
    let n: usize = src.count
    var i: usize = start
    for i < n && (src[i] == 0x30 || src[i] == 0x31 || src[i] == 0x5F) limit n - i { i += 1 }
    i
}

/// Scans decimal digits (`0-9`, `_`) starting at `start`.
pub fun scan_dec_digits(_ src: Span<u8>, from start: usize) -> usize {
    let n: usize = src.count
    var i: usize = start
    for i < n && (is_digit(src[i]) || src[i] == 0x5F) limit n - i { i += 1 }
    i
}

/// Scans an integer (`0x`, `0b`, decimal) or float literal; writes `26` or `27` to `kind_out[0]`.
pub fun scan_number_end(_ src: Span<u8>, from start: usize, mut kind_out: Span<u8>) -> usize {
    let n: usize = src.count
    let b: u8 = src[start]
    let next: u8 = start + 1 < n ? src[start + 1] : 0
    kind_out[0] = 26
    if b == 0x30 && (next == 0x78 || next == 0x58) { return scan_hex_digits(src, from: start + 2) }
    if b == 0x30 && (next == 0x62 || next == 0x42) { return scan_bin_digits(src, from: start + 2) }
    let i: usize = scan_dec_digits(src, from: start + 1)
    if i + 1 < n && src[i] == 0x2E && is_digit(src[i + 1]) {
        kind_out[0] = 27
        return scan_dec_digits(src, from: i + 2)
    }
    i
}

/// Returns the kind (`75`/`74`/`85`) and byte length of a 3- or 4-byte operator, or `0`.
pub fun multi_char_op_len(_ b0: u8, _ b1: u8, _ b2: u8, _ b3: u8, mut kind_out: Span<u8>) -> usize {
    let pack4: u32 = ((b0 as u32) << 24) | ((b1 as u32) << 16) | ((b2 as u32) << 8) | (b3 as u32)
    if pack4 == 0x3C3D3D3E { kind_out[0] = 75; return 4 } // <==>
    let pack3: u32 = pack4 >> 8
    switch pack3 {
        case 0x3D3D3E         { kind_out[0] = 74; 3 } // ==>
        case 0x3C403E, 0x3C2B3E { kind_out[0] = 85; 3 } // <@>, <+>
        default               { 0 }
    }
}

/// Scans an operator token (`<==>`, `==>`, `<@>`, 2-char, or 1-char) and writes its kind to `kind_out[0]`.
pub fun scan_op_end(_ src: Span<u8>, from start: usize, mut kind_out: Span<u8>) -> usize {
    let n: usize = src.count
    let b0: u8 = src[start]
    let b1: u8 = start + 1 < n ? src[start + 1] : 0
    let b2: u8 = start + 2 < n ? src[start + 2] : 0
    let b3: u8 = start + 3 < n ? src[start + 3] : 0
    let multi: usize = multi_char_op_len(b0, b1, b2, b3, mut kind_out)
    if multi != 0 { return start + multi }
    let two: u8 = two_char_op(b0, b1)
    if two != 0 { kind_out[0] = two; return start + 2 }
    kind_out[0] = one_char_op(b0)
    start + 1
}
