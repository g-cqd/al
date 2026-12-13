mod al.bootstrap.lexer.main

/// Scans `#` or a raw extended-delimiter string `#"..."#` / `#"""..."""#`.
pub fun scan_hash_or_raw(_ src: Span<u8>, from start: usize, mut meta: Span<u8>) -> usize {
    let hashes: usize = count_hashes(src, from: start)
    if start + hashes < src.count && src[start + hashes] == 0x22 {
        meta[0] = 29; meta[1] = 4
        return scan_string_end(src, start: start, prefix_len: 0, hashes: hashes, mut meta)
    }
    meta[0] = 43
    start + 1
}

/// Scans a backtick-escaped identifier (`` `type` ``, `` `let` ``, etc.).
pub fun scan_backtick_ident(_ src: Span<u8>, from start: usize, mut meta: Span<u8>) -> usize {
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
pub fun scan_keypath_or_tag(_ src: Span<u8>, from start: usize, mut meta: Span<u8>) -> usize {
    let n: usize = src.count
    if start + 1 >= n { return 0 }
    let b: u8 = src[start]
    let next: u8 = src[start + 1]
    if b == 0x5C && (next == 0x2E || is_upper(next)) {
        var i: usize = start + 1
        for i < n && (is_ident_continue(src[i]) || src[i] == 0x2E) limit n - i { i += 1 }
        meta[0] = 31
        return i
    }
    if b == 0x40 && is_ident_start(next) {
        var i: usize = start + 1
        for i < n && is_ident_continue(src[i]) limit n - i { i += 1 }
        meta[0] = 32
        return i
    }
    0
}

/// Scans a single non-trivia token starting at `start`, writing `(kind, extra_flags)` into `meta[0..2]`.
pub fun scan_single_token(_ src: Span<u8>, from start: usize, mut meta: Span<u8>) -> usize {
    let b: u8 = src[start]
    meta[1] = 0
    let delim: u8 = single_delim_kind(b)
    if delim != 0 { meta[0] = delim; return start + 1 }
    if b == 0x23 { return scan_hash_or_raw(src, from: start, mut meta) }
    if b == 0x22 { meta[0] = 29; return scan_string_end(src, start: start, prefix_len: 0, hashes: 0, mut meta) }
    if b == 0x27 { meta[0] = 28; return scan_char_end(src, from: start, mut meta) }
    if b == 0x60 { return scan_backtick_ident(src, from: start, mut meta) }
    let kp_end: usize = scan_keypath_or_tag(src, from: start, mut meta)
    if kp_end != 0 { return kp_end }
    if is_ident_start(b) { return scan_ident_or_byte_str(src, from: start, mut meta) }
    if is_digit(b) { return scan_number_end(src, from: start, mut meta) }
    scan_dot_gt_or_op(src, from: start, mut meta)
}

/// Scans an identifier, hard keyword, or `b"..."` / `b#"..."#` byte-string literal.
pub fun scan_ident_or_byte_str(_ src: Span<u8>, from start: usize, mut meta: Span<u8>) -> usize {
    let n: usize = src.count
    if src[start] == 0x62 && start + 1 < n && (src[start + 1] == 0x22 || src[start + 1] == 0x23) {
        let hashes: usize = count_hashes(src, from: start + 1)
        if start + 1 + hashes < n && src[start + 1 + hashes] == 0x22 {
            meta[0] = 30
            meta[1] = hashes > 0 ? 4 : 0
            return scan_string_end(src, start: start, prefix_len: 1, hashes: hashes, mut meta)
        }
    }
    var i: usize = start + 1
    for i < n && is_ident_continue(src[i]) limit n - i { i += 1 }
    meta[0] = classify_keyword_swar(src, start: start, length: i - start)
    i
}

/// Scans `.`, `..`, `..=`, `>`, `>=`, or any operator sequence.
pub fun scan_dot_gt_or_op(_ src: Span<u8>, from start: usize, mut meta: Span<u8>) -> usize {
    let n: usize = src.count
    let b: u8 = src[start]
    if b == 0x2E {
        if start + 1 < n && src[start + 1] == 0x2E {
            let is_eq: bool = start + 2 < n && src[start + 2] == 0x3D
            meta[0] = is_eq ? 77 : 76
            return is_eq ? start + 3 : start + 2
        }
        meta[0] = 42
        return start + 1
    }
    if b == 0x3E {
        let is_ge: bool = start + 1 < n && src[start + 1] == 0x3D
        meta[0] = is_ge ? 51 : 46
        return is_ge ? start + 2 : start + 1
    }
    scan_op_end(src, from: start, mut meta)
}

/// Skips a `//` line comment starting at `start`.
pub fun skip_line_comment(_ src: Span<u8>, from start: usize) -> usize {
    let n: usize = src.count
    var i: usize = start + 2
    for i < n && src[i] != 0x0A limit n - i { i += 1 }
    i
}

/// Skips whitespace and `//` or nested `/* */` comments; sets `nl[0] = 1` on newlines.
pub fun skip_trivia(_ src: Span<u8>, from start: usize, mut nl: Span<u8>) -> usize {
    let n: usize = src.count
    var i: usize = start
    for i < n limit n - i {
        let b: u8 = src[i]
        if b == 0x20 || b == 0x09 || b == 0x0D { i += 1; continue }
        if b == 0x0A { nl[0] = 1; i += 1; continue }
        if b == 0x2F && i + 1 < n {
            if src[i + 1] == 0x2F { i = skip_line_comment(src, from: i); continue }
            if src[i + 1] == 0x2A { i = skip_block_comment(src, from: i, mut nl); continue }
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
    var first_token: bool = true

    for i < n limit n - i {
        scratch[0] = 0 // saw_nl
        let next_i: usize = skip_trivia(src, from: i, mut scratch)
        let saw_gap: bool = first_token || next_i > i
        let saw_nl: bool = scratch[0] != 0
        i = next_i
        if i >= n {
            if count < cap {
                out[count] = pack_token(0, flags: saw_nl ? 1 : 0, offset: n, length: 0)
                count += 1
            }
            return count
        }

        let start: usize = i
        i = scan_single_token(src, from: start, mut scratch)
        let flags: u8 = (saw_nl ? 1 : 0) | (saw_gap ? 0 : 2) | scratch[1]
        if count < cap {
            out[count] = pack_token(scratch[0], flags: flags, offset: start, length: i - start)
            count += 1
        }
        first_token = false
    }

    if count < cap {
        out[count] = pack_token(0, flags: 0, offset: n, length: 0)
        count += 1
    }
    count
}
