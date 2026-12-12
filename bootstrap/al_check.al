mod al.bootstrap.checker

/// Stage-3 self-hosted static semantic, policy, linearity-container & secrecy checker in `al`.
///
/// Audits a parsed module (`src`, `tokens` from `al_lex.al`, `meta` from `al_parse.al`) and
/// returns `0` when valid or a non-zero diagnostic code:
///   1 = `proven`/`sealed` module missing `spec { ... }` on `pub fun`
///   2 = `sealed` module uses forbidden `unsafe` effect
///   3 = `seam` module exports open generic `pub fun<T>`
///   4 = `Arena`/`Shared` parameterized by a `linear` type (`Free` kind required)
///   5 = `reflect.declassify` used in runtime code (only allowed inside `spec`)
///   6 = `safe+` conditional `for` loop missing `limit` (without `effects div`)

pub fun chk_kind(_ tok: u64) -> u8
spec { effects total } {
    ((tok >> 56) & 0xFF) as u8
}

pub fun chk_len(_ tok: u64) -> usize
spec { effects total } {
    ((tok >> 32) & 0xFFFFF) as usize
}

pub fun chk_off(_ tok: u64) -> usize
spec { effects total } {
    (tok & 0xFFFFFFFF) as usize
}

pub fun chk_word(_ src: Span<u8>, _ tok: u64, expected: u64, expected_len: usize) -> bool
spec { effects total } {
    if chk_kind(tok) != 25 || chk_len(tok) != expected_len { return false }
    let off: usize = chk_off(tok)
    if off + expected_len > src.len { return false }
    var packed: u64 = 0
    for k in 0..expected_len {
        packed = packed | ((src[off + k] as u64) << ((k as u64) * 8))
    }
    packed == expected
}

pub fun chk_word_declassify(_ src: Span<u8>, _ tok: u64) -> bool
spec { effects total } {
    // "declassify" = 10 bytes: "declassi" (0x697373616c636564) + "fy" (0x66, 0x79)
    if chk_kind(tok) != 25 || chk_len(tok) != 10 { return false }
    let off: usize = chk_off(tok)
    if off + 10 > src.len { return false }
    var p8: u64 = 0
    for k in 0..8 {
        p8 = p8 | ((src[off + k] as u64) << ((k as u64) * 8))
    }
    p8 == 0x697373616c636564 && src[off + 8] == 0x66 && src[off + 9] == 0x79
}

pub fun is_known_linear_name(_ src: Span<u8>, _ tok: u64) -> bool
spec { effects total } {
    chk_word(src, tok, expected: 0x616e657241, expected_len: 5)          // Arena
    || chk_word(src, tok, expected: 0x74656b636f53, expected_len: 6)     // Socket
}

pub fun skip_balanced(_ tokens: Span<u64>, start: usize, open_k: u8, close_k: u8) -> usize
spec { effects total } {
    let n: usize = tokens.len
    if start >= n || chk_kind(tokens[start]) != open_k { return start }
    var i: usize = start + 1
    var depth: usize = 1
    for i < n && depth > 0 limit n - i {
        let k: u8 = chk_kind(tokens[i])
        if k == open_k { depth += 1 }
        else if k == close_k { depth -= 1 }
        i += 1
    }
    i
}

/// Checks `tokens` against `meta[0]` (policy) and `meta[1]` (isSeam).
/// Returns `0` if all checks pass, else the first failing diagnostic code (`1..6`).
pub fun al_check_module(_ src: Span<u8>, _ tokens: Span<u64>, _ meta: Span<u64>) -> u64
spec { effects total } {
    let n: usize = tokens.len
    let policy: u64 = meta[0]
    let is_seam: u64 = meta[1]

    var i: usize = 0
    var brace_depth: usize = 0
    var in_spec: bool = false
    var spec_depth: usize = 0
    var fn_allows_div: bool = false

    for i < n limit n - i {
        let t: u64 = tokens[i]
        let k: u8 = chk_kind(t)
        if k == 0 { break }

        // Track `{` / `}` depth and whether we are inside `spec { ... }`
        if k == 33 {
            brace_depth += 1
            i += 1
            continue
        }
        if k == 34 {
            if brace_depth > 0 { brace_depth -= 1 }
            if in_spec && brace_depth < spec_depth { in_spec = false }
            if brace_depth == 0 { fn_allows_div = false }
            i += 1
            continue
        }

        // Check `Arena<Linear>` / `Shared<Linear>` (`Free` kind rule!)
        if (chk_word(src, t, expected: 0x616e657241, expected_len: 5)
            || chk_word(src, t, expected: 0x646572616853, expected_len: 6))
            && i + 2 < n && chk_kind(tokens[i + 1]) == 45
        {
            if is_known_linear_name(src, tokens[i + 2]) { return 4 }
        }

        // Check `reflect.declassify` outside `spec`
        if !in_spec
            && chk_word(src, t, expected: 0x7463656c666572, expected_len: 7) // reflect
            && i + 2 < n && chk_kind(tokens[i + 1]) == 42
            && chk_word_declassify(src, tokens[i + 2])
        {
            return 5
        }

        // Check top-level `pub fun` rules (policy >= proven, seam open generics, sealed unsafe)
        if brace_depth == 0 && k == 3 && i + 1 < n && chk_kind(tokens[i + 1]) == 4 { // `pub fun`
            var j: usize = i + 3 // after `pub fun name`
            // Soundness Fix #7: open generics across `seam` forbidden!
            if is_seam != 0 && j < n && chk_kind(tokens[j]) == 45 {
                return 3
            }
            if j < n && chk_kind(tokens[j]) == 45 {
                j = skip_balanced(tokens, start: j, open_k: 45, close_k: 46)
            }
            // Skip parameter list `(...)`
            if j < n && chk_kind(tokens[j]) == 35 {
                j = skip_balanced(tokens, start: j, open_k: 35, close_k: 36)
            }
            // Skip optional `-> ReturnType` up to `spec` or `{`
            for j < n && chk_kind(tokens[j]) != 33 && !chk_word(src, tokens[j], expected: 0x63657073, expected_len: 4) limit n - j {
                j += 1
            }
            let has_spec: bool = j < n && chk_word(src, tokens[j], expected: 0x63657073, expected_len: 4)
            if policy >= 2 && !has_spec { return 1 }

            // Inspect `spec { ... }` for `unsafe` (forbidden in `sealed`) and `div`
            if has_spec && j + 1 < n && chk_kind(tokens[j + 1]) == 33 {
                let spec_end: usize = skip_balanced(tokens, start: j + 1, open_k: 33, close_k: 34)
                var s: usize = j + 2
                for s < spec_end limit spec_end - s {
                    if policy == 3 && chk_word(src, tokens[s], expected: 0x656661736e75, expected_len: 6) { // unsafe
                        return 2
                    }
                    if chk_word(src, tokens[s], expected: 0x766964, expected_len: 3) { // div
                        fn_allows_div = true
                    }
                    s += 1
                }
            }
        }

        // Entering `spec { ... }`
        if chk_word(src, t, expected: 0x63657073, expected_len: 4) && i + 1 < n && chk_kind(tokens[i + 1]) == 33 {
            in_spec = true
            spec_depth = brace_depth + 1
            i += 1
            continue
        }

        // Check conditional `for cond { ... }` has `limit` when policy >= safe && !fn_allows_div
        if k == 16 && policy >= 1 && !fn_allows_div {
            let is_range: bool = i + 2 < n && chk_kind(tokens[i + 1]) == 25 && chk_kind(tokens[i + 2]) == 20
            if !is_range {
                var j: usize = i + 1
                var found_limit: bool = false
                for j < n && chk_kind(tokens[j]) != 33 limit n - j {
                    if chk_word(src, tokens[j], expected: 0x74696d696c, expected_len: 5) { // limit
                        found_limit = true
                    }
                    j += 1
                }
                if !found_limit { return 6 }
            }
        }

        i += 1
    }
    0
}
