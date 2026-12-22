/// Formally verified Stage-1 static safety & policy auditor (`proven`, 0 OOB, 0 overflow).
proven mod al.compiler.checker

use compiler.parser.cursor

/// Self-hosted Stage-1 static safety & policy auditor scoped on `ModuleChecker`.
pub struct ModuleChecker {
    /// Exact 10-byte matcher for `declassify`.
    pub static fun isWordDeclassify(_ src: Span<u8>, _ tok: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000
    } {
        if tokenKind(tok) != 25 || tokenLength(tok) != 10 {
            return false
        }
        let off: usize = tokenOffset(tok)
        if off > src.count || 10 > src.count - off {
            return false
        }
        var p8: u64 = 0
        for k in 0..8 {
            p8 = p8 | ((src[off + k] as u64) << ((k as u64) * 8))
        }
        p8 == 0x697373616c636564 && src[off + 8] == 0x66 && src[off + 9] == 0x79
    }

    /// Returns `true` if `tok` names a built-in linear type (`Arena` or `Socket`).
    pub static fun isLinearTypeName(_ src: Span<u8>, _ tok: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000
    } {
        isWord(src, tok, expected: 0x616e657241, expectedLength: 5)
            || isWord(src, tok, expected: 0x74656b636f53, expectedLength: 6)
    }

    /// Returns `true` if `tok` names a `Free`-only container (`Arena` or `Shared`).
    pub static fun isFreeContainerName(_ src: Span<u8>, _ tok: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000
    } {
        isWord(src, tok, expected: 0x616e657241, expectedLength: 5)
            || isWord(src, tok, expected: 0x646572616853, expectedLength: 6)
    }

    /// Skips balanced delimiter pairs (`<...>`, `(...)`, `{...}`) starting at `start`.
    pub static fun skipBalanced(_ tokens: Span<u64>, start: usize, openK: u8, closeK: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= tokens.count && tokens.count <= 1_000_000_000
        ensures result >= start && result <= tokens.count
    } {
        let n: usize = tokens.count
        if start >= n || tokenKind(tokens[start]) != openK {
            return start
        }
        var i: usize = start + 1
        var depth: usize = 1
        for i < n && depth > 0 invariant i >= start + 1 && i <= n limit n - i {
            let k: u8 = tokenKind(tokens[i])
            if k == openK {
                depth = depth +% 1
            }
            else if k == closeK {
                depth -%= 1
            }
            i += 1
        }
        i
    }

    /// Scans a `spec { ... }` body for `unsafe` (forbidden in `sealed`) and `div`.
    pub static fun auditSpecEffects(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        at bracePosition: usize,
        policy: u64,
        divideFlag: inout Span<u8>,
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000
        requires bracePosition < tokens.count && divideFlag.count >= 4
        ensures result <= 2
    } {
        let end: usize = ModuleChecker.skipBalanced(tokens, start: bracePosition, openK: 33, closeK: 34)
        if bracePosition + 1 > end {
            return 0
        }
        var errCode: u64 = 0
        for s in (bracePosition + 1)..end invariant errCode <= 2 {
            if policy == 3 && isWord(src, tokens[s], expected: 0x656661736e75, expectedLength: 6) {
                errCode = 2
            } else if isWord(src, tokens[s], expected: 0x766964, expectedLength: 3) {
                divideFlag[3] = 1
            }
        }
        errCode
    }

    private static fun isDeclarationBoundary(_ k: u8) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        k == 34 || (k >= 3 && k <= 7)
    }

    /// Advances past generics, parameter list, and return type to reach `spec` or `{`.
    pub static fun findFunSpecOrBody(_ src: Span<u8>, _ tokens: Span<u64>, from start: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000 && start <= tokens.count
        ensures result >= start && result <= tokens.count
    } {
        let n: usize = tokens.count
        var j: usize = start
        if j < n && tokenKind(tokens[j]) == 45 {
            j = ModuleChecker.skipBalanced(tokens, start: j, openK: 45, closeK: 46)
        }
        if j < n && tokenKind(tokens[j]) == 35 {
            j = ModuleChecker.skipBalanced(tokens, start: j, openK: 35, closeK: 36)
        }
        for j < n && tokenKind(tokens[j]) != 33 && !isWord(src, tokens[j], expected: 0x63657073, expectedLength: 4) invariant j >= start && j <= n limit n - j {
            if ModuleChecker.isDeclarationBoundary(tokenKind(tokens[j])) {
                return n
            }
            j += 1
        }
        j
    }

    /// Audits one top-level `pub fun` signature (`1` = missing spec, `2` = unsafe in sealed, `3` = generic seam).
    pub static fun auditPublicFun(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        at pos: usize,
        policy: u64,
        isSeam: u64,
        divideFlag: inout Span<u8>,
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000
        requires pos < tokens.count && divideFlag.count >= 4
        ensures result <= 3
    } {
        let n: usize = tokens.count
        if pos + 3 > n {
            return 0
        }
        if isSeam != 0 && pos + 3 < n && tokenKind(tokens[pos + 3]) == 45 {
            return 3
        }
        let j: usize = ModuleChecker.findFunSpecOrBody(src, tokens, from: pos + 3)
        let hasSpec: bool = j < n && isWord(src, tokens[j], expected: 0x63657073, expectedLength: 4)
        if policy >= 2 && !hasSpec {
            return 1
        }
        if hasSpec && j + 1 < n && tokenKind(tokens[j + 1]) == 33 {
            return ModuleChecker.auditSpecEffects(src, tokens, at: j + 1, policy: policy, &divideFlag)
        }
        0
    }

    /// Returns `true` if the `for` loop at `pos` is a bounded range or carries a `limit` clause.
    pub static fun hasLoopLimit(_ src: Span<u8>, _ tokens: Span<u64>, at pos: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000 && pos < tokens.count
    } {
        let n: usize = tokens.count
        if pos + 2 < n && tokenKind(tokens[pos + 1]) == 25 && tokenKind(tokens[pos + 2]) == 20 {
            return true
        }
        var j: usize = pos + 1
        for j < n && tokenKind(tokens[j]) != 33 invariant j >= pos + 1 && j <= n limit n - j {
            if isWord(src, tokens[j], expected: 0x74696d696c, expectedLength: 5) {
                return true
            }
            j += 1
        }
        false
    }

    /// Checks token-level safety rules (`4` = Linear in Arena/Shared, `5` = runtime `reflect.declassify`).
    pub static fun checkTokenSafety(_ src: Span<u8>, _ tokens: Span<u64>, at i: usize, inSpec: bool) -> u64
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000 && i < tokens.count
        ensures result == 0 || result == 4 || result == 5
    } {
        let n: usize = tokens.count
        let t: u64 = tokens[i]
        if ModuleChecker.isFreeContainerName(src, t) && i + 2 < n && tokenKind(tokens[i + 1]) == 45 {
            if ModuleChecker.isLinearTypeName(src, tokens[i + 2]) {
                return 4
            }
        }
        if !inSpec && isWord(src, t, expected: 0x7463656c666572, expectedLength: 7) && i + 2 < n {
            if tokenKind(tokens[i + 1]) == 42 && ModuleChecker.isWordDeclassify(src, tokens[i + 2]) {
                return 5
            }
        }
        0
    }

    /// Marks `state[1] = 1` when entering a `spec { ... }` block.
    pub static fun enterSpecIfNeeded(_ src: Span<u8>, _ tokens: Span<u64>, at i: usize, state: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000
        requires i < tokens.count && state.count >= 4
    } {
        if isWord(src, tokens[i], expected: 0x63657073, expectedLength: 4)
            && i + 1 < tokens.count && tokenKind(tokens[i + 1]) == 33
        {
            state[1] = 1
            state[2] = state[0] +% 1
        }
    }

    /// Audits one token at `i` inside `ModuleChecker.check`.
    pub static fun checkStep(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        at i: usize,
        _ meta: Span<u64>,
        state: inout Span<u8>,
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000
        requires i < tokens.count && meta.count >= 2 && state.count >= 4
        ensures result <= 6
    } {
        let k: u8 = tokenKind(tokens[i])
        let err: u64 = ModuleChecker.checkTokenSafety(src, tokens, at: i, inSpec: state[1] != 0)
        if err != 0 {
            return err
        }
        if state[0] == 0 && k == 3 && i + 1 < tokens.count && tokenKind(tokens[i + 1]) == 4 {
            let functionError: u64 = ModuleChecker.auditPublicFun(
                src,
                tokens,
                at: i,
                policy: meta[0],
                isSeam: meta[1],
                &state,
            )
            if functionError != 0 {
                return functionError
            }
        }
        ModuleChecker.enterSpecIfNeeded(src, tokens, at: i, &state)
        let isLoopKw: bool = k == 16 || isWord(src, tokens[i], expected: 0x656c696877, expectedLength: 5)
        if isLoopKw && meta[0] >= 1 && state[3] == 0 && !ModuleChecker.hasLoopLimit(src, tokens, at: i) {
            return 6
        }
        0
    }

    /// Checks a tokenized module against policy, `seam`, `Free`/`Linear`, `reflect.declassify`, and `limit`.
    /// Returns `0` when valid or diagnostic code `1..6`.
    pub static fun check(_ src: Span<u8>, _ tokens: Span<u64>, _ meta: Span<u64>, state: inout Span<u8>) -> u64
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000
        requires meta.count >= 2 && state.count >= 4
        ensures result <= 6
    } {
        let n: usize = tokens.count
        state[0] = 0
        state[1] = 0
        state[2] = 0
        state[3] = 0

        for i in 0..n {
            let k: u8 = tokenKind(tokens[i])
            if k == 0 {
                return 0
            }
            if k == 33 {
                state[0] +%= 1
                continue
            }
            if k == 34 {
                state[0] = state[0] > 0 ? state[0] - 1 : 0
                if state[1] != 0 && state[0] < state[2] {
                    state[1] = 0
                }
                if state[0] == 0 {
                    state[3] = 0
                }
                continue
            }
            let stepError: u64 = ModuleChecker.checkStep(src, tokens, at: i, meta, &state)
            if stepError != 0 {
                return stepError
            }
        }
        0
    }
}

/// C-ABI entry point forwarding to `ModuleChecker.check`.
pub fun al_check_module(_ src: Span<u8>, _ tokens: Span<u64>, _ meta: Span<u64>, state: inout Span<u8>) -> u64
spec {
    effects no_alloc, no_recursion
    requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000
    requires meta.count >= 2 && state.count >= 4
    ensures result <= 6
} {
    ModuleChecker.check(src, tokens, meta, &state)
}

test "ModuleChecker accepts a clean token stream with zero diagnostics" {
    let src: Span<u8> = "mod demo"
    var toks = Span<u64>(stack: 3)
    toks[0] = ((1 as u64) << 56) | ((3 as u64) << 32) | 0
    toks[1] = ((25 as u64) << 56) | ((4 as u64) << 32) | 4
    toks[2] = 0
    let meta: Span<u64> = [0, 3]
    var st = Span<u8>(stack: 4)
    expect(al_check_module(src, toks, meta, &st) == 0)
}
